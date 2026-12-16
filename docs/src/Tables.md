# Choosing rates for a policy

An employee retires at 60. You have one SOA file for women in a pension plan. Which rate should you use for her first year in retirement?

## Choose a series

We can inspect the RPH-2014 total dataset for women by loading file 3142. If you know the name instead, `MT.table(name)` accepts an exact, unambiguous name. Use the ID when two studies share a name.

```@example lookup
import MortalityTables as MT
rph = MT.table(3142)
@assert keys(rph) == [:employee, :healthy_annuitant, :disabled_retiree] # hide
rph
```

The result is a `TableSet`. Each key identifies a **component**, a table with its own interpretation. Assuming she retired in good health, we choose `:healthy_annuitant`. We can check how much that choice matters by looking up the same age in the employee table.

```@example lookup
retired = rph[:healthy_annuitant]
info = MT.tableinfo(retired)
employee_q = MT.rates(rph[:employee]; issue_age=60, years=1)
retired_q = MT.rates(retired; issue_age=60, years=1)
@assert employee_q[60] == 0.003009 && retired_q[60] == 0.005931 # hide
(employee=employee_q[60], retired=retired_q[60], year=info.base_year)
```

The retiree rate is almost double the employee rate. The two groups have different experience, so the comparison alone tells us little about the effect of retiring on one woman's health. These are rates for 2014. For a retirement in a later year you may also want to [project improvement](improvement.md).

Both components are ultimate tables. Age alone determines the annual rate. Here `issue_age=60` tells `rates` where to start, and `years=1` limits the check to the year ending at 61.

## What did we load?

