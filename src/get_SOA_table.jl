# The registry describes the artifact. There is no identity inference for external files.
const ARTIFACT_TREE = "5edc97f38ebd48e5d040a720f9bd9afd43f299d2"
struct Recipe
    fields::Vector{String}
    blocks::Vector{Tuple{Int,Symbol,Int,Int}}
    coverage::Vector{AxisCoverage}
end
function _records(name)
    path = joinpath(@__DIR__,"..","data",name*".tsv")
    include_dependency(path)
    [String.(split(s,'\t')) for s in Iterators.drop(eachline(path),1)]
end
function _registry()
    recipes = Dict{Tuple{Int,Symbol},Recipe}()
    index = Dict{String,Vector{Int}}()
    components = Dict{Int,Vector{Recipe}}()
    for r in _records("components")
        id,key = parse(Int,r[1]),Symbol(r[2])
        length(r)==16 || error("invalid registry row $id")
        r[4] in ("mortality","data","decrement","scale") || error("invalid kind $id")
        if r[4]=="mortality"
            r[5:6]==["probability","death"] && r[8:9]==["year","Absolute"] || error("invalid mortality semantics $id")
        elseif r[4]=="decrement"
            r[5]=="probability" && r[8]!="-" || error("invalid decrement semantics $id")
        elseif r[4]=="scale"
            r[5]=="improvement" || error("invalid scale semantics $id")
        end
        recipe = Recipe(r,[],[])
        haskey(recipes,(id,key)) && error("duplicate component $id $key")
        recipes[id,key] = recipe
        push!(get!(components,id,Recipe[]),recipe)
        ids = get!(index,r[3],Int[])
        id in ids || push!(ids,id)
    end
    for (id,key,n,role,divisor,offset) in _records("blocks")
        role in ("values","select","ultimate") && parse(Int,divisor)>0 || error("invalid recipe $id")
        offset=="0" || (role=="select" && offset=="1") || error("unsupported duration offset $id")
        push!(recipes[parse(Int,id),Symbol(key)].blocks,
              (parse(Int,n),Symbol(role),parse(Int,divisor),parse(Int,offset)))
    end
    for (id,key,axis,kind,bounds) in _records("coverage")
        r = recipes[parse(Int,id),Symbol(key)]
        split(r.fields[7],',')[length(r.coverage)+1]==axis || error("wrong axis $axis")
        intervals = map(split(bounds,','; keepempty=false)) do bound
            x,lo,hi = split(bound,':')
            parse(Int,x)=>LabelInterval(parse(Int,lo),hi=="*" ? nothing : parse(Int,hi))
        end
        push!(r.coverage,AxisCoverage(getproperty(LabelCoverage,Symbol(uppercasefirst(kind))),Tuple(intervals)))
    end
    for (id,rs) in components, r in rs
        r.fields[16] == first(rs).fields[16] || error("inconsistent file digest $id")
        roles = getindex.(r.blocks,2)
        (all(==(:values),roles) || (length(roles)>1 && last(roles)==:ultimate &&
            all(==(:select),roles[1:end-1]))) || error("inconsistent block roles $id")
    end
    # Retain unambiguous pre-refresh RP-2000 spellings.
    index["RP-2000 - 1992 Base Mortality Table - Male Aggregate – Combined Healthy"] = [987]
    index["RP-2000 - 1992 Base Mortality Table - Female Aggregate - Combined Healthy"] = [991]
    components,index
end
const _REGISTRY, table_source_map = _registry()
function _id(name::AbstractString)
    ids = get(table_source_map,name,Int[])
    if isempty(ids)
        similar,_ = StringDistances.findnearest(name,collect(keys(table_source_map)),
            StringDistances.Partial(StringDistances.Levenshtein()))
        throw(ArgumentError("unknown table $name, closest name is $similar"))
    end
    length(ids)==1 || throw(ArgumentError("ambiguous name $name, choose an id from $ids"))
    only(ids)
