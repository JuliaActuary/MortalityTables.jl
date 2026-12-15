# Labels and coverage live in metadata. Irregular regions store values by position.
struct GroupedRows{A}
    values::A
end
Base.getindex(::GroupedRows, i...) = throw(ArgumentError("grouped issue ages require rates(t; issue_age)"))
Base.isequal(a::GroupedRows,b::GroupedRows) = isequal(a.values,b.values)
Base.hash(r::GroupedRows,h::UInt) = _hash_rates(r.values,h)
struct Regions{S,U}
    select::S
    ultimate::U
end
for T in (:DecrementTable, :DataTable)
    @eval struct $T{A} <: ActuarialTable
        values::A
        metadata::TableMetaData
        function $T(values::A, metadata::TableMetaData) where A
            isnothing(metadata.info) && throw(ArgumentError("table requires an interpretation"))
            new{A}(values,metadata)
        end
    end
end
struct ImprovementScale{A} <: ActuarialTable
    values::A
    metadata::TableMetaData
    extrapolation::Symbol
    function ImprovementScale(values::A, metadata::TableMetaData, rule=:error) where A
        isnothing(metadata.info) && throw(ArgumentError("scale requires an interpretation"))
        rule in (:error,:repeat_last_year) || throw(ArgumentError("unknown extrapolation rule"))
        new{A}(values,metadata,rule)
    end
end

struct TableSet <: ActuarialTable
    tables::Vector{Pair{Symbol,ActuarialTable}}
    metadata::TableMetaData
    function TableSet(tables, metadata)
        allunique(first.(tables)) && isnothing(metadata.info) || throw(ArgumentError("invalid table set"))
        new(tables,metadata)
    end
end
Base.keys(s::TableSet) = first.(s.tables)
Base.pairs(s::TableSet) = copy(s.tables)
Base.length(s::TableSet) = length(s.tables)
Base.getindex(s::TableSet, i::Integer) = last(s.tables[i])
function Base.getindex(s::TableSet, k::Symbol)
    i = findfirst(==(k),keys(s))
    isnothing(i) && throw(KeyError(k))
    s[i]
end
tableinfo(s::TableSet) = throw(ArgumentError("choose a component from $(keys(s))"))
tableinfo(t::ActuarialTable) = t.metadata.info::TableInfo
function tableinfo(t::MortalityTable)
    !isnothing(t.metadata.info) && return t.metadata.info
    age = TableAxis(:attained_age, axes(t.ultimate,1))
    # Legacy preassembled rows have no record of their splice point.
    axs = t isa UltimateTable ? (age,) : (TableAxis(:issue_age,axes(t.select,1)),age)
    TableInfo(measure=:probability,event=:death,axes=axs,basis=ProbabilityBasis.Absolute)
end

function DecrementTable(v::AbstractVector; event, axis=:duration, period=Year(1),
                        basis=ProbabilityBasis.Unknown, age_basis=nothing)
    event in (:lapse,:death,:total_termination,:disability,:recovery,:claim_termination,
              :accidental_death,:remarriage,:incidence) || throw(ArgumentError("unknown event $event"))
    all(q -> ismissing(q) || isfinite(q) && 0 <= q <= 1,v) || throw(DomainError(v,"invalid probability"))
    period > zero(period) || throw(ArgumentError("period must be positive"))
    a = axis isa TableAxis ? axis : TableAxis(axis, axes(v,1))
    length(a.labels)==length(v) || throw(DimensionMismatch("rate labels"))
    info = TableInfo(; measure=:probability,event,period,basis,age_basis,axes=(a,))
    DecrementTable(_store(collect(v),(a,)),TableMetaData(; info))
end

const ValueTable = Union{DataTable,ImprovementScale,DecrementTable}
_regions(t::ValueTable) = t.values isa Regions
_regions(t::MortalityTable) = t isa SelectUltimateTable
function _axes(t,region)
    a = tableinfo(t).axes
    !_regions(t) && return a
    region === :ultimate ? (last(a),) : Base.front(a)
end
axislabels(t::ActuarialTable; region=:select) =
    (; (a.name => a.labels for a in _axes(t,region))...)
function _store(v,axs)
    size(v)==map(a->length(a.labels),axs) || throw(DimensionMismatch("axes disagree with values"))
    all(a->a.labels isa UnitRange,axs) ? OffsetArray(v,map(a->a.labels,axs)...) : v
