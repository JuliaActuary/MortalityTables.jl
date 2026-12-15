"""
    survival(mortality_vector,to_age)
    survival(mortality_vector,from_age,to_age)

Returns the survival through attained age `to_age`. The start of the calculation is either the start of the vector, or attained_age `from_age`. `from_age` and `to_age` need to be Integers. Add a DeathDistribution as the last argument to handle floating point and non-whole ages:

    survival(mortality_vector,to_age,::DeathDistribution)
    survival(mortality_vector,from_age,to_age,::DeathDistribution)

Survival from a fractional `from_age` is conditional on surviving to `from_age`: it equals `survival(v, to_age, dd) / survival(v, from_age, dd)` under the same assumption, so survival over consecutive intervals multiplies. Where the assumption gives zero survival to a fractional `from_age` (after a rate of one under `ConstantForce` or `Balducci`) a positive interval raises a `DomainError`.

When `to_age` is before `from_age`, the result is the reverse factor `1 / survival(v, to_age, from_age)`: the number expected alive at the earlier age for each life alive at the later one, as used to project a population backward or to accumulate with the benefit of survivorship. It is not a probability (it can exceed one, and the corresponding `decrement` is negative), and it is an expected-value back-calculation rather than a reconstruction of realized deaths. It is defined where the forward survival is positive; a zero forward survival gives `Inf`. With it, survival composes over any three ages whose factors are positive and representable: `survival(v, a, c) == survival(v, a, b) * survival(v, b, c)`, whatever their order. (A zero factor has no inverse: `0 * Inf` is not one.) Ages outside the table (such as a negative `to_age` for a table starting at zero) are a `BoundsError`.

Results have the numeric type of the rates, promoted with the ages' type for fractional ages, including the exact one of an empty interval: a `BigFloat` table gives `BigFloat` survival, and a `Float32` table gives `Float32` survival at whole ages. A vector whose element type doesn't name the rates' number type (such as `Any`, `Real`, or `Missing` for a column with no rates) has `Float64` identities, as in version 2: an empty interval gives `1.0`, and a nonempty result takes the type its rates' arithmetic gives. Use a concretely typed vector for type-consistent and fast results.

Parametric models (see `ParametricMortality`) are continuous and need no fractional-age assumption, so they accept a trailing `DeathDistribution` and ignore it.

# Examples
```julia-repl
julia> qs = UltimateMortality([0.1,0.3,0.6,1]);

julia> survival(qs,0)
1.0
julia> survival(qs,1)
0.9

julia> survival(qs,1,1)
1.0
julia> survival(qs,1,2)
0.7

julia> survival(qs,0.5,UniformDeaths())
0.95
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
    decrement(mortality_vector,to_age)
    decrement(mortality_vector,from_age,to_age)

Returns the cumulative decrement through attained age `to_age`. The start of the calculation is either the start of the vector, or attained_age `from_age`. `from_age` and `to_age` need to be Integers. Add a DeathDistribution as the last argument to handle floating point and non-whole ages:

    decrement(mortality_vector,to_age,::DeathDistribution)
    decrement(mortality_vector,from_age,to_age,::DeathDistribution)

# Examples
```julia-repl
julia> qs = UltimateMortality([0.1,0.3,0.6,1]);

julia> decrement(qs,0)
0.0
julia> decrement(qs,1)
0.1

julia> decrement(qs,1,1)
0.0
julia> decrement(qs,1,2)
0.3

julia> decrement(qs,0.5,UniformDeaths())
0.05
```

The decrement is accumulated directly (``d \\leftarrow q + d(1 - q)``) rather than computed as one minus the survival product, so a small decrement keeps its precision. A reversed interval gives the negative decrement `1 - survival(v, from_age, to_age)` of the reverse factor, computed as `-d / S` from the forward decrement `d` and forward survival `S`, so it keeps its precision both for a small decrement and for a small forward survival.

A type that defines only `survival` gets `decrement` as `1 - survival`; define `decrement` too where that complement would lose precision.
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

"""Conditional survival and direct death probability over a forward interval, in one pass."""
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
    omega(x)
    ω(x)

Returns the last index of the given vector. For mortality vectors this means the last attained age for which a rate is defined.

Note that `omega` can vary depending on the issue age for a select table, and that a select `omega` may differ from the table's ultimate `omega`.

For a parametric model (see `ParametricMortality`), `omega` is the last age at which its law is defined: `Inf` for a law defined at every age, `m` for `Wittstein` (where its formula ends), and `n` for `VanderMaen` and `VanderMaen2` (whose hazard has a pole there). An age past `omega` is a `DomainError`. Survival need not reach zero at `omega` (for `Wittstein` it does not), so a projection that stops at `omega` truncates such a law. `omega` does not validate a law's parameters either: some parameters give a negative hazard at ages inside the domain.

ω is aliased to omega, but un-exported. To use, do `using MortalityTables: ω` when importing or call `MortalityTables.ω()`

# Examples

```julia-repl
julia> qs = UltimateMortality([0.1,0.3,0.6,1]);
julia> omega(qs)
3

julia> qs = UltimateMortality([0.1,0.3,0.6,1],start_age=10);
julia> omega(qs)
13

```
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
