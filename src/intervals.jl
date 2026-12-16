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

_decrement(surv, q) = surv * (1 - q)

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

function survival(v::AbstractVector, from_age::Int, to_age::Int)
    # a reversed interval is the reverse factor (see the docstring)
    from_age > to_age && return inv(survival(v, to_age, from_age))
    # an empty age range (from_age == to_age) reduces to `init`, i.e. one
    return @views reduce(_decrement, v[from_age:(to_age - 1)], init = one(_rate_type(v)))
end

function survival(v::AbstractVector, from_age, to_age, dd::DeathDistribution)
    from_age == to_age && return one(_survival_type(v, from_age, to_age))
    from_age > to_age && return inv(survival(v, to_age, from_age, dd))
    T = _survival_type(v, from_age, to_age)
    # the survival over the whole ages, times the partial years before and after them
    age_low = ceil(Int, from_age)
    age_high = floor(Int, to_age)
    # within one year of age
    age_high < age_low && return _partial_pair(v, from_age, to_age, dd)[1]
    low_residual = age_low == from_age ? one(T) : _partial_pair(v, from_age, age_low, dd)[1]
    high_residual = age_high == to_age ? one(T) : _partial_pair(v, age_high, to_age, dd)[1]
    # an empty interval reduces to `init`, i.e. one
    whole = @views reduce(_decrement, v[age_low:(age_high - 1)], init = one(T))
    return whole * low_residual * high_residual
end

# Reference: Experience Study Calculations, 2016, Society of Actuaries
# https://www.soa.org/globalassets/assets/Files/Research/2016-10-experience-study-calculations.pdf
#
# The decrement between `from_age` and `to_age` within one year of age x = ⌊from_age⌋,
# conditional on surviving to `from_age`. With s = from_age - x and t = to_age - x, it is
# 1 - S(x+t)/S(x+s), where S(x+u)/S(x) is 1 - u·q (UniformDeaths), (1-q)^u (ConstantForce), or
# (1-q)/(1-(1-u)·q) (Balducci).
function decrement_partial_year(v, from_age, to_age, dd::UniformDeaths)
    x = floor(Int, from_age)
    q = v[x]
    s, t = from_age - x, to_age - x
    return q * (t - s) / (1 - s * q)
end

function decrement_partial_year(v, from_age, to_age, dd::ConstantForce)
    return _decrement_piece(v, from_age, to_age, ConstantForce())
end

function decrement_partial_year(v, from_age, to_age, dd::Balducci)
    x = floor(Int, from_age)
    q = v[x]
    s, t = from_age - x, to_age - x
    !iszero(s) && isone(q) && throw(DomainError(from_age, "cannot condition after certain death"))
    return q * (t - s) / (1 - q + t * q)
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

# d ← q + d·(1 - q), i.e. 1 - (1 - d)(1 - q): the complement of the survival product without
# the cancellation in 1 - ∏(1 - q), so a small decrement is not rounded away. For rates in
# [0, 1] both terms are non-negative, so the sum is accurate to a few ulps; `1 - q` does not
# depend on d, so each step is one fused multiply-add, as fast as the product. Values above one
# (claim costs or factors, which some bundled tables hold) are not probabilities; the same
# expression is evaluated for them, and it can round more than the product would.
_accumulate_decrement(d, q) = muladd(d, 1 - q, q)

# The decrement of a reversed interval, 1 - 1/S = -d/S for the forward decrement d and survival
# S. Both are accurate to a few ulps, so the quotient is too: rebuilding S as 1 - d would round it
# to zero once d rounds to one, although S (say 2^-60) is representable.
_reverse_decrement(v, args...) = -decrement(v, args...) / survival(v, args...)

function decrement(v::AbstractVector, from_age::Int, to_age::Int)
    from_age > to_age && return _reverse_decrement(v, to_age, from_age)
    return @views reduce(_accumulate_decrement, v[from_age:(to_age - 1)], init = zero(_rate_type(v)))