end
const _RAW_CACHE = Dict{Int,RawTable}()
const _CACHE_LOCK = ReentrantLock()
function _raw(id)
    haskey(_REGISTRY,id) || throw(ArgumentError("unknown SOA id $id"))
    lock(_CACHE_LOCK) do
        get!(_RAW_CACHE,id) do
            path = joinpath(artifact"mort.soa.org","t$id.xml")
            bytes = read(path)
            bytes2hex(sha256(bytes)) == first(_REGISTRY[id]).fields[16] ||
                error("SOA $id changed, review the registry before interpreting")
            raw = _parse_raw(_xml_string(bytes),path)
            raw.metadata.id == string(id) || error("wrong table identity $id")
            sort([b[1] for r in _REGISTRY[id] for b in r.blocks]) == collect(eachindex(raw.blocks)) ||
                error("invalid block partition for SOA $id")
            raw
        end
    end
end
"""Read a private copy of every published block, before normalization or interpretation."""
rawtable(id::Int) = deepcopy(_raw(id))

function _normalize(block,divisor)
    v = block.values
    clean = any(ismissing,v) ? copy(v) : Float64.(v)
    divisor==1 ? clean : clean ./ divisor
end
function _reindex(block,offset)
    iszero(offset) && return block.labels
    x,d = block.labels
    x,_labels(collect(d) .+ offset)
end
function _stitch(raw,entries)
    parts = [( _normalize(raw.blocks[n],divisor), _reindex(raw.blocks[n],offset))
             for (n,_,divisor,offset) in entries]
    length(parts)==1 && return only(parts)
    tail = Base.tail(first(parts)[2])
    all(p->Base.tail(p[2])==tail,parts) || error("incompatible blocks")
    labels = reduce(vcat,[collect(p[2][1]) for p in parts])
    allunique(labels) || throw(ArgumentError("duplicate coordinate across blocks"))
    v = reduce(vcat,first.(parts))
    order = sortperm(labels)
    selectdim(v,1,order) |> copy, (_labels(labels[order]),tail...)
end

function _select_ultimate(s,u,md)
    x,d,a = md.info.axes
    ultimate = _store(u,(a,))
    if x.coverage.kind != LabelCoverage.Exact || !(x.labels isa UnitRange)
        return MortalityTable(GroupedRows(s),ultimate;metadata=md)
    end
    rows = map(enumerate(x.labels)) do (i,age)
        row = s[i,1:min(length(d.labels),last(a.labels)-age+1)]
        v = any(ismissing,row) ? row : collect(skipmissing(row))
        _select_row(age,v,ultimate)
    end
    T = mapreduce(typeof,(a,b)->Union{a,b},rows)
    MortalityTable(OffsetArray(Vector{T}(rows),first(x.labels)-1),ultimate;metadata=md)
end

const _periods = Dict("-"=>nothing,"year"=>Year(1),"week"=>Week(1),"month"=>Month(1),"day"=>Day(1))
_int_or_none(x) = x=="-" ? nothing : parse(Int,x)
_digest(x) = bytes2hex(sha256(repr(x; context=:limit=>false)))
function _component(raw,r)
    id,key,name,kind,measure,event,axesstr,period,basis,age,year,rule,evidence,exposure,note,filehash = r.fields
    sel = first(r.blocks)[2] == :select
    data,labels = _stitch(raw,sel ? r.blocks[1:end-1] : r.blocks)
    if sel
        u,ulabels = _stitch(raw,[last(r.blocks)])
        labels = (labels...,ulabels...)
    end
    names = Symbol.(split(axesstr,','))
    length(names)==length(labels)==length(r.coverage) || error("wrong axes on $id")
    axs = ntuple(i->TableAxis(names[i],labels[i],r.coverage[i]),length(labels))
    blocks = Tuple(first.(r.blocks))
    content = length(raw.blocks)==length(blocks) ? filehash : _digest([raw.blocks[k] for k in blocks])
    src = SOASource(parse(Int,id),blocks,content,_digest((r.fields[1:15],r.blocks,r.coverage)),ARTIFACT_TREE)
    info = TableInfo(measure=Symbol(measure),event=Symbol(event),axes=axs,period=_periods[period],
        basis=getproperty(ProbabilityBasis,Symbol(basis)),age_basis=age=="-" ? nothing : Symbol("age_",age),
        base_year=_int_or_none(year),time_basis=year=="-" ? TimeBasis.Unspecified : TimeBasis.Period,
        source=src,notes=isempty(note) ? () : (note,))
    md = _withinfo(raw.metadata,info)
    if kind=="mortality"
        return sel ? _select_ultimate(data,u,md) : MortalityTable(_store(data,axs);metadata=md)
    end
    values = sel ? Regions(_store(data,Base.front(axs)),_store(u,(last(axs),))) : _store(data,axs)
    kind=="decrement" && return DecrementTable(values,md)
    kind=="scale" && return ImprovementScale(values,md,Symbol(rule))
    DataTable(values,md)
