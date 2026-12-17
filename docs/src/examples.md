# Comparing and adjusting rates

At issue age 80, the first-year death probability in one 2017 CSO table is less than half the corresponding 2001 rate. Would you expect many more lives to survive ten years under the newer table?

## Compare the same policy on two bases

We'll compare super preferred male nonsmokers, using age nearest birthday in both tables. The 2017 table is a loaded table. This is a comparison of two published assumptions, so the difference includes more than changes in population mortality.

```@example compare
import MortalityTables as MT
cso01 = MT.table(1076)
cso17 = MT.table(3299)
q01 = MT.rates(cso01; issue_age=80)
q17 = MT.rates(cso17; issue_age=80)
@assert MT.tableinfo(cso01).age_basis == MT.tableinfo(cso17).age_basis == :age_nearest # hide
@assert q01[80] == 0.01070 && q17[80] == 0.00452 # hide
(earlier=q01[80], later=q17[80], ratio=q17[80] / q01[80])
```

For survival from 80 to 90, the last rate we need is the one at 89. The two series cross between ages 86 and 87.

```@setup compare
include(pkgdir(MT, "docs", "figures.jl"))
```

```@example compare
@assert all(q17[a] < q01[a] for a in 80:86) && all(q17[a] > q01[a] for a in 87:89) # hide
comparison_figure(80:89, q01, q17) # hide
```

By age 87 the newer table has about 31 more survivors per 1,000 lives issued. Its higher death probabilities in the final three years erase that advantage.

```@example compare
function survivors(q, age)
    1_000 * MT.survival(q, 80, age)
end

@assert survivors(q17, 90) ≈ 670.3156459731544 # hide
@assert survivors(q01, 90) ≈ 671.8157208143251 # hide
[(age=x, earlier=survivors(q01, x), later=survivors(q17, x)) for x in (87, 90)]
```

To repeat the comparison across issue ages, align by duration. The tenth policy year begins at age 89 for a life issued at 80 and at 79 for one issued at 70.

```@example compare
function relative_rates(old, new, issue_age, years)
    a = MT.rates(old; issue_age, years)
    b = MT.rates(new; issue_age, years)
    [b[x] / a[x] for x in issue_age:(issue_age + years - 1)]
end
ratios = [relative_rates(cso01, cso17, age, 10) for age in 70:80]
@assert last(ratios)[10] ≈ q17[89] / q01[89] # hide
(first_year=last(ratios)[1], tenth_year=last(ratios)[10])
```

The denominator must be positive to interpret a ratio. To explore other pairs visually, see the [mortality table comparison tool](https://juliaactuary.org/tutorials/mortalitytablecomparison/).

## Scale one assumption

Suppose a sensitivity test calls for 130% of the 2017 probabilities at every age, capped at one. Broadcasting over one policy's vector preserves the attained-age indices. Each entry of `t.select` is itself a row, so choose the policy before applying the multiplier.

```@example compare
stress = min.(1.3 .* q17, 1.0)
@assert axes(stress) == axes(q17) && last(stress) == 1 # hide
(base=survivors(q17, 90), stressed=survivors(stress, 90))
```

`rates` gives us a checked copy, so we can keep both scenarios without editing the table. Reducing every rate to 85% would also reduce a terminal rate of one to 0.85. For a [full expectation](survival.md), decide how to model any remaining survivors.

## Change the age convention

If the experience data use age last birthday (ALB) and the assumption uses age nearest birthday (ANB), a single ALB year overlaps two ANB years. Under uniform deaths we can convert a complete set of rates. The last rate must be one since we have no rate at the next age.

```@example compare
nearest = MT.UltimateMortality([0.2, 0.5, 1.0]; start_age=80)
last_birthday = MT.age_nearest_to_age_last(nearest)
@assert MT.age_last_to_age_nearest(last_birthday) ≈ nearest # hide
(anb=nearest[80], alb=last_birthday[80])
```

At exact age 80 we've crossed half of the ANB interval centred on 80. Of 100 who entered it, 90 remain. We expect 10 more deaths by the end of that interval and another 20 among the 80 who enter the next half-year. That gives ``30/90`` for ALB age 80. The inverse conversion works backward from the terminal age and can reject incompatible probabilities.

## Selective lapses and Dukes–MacDonald

If healthier lives are more likely to leave after a premium increase, mortality can rise among the policies that remain. The three Dukes–MacDonald methods allocate excess lapses differently. We'll use the example in [Doll (2003)](https://www.soa.org/globalassets/assets/library/newsletters/product-development-news/2003/july/pdn-2003-iss56-doll-a.pdf).

The **point-in-scale** rate is the rate for the existing cohort at its current duration. The **select** rate applies to a newly underwritten life of the same attained age. Let those rates be 3% and 1%. We expected 10% to lapse, observed 85% and assume 80% effectiveness.

```@example compare
point, select_rate = 0.03, 0.01
expected, total, effectiveness = 0.10, 0.85, 0.80
methods_dm = (MT.dukes_macdonald1, MT.dukes_macdonald2, MT.dukes_macdonald3)
adjusted = [f(point, select_rate, expected, total, effectiveness) for f in methods_dm]
@assert adjusted ≈ [0.11, 0.07, 0.06] # hide
round.(adjusted; digits=4)
```

Per 100 policies, 75 lapses are in excess of expectation. We treat 60 of those as select, leaving 15 other excess lapses and 15 policies still in force. The shortfall in deaths from the select group is ``60(0.03-0.01)=1.2``. Each method adds that shortfall to the point-in-scale rate over a different group.

| Method | Group sharing the shortfall | Adjusted rate |
|:---|:---|---:|
| 1 | 15 continuing policies | 3% + 1.2/15 = 11% |
| 2 | 15 continuing policies and 15 other excess lapses | 3% + 1.2/30 = 7% |
| 3 | All 40 policies outside the select lapse group | 3% + 1.2/40 = 6% |

On an exact-age select table, the table form reads the two rates from different rows at the same attained age. For grouped ages, use `rates` to obtain the two inputs and call the numerical form.

```@example compare
existing = MT.rates(cso17; issue_age=50)[60]
new = MT.rates(cso17; issue_age=60)[60]
inputs = (expected, total, effectiveness)
@assert MT.dukes_macdonald1(cso17, 50, 60, inputs...) ≈ MT.dukes_macdonald1(existing, new, inputs...) # hide
MT.dukes_macdonald1(cso17, 50, 60, inputs...)
```

Check that the group in the denominator is nonempty and the resulting probability is between zero and one. The formulas do not cap the answer.
