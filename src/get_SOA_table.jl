# The registry describes the artifact. There is no identity inference for external files.
const ARTIFACT_TREE = "5edc97f38ebd48e5d040a720f9bd9afd43f299d2"
struct Recipe
    fields::Vector{String}
    blocks::Vector{Tuple{Int, Symbol, Int, Int, Int}}
    coverage::Vector{AxisCoverage}
end
function _records(name)
    path = joinpath(@__DIR__, "..", "data", name * ".tsv")
    include_dependency(path)
    return [String.(split(s, '\t')) for s in Iterators.drop(eachline(path), 1)]
end
function _registry()
    recipes = Dict{Tuple{Int, Symbol}, Recipe}()
    index = Dict{String, Vector{Int}}()
    components = Dict{Int, Vector{Recipe}}()
    for r in _records("components")
        id, key = parse(Int, r[1]), Symbol(r[2])
        length(r) == 16 || error("invalid registry row $id")
        r[4] in ("mortality", "data", "decrement", "scale") || error("invalid kind $id")
        if r[4] == "mortality"
            r[5:6] == ["probability", "death"] && r[8:9] == ["year", "Absolute"] || error("invalid mortality semantics $id")
        elseif r[4] == "decrement"
            r[5] == "probability" && r[8] != "-" || error("invalid decrement semantics $id")
        elseif r[4] == "scale"
            r[5] == "improvement" || error("invalid scale semantics $id")
        end
        recipe = Recipe(r, [], [])
        haskey(recipes, (id, key)) && error("duplicate component $id $key")
        recipes[id, key] = recipe
        push!(get!(components, id, Recipe[]), recipe)
        ids = get!(index, r[3], Int[])
        id in ids || push!(ids, id)
    end
    for (id, key, n, role, divisor, offset, sign) in _records("blocks")
        role in ("values", "select", "ultimate") && parse(Int, divisor) > 0 || error("invalid recipe $id")
        sign in ("1", "-1") || error("invalid sign for $id")
        axes = recipes[parse(Int, id), Symbol(key)].fields[7]
        offset == "0" || endswith(axes, ",calendar_year") || (role == "select" && offset == "1") || error("unsupported duration offset $id")
        push!(
            recipes[parse(Int, id), Symbol(key)].blocks,
            (parse(Int, n), Symbol(role), parse(Int, divisor), parse(Int, offset), parse(Int, sign))
        )
    end
    for (id, key, axis, kind, bounds) in _records("coverage")
        r = recipes[parse(Int, id), Symbol(key)]
        split(r.fields[7], ',')[length(r.coverage) + 1] == axis || error("wrong axis $axis")
        intervals = map(split(bounds == "-" ? "" : bounds, ','; keepempty = false)) do bound
            x, lo, hi = split(bound, ':')
            parse(Int, x) => LabelInterval(parse(Int, lo), hi == "*" ? nothing : parse(Int, hi))
        end
        push!(r.coverage, AxisCoverage(getproperty(LabelCoverage, Symbol(uppercasefirst(kind))), Tuple(intervals)))
    end
    for (id, rs) in components, r in rs
        r.fields[16] == first(rs).fields[16] || error("inconsistent file digest $id")
        roles = getindex.(r.blocks, 2)
        (
            all(==(:values), roles) || (
                length(roles) > 1 && last(roles) == :ultimate &&
                    all(==(:select), roles[1:(end - 1)])
            )
        ) || error("inconsistent block roles $id")
        # projections read the open last-year band, so the rule recorded next to it must agree
        repeats = r.fields[4] == "scale" && any(b -> isnothing(last(b).hi), last(r.coverage).bounds)
        repeats == (r.fields[12] == "repeat_last_year") || error("extrapolation contradicts the year coverage of $id")
    end
    # Retain unambiguous pre-refresh RP-2000 spellings.
    index["RP-2000 - 1992 Base Mortality Table - Male Aggregate – Combined Healthy"] = [987]
    index["RP-2000 - 1992 Base Mortality Table - Female Aggregate - Combined Healthy"] = [991]
    return components, index
