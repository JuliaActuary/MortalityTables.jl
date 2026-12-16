# Labels and coverage live in metadata. Irregular regions store values by position.
struct GroupedRows{A}
    values::A
end
Base.getindex(::GroupedRows, i...) = throw(ArgumentError("grouped issue ages require rates(t; issue_age)"))
Base.isequal(a::GroupedRows, b::GroupedRows) = isequal(a.values, b.values)
Base.hash(r::GroupedRows, h::UInt) = _hash_rates(r.values, h)
struct Regions{S, U}
    select::S
    ultimate::U
end
for T in (:DecrementTable, :DataTable)
    @eval struct $T{A} <: ActuarialTable
        values::A
        metadata::TableMetaData
        function $T(values::A, metadata::TableMetaData) where {A}
            isnothing(metadata.info) && throw(ArgumentError("table requires an interpretation"))
            return new{A}(values, metadata)
        end
    end
end

"""
    DecrementTable(v; event, axis=:duration, period=Year(1),
                   basis=ProbabilityBasis.Unknown, age_basis=nothing)

Construct a series of probabilities for an event such as `:lapse`. Supply a
vector of probabilities or `missing` entries. A symbolic axis uses the indices
of `v` as labels. For different increasing integer labels, pass
`TableAxis(name, labels)`. The default period is one year.

Check [`ProbabilityBasis`](@ref) before combining exits. For annual rates,
[`rates`](@ref) takes the policy's issue age and a horizon in years.
"""
DecrementTable

"""
    DataTable

A component holding data such as survivor counts, central rates, costs or
factors. Check [`tableinfo`](@ref) for the measure and period. A measure of
`:unresolved` means the catalogue has no established interpretation.

Use [`axislabels`](@ref) to inspect the grid. For survivor counts at consecutive
exact ages, [`lives_to_rates`](@ref) converts the counts to annual mortality.
"""
DataTable

"""
    ImprovementScale(v; ages=axes(v, 1), years=nothing, extrapolation=:error)

Annual proportional changes to mortality. A positive value reduces the death
probability. A vector supplies one change per age, repeated each year. For a
matrix, supply `ages` for the rows and `years` for the calendar years ending
each improvement step across columns.

Use `extrapolation=:repeat_last_year` only if the last column applies to later
years. Apply the scale to a base table with [`improve`](@ref) or [`cohort`](@ref).
"""
struct ImprovementScale{A} <: ActuarialTable
    values::A
    metadata::TableMetaData
    extrapolation::Symbol
    function ImprovementScale(values::A, metadata::TableMetaData, rule = :error) where {A}
        isnothing(metadata.info) && throw(ArgumentError("scale requires an interpretation"))
        rule in (:error, :repeat_last_year) || throw(ArgumentError("unknown extrapolation rule"))
        return new{A}(values, metadata, rule)
    end
end

"""
    TableSet

Named components of one file, in file order. Inspect `keys(s)`, `pairs(s)` or
`length(s)`. Use a name such as `s[:employee]` to choose a population, or
`s[i]` for the component at one-based position `i`.

Call [`tableinfo`](@ref) on the chosen component. Other components can have
different populations, periods or measures.
"""
struct TableSet <: ActuarialTable
    tables::Vector{Pair{Symbol, ActuarialTable}}
    metadata::TableMetaData
    function TableSet(tables, metadata)
        allunique(first.(tables)) && isnothing(metadata.info) || throw(ArgumentError("invalid table set"))
        return new(tables, metadata)
    end
end
Base.keys(s::TableSet) = first.(s.tables)
Base.pairs(s::TableSet) = copy(s.tables)
Base.length(s::TableSet) = length(s.tables)
Base.getindex(s::TableSet, i::Integer) = last(s.tables[i])
function Base.getindex(s::TableSet, k::Symbol)
    i = findfirst(==(k), keys(s))
    isnothing(i) && throw(KeyError(k))
    return s[i]
end

"""
    tableinfo(t)
    tableinfo(key)

Return the `TableInfo` record for one component, including its measure, event,
axes, period, probability basis, source and notes. An integer SOA ID or table
name loads the corresponding bundled table first.

For a [`TableSet`](@ref), choose one component, for example
`tableinfo(table(3142)[:employee])`. A hand-built mortality table without a
record gets the interpretation implied by its type and `source = nothing`.
"""
tableinfo(s::TableSet) = throw(ArgumentError("choose a component from $(keys(s))"))
tableinfo(t::ActuarialTable) = t.metadata.info::TableInfo
function tableinfo(t::MortalityTable)
    !isnothing(t.metadata.info) && return t.metadata.info
    age = TableAxis(:attained_age, axes(t.ultimate, 1))
    # Legacy preassembled rows have no record of their splice point.
    axs = t isa UltimateTable ? (age,) : (TableAxis(:issue_age, axes(t.select, 1)), age)
    return TableInfo(measure = :probability, event = :death, axes = axs, basis = ProbabilityBasis.Absolute)