end
function _position(a,x)
    j = findfirst(==(x),a.labels)
    isnothing(j) && throw(KeyError(a.name=>x))
    j
end
function _lookup(v,axs,coords)
    length(axs)==length(coords) && all(a->haskey(coords,a.name),axs) ||
        throw(ArgumentError("expected coordinates $(map(a->a.name,axs))"))
    idx = ntuple(length(axs)) do i
        a = axs[i]
        _position(a,coords[a.name]) + firstindex(v,i)-1
    end
    v[idx...]
end
function _label(a,x,allow)
    x isa Integer || throw(ArgumentError("expected integer $(a.name)"))
    a.coverage.kind == LabelCoverage.Unknown && throw(ArgumentError("unknown coverage on $(a.name)"))
    for (label,b) in a.coverage.bounds
        if b.lo <= x && (isnothing(b.hi) || x < b.hi)
            isnothing(b.hi) && x!=label && !allow &&
                throw(ArgumentError("open band on $(a.name) requires allow_open_band=true"))
            return label
        end
    end
    _position(a,x)
    x
end
function _mapcoords(axs,c,allow)
    (; (a.name => _label(a,get(()->throw(ArgumentError("missing $(a.name)")),c,a.name),allow) for a in axs)...)
end
function _selectcell(t,c)
    if t isa SelectUltimateTable && !(t.select isa GroupedRows)
        row = t.select[c.issue_age]
        ismissing(row) && throw(ArgumentError("missing selected row $(c.issue_age)"))
        return row[c.issue_age+c.duration-1]
    end
    v = t isa SelectUltimateTable ? t.select.values : t.values.select
    _lookup(v,_axes(t,:select),c)
end
function Base.getindex(t::Union{MortalityTable,ValueTable},cell::NamedTuple)
    region = only(keys(cell))
    c = only(values(cell))
    if region === :select && _regions(t)
        return _selectcell(t,c)
    elseif region === :ultimate && (t isa MortalityTable || _regions(t))
        v = t isa MortalityTable ? t.ultimate : t.values.ultimate
        return _lookup(v,_axes(t,:ultimate),c)
    elseif region === :values && t isa ValueTable && !_regions(t)
        return _lookup(t.values,tableinfo(t).axes,c)
    end
    throw(ArgumentError("unknown region $region"))
end

"""Return the published region and labels for actual, one-based policy coordinates."""
function locate(t::ActuarialTable,actual::NamedTuple;select=true,allow_open_band=false)
    axs = tableinfo(t).axes
    all(k->k in (:issue_age,:duration,:attained_age,:calendar_year) ||
           any(a->a.name==k,axs),keys(actual)) || throw(ArgumentError("unknown coordinate"))
    x = get(actual,:issue_age,nothing)
    d = get(actual,:duration,nothing)
    age = get(actual,:attained_age,nothing)
    if !isnothing(x)
        if !isnothing(d)
            isnothing(age) || age==x+d-1 || throw(ArgumentError("inconsistent coordinates"))
            age = x+d-1
        elseif !isnothing(age)
            d = age-x+1
        end
    end
    isnothing(d) || d>=1 || throw(DomainError(d,"duration starts at one"))
    c = (;actual...,attained_age=age,duration=d)
    if _regions(t) && select
        (isnothing(x) || isnothing(d)) && throw(ArgumentError("need issue_age and duration or attained_age"))
        label = _label(first(axs),x,allow_open_band)
        if length(axs)==2 || d<=last(axs[2].labels)
            return (select=(issue_age=label,duration=d),)
        end
        if t isa SelectUltimateTable && !(t.select isa GroupedRows) && checkbounds(Bool,t.ultimate,age)
            isequal(t.select[x][age],t.ultimate[age]) ||
                throw(ArgumentError("inconsistent ultimate at age $age in issue row $x"))
        end
    end
    if t isa MortalityTable || _regions(t)
        return (ultimate=_mapcoords((last(axs),),c,allow_open_band),)
    end
    (values=_mapcoords(axs,c,allow_open_band),)
end