end
const _REGISTRY, table_source_map = _registry()
function _id(name::AbstractString)
    ids = get(table_source_map, name, Int[])
    if isempty(ids)
        similar, _ = StringDistances.findnearest(
            name, collect(keys(table_source_map)),
            StringDistances.Partial(StringDistances.Levenshtein())
        )
        throw(ArgumentError("unknown table $name, closest name is $similar"))
    end
    length(ids) == 1 || throw(ArgumentError("ambiguous name $name, choose an id from $ids"))
    return only(ids)
end
const _RAW_CACHE = Dict{Int, RawTable}()
const _CACHE_LOCK = ReentrantLock()
function _raw(id)
    haskey(_REGISTRY, id) || throw(ArgumentError("unknown SOA id $id"))
    return lock(_CACHE_LOCK) do
        get!(_RAW_CACHE, id) do
            path = joinpath(artifact"mort.soa.org", "t$id.xml")
            bytes = read(path)
            bytes2hex(sha256(bytes)) == first(_REGISTRY[id]).fields[16] ||
                error("SOA $id changed, review the registry before interpreting")
            raw = _parse_raw(_xml_string(bytes), path)
            raw.metadata.id == string(id) || error("wrong table identity $id")
            sort([b[1] for r in _REGISTRY[id] for b in r.blocks]) == collect(eachindex(raw.blocks)) ||
                error("invalid block partition for SOA $id")
            raw
        end
    end
end
"""
    rawtable(id::Int)
    rawtable(path::AbstractString)
    rawtable(file::CSV.File)

Read a bundled ID, local XTbML file or SOA-format CSV into a `RawTable`.
Load CSV.jl first for the CSV method and use `header=false`. Strings are paths.
Each block's `values` array uses positions in its `labels`, before scaling or
duration adjustments. A published blank is `missing`.
"""
rawtable(id::Int) = deepcopy(_raw(id))

function _normalize(block, divisor, sign = 1)
    v = block.values
    clean = any(ismissing, v) ? copy(v) : Float64.(v)
    sign == -1 && (clean .= .-clean)
    return divisor == 1 ? clean : clean ./ divisor
end
function _reindex(block, offset)
    iszero(offset) && return block.labels
    x, d = block.labels
    return x, _labels(collect(d) .+ offset)
end
function _stitch(raw, entries)
    parts = [
        (_normalize(raw.blocks[n], divisor, sign), _reindex(raw.blocks[n], offset))
            for (n, _, divisor, offset, sign) in entries
    ]
    length(parts) == 1 && return only(parts)
    tail = Base.tail(first(parts)[2])
    all(p -> Base.tail(p[2]) == tail, parts) || error("incompatible blocks")
    labels = reduce(vcat, [collect(p[2][1]) for p in parts])
    allunique(labels) || throw(ArgumentError("duplicate coordinate across blocks"))
    v = reduce(vcat, first.(parts))
    order = sortperm(labels)
    return selectdim(v, 1, order) |> copy, (_labels(labels[order]), tail...)
end

function _select_ultimate(s, u, md)
    x, d, a = md.info.axes
    ultimate = _store(u, (a,))
    if x.coverage.kind != LabelCoverage.Exact || !(x.labels isa UnitRange)
        return MortalityTable(GroupedRows(s), ultimate; metadata = md)
    end
    rows = map(enumerate(x.labels)) do (i, age)
        n = min(length(d.labels), last(a.labels) - age + 1)
        n >= 1 && all(ismissing, view(s, i, (n + 1):size(s, 2))) ||
            throw(ArgumentError("select rates extend beyond ultimate support at $age"))
        row = s[i, 1:n]
        v = any(ismissing, row) ? row : collect(skipmissing(row))
        _select_row(age, v, ultimate)
    end
    T = mapreduce(typeof, (a, b) -> Union{a, b}, rows)
    return MortalityTable(OffsetArray(Vector{T}(rows), first(x.labels) - 1), ultimate; metadata = md)
