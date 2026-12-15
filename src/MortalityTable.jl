"""
    UltimateMortality(vector; start_age=0)

Given a vector of rates, returns an `OffsetArray` that is indexed by attained age.

Any `AbstractVector` is accepted (a `Vector`, a range, a `view`, or a vector containing `missing`); the input is wrapped without copying.

Give the optional keyword argument to start the indexing at an age other than zero.

# Examples
```julia-repl
julia> m = UltimateMortality([0.1,0.3,0.6,1]);

julia> m[0]
0.1

julia> m = UltimateMortality([0.1,0.3,0.6,1], start_age = 18);

julia> m[18]
0.1

```
"""
function UltimateMortality(v::AbstractVector; start_age = 0)
    # the offset is relative to `v`'s own axes, which need not start at 1 (a view, or a vector
    # that is already indexed by age)
    return OffsetArray(v, start_age - firstindex(v))
end

"""
    SelectMortality(select, ultimate; start_age=0)

Given a matrix of rates, where each row holds the select rates for one issue age, creates an `OffsetArray` that is indexed by issue age, containing a vector of rates indexed by attained age. The ultimate mortality vector is used for rates in the post-select period.

Give the optional keyword argument to start the indexing at an age other than zero.

# Examples
``` 
julia> ult = UltimateMortality([x / 100 for x in 0:100]);

julia> matrix = rand(50,10); # represents random(!) mortality rates with a select period of 10 years

julia> sel = SelectMortality(matrix,ult,start_age=0);

julia> sel[0] # the mortality vector for a select life with issue age 0
 0.12858960119349439
 0.1172480189376135
 0.8237661916705163
 ⋮
 0.98
 0.99
 1.0

julia> sel[0][95] # the mortality rate for a life age 95, that was issued at age 0
0.95
```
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
    MortalityTable(ultimate)
    MortalityTable(select, ultimate)
    MortalityTable(select, ultimate; metadata::TableMetaData)

Constructs a container object which can hold either:
- ultimate-only rates (an `UltimateTable`)
- select and ultimate rates (a `SelectUltimateTable`)

Also pass a keyword argument `metadata=TableMetaData(...)` to store relevant information (source, notes, etc) about the table itself.

# Examples
```julia
# first construct the underlying data
ult = UltimateMortality([x / 100 for x in 0:100]);
matrix = rand(50,10); # random(!) rates for issue ages 0 to 49, with a select period of 10 years
sel = SelectMortality(matrix,ult,start_age=0);

table = MortalityTable(sel,ult)

# can now get rates, indexed by attained age:

table.select[10] # the vector of rates for a risk issued select at age 10 

table.ultimate[99] # 0.99

```
"""
abstract type MortalityTable <: ActuarialTable end

struct SelectUltimateTable{S,U} <: MortalityTable
    select::S
    ultimate::U
    metadata::TableMetaData
end

struct UltimateTable{U} <: MortalityTable
    ultimate::U
    metadata::TableMetaData
end

Base.:(==)(tbl1::UltimateTable, tbl2::UltimateTable) = tbl1.metadata == tbl2.metadata && isequal(tbl1.ultimate, tbl2.ultimate)
function Base.:(==)(tbl1::SelectUltimateTable, tbl2::SelectUltimateTable)
    return (
        tbl1.metadata == tbl2.metadata &&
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
Base.hash(tbl::UltimateTable, h::UInt) = _hash_rates(tbl.ultimate, hash(tbl.metadata, hash(UltimateTable, h)))
function Base.hash(tbl::SelectUltimateTable, h::UInt)
    return _hash_rates(tbl.select, _hash_rates(tbl.ultimate, hash(tbl.metadata, hash(SelectUltimateTable, h))))
end



function MortalityTable(select, ultimate; metadata = TableMetaData())
    return SelectUltimateTable(select, ultimate, metadata)
end

function MortalityTable(ultimate; metadata = TableMetaData())
    return UltimateTable(ultimate, metadata)
end


function Base.show(io::IO, ::MIME"text/plain", mt::MortalityTable)
    print(
        io,
        """
        MortalityTable ($(mt.metadata.content_type)):
           Name:
               $(mt.metadata.name)
           Fields:
               $(fieldnames(typeof(mt)))
           Provider:
               $(mt.metadata.provider)
        """,
    )
    # only mort.SOA.org sourced tables have an id and a link
    if mt.metadata.id !== nothing
        print(
            io,
            """
               mort.SOA.org ID:
                   $(mt.metadata.id)
               mort.SOA.org link:
                   https://mort.soa.org/ViewTable.aspx?&TableIdentity=$(mt.metadata.id)
            """,
        )
    end
    print(
        io,
        """
           Description:
               $(mt.metadata.description)
        """,
    )
end
