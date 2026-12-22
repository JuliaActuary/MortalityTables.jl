"""
    UltimateMortality(vector; start_age=0)

Give the first entry age `start_age` and the remaining entries consecutive attained ages.
This wraps the input vector without copying it, so edits to the input also change the rates.
Use `start_age` even for a vector whose first meaningful age is 1.

```jldoctest
julia> rates = UltimateMortality([0.01, 0.02]; start_age=65);

julia> rates[66]
0.02
```
"""
function UltimateMortality(v::AbstractVector; start_age = 0)
    # the offset is relative to `v`'s own axes, which need not start at 1 (a view, or a vector
    # that is already indexed by age)
    return OffsetArray(v, start_age - firstindex(v))
end

"""
    SelectMortality(select, ultimate; start_age=0)

Build a vector of rows indexed by issue age, beginning at `start_age`. Matrix columns
give select durations starting at one. Each row is indexed by attained age and
continues with the corresponding `ultimate` rates after its last select duration.

To retain the select boundary in a table, pass the matrix directly to
[`MortalityTable`](@ref). Preassembled rows alone do not identify that boundary.
"""
function SelectMortality(select, ultimate; start_age = 0)
    # iterate down the rows (issue ages)
    vs = map(enumerate(eachrow(select))) do (i, row)
        _select_row(start_age + i - 1, row, ultimate)
    end

    return OffsetArray(vs, start_age - 1)
end

# One row of a select table: `select_rates` covers attained ages
# `issue_age:issue_age+length(select_rates)-1` (leading `missing` allowed);
# the ultimate table supplies every age after that, through its omega. A
# select period that runs past the ultimate omega simply has no ultimate tail.
function _select_row(issue_age::Integer, select_rates::AbstractVector, ultimate::AbstractVector)
    last_select_age = issue_age + length(select_rates) - 1
    return OffsetArray([select_rates; ultimate[last_select_age+1:end]], issue_age - 1)
end



"""
    MortalityTable(ultimate; metadata=TableMetaData())
    MortalityTable(select::AbstractMatrix, ultimate; start_age=0, metadata=TableMetaData())
    MortalityTable(rows, ultimate; metadata=TableMetaData())
    MortalityTable(raw::RawTable)

Construct an `UltimateTable` or `SelectUltimateTable` of annual all-cause death
probabilities per one. Supply an ultimate vector indexed by attained age. For
a matrix, `start_age` is the issue age in the first row and the columns represent
durations beginning at one. The `rows` form accepts preassembled select rows.

For raw data you are declaring the units and meaning. Supply consecutive ultimate
ages, optionally preceded by a select block with consecutive issue ages and
durations starting at one. No catalogue rules are applied.

```jldoctest
julia> u = UltimateMortality([0.04, 0.06]; start_age=62);

julia> t = MortalityTable([0.01 0.02; 0.02 0.03], u; start_age=60);

julia> (t.select[60][62], t.select[61][62])
(0.04, 0.03)
```
"""
abstract type MortalityTable <: ActuarialTable end

"""
    SelectUltimateTable

Annual death probabilities that depend on issue age and duration during selection,
then on attained age alone. For exact issue ages, `t.select[x][a]` gives the rate
at age `a` for a life issued at `x`. For grouped issue ages use [`rates`](@ref)
with the actual issue age. The ultimate rates are indexed by attained age in
`t.ultimate`. Construct a table with [`MortalityTable`](@ref). The constructor that
takes every field is internal and does not check that `info` describes the rates.
"""
struct SelectUltimateTable{S,U<:AbstractVector} <: MortalityTable
    select::S
    ultimate::U
    info::TableInfo
    metadata::TableMetaData
end

"""
    UltimateTable

Annual death probabilities indexed by attained age alone. `t.ultimate[x]` applies
from age `x` to age `x+1`. Use [`rates`](@ref) to check and copy a range of ages.
Construct a table with [`MortalityTable`](@ref). The constructor that takes every
field is internal and does not check that `info` describes the rates.
"""
struct UltimateTable{U<:AbstractVector} <: MortalityTable
    ultimate::U
    info::TableInfo
    metadata::TableMetaData
end

Base.:(==)(tbl1::UltimateTable, tbl2::UltimateTable) =
    tbl1.metadata == tbl2.metadata && tbl1.info == tbl2.info && isequal(tbl1.ultimate, tbl2.ultimate)
function Base.:(==)(tbl1::SelectUltimateTable, tbl2::SelectUltimateTable)
    return (
        tbl1.metadata == tbl2.metadata && tbl1.info == tbl2.info &&
        isequal(tbl1.ultimate, tbl2.ultimate) &&
        isequal(tbl1.select, tbl2.select)
    )