end

function DecrementTable(
        v::AbstractVector; event, axis = :duration, period = Year(1),
        basis = ProbabilityBasis.Unknown, age_basis = nothing
    )
    event in (
        :lapse, :death, :total_termination, :disability, :recovery, :claim_termination,
        :accidental_death, :remarriage, :incidence,
    ) || throw(ArgumentError("unknown event $event"))
    all(q -> ismissing(q) || isfinite(q) && 0 <= q <= 1, v) || throw(DomainError(v, "invalid probability"))
    period > zero(period) || throw(ArgumentError("period must be positive"))
    basis == ProbabilityBasis.NotApplicable && throw(ArgumentError("probabilities need a basis or Unknown"))
    a = axis isa TableAxis ? axis : TableAxis(axis, axes(v, 1))
    length(a.labels) == length(v) || throw(DimensionMismatch("rate labels"))
    info = TableInfo(; measure = :probability, event, period, basis, age_basis, axes = (a,))
    return DecrementTable(_store(collect(v), (a,)), TableMetaData(; info))
end

const ValueTable = Union{DataTable, ImprovementScale, DecrementTable}
_regions(t::ValueTable) = t.values isa Regions
_regions(t::MortalityTable) = t isa SelectUltimateTable
function _axes(t, region)
    a = tableinfo(t).axes
    !_regions(t) && return a
    return region === :ultimate ? (last(a),) : Base.front(a)
end

"""
    axislabels(t; region=:select)

Return the typed grid's labels as a named tuple keyed by axis name. For a table
with two regions, the default gives the select labels. Pass `region=:ultimate`
for the tail. To find the label covering an actual policy age, use [`locate`](@ref).
"""
axislabels(t::ActuarialTable; region = :select) =
    (; (a.name => a.labels for a in _axes(t, region))...)
function _store(v, axs)
    size(v) == map(a -> length(a.labels), axs) || throw(DimensionMismatch("axes disagree with values"))
    return all(a -> a.labels isa UnitRange, axs) ? OffsetArray(v, map(a -> a.labels, axs)...) : v
end
function _position(a, x)
    j = findfirst(==(x), a.labels)
    isnothing(j) && throw(KeyError(a.name => x))
    return j
end
function _lookup(v, axs, coords)
    length(axs) == length(coords) && all(a -> haskey(coords, a.name), axs) ||
        throw(ArgumentError("expected coordinates $(map(a -> a.name, axs))"))
    idx = ntuple(length(axs)) do i
        a = axs[i]
        _position(a, coords[a.name]) + firstindex(v, i) - 1
    end
    return v[idx...]
end
function _covered_label(t, a, x, allow = false)
    x isa Integer || throw(ArgumentError("expected integer $(a.name)"))
    a.coverage.kind == LabelCoverage.Unknown && throw(ArgumentError("unknown coverage on $(a.name)"))
    for (label, b) in a.coverage.bounds
        if b.lo <= x && (isnothing(b.hi) || x < b.hi)
            isnothing(b.hi) && x != label && !allow &&
                throw(ArgumentError("open band on $(a.name) requires allow_open_band=true"))
            return label
        end
    end
    x in a.labels || _unsupported(t, a.name, x, a.labels)
    return x
end
function _mapcoords(t, axs, c, allow)
    labels = map(axs) do a
        haskey(c, a.name) || throw(ArgumentError("missing $(a.name)"))
        a.name => _covered_label(t, a, c[a.name], allow)
    end
    return (; labels...)
end
function _selectcell(t, c)
    if t isa SelectUltimateTable && !(t.select isa GroupedRows)
        length(c) == 2 && haskey(c, :issue_age) && haskey(c, :duration) ||
            throw(ArgumentError("expected issue_age and duration"))
        row = t.select[c.issue_age]
        ismissing(row) && throw(ArgumentError("missing selected row $(c.issue_age)"))
        return row[c.issue_age + c.duration - 1]
    end
    v = t isa SelectUltimateTable ? t.select.values : t.values.select
    return _lookup(v, _axes(t, :select), c)