function Base.getindex(t::ValueTable,i::Integer;kw...)
    axs = tableinfo(t).axes
    isempty(kw) && length(axs)==1 || throw(ArgumentError("name the coordinates"))
    _lookup(t.values,axs,NamedTuple{(first(axs).name,)}((i,)))
end
Base.getindex(t::ValueTable,i::Integer,j::Integer,rest...) = throw(ArgumentError("name the coordinates"))
function Base.getindex(t::ValueTable;kw...)
    c = (;kw...)
    !_regions(t) && return _lookup(t.values,tableinfo(t).axes,c)
    if haskey(c,:attained_age)
        length(c)==2 && haskey(c,:issue_age) || throw(ArgumentError("expected issue_age and attained_age"))
        a = first(tableinfo(t).axes)
        a.coverage.kind==LabelCoverage.Exact && !any(p->first(p)==c.issue_age,a.coverage.bounds) ||
            throw(ArgumentError("grouped issue ages require duration"))
        return t[locate(t,c)]
    end
    _selectcell(t,c)
end
function rawvalues(t::ValueTable;region=nothing)
    v = t.values
    if _regions(t)
        region in (:select,:ultimate) || throw(ArgumentError("choose a region"))
        v = getproperty(v,region)
    end
    v isa OffsetArray || throw(ArgumentError("irregular labels, use axislabels and rawtable"))
    v
end
rawvalues(t::UltimateTable) = t.ultimate
function rawvalues(t::SelectUltimateTable;issue_age=nothing,region=nothing)
    region===:ultimate && return t.ultimate
    isnothing(issue_age) && throw(ArgumentError("specify issue_age or region=:ultimate"))
    t.select[issue_age]
end

"""Exclusive covered age. This endpoint makes no assertion about extinction."""
function covered_through(t::MortalityTable;issue_age,select=true)
    if select && t isa SelectUltimateTable && !(t.select isa GroupedRows)
        row = t.select[issue_age]
        ismissing(row) && throw(ArgumentError("missing row at issue age $issue_age"))
        return lastindex(row)+1
    end
    lastindex(t.ultimate)+1
end

"""Extract an owned vector indexed by attained age for the requested policy path."""
function rates(t::Union{MortalityTable,DecrementTable}; issue_age, issue_year=nothing,
               years=nothing, select=true, allow_open_band=false)
    info = tableinfo(t)
    info.measure == :probability && info.period == Year(1) ||
        throw(ArgumentError("expected annual probabilities"))
    if info.time_basis == TimeBasis.Cohort
        issue_year == info.base_year + issue_age - info.anchor_age ||
            throw(ArgumentError("cohort requires matching issue_year"))
    end
    if isnothing(years)
        t isa MortalityTable || throw(ArgumentError("specify years"))
        years = covered_through(t;issue_age,select)-issue_age
    end
    years isa Integer && years>0 || throw(ArgumentError("need a positive horizon"))
    if select && t isa SelectUltimateTable && length(info.axes)==2
        row = t.select[issue_age]
        ismissing(row) && throw(ArgumentError("missing row at issue age $issue_age"))
    end
    q = map(0:years-1) do k
        actual = (;issue_age, duration=k+1, attained_age=issue_age+k)
        isnothing(issue_year) || (actual = (;actual...,calendar_year=issue_year+k))
        cell = locate(t,actual;select,allow_open_band)
        v = t[cell]
        !ismissing(v) && isfinite(v) && 0<=v<=1 ||
            throw(DomainError(v,"$(info.event) at policy year $(k+1), age $(issue_age+k), $cell"))
        v
    end
    OffsetArray(q,issue_age-1)
end

# An explicit matrix retains its duration boundary, unlike preassembled rows.
function MortalityTable(select::AbstractMatrix,ultimate::AbstractVector;
                        start_age=0,metadata=TableMetaData())
    isnothing(metadata.info) || throw(ArgumentError("build a new interpretation for manual rates"))
    x = TableAxis(:issue_age,start_age:start_age+size(select,1)-1)
    d = TableAxis(:duration,1:size(select,2))
    a = TableAxis(:attained_age,axes(ultimate,1))
    info = TableInfo(measure=:probability,event=:death,basis=ProbabilityBasis.Absolute,axes=(x,d,a))
    rows = SelectMortality(collect(select),ultimate;start_age)
    MortalityTable(rows,ultimate;metadata=_withinfo(metadata,info))
end
