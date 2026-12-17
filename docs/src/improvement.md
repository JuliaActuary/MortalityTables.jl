# Mortality improvement

A man retires at age 65 in 2025. We have a mortality table for 2012 and an improvement scale. How long do we expect him to live if we hold 2025 rates fixed? How much longer if we allow for future improvements?

We'll use the Pri-2012 Male Retiree table with the male MP-2021 scale. You should choose a base population and improvement assumption appropriate to your projection.

## Project one age

The base year is the year the rates represent. The year in the scale's name identifies its edition. To bring a 2012 rate to 2025 we need 13 changes, including the one ending in 2025.

```@example pension
import MortalityTables as MT
base = MT.table(3534)
mp = MT.table(3612)
@assert mp isa MT.ImprovementScale && MT.tableinfo(base).base_year == 2012 # hide
(base_year=MT.tableinfo(base).base_year, scale=MT.axislabels(mp))
```

First consider everyone aged 65 in each successive year. Holding age fixed lets us compare the mortality of 65-year-olds in 2012 with that of 65-year-olds in 2025. If the improvement in year ``j`` is ``I(65,j)``, we multiply the previous rate by ``1-I(65,j)``.

```@example pension
changes = [mp[attained_age=65, calendar_year=j] for j in 2013:2025]
q65 = base.ultimate[65] * prod(1 .- changes)
@assert last(changes) == 0.008 && q65 ≈ 0.010864720731729 # hide
(base=base.ultimate[65], final_change=last(changes), projected=q65)
```

Why is the projected rate a little **higher** than the base rate? The 2025 improvement reduces mortality by 0.8% relative to 2024, but the changes from 2014 through 2021 were negative. In this scale a negative improvement increases the death probability. The earlier increases more than offset the reductions.

## Project a period or follow a life

`improve` repeats that calculation at every attained age to produce a **period table**. If we use its rates for the rest of the retiree's life, we give him the mortality of today's 66-year-olds next year, today's 67-year-olds the year after, and so on.

```@example pension
period = MT.improve(base, mp; year=2025)
@assert period.ultimate[65] ≈ q65 # hide
(at_65=period.ultimate[65], at_66=period.ultimate[66])
```

For a **cohort**, both age and calendar year advance. Our retiree will be 66 in 2026. To find that year's probability, start again at the 2012 rate for age **66** and apply every change at **66** through 2026.

```@example pension
generation = MT.cohort(base, mp; age=65, year=2025)
next_year = MT.improve(base, mp; year=2026)
@assert generation.ultimate[65] ≈ q65 # hide
@assert generation.ultimate[66] ≈ next_year.ultimate[66] ≈ 0.011550039918868 # hide
(at_65=generation.ultimate[65], at_66=generation.ultimate[66])
```

The two paths share the top left cell. Read down the first column for a period table, or along the outlined diagonal for the retiree.

```@setup pension
include(pkgdir(MT, "docs", "figures.jl"))
```

```@example pension
columns = [MT.improve(base, mp; year=y).ultimate for y in 2025:2028] # hide
@assert all(columns[i][64+i] ≈ generation.ultimate[64+i] for i in 1:4) # hide
improvement_figure(2025:2028, 65:68, columns) # hide
```

The rates in the figure are rounded for display. We keep the full precision when calculating the two complete expectations.

```@example pension
frozen = MT.complete_life_expectancy(period.ultimate, 65)
projected = MT.complete_life_expectancy(generation.ultimate, 65)
@assert frozen ≈ 19.895744083059657 && projected ≈ 20.760217530910047 # hide
(period=frozen, cohort=projected, extra_months=12 * (projected - frozen))
```

On these assumptions the period expectation is 19.90 years and the cohort expectation is 20.76 years. Allowing for future changes adds about ten months. The last years of that calculation depend on what happens after the last column of the scale.

## How far can you project?

The last MP-2021 column is 2037. Our retiree is 77 then. The published rule repeats the **improvement rate** for each age after 2037, so mortality can keep changing. To forbid any extrapolation, pass `extrapolation=:error` and limit the projection to the ages covered.

```@example pension
limited = MT.cohort(base, mp; age=65, year=2025, last_age=77,
                    extrapolation=:error)
@assert lastindex(limited.ultimate) == 77 # hide
@assert limited.ultimate[77] ≈ generation.ultimate[77] # hide
MT.complete_life_expectancy(limited.ultimate, 65; through_age=78)
```

In a projection, `last_age=77` includes the rate at 77. In an expectation, `through_age=78` stops on the 78th birthday. Together they include the entire year of age 77.

The MP scales from 2014 through 2021 apply the first row to ages 0 through 20. Their last columns repeat under the default `extrapolation=:source`. CIA MI-2017 scales 61021 and 61022 stop at 2033. Since no extension rule has been verified, both projection functions reject later years on these scales.

## Choosing the starting point

- For a table without a recorded base year, supply `base_year`. A year that contradicts the table raises an error. Projecting a period table updates its base year, so another projection starts from there. A cohort already assigns different years to different ages and cannot be projected again with `improve`.
- For a select table, pass the original `issue_age` to `cohort` along with the current `age` and `year`. Selection runs from issue and improvement runs from the base year. For grouped issue ages, work with a single cohort so you can supply the actual age at issue.
- To extract rates from the resulting cohort, give `rates` the starting age. For our retiree, `MT.rates(generation; issue_age=66)` starts in 2026, one year after retirement. The cohort fixes the calendar year, so `issue_year` is optional and a conflicting year raises an error.

See [Your own tables and files](inputs.md) for constructing a scale and [the API reference](Reference.md) for all projection options.