end
function Base.getindex(t::Union{MortalityTable, ValueTable}, cell::NamedTuple)
    region = only(keys(cell))
    c = only(values(cell))
    if region === :select && _regions(t)
        return _selectcell(t, c)
    elseif region === :ultimate && (t isa MortalityTable || _regions(t))
        v = t isa MortalityTable ? t.ultimate : t.values.ultimate
        return _lookup(v, _axes(t, :ultimate), c)
    elseif region === :values && t isa ValueTable && !_regions(t)
        return _lookup(t.values, tableinfo(t).axes, c)
    end
    throw(ArgumentError("unknown region $region"))
end

"""
    locate(t, actual::NamedTuple; select=true, allow_open_band=false)

Translate actual policy coordinates into a region and labels. Read the value
with `t[locate(t, actual)]`. For a select policy give `issue_age` and either
`duration` (starting at 1) or `attained_age`. If both are given they must agree.
Use `select=false` to request ultimate rates. Supply other required axes by name.

Coverage must be known. Set `allow_open_band=true` to use a documented open band
beyond its label. This does not extrapolate a closed band.
"""
function locate(t::ActuarialTable, actual::NamedTuple; select = true, allow_open_band = false)
    axs = tableinfo(t).axes
    all(
        k -> k in (:issue_age, :duration, :attained_age, :calendar_year) ||
            any(a -> a.name == k, axs), keys(actual)
    ) || throw(ArgumentError("unknown coordinate"))
    x = get(actual, :issue_age, nothing)
    d = get(actual, :duration, nothing)
    age = get(actual, :attained_age, nothing)
    if !isnothing(x)
        if !isnothing(d)
            isnothing(age) || age == x + d - 1 || throw(ArgumentError("inconsistent coordinates"))
            age = x + d - 1
        elseif !isnothing(age)
            d = age - x + 1
        end
    end
    isnothing(d) || d >= 1 || throw(DomainError(d, "duration starts at one"))
    c = (; actual..., attained_age = age, duration = d)
    if _regions(t) && select
        if first(axs).name === :attained_age
            isnothing(d) && throw(ArgumentError("need duration"))
            if d <= last(axs[2].labels)
                return (select = _mapcoords(t, Base.front(axs), c, allow_open_band),)
            end
            return (ultimate = _mapcoords(t, (last(axs),), c, allow_open_band),)
        end
        (isnothing(x) || isnothing(d)) && throw(ArgumentError("need issue_age and duration or attained_age"))
        label = _covered_label(t, first(axs), x, allow_open_band)
        if length(axs) == 2 || d <= last(axs[2].labels)
            return (select = (issue_age = label, duration = d),)
        end
        if t isa SelectUltimateTable && !(t.select isa GroupedRows) && checkbounds(Bool, t.ultimate, age)
            isequal(t.select[x][age], t.ultimate[age]) ||
                throw(ArgumentError("inconsistent ultimate at age $age in issue row $x"))
        end
    end
    if t isa MortalityTable || _regions(t)
        return (ultimate = _mapcoords(t, (last(axs),), c, allow_open_band),)
    end
    return (values = _mapcoords(t, axs, c, allow_open_band),)
end

function Base.getindex(t::ValueTable, i::Integer; kw...)
    axs = tableinfo(t).axes
    isempty(kw) && length(axs) == 1 || throw(ArgumentError("name the coordinates"))
    return _lookup(t.values, axs, NamedTuple{(first(axs).name,)}((i,)))
end
Base.getindex(t::ValueTable, i::Integer, j::Integer, rest...) = throw(ArgumentError("name the coordinates"))
function Base.getindex(t::ValueTable; kw...)
    c = (; kw...)
    !_regions(t) && return _lookup(t.values, tableinfo(t).axes, c)
    first(tableinfo(t).axes).name === :attained_age && return _selectcell(t, c)
    if haskey(c, :attained_age)
        length(c) == 2 && haskey(c, :issue_age) || throw(ArgumentError("expected issue_age and attained_age"))
        a = first(tableinfo(t).axes)
        a.coverage.kind == LabelCoverage.Exact && !any(p -> first(p) == c.issue_age, a.coverage.bounds) ||
            throw(ArgumentError("grouped issue ages require duration"))
        return t[locate(t, c)]
    end
    return _selectcell(t, c)
end