end

"""Load a classified table by SOA id or unambiguous name. Each call owns its arrays."""
function table(id::Int)
    raw = _raw(id)
    rr = _REGISTRY[id]
    length(rr)==1 && return _component(raw,only(rr))
    TableSet([Symbol(r.fields[2])=>_component(raw,r) for r in rr],raw.metadata)
end
table(name::AbstractString) = table(_id(name))
# Future reviewed alternatives can implement _alternative for a specific type and id.
_alternative(::Type{T},id) where T = nothing
function table(::Type{T},key) where T<:ActuarialTable
    t = table(key)
    t isa T && return t
    other = _alternative(T,key isa AbstractString ? _id(key) : key)
    other isa T && return other
    throw(ArgumentError("$key gives $(nameof(typeof(t))), no reviewed $T interpretation"))
end
const get_SOA_table = table
tableinfo(k::Union{Int,AbstractString}) = tableinfo(table(k))

function MortalityTable(raw::RawTable)
    s,b = _select_and_ultimate(raw.blocks,"blocks",raw.metadata.name)
    length(b.labels)==1 && b.labels[1] isa UnitRange || throw(ArgumentError("expected consecutive ultimate ages"))
    u = _store(_normalize(b,1),(TableAxis(:attained_age,b.labels[1]),))
    isnothing(s) && return MortalityTable(u;metadata=raw.metadata)
    length(s.labels)==2 && all(x->x isa UnitRange,s.labels) && first(s.labels[2])==1 ||
        throw(ArgumentError("expected exact issue ages and one-based duration"))
    a = (TableAxis(:issue_age,s.labels[1]),TableAxis(:duration,s.labels[2]),TableAxis(:attained_age,b.labels[1]))
    info = TableInfo(measure=:probability,event=:death,basis=ProbabilityBasis.Absolute,axes=a)
    _select_ultimate(_normalize(s,1),collect(u),_withinfo(raw.metadata,info))
end
function _external(raw)
    tables = map(enumerate(raw.blocks)) do (i,b)
        a = ntuple(k->TableAxis(Symbol("axis",k),b.labels[k],AxisCoverage(LabelCoverage.Unknown,())),length(b.labels))
        info = TableInfo(measure=:unresolved,event=:none,axes=a,period=nothing)
        Symbol("block_",i)=>DataTable(_store(b.values,a),_withinfo(raw.metadata,info))
    end
    length(tables)==1 ? last(only(tables)) : TableSet(tables,raw.metadata)
end
"""Load XML files keyed by relative path. External files retain an unresolved interpretation."""
function read_tables(dir=nothing)
    isnothing(dir) && return Dict{String,ActuarialTable}("t$id.xml"=>table(id) for id in keys(_REGISTRY))
    Dict{String,ActuarialTable}(relpath(joinpath(root,f),dir)=>_external(rawtable(joinpath(root,f)))
        for (root,_,files) in walkdir(dir) for f in files if endswith(f,".xml") && !startswith(f,"."))
end