end

const _periods = Dict("-" => nothing, "year" => Year(1), "week" => Week(1), "month" => Month(1), "day" => Day(1))
_int_or_none(x) = x == "-" ? nothing : parse(Int, x)
# Hash logical fields, never display output. Length prefixes distinguish missing
# strings, empty strings and adjacent fields. Preserve binary64 values exactly.
_field(io, ::Nothing) = print(io, "-:")
_field(io, x::Float64) = _field(io, string(reinterpret(UInt64, x); base = 16))
function _field(io, x)
    value = string(x)
    return print(io, sizeof(value), ':', value)
end
function _content_digest(raw, blocks)
    io = IOBuffer()
    for k in blocks
        b = raw.blocks[k]
        _field(io, b.description)
        _field(io, b.scaling_factor)
        _field(io, length(b.definitions))
        for a in b.definitions, v in _fields(a)
            _field(io, v)
        end
        _field(io, length(b.labels))
        for labels in b.labels
            _field(io, length(labels))
            for x in labels
                _field(io, x)
            end
        end
        for x in b.values
            write(io, ismissing(x) ? 0x00 : 0x01)
            ismissing(x) || write(io, hton(reinterpret(UInt64, x)))
        end
    end
    return bytes2hex(sha256(take!(io)))
end
function _recipe_digest(r)
    io = IOBuffer()
    for x in r.fields[1:15]
        _field(io, x)
    end
    for b in r.blocks, x in b
        _field(io, x)
    end
    for a in r.coverage
        _field(io, a.kind)
        for (label, interval) in a.bounds
            _field(io, label)
            _field(io, interval.lo)
            _field(io, interval.hi)
        end
    end
    return bytes2hex(sha256(take!(io)))
end
function _component(raw, r)
    id, key, name, kind, measure, event, axesstr, period, basis, age, year, rule, evidence, exposure, note, filehash = r.fields
    sel = first(r.blocks)[2] == :select
    data, labels = _stitch(raw, sel ? r.blocks[1:(end - 1)] : r.blocks)
    if sel
        # A reviewed select block with a single physical age axis covers
        # exactly one year. The duration coordinate is implicit in its role.
        if length(labels) == 1
            data = reshape(data, :, 1)
            labels = (only(labels), 1:1)
        end
        u, ulabels = _stitch(raw, [last(r.blocks)])
        labels = (labels..., ulabels...)
    end
    names = Symbol.(split(axesstr, ','))
    length(names) == length(labels) == length(r.coverage) || error("wrong axes on $id")
    axs = ntuple(i -> TableAxis(names[i], labels[i], r.coverage[i]), length(labels))
    blocks = Tuple(first.(r.blocks))
    content = length(raw.blocks) == length(blocks) ? filehash : _content_digest(raw, blocks)
    src = SOASource(parse(Int, id), blocks, content, _recipe_digest(r), ARTIFACT_TREE)
    info = TableInfo(
        measure = Symbol(measure), event = Symbol(event), axes = axs, period = _periods[period],
        basis = getproperty(ProbabilityBasis, Symbol(basis)), age_basis = age == "-" ? nothing : Symbol("age_", age),
        base_year = _int_or_none(year), time_basis = year == "-" ? TimeBasis.Unspecified : TimeBasis.Period,
        source = src, notes = isempty(note) ? () : (note,)
    )
    md = _withinfo(raw.metadata, info)
    if kind == "mortality"
        return sel ? _select_ultimate(data, u, md) : MortalityTable(_store(data, axs); metadata = md)
    end
    values = sel ? Regions(_store(data, Base.front(axs)), _store(u, (last(axs),))) : _store(data, axs)
    kind == "decrement" && return DecrementTable(values, md)
    kind == "scale" && return ImprovementScale(values, md)
    return DataTable(values, md)