All 3,057 files from the [mort.SOA.org](https://mort.soa.org/) snapshot of December 12, 2026 load with `MT.table(id)`. The following counts describe what you get on opening a file, before choosing components.

| Result | Files | What you can do |
|:---|---:|:---|
| `UltimateTable` or `SelectUltimateTable` | 1,717 | Get annual all-cause death probabilities with `rates`. Both are subtypes of `MortalityTable`. |
| `DecrementTable` | 52 | Identify the event and probability basis before using the rates. |
| `ImprovementScale` | 61 | Apply annual changes to a base table with `improve` or `cohort`. |
| `DataTable` | 600 | Inspect the measure. Counts, costs, factors and unresolved series need different treatment. |
| `TableSet` | 627 | Use `keys` to choose a component, then call `tableinfo` on it. |

!!! warning "Check the study before relying on a rate"
    The files contain 4,078 component tables. Rules assigned their types without human review. Of those components, 1,012 have no recorded measure (`:unresolved`). Read the source description and check `tableinfo(t).notes`, the population, age basis, period and units. See the [SOA terms of use](https://mort.soa.org/TermsOfUse.aspx).

    Tables 2, 4 and 7 retain published final probabilities just above one. `rates` rejects a path through that year. CIA MI-2017 scales 61021 and 61022 end in 2033. The package has no verified extension rule for them.

To require a particular type, use `MT.table(MT.MortalityTable, id)`. This is useful in a batch where a lapse study should stop the calculation. It expects a mortality table at the top level. For a file like 3142 you still have to choose the component.

## Find a rate by policy year

For a select table, duration 1 begins at issue. At the start of duration ``d`` the attained age is ``x+d-1`` for a life issued at age ``x``. A **label** is the number printed next to a row or column. Sometimes one label covers several actual ages.

Suppose we insured a life at 13 under table 352. The published select rows cover age bands. We can see the labels and the number of select years with `axislabels`.

```@example lookup
basic = MT.table(352)
MT.axislabels(basic)
```

Label 12 covers issue ages 10 through 14. When the insured reaches 27, the policy is in year ``27-13+1=15``. Substituting 12 for 13 in this calculation would move us into the ultimate period one year early.

```@example lookup
last_select = MT.locate(basic, (issue_age=13, attained_age=27))
first_ultimate = MT.locate(basic, (issue_age=13, duration=16))
@assert last_select == (select=(issue_age=12, duration=15),) # hide
@assert first_ultimate == (ultimate=(attained_age=28,),) # hide
(last_select, first_ultimate)
```

Use `locate` when you need to explain **which cell** applies. Reading `basic[last_select]` gives its value. For a whole calculation use `rates`, which follows the policy across that boundary and checks every requested rate.

```@example lookup
q = MT.rates(basic; issue_age=13)
@assert q[27] == basic[last_select] == 0.00116 # hide
@assert q[28] == basic[first_ultimate] == 0.00122 # hide
(at_27=q[27], at_28=q[28])
```

With exact issue ages you can also read `t.select[issue_age][attained_age]`. On grouped tables 352–355, `.select[age]` throws because the row label alone would lose the policy's actual starting age. To use only the ultimate rates, pass `select=false` and choose a starting age covered by `t.ultimate`.

## Weights, periods and open bands

A persistency study may give a rate by number of policies and another by face amount. For the expected number of lapses, use the count series. For the amount of insurance lost to lapse, use the amount series. The difference in table 2064 is material even in the last published year.

```@example lookup
study = MT.table(2064)
counts = study[:policy_count]
amounts = study[:face_amount]
@assert counts isa MT.DecrementTable && MT.tableinfo(counts).event == :lapse # hide
@assert (counts[30], amounts[30]) == (0.048, 0.071) # hide
(by_count=counts[30], by_amount=amounts[30])
```

The study combines years 30 and over in one band. `counts[31]` would ask for a separate year 31 observation. To use the pooled rate in year 31, give `locate` permission to extend the documented band.

```@example lookup
address = MT.locate(counts, (duration=31,); allow_open_band=true)
@assert address == (values=(duration=30,),) && counts[address] == 0.048 # hide
(address=address, rate=counts[address])
```

This option works only where the table records an open band. If coverage is unknown, you can inspect the labelled cells but the package cannot match a policy to them. When a table has multiple axes, name the labels, for example `MT.table(1702)[issue_age=12, duration=5]`. For an actual issue age, use `locate`.

Each lapse series is a `DecrementTable`. Before combining a decrement with mortality, check how the study treated other exits. Table 2064 records an absolute basis, meaning the assumption describes lapse acting alone. Table 1701 gives us probabilities by policy duration but leaves the basis unknown.

```@example lookup
linton = MT.table(1701)
@assert MT.tableinfo(counts).basis == MT.ProbabilityBasis.Absolute # hide
@assert MT.tableinfo(linton).basis == MT.ProbabilityBasis.Unknown # hide
(by_count=MT.tableinfo(counts).basis, linton=MT.tableinfo(linton).basis)
```

The package can still return either series. You have to decide whether the study supports your assumption before combining the rates with another exit.

Check `tableinfo(t).period` separately. In table 1158 the components `:weeks`, `:months` and `:years` describe different periods of claim termination. In abridged table 2965 the probability at age 1 covers the entire interval to age 5. Applying that probability in each of four years would count the same interval four times.

## Check a number against the file

The first block of table 3720 quotes rates per thousand. `rawtable` returns the published numbers. Its arrays use positions starting at 1, and `labels` identifies the age at each position. The first typed component is indexed by its age labels.

```@example lookup
block = MT.rawtable(3720).blocks[1]
age = first(only(block.labels))
series = MT.table(3720)[1]
@assert age == 22 && series[age] == block.values[1] / 1000 # hide
(age=age, published=block.values[1], per_one=series[age],
 measure=MT.tableinfo(series).measure)
```

We know the divisor here even though the measure remains unresolved. A number between zero and one is insufficient evidence that we have a one-year death probability. A published blank stays `missing` in the raw block, while an absent label has no position at all.

If the table contains **survivor counts** at consecutive ages, we can obtain the annual probability of death from the fall in the count. In table 2759, 431 of the original 513 lives remain at age 1.

```@example lookup
lives = MT.table(2759)
mortality = MT.lives_to_rates(lives)
@assert mortality.ultimate[0] ≈ (513 - 431) / 513 # hide
@assert mortality.ultimate[96] == 1 && lives[97] == 0 # hide
(first_rate=mortality.ultimate[0], last_rate_age=MT.omega(mortality.ultimate))
```

The last count is zero at 97, so the last rate is one at 96. Even if the last count were positive, we couldn't calculate a rate at 97 without another observation. That distinction matters when calculating [life expectancy](survival.md).