end
# Julia 1.13.0/1.13.1 hash offset arrays of length 8:32767 with one-based indices
# (JuliaLang/julia#63659, fixed upstream by #63661). Hash table rates locally by
# iteration, including nested select rows. Encode axes as scalar bounds/lengths:
# hashing the axes themselves can reach the same bug. Storage and numeric element
# types are omitted, and empty axes have a canonical start, so arrays that compare
# `isequal` have the same hash.
# Track the workaround in JuliaActuary/MortalityTables.jl#156.
_hash_rates(x, h::UInt) = hash(x, h)
function _hash_rates(rates::AbstractArray, h::UInt)
    h = hash(map(axis -> (isempty(axis) ? 0 : first(axis), length(axis)), axes(rates)), h)
    for rate in rates
        h = _hash_rates(rate, h)
    end
    return h
end

# Equal tables (`==`, and so `isequal`) hash alike, including across rate storage types.
Base.hash(tbl::UltimateTable, h::UInt) = _hash_rates(tbl.ultimate, hash((tbl.info, tbl.metadata, UltimateTable), h))
function Base.hash(tbl::SelectUltimateTable, h::UInt)
    return _hash_rates(tbl.select, _hash_rates(tbl.ultimate, hash((tbl.info, tbl.metadata, SelectUltimateTable), h)))
end



# Rates supplied by hand are annual death probabilities without a recorded source.
_death_rates(axes...) = TableInfo(; measure = :probability, event = :death, basis = ProbabilityBasis.Absolute, axes)
_ages(name, v) = TableAxis(name, axes(v, 1))
# an ultimate table may have no rates
_attained_ages(v) = TableAxis(:attained_age, axes(v, 1); allowempty = true)

function MortalityTable(ultimate::AbstractVector; metadata = TableMetaData())
    return UltimateTable(ultimate, _death_rates(_attained_ages(ultimate)), metadata)
end

# preassembled rows do not say where selection ends, so there is no duration axis
function MortalityTable(rows::AbstractVector, ultimate::AbstractVector; metadata = TableMetaData())
    return SelectUltimateTable(rows, ultimate, _death_rates(_ages(:issue_age, rows), _attained_ages(ultimate)), metadata)
end

function MortalityTable(select::AbstractMatrix, ultimate::AbstractVector; start_age = 0, metadata = TableMetaData())
    rows = SelectMortality(collect(select), ultimate; start_age)
    duration = TableAxis(:duration, 1:size(select, 2))
    return SelectUltimateTable(rows, ultimate, _death_rates(_ages(:issue_age, rows), duration, _attained_ages(ultimate)), metadata)
end


# The calculations behind a table, in the order they were applied. A table read from a file has none.
_calculations(::Union{Nothing, SOASource}) = String[]
_calculations(d::Derivation) = [_calculations(first(d.inputs)); _calculation(d)]
function _calculation(d::Derivation)
    p = d.params
    d.op === :lives_to_rates && return "annual rates from survivor counts"
    scale = last(d.inputs) isa SOASource ? "scale SOA $(last(d.inputs).id)" : "a scale without a recorded source"
    d.op === :improve && return "improved from $(p.base_year) to $(p.year) with $scale"
    issued = isnothing(p.issue_age) ? "" : "issued at $(p.issue_age) and "
    return "cohort $(issued)aged $(p.age) in $(p.year), improved from $(p.base_year) with $scale"
end
_origin(source::Union{Nothing, SOASource}) = source
_origin(d::Derivation) = _origin(first(d.inputs))
# The hashes stay available as fields. The blocks tell the components of one file apart.
Base.show(io::IO, s::SOASource) =
    print(io, "SOA ", s.id, length(s.blocks) == 1 ? " block " : " blocks ", join(s.blocks, ", "))
Base.show(io::IO, d::Derivation) =
    join(io, [something(_origin(d), "a table without a recorded source"); _calculations(d)], ", ")

# A calculated table keeps the metadata of the table it came from, so the labels say so.
function Base.show(io::IO, ::MIME"text/plain", mt::MortalityTable)
    md, steps = mt.metadata, _calculations(mt.info.source)
    of_source = isempty(steps) ? "" : " of the source table"
    println(io, "MortalityTable ($(md.content_type)):")
    field(label, values...) = (println(io, "   ", label, ":"); foreach(v -> println(io, "       ", v), values))
    isempty(steps) || field("Calculation", steps...)
    field(isempty(steps) ? "Name" : "Source table", md.name)
    field("Fields", fieldnames(typeof(mt)))
    field("Provider", md.provider)
    # only mort.SOA.org sourced tables have an id and a link
    if md.id !== nothing
        field("mort.SOA.org ID" * of_source, md.id)
        field("mort.SOA.org link", "https://mort.soa.org/ViewTable.aspx?&TableIdentity=$(md.id)")
    end
    return field("Description" * of_source, md.description)
end
