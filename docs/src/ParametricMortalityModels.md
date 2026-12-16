# Parametric mortality

How much mortality should we allow between age 80 and 80½? A table of annual probabilities leaves that choice to a [within-year assumption](survival.md). A parametric mortality law specifies a force of mortality at each instant, so we can integrate over the exact interval.

## From a force to a probability

Under Makeham's law the force at age ``x`` is ``\mu_x=a\exp(bx)+c``. We'll use illustrative parameters. The first two control the increase with age and the last adds the same force at every age.

```@example law
import MortalityTables as MT
m = MT.Makeham(a=0.00002, b=0.09, c=0.001)
force = MT.hazard(m, 80)
integral = MT.cumhazard(m, 80, 80.5)
probability = MT.decrement(m, 80, 80.5)
@assert force == m(80) && probability ≈ -expm1(-integral) # hide
(; force, integral, probability)
```

The force has units of deaths per year of exposure. Integrating it gives a cumulative hazard ``H`` over the half-year. The probability of surviving that interval is ``\exp(-H)``, so our probability of death is ``1-\exp(-H)``. You can call `MT.survival(m, 80, 80.5)` directly. A trailing `DeathDistribution` argument is accepted and ignored because the law already specifies timing.

If your projection needs annual rates, sample one **probability** for each year of age. Indexing a model as `m[80]` is unsupported because a force and an annual probability have different meanings.

```@example law
ages = 80:89
annual = MT.UltimateMortality([MT.decrement(m, x, x+1) for x in ages]; start_age=80)
@assert MT.survival(annual, 80, 90) ≈ MT.survival(m, 80, 90) # hide
(annual_rate=annual[80], ten_year_survival=MT.survival(m, 80, 90))
```

The two calculations agree at birthdays. Converting to annual rates discards information within each year and ends our sample at 90. For a full expectation use the original law when its mean is finite.

## Choosing parameters

`Makeham` and `Gompertz` are exported. For other laws use the package name or alias, for example `MT.Kostaki()`. Constructors accept keyword arguments with defaults. Type `?MT.Gompertz` at the Julia prompt to see the formula and defaults. Many laws were adapted from the [MortalityLaws R package](https://github.com/mpascariu/MortalityLaws).

`Gompertz2` and `Makeham2` express the Gompertz component with a location ``\mu`` and scale ``\sigma``. The equivalent coefficients are ``a=\exp(-\mu/\sigma)/\sigma`` and ``b=1/\sigma``. Retaining the location and scale directly avoids losing the entire age-dependent term if the converted coefficient ``a`` underflows.

```@example law
g = MT.Gompertz2(mu=88, sigma=9.5)
equivalent = MT.Gompertz(a=exp(-88/9.5)/9.5, b=1/9.5)
@assert MT.hazard(g, 80) ≈ MT.hazard(equivalent, 80) # hide
MT.decrement(g, 80, 81)
```

Use either spelling of a keyword, for example `sigma` or `σ`, `gamma` or `γ`, `mu` or `μ`, `v0` or `v₀`, and `a0` through `a3` or `a₀` through `a₃`. Supplying both spellings for one parameter raises an `ArgumentError`.

## Carrière mixtures

Suppose 1% of a population belongs to a group with different mortality. That group need not make up 1% of the survivors at 80. A Carrière model mixes **survival functions**. At each age, each component's remaining survivors determine its weight in the overall hazard.

Both models begin with weights ``p_1,p_2,1-p_1-p_2``. `Carriere1` combines Weibull, inverse Weibull and Gompertz survival. `Carriere2` replaces the middle component with inverse Gompertz. Each component starts with survival one. For component survival ``S_i(x)`` and hazard ``\mu_i(x)``, the population hazard is

```math
\mu(x) = \frac{\sum_i p_i S_i(x)\mu_i(x)}{\sum_i p_i S_i(x)}.
```

```@example law
mix = MT.Carriere1(p1=0.003, p2=0.007, sigma2=6)
@assert MT.survival(mix, 0) == 1 # hide
[(age=x, force=MT.hazard(mix, x), annual=MT.decrement(mix, x, x+1))
 for x in (20, 40, 60, 80)]
```

Choose nonnegative weights `p1` and `p2` whose sum is at most one. The remaining weight, `1 - p1 - p2`, goes to the third component. Any component can have zero weight.

Use `mu1` through `mu3` for the locations and `sigma1` through `sigma3` for the scales. All six must be finite and positive. Invalid parameters raise an `ArgumentError` and negative ages raise a `DomainError`.

### Check the tails before using an expectation

With positive weight on the inverse-Weibull component, `Carriere1` has an infinite mean if ``\mu_2/\sigma_2 \leq 1``. This includes the inherited defaults. At high ages the remaining population becomes dominated by that component and the default hazard declines sharply. For a finite mean, use a fitted ratio above one or set `p2=0`. `Carriere2` has a finite mean for all allowed parameters. The defaults illustrate the formulas and have no calibration to your population.

Older MortalityLaws implementations used `σ₁` in the inverse-Weibull component of `Carriere1` and ignored `σ₂`. This package uses `σ₂`, as in the [upstream correction](https://github.com/mpascariu/MortalityLaws/commit/8f13abb1417cc22aec01b82848eea689bf01f048). Parameters fitted to the earlier formula generally need refitting. When comparing results, remember that MortalityLaws reports finite differences of cumulative hazard and `MT.hazard` returns the instantaneous force.

### Age zero and automatic differentiation

At zero, an active Weibull component with ``\mu_1 < \sigma_1`` gives an infinite hazard. The singularity is integrable, so survival at zero is still one and cumulative hazard is zero. The inverse-Weibull hazard itself has limit zero.

!!! warning "ForwardDiff at age zero"
    These limits describe ordinary numeric ages. ForwardDiff age derivatives at exactly zero can return `NaN` for `InverseWeibull` and both Carrière mixtures. This can happen when the right derivative is finite or when a singular Weibull component makes it infinite, including in the default `Carriere2`. See [issue #157](https://github.com/JuliaActuary/MortalityTables.jl/issues/157).

## Domain and integration

`MT.omega(m)` describes the upper end of a law's domain. Most laws extend to infinity. `Wittstein` ends at its parameter `m` and the two VanderMaen laws at their parameter `n`. A lifetime calculation for a bounded law assigns any remaining survival to death at that endpoint. Check the hazard throughout your age range, since a formula can produce negative values for some parameter choices.

Where there is no closed form for cumulative hazard, the package integrates numerically. See the [mortality law reference](laws.md) for model families and parameters, and the [API reference](Reference.md#Survival,-decrement-and-lifetime) for the convergence controls on life expectancy.