end

"""
    table(key)
    table(T, key)

Load by integer SOA ID or exact, unambiguous name. Each call owns its arrays.
The optional type `T` requests a supported interpretation of that type and
raises an `ArgumentError` if there is none. It does not convert the numbers
into another measure. `get_SOA_table` is the exported alias.
"""
function table(id::Int)
    raw = _raw(id)
    rr = _REGISTRY[id]
    length(rr) == 1 && return _component(raw, only(rr))
    return TableSet([Symbol(r.fields[2]) => _component(raw, r) for r in rr], raw.metadata)
end
table(name::AbstractString) = table(_id(name))
# Future reviewed alternatives can implement _alternative for a specific type and id.
_alternative(::Type{T}, id) where {T} = nothing
function table(::Type{T}, key) where {T <: ActuarialTable}
    t = table(key)
    t isa T && return t
    other = _alternative(T, key isa AbstractString ? _id(key) : key)
    other isa T && return other
    throw(ArgumentError("$key gives $(nameof(typeof(t))), no reviewed $T interpretation"))
end
"""
    get_SOA_table(key)
    get_SOA_table(T, key)

Exported alias for [`table`](@ref). Load a bundled file by integer SOA ID or
unambiguous name. The result can be a [`TableSet`](@ref) or a single component.
"""
const get_SOA_table = table
tableinfo(k::Union{Int, AbstractString}) = tableinfo(table(k))

function MortalityTable(raw::RawTable)
    n = length(raw.blocks)
    n in (1, 2) || throw(ArgumentError("$(raw.metadata.name) has $n blocks; expected ultimate rates, or select rates and then ultimate rates"))
    s, b = n == 1 ? nothing : first(raw.blocks), last(raw.blocks)
    length(b.labels) == 1 && b.labels[1] isa UnitRange || throw(ArgumentError("expected consecutive ultimate ages"))
    u = _store(_normalize(b, 1), (TableAxis(:attained_age, b.labels[1]),))
    isnothing(s) && return MortalityTable(u; metadata = raw.metadata)
    length(s.labels) == 2 && all(x -> x isa UnitRange, s.labels) && first(s.labels[2]) == 1 ||
        throw(ArgumentError("expected exact issue ages and one-based duration"))
    a = (TableAxis(:issue_age, s.labels[1]), TableAxis(:duration, s.labels[2]), TableAxis(:attained_age, b.labels[1]))
    info = TableInfo(measure = :probability, event = :death, basis = ProbabilityBasis.Absolute, axes = a)
    return _select_ultimate(_normalize(s, 1), collect(u), _withinfo(raw.metadata, info))
end
function _external(raw)
    tables = map(enumerate(raw.blocks)) do (i, b)
        a = ntuple(k -> TableAxis(Symbol("axis", k), b.labels[k], AxisCoverage(LabelCoverage.Unknown, ())), length(b.labels))
        info = TableInfo(measure = :unresolved, event = :none, axes = a, period = nothing)
        Symbol("block_", i) => DataTable(_store(b.values, a), _withinfo(raw.metadata, info))
    end
    return length(tables) == 1 ? last(only(tables)) : TableSet(tables, raw.metadata)
end
"""
    read_tables()
    read_tables(dir)

Return a dictionary keyed by relative path. Without a directory this loads the
classified catalogue under filenames such as `"t1118.xml"`. With a directory it
reads files ending in `.xml` recursively, skipping filenames beginning with a dot.
Each external block remains unresolved because no registry entry identifies it.
"""
function read_tables(dir = nothing)
    isnothing(dir) && return Dict{String, ActuarialTable}("t$id.xml" => table(id) for id in keys(_REGISTRY))
    return Dict{String, ActuarialTable}(
        relpath(joinpath(root, f), dir) => _external(rawtable(joinpath(root, f)))
            for (root, _, files) in walkdir(dir) for f in files if endswith(f, ".xml") && !startswith(f, ".")
    )
end
