"""
    survival(v, [from_age,] to_age)
    survival(v, [from_age,] to_age, distribution::DeathDistribution)
    survival(law, [from_age,] to_age)

Return survival from `from_age` to `to_age`. For a vector `v`, omit the starting age
to start at `firstindex(v)`. Supply whole ages as `Int` or pass a distribution
for fractional ages. A continuous law starts at zero by default and ignores
an optional distribution.

For a fractional starting age, condition on reaching it. Constant force and
Balducci cannot condition partway through a year with certain death. A positive
interval starting there raises a `DomainError`.

Reversing the ages gives the reciprocal of forward survival. This factor can
exceed one and gives `Inf` for zero forward survival. It projects expected counts
backward. It cannot reconstruct observed deaths.

Whole-age calculations on floating-point vectors preserve the rate type, including
for empty intervals. Fractional calculations promote with the ages. For an
abstract element type such as `Real`, the empty-interval identity is `1.0`.

```jldoctest
julia> q = UltimateMortality([0.1, 0.3, 0.6, 1]);

julia> survival(q, 0.5, UniformDeaths())
0.95

julia> survival(q, 1, 2)
0.7
```
"""
function survival(v::AbstractVector, to_age)
    return survival(v, firstindex(v), to_age)
end
function survival(v::AbstractVector, to_age, dd::DeathDistribution)
    return survival(v, firstindex(v), to_age, dd)
end

# The numeric type of survival and decrement: that of the rates (ignoring `missing`, as in a
# select row with a gap), promoted with the ages' type for fractional ages. Identities such as
# the survival over an empty interval have this type too, so a BigFloat or Float32 table keeps
# its precision whether or not an interval is empty. An element type that isn't concrete says
# nothing about the rates' numbers (`Any`, `Real`, or `Union{}` for an all-`missing` vector), so
# the identities are Float64's, as before v3. A concrete non-number, such as a `String` rate,
# still fails where it is converted.
_rate_type(v) = _rate_type(nonmissingtype(eltype(v)))
_rate_type(::Type{T}) where {T} = isconcretetype(T) ? float(T) : Float64
_survival_type(v, ages...) = float(promote_type(_rate_type(v), map(typeof, ages)...))

# whole years need no assumption about deaths within a year
function survival(v::AbstractVector, from_age::Int, to_age::Int)
    from_age > to_age && return inv(survival(v, to_age, from_age))
    return @views foldl((s, q) -> s * (1 - q), v[from_age:(to_age - 1)]; init = one(_rate_type(v)))
end
function survival(v::AbstractVector, from_age, to_age, dd::DeathDistribution)
    # a reversed interval is the reverse factor (see the docstring)
    from_age > to_age && return inv(survival(v, to_age, from_age, dd))
    return first(survival_decrement(v, from_age, to_age, dd))
end

"""
    decrement(v, [from_age,] to_age)
    decrement(v, [from_age,] to_age, distribution::DeathDistribution)
    decrement(law, [from_age,] to_age)

Return the probability of death over a forward interval, conditional on survival to
its start. Ages and distributions follow [`survival`](@ref). Reversing the ages
returns the negative of the forward decrement divided by forward survival.

Vector methods accumulate the decrement directly so a very small rate survives
rounding of the survival product. A custom type defining only `survival` gets
the fallback `1 - survival(...)`. Implement `decrement` too if cancellation matters.

```jldoctest
julia> decrement([1e-20], 1, 2)
1.0e-20
```
"""
decrement(v::AbstractVector, to_age) = decrement(v, firstindex(v), to_age)
decrement(v::AbstractVector, to_age, dd::DeathDistribution) = decrement(v, firstindex(v), to_age, dd)

# the extension contract: a type that defines `survival` has the complementary `decrement`
decrement(v, args...) = 1 - survival(v, args...)

