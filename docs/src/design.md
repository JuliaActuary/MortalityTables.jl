# The design of MortalityTables.jl

## MortalityTables.jl types

Annual all-cause mortality uses `SelectUltimateTable` or `UltimateTable`. A rule-based registry also identifies decrement probabilities, improvement scales and other data. A `TableSet` holds several named components. Use `tableinfo` on an individual component to inspect its interpretation.

A table with both select and ultimate rates:

```@example
using MortalityTables
MortalityTables.table("2001 VBT Residual Standard Select and Ultimate - Male Nonsmoker, ANB")
```

A table with just ultimate rates:

```@example
using MortalityTables
MortalityTables.table("1941 CSO Basic Table, ANB")
```

## Motivation for the current design

### Encourage data-driven design

Probably best explained with an example. In the following example, we calculate the ultimate survivorship for every age in the `cso` table from above. The table itself gives us the right range of ages to do this with. No need to assume a 100 or 121 omega age and handle edge cases when working with tables that don't line up to the usual expectations.

```julia
map(eachindex(cso.ultimate)) do issue_age
	survival(cso.ultimate,issue_age,omega(cso.ultimate))
end
```

Of course, here we are limited by the quality of the input tables. For example, in the `vbt` table from the SOA loaded above, select rates are missing from under-18s, even though select rates are defined for a life issued under-18.

### Speed of calculation

In modeling contexts, efficiency is often a key part of the model. This is probably close to the fastest single-threaded computation of survival probabilities possible, and easy to extend to parallel calculations.

### Parametric models

With MortalityTables.jl, virtually transparent to the user of the package, you can drop in parametric models in place of tabular-SOA-like tables. Here is a Makeham mortality model and the same syntax is used as with the SOA tables:

```julia
survival(MortalityTables.Makeham(),25,50) # 25 to 50 year old survival
```

The functions that accept either a vector of rates or a parametric model are `survival`, `decrement`, `curtate_life_expectancy`, `complete_life_expectancy`, and `omega`. A parametric model also accepts (and ignores) a `DeathDistribution` argument, since it is continuous. Its `omega` is the last age at which its law is defined: `Inf` for most laws, but finite for a law whose formula ends, such as `Wittstein` (see the `omega` docstring). Survival need not be zero there, so a projection over a parametric law needs a horizon of its own rather than a fixed age cap. Indexing is *not* interchangeable: `rates[65]` is the annual rate ``q_{65}``, whereas a model is queried with `hazard(m, 65)` (or `m(65)`) for the instantaneous force of mortality; a model cannot be indexed.

### Table metadata

When you display a table, you get to see related metadata, which can be lost if simply parsing into a matrix or dataframe:

```@example
using MortalityTables
MortalityTables.table("2001 VBT Residual Standard Select and Ultimate - Male Nonsmoker, ANB")
```

### Partial Year assumptions

Built in are partial year assumptions, making it easy to use more realistic assumptions like a uniform distribution of deaths. The types `Balducci()`, `UniformDeaths()`, and `ConstantForce()` are used to dispatch to the appropriate function without any runtime overhead.

## Mortality improvement

`MortalityTables.improve` projects a period table at fixed attained ages. `MortalityTables.cohort` reads the age and year diagonal. Both use the scale's stated coverage and the same annual calculation. See [Migrating to MortalityTables 4](migration.md).

A formula parameter such as AVÖ lambda stays in a `DataTable`. An annual percentage reduction would apply the wrong model. For MP-2014 through MP-2021, the first age row covers ages 0 through 20. The last year repeats under the source convention. Specify `extrapolation=:error` for strict year limits.

## Limits

Published data can contain contradictory descriptions and invalid rates. Inspect the study, coverage, period and notes before binding. Rule-based classification still requires human review. An unlabelled rate vector carries no evidence of its event or origin.
