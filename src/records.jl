abstract type ActuarialTable end

"""
    ProbabilityBasis

How a decrement probability accounts for other exits. Check `tableinfo(t).basis`
before combining probabilities from different studies.

- `ProbabilityBasis.Absolute` describes the event acting alone.
- `ProbabilityBasis.Dependent` includes the effect of competing exits.
- `ProbabilityBasis.Unknown` means the basis has not been established.
- `ProbabilityBasis.NotApplicable` is used when no probability basis applies,
  as for an improvement scale.
"""
module ProbabilityBasis
    @enum T Absolute Dependent Unknown NotApplicable
end
module TimeBasis
    @enum T Period Cohort Unspecified
end
module LabelCoverage
    @enum T Exact Grouped Unknown
end

struct LabelInterval
    lo::Int
    hi::Union{Nothing, Int}
    function LabelInterval(lo, hi)
        isnothing(hi) || lo < hi || throw(ArgumentError("empty label interval"))
        return new(lo, hi)
    end
end
struct AxisCoverage
    kind::LabelCoverage.T
    bounds::Tuple{Vararg{Pair{Int, LabelInterval}}}
end
const AxisLabels = Union{UnitRange{Int}, Tuple{Vararg{Int}}}
_labels(xs) = isempty(xs) ? () : last(xs) - first(xs) + 1 == length(xs) ? (first(xs):last(xs)) : Tuple(xs)

struct TableAxis
    name::Symbol
    labels::AxisLabels
    coverage::AxisCoverage
    function TableAxis(name, labels, coverage = AxisCoverage(LabelCoverage.Exact, ()); allowempty = false)
        isempty(labels) && !allowempty && throw(ArgumentError("empty axis $name"))
        issorted(labels) && allunique(labels) || throw(ArgumentError("labels must increase"))
        bounds = Dict(coverage.bounds)
        length(bounds) == length(coverage.bounds) && all(in(labels), keys(bounds)) ||
            throw(ArgumentError("invalid coverage labels on $name"))
        if coverage.kind == LabelCoverage.Unknown
            isempty(bounds) || throw(ArgumentError("unknown axis has bounds"))
        elseif !isempty(bounds) || coverage.kind == LabelCoverage.Grouped
            prev = typemin(Int)
            for x in labels
                coverage.kind == LabelCoverage.Grouped && !haskey(bounds, x) &&
                    throw(ArgumentError("missing bounds for $x"))
                b = get(bounds, x, LabelInterval(x, x + 1))
                prev <= b.lo <= x < something(b.hi, typemax(Int)) ||
                    throw(ArgumentError("overlap or invalid bounds at $x"))
                prev = something(b.hi, typemax(Int))
            end
        end
        return new(name, _labels(labels), coverage)
    end
end

# Where a bundled table comes from: the blocks of an SOA file, the hash of that file, and the hash
# of the table's rows in data/*.tsv, which say how to interpret those blocks. Two sources are equal
# if all four fields are.
struct SOASource
    id::Int
    blocks::Tuple{Vararg{Int}}
    file_sha256::String
    registry_sha256::String
end
struct Derivation
    op::Symbol
    inputs::Tuple{Vararg{Union{Nothing, SOASource, Derivation}}}
    params::NamedTuple
end

Base.@kwdef struct TableInfo
    measure::Symbol
    event::Symbol
    axes::Tuple{Vararg{TableAxis}}
    period::Union{Nothing, Year, Month, Week, Day} = Year(1)
    basis::ProbabilityBasis.T = ProbabilityBasis.Unknown
    age_basis::Union{Nothing, Symbol} = nothing
    base_year::Union{Nothing, Int} = nothing
    anchor_age::Union{Nothing, Int} = nothing
    time_basis::TimeBasis.T = TimeBasis.Unspecified
    source::Union{Nothing, SOASource, Derivation} = nothing
    notes::Tuple{Vararg{String}} = ()
end
_fields(x) = NamedTuple{fieldnames(typeof(x))}(ntuple(i -> getfield(x, i), fieldcount(typeof(x))))
for T in (Derivation, TableInfo)
    @eval Base.:(==)(a::$T, b::$T) = isequal(_fields(a), _fields(b))
    @eval Base.hash(a::$T, h::UInt) = hash(_fields(a), h)
end