function decrement(v::AbstractVector, from_age::Int, to_age::Int)
    from_age > to_age && return decrement(v, from_age, to_age, UniformDeaths())
    return @views foldl((d, q) -> muladd(d, 1 - q, q), v[from_age:(to_age - 1)]; init = zero(_rate_type(v)))
end
function decrement(v::AbstractVector, from_age, to_age, dd::DeathDistribution)
    from_age > to_age || return last(survival_decrement(v, from_age, to_age, dd))
    # reversed: 1 - 1/S = -d/S for the forward decrement d and survival S
    p, d = survival_decrement(v, to_age, from_age, dd)
    return -d / p
end

# Reference: Experience Study Calculations, 2016, Society of Actuaries
# https://www.soa.org/globalassets/assets/Files/Research/2016-10-experience-study-calculations.pdf
#
# (survival, death probability) from u to w within one year of age with annual rate q, given
# survival to u. S(x+u)/S(x) is 1 - u·q (UniformDeaths), (1-q)^u (ConstantForce), or
# (1-q)/(1-(1-u)·q) (Balducci). Both are computed directly: subtracting a probability near one
# from one would discard the digits of its small complement.
function _within_year(::UniformDeaths, q, u, w)
    den = muladd(-u, q, one(q))
    return (muladd(-w, q, one(q)) / den, (w - u) * q / den)
end
function _within_year(::Balducci, q, u, w)
    _require_alive(q, u)
    den = muladd(w, q, 1 - q)
    return (muladd(u, q, 1 - q) / den, (w - u) * q / den)
end
function _within_year(::ConstantForce, q, u, w)
    _require_alive(q, u)
    h = (w - u) * log1p(-q)
    return (exp(h), -expm1(h))
end
_require_alive(q, u) = u > 0 && isone(q) && throw(DomainError(u, "cannot condition after certain death"))

"""
    survival_decrement(v, from_age, to_age, distribution=UniformDeaths())

Return `(survival, death_probability)` in one pass over a rate vector.
Both ages are required and the interval must run forward or be empty.
The two probabilities are calculated separately to preserve small decrements.
"""
@inline function survival_decrement(v::AbstractVector, a, b, dist::DeathDistribution = UniformDeaths())
    a <= b || throw(DomainError((a, b), "expected a forward interval"))
    T = _survival_type(v, a, b)
    p, d = one(T), zero(T)
    a == b && return (p, d)
    # one whole year, the step of every annual projection
    a isa Integer && b isa Integer && b - a == 1 && return (one(T) - v[a], one(T) * v[a])
    for x in floor(Int, a):(ceil(Int, b) - 1)
        # the result's precision, not the rate's, decides how 1 - q rounds
        q = one(T) * v[x]
        ismissing(q) && return (missing, missing)
        u, w = max(a, x) - x, min(b, x + 1) - x
        r, q = iszero(u) && isone(w) ? (1 - q, q) : _within_year(dist, q, u, w)
        p *= r
        # 1 - (1 - d)(1 - q) without its cancellation, and exactly one at certain death
        d = muladd(d, r, q)
    end
    return (p, d)
end

"""
    omega(v)
    omega(law)

For a rate vector return the last attained age with a rate. The last covered
interval ends at `omega(v) + 1`. Select rows can have different endpoints.

For a continuous law return the last age at which its formula is defined.
This is `Inf` for most laws, `m` for `Wittstein` and `n` for `VanderMaen` and
`VanderMaen2`. An age past this limit raises a `DomainError`. The limit alone
guarantees neither extinction nor nonnegative hazards.

`MortalityTables.ω` is an unexported alias.
"""
function omega(x)
    return lastindex(x)
end

const ω = omega


"""
    mortality_vector(vec; start_age=0)

An alias for [`UltimateMortality`](@ref): wraps `vec` in an `OffsetArray` indexed by attained age, starting at `start_age`, rather than always starting from `1`. The package and JuliaActuary ecosystem assume that the rates are indexed by attained age, and this allows transformation of tables without a direct dependency on **OffsetArrays.jl**.
"""
const mortality_vector = UltimateMortality