"""
    rawvalues(t)
    rawvalues(t; region)
    rawvalues(t; issue_age)

Return the stored array **after** normalization. Edits change the table.
To inspect the original published cells use [`rawtable`](@ref).

For a decrement, data or scale grid the labels must be consecutive. If there
are two regions, choose `region=:select` or `region=:ultimate`. For select
mortality, give an exact `issue_age` or choose `region=:ultimate`. For grouped
issue ages or a checked copy use [`rates`](@ref).
"""
function rawvalues(t::ValueTable; region = nothing)
    v = t.values
    if _regions(t)
        region in (:select, :ultimate) || throw(ArgumentError("choose a region"))
        v = getproperty(v, region)
    end
    v isa OffsetArray || throw(ArgumentError("irregular labels, use axislabels and rawtable"))
    return v
end
rawvalues(t::UltimateTable) = t.ultimate
function rawvalues(t::SelectUltimateTable; issue_age = nothing, region = nothing)
    region === :ultimate && return t.ultimate
    isnothing(issue_age) && throw(ArgumentError("specify issue_age or region=:ultimate"))
    return t.select[issue_age]
end

"""
    covered_through(t::MortalityTable; issue_age, select=true)

Return the endpoint of the last interval in the selected row or ultimate vector.
This describes the available age range. Use `rates` to validate the cells on a
particular path and `omega` for the final label of a shortened vector.
"""
function covered_through(t::MortalityTable; issue_age, select = true)
    if select && t isa SelectUltimateTable && !(t.select isa GroupedRows)
        checkbounds(Bool, t.select, issue_age) || _unsupported(t, :issue_age, issue_age, axes(t.select, 1))
        row = t.select[issue_age]
        ismissing(row) && throw(ArgumentError("missing row at issue age $issue_age"))
        return lastindex(row) + 1
    end
    return lastindex(t.ultimate) + 1
end

"""
    rates(t; issue_age, issue_year=nothing, years=nothing,
          select=true, allow_open_band=false)

Return a checked copy of annual probabilities indexed by attained age starting
at `issue_age`. For mortality the default extends to the end of coverage. For a
`DecrementTable` give a positive integer `years`. The returned vector carries no
event or probability basis, so keep the component's interpretation separately.

Pass `issue_year` for a calendar-year axis. A cohort fixes the year for each
starting age, so `issue_year` is optional there and a conflicting year raises an
error. Selection and band options follow [`locate`](@ref).
Missing, nonfinite or out-of-range rates on the requested path raise a `DomainError`.
"""
function rates(
        t::Union{MortalityTable, DecrementTable}; issue_age, issue_year = nothing,
        years = nothing, select = true, allow_open_band = false
    )
    info = tableinfo(t)
    info.measure == :probability && info.period == Year(1) ||
        throw(ArgumentError("expected annual probabilities"))
    issue_age isa Integer && issue_age >= 0 || throw(ArgumentError("invalid issue_age"))
    isnothing(issue_year) || issue_year isa Integer || throw(ArgumentError("invalid issue_year"))
    if info.time_basis == TimeBasis.Cohort
        cohort_year = info.base_year + issue_age - info.anchor_age
        issue_year = something(issue_year, cohort_year)
        issue_year == cohort_year ||
            throw(ArgumentError("issue_year $issue_year conflicts with the cohort, which is aged $issue_age in $cohort_year"))
    end
    if t isa MortalityTable && all(_exact, info.axes)
        if select && t isa SelectUltimateTable && !(t.select isa GroupedRows)
            checkbounds(Bool, t.select, issue_age) || _unsupported(t, :issue_age, issue_age, axes(t.select, 1))
            row = t.select[issue_age]
            ismissing(row) && throw(ArgumentError("missing row at issue age $issue_age"))
            tail = length(info.axes) == 3 ? issue_age + last(info.axes[2].labels) : nothing
            return _exact_rates(t, row, issue_age, years, tail)
        elseif !select || t isa UltimateTable
            return _exact_rates(t, t.ultimate, issue_age, years, nothing)
        end
    end
    if isnothing(years)
        t isa MortalityTable || throw(ArgumentError("specify years"))
        years = covered_through(t; issue_age, select) - issue_age
    end
    years isa Integer && years > 0 || throw(ArgumentError("need a positive horizon"))
    if select && t isa SelectUltimateTable && length(info.axes) == 2
        checkbounds(Bool, t.select, issue_age) || _unsupported(t, :issue_age, issue_age, axes(t.select, 1))
        row = t.select[issue_age]
        ismissing(row) && throw(ArgumentError("missing row at issue age $issue_age"))
    end
    q = map(0:(years - 1)) do k
        actual = (; issue_age, duration = k + 1, attained_age = issue_age + k)
        isnothing(issue_year) || (actual = (; actual..., calendar_year = issue_year + k))
        cell = locate(t, actual; select, allow_open_band)
        v = t[cell]
        !ismissing(v) && isfinite(v) && 0 <= v <= 1 ||
            throw(DomainError(v, "$(info.event) at policy year $(k + 1), age $(issue_age + k), $cell"))
        v
    end
    return OffsetArray(q, issue_age - 1)