end

function decrement(v::AbstractVector, from_age, to_age, dd::DeathDistribution)
    from_age > to_age && return _reverse_decrement(v, to_age, from_age, dd)
    T = _survival_type(v, from_age, to_age)
    from_age == to_age && return zero(T)
    age_low = ceil(Int, from_age)
    age_high = floor(Int, to_age)
    # within one year of age
    age_high < age_low && return _decrement_piece(v, from_age, to_age, dd)
    d = age_low == from_age ? zero(T) : _decrement_piece(v, from_age, age_low, dd)
    d = @views reduce(_accumulate_decrement, v[age_low:(age_high - 1)], init = d)
    return age_high == to_age ? d : _accumulate_decrement(d, _decrement_piece(v, age_high, to_age, dd))
end

# The decrement over part of one year of age: `decrement_partial_year`, except that the
# constant force is written as -expm1((t - s)·log1p(-q)), since 1 - (1 - q)^(t - s) rounds a
# small rate away. (`survival` keeps `1 - decrement_partial_year`, so its values are unchanged.)
_decrement_piece(v, from_age, to_age, dd::DeathDistribution) = decrement_partial_year(v, from_age, to_age, dd)
function _decrement_piece(v, from_age, to_age, ::ConstantForce)
    q = v[floor(Int, from_age)]
    if isone(q)
        isinteger(from_age) || throw(DomainError(from_age, "cannot condition after certain death"))
        return one(q)
    end
    return -expm1((to_age - from_age) * log1p(-q))
end

# When death is likely, compute the smaller survival directly. Subtraction
# would discard most of its significant digits.
function _partial_pair(v, a, b, dist)
    d = _decrement_piece(v, a, b, dist)
    ismissing(d) && return (missing, missing)
    d <= 0.5 && return (one(d) - d, d)
    x = floor(Int, a)
    q = v[x]
    u, w = a - x, b - x
    r = if dist isa UniformDeaths
        muladd(-w, q, one(q)) / muladd(-u, q, one(q))
    elseif dist isa Balducci
        ((1 - q) + u * q) / ((1 - q) + w * q)
    elseif dist isa ConstantForce
        exp((b - a) * log1p(-q))
    else
        one(d) - d
    end
    return (r, d)
end

"""
    survival_decrement(v, from_age, to_age, distribution=UniformDeaths())

Return `(survival, death_probability)` in one pass over a rate vector.
Both ages are required and the interval must run forward or be empty.
The two probabilities are calculated separately to preserve small decrements.
"""
@inline function survival_decrement(v::AbstractVector, a, b, dist::DeathDistribution = UniformDeaths())
    # Annual projections read a single rate. Preserve a tiny q even if 1-q rounds to one.
    if a isa Integer && b isa Integer && b > a && b - a == 1
        q = v[a]
        return (one(_survival_type(v, a, b)) - q, q * one(_survival_type(v, a, b)))
    end
    if dist isa UniformDeaths && a isa AbstractFloat && a < b
        x = floor(Int, a)
        if b <= x + 1
            q = v[x]
            ismissing(q) && return (missing, missing)
            u, w = a - x, b - x
            den = muladd(-u, q, one(q))
            d = (b - a) * q / den
            r = d <= 0.5 ? one(d) - d : muladd(-w, q, one(q)) / den
            return (r, d)
        end
    end
    return _interval_pair(v, a, b, dist)
end
function _interval_pair(v, a, b, dist)
    a <= b || throw(DomainError((a, b), "expected a forward interval"))
    T = _survival_type(v, a, b)
    p, d = one(T), zero(T)
    a == b && return (p, d)
    for x in floor(Int, a):(ceil(Int, b) - 1)
        left, right = max(x, a), min(x + 1, b)
        if left == x && right == x + 1
            q = v[x]
            r = 1 - q
        else
            r, q = _partial_pair(v, left, right, dist)
        end
        d = muladd(p, q, d)
        p *= r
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