end

# An explicit matrix retains its duration boundary, unlike preassembled rows.
function MortalityTable(
        select::AbstractMatrix, ultimate::AbstractVector;
        start_age = 0, metadata = TableMetaData()
    )
    isnothing(metadata.info) || throw(ArgumentError("build a new interpretation for manual rates"))
    x = TableAxis(:issue_age, start_age:(start_age + size(select, 1) - 1))
    d = TableAxis(:duration, 1:size(select, 2))
    a = TableAxis(:attained_age, axes(ultimate, 1))
    info = TableInfo(measure = :probability, event = :death, basis = ProbabilityBasis.Absolute, axes = (x, d, a))
    rows = SelectMortality(collect(select), ultimate; start_age)
    return MortalityTable(rows, ultimate; metadata = _withinfo(metadata, info))
end

Base.isequal(a::Regions, b::Regions) = isequal(a.select, b.select) && isequal(a.ultimate, b.ultimate)
_hash_rates(r::Regions, h::UInt) = _hash_rates(r.ultimate, _hash_rates(r.select, h))
for T in (:DecrementTable, :DataTable, :ImprovementScale)
    @eval begin
        Base.:(==)(a::$T, b::$T) = a.metadata == b.metadata &&
            isequal(a.values, b.values) && _tail_rule(a) == _tail_rule(b)
        Base.hash(t::$T, h::UInt) = _hash_rates(t.values, hash((_tail_rule(t), t.metadata, $T), h))
    end
end
_tail_rule(::ValueTable) = nothing
_tail_rule(t::ImprovementScale) = t.extrapolation
Base.:(==)(a::TableSet, b::TableSet) = a.metadata == b.metadata && isequal(a.tables, b.tables)
Base.hash(t::TableSet, h::UInt) = _hash_rates(t.tables, hash(t.metadata, hash(TableSet, h)))

_table_name(t) = isnothing(t.metadata.id) ? something(t.metadata.name, string(nameof(typeof(t)))) : "SOA $(t.metadata.id)"
@noinline function _unsupported(t, name, x, labels)
    throw(KeyError("$(_table_name(t)) $name=$x outside supported labels $(first(labels)):$(last(labels))"))
end

function _table_summary(io, t)
    i = tableinfo(t)
    print(io, nameof(typeof(t)), " ", i.event === :none ? i.measure : i.event)
    isnothing(i.period) || print(io, " (", i.period, ")")
    for a in i.axes
        print(io, " ", a.name, " ", first(a.labels), a.labels isa UnitRange ? ":" : "…", last(a.labels))
    end
    return
end
function Base.show(io::IO, t::ValueTable)
    print(io, _table_name(t), " ")
    return _table_summary(io, t)
end
function Base.show(io::IO, t::TableSet)
    print(io, "TableSet ", _table_name(t), " with ", length(t), " components")
    for (k, v) in t.tables
        print(io, "\n  :", k, "  ")
        _table_summary(io, v)
    end
    return
end
Base.show(io::IO, ::MIME"text/plain", t::Union{ValueTable, TableSet}) = show(io, t)

# Fast path for consecutive exact ages. Only inspect the requested horizon.
_exact(a) = a.labels isa UnitRange && a.coverage.kind == LabelCoverage.Exact && isempty(a.coverage.bounds)
function _exact_rates(t, row, x, years, tail)
    checkbounds(Bool, row, x) || _unsupported(t, :attained_age, x, axes(row, 1))
    n = isnothing(years) ? lastindex(row) - x + 1 : years
    n isa Integer && n > 0 || throw(ArgumentError("need a positive horizon"))
    stop = Base.checked_add(x, n - 1)
    stop <= lastindex(row) || _unsupported(t, :attained_age, stop, axes(row, 1))
    T = nonmissingtype(eltype(row))
    out = Vector{T}(undef, n)
    for a in x:stop
        q = row[a]
        if !isnothing(tail) && a >= tail && !isequal(q, t.ultimate[a])
            throw(ArgumentError("$(_table_name(t)) inconsistent ultimate at age $a in issue row $x"))
        end
        !ismissing(q) && isfinite(q) && 0 <= q <= 1 ||
            throw(DomainError(q, "$(_table_name(t)) death at policy year $(a - x + 1), age $a"))
        out[a - x + 1] = q
    end
    return OffsetArray(out, x - 1)
end
