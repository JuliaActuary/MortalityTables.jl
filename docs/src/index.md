# MortalityTables.jl

A man bought life insurance at age 40. He has just reached 45. What is the probability that he will live to 65?

The answer depends on when he bought the policy. Underwriting at 40 tells us something about his health then. A man who passes underwriting today at 45 has just provided new evidence. A **select and ultimate table** gives us different rates for these two men in the early years of their policies. After the select period, both use the same rate at each attained age.

We'll use MortalityTables.jl to find the right row and calculate survival. You can also [bring your own rates](inputs.md), [project changes in mortality](improvement.md) or [work with a continuous law](ParametricMortalityModels.md).

## Set up Julia

The examples use Julia 1.10 or later and MortalityTables 4. In the Julia REPL, press `]` to enter package mode. For a registered release, enter `add MortalityTables@4`. If you're trying version 4 from a local checkout before registration, use `develop /path/to/MortalityTables.jl` with the path to that checkout instead.

Press Backspace to return to Julia. Check the installed version with `pkgversion(MT)` after the import below. If you're updating an existing calculation, see [Migrating from 3.x](migration.md).

## Which rate applies at age 45?

For this example we'll use the 2001 Valuation Basic Table for residual standard male nonsmokers, with ages measured to the nearest birthday. We can look up the table by its [SOA ID of 1118](https://mort.soa.org/ViewTable.aspx?TableIdentity=1118). The examples use `MT` as a short name for the package.

```@example policy
import MortalityTables as MT

vbt = MT.table(1118)
info = MT.tableinfo(vbt)
@assert vbt isa MT.SelectUltimateTable && info.age_basis == :age_nearest # hide
(name=vbt.metadata.name, event=info.event, period=info.period, ages=info.age_basis)
```

Use the age at **issue** to choose a row. The result of `rates` is a vector indexed by **attained age**. Its first entry, `q[40]`, is the probability of death between ages 40 and 41. At 45 we need the sixth entry, `q[45]`.

```@example policy
q = MT.rates(vbt; issue_age=40)
new_policy = MT.rates(vbt; issue_age=45)
@assert q[45] == 0.00142 && new_policy[45] == 0.00070 # hide
(issued_at_40=q[45], issued_at_45=new_policy[45])
```

Among 100,000 men alive at 45, we'd expect 142 deaths over the next year in the first group and 70 in the newly insured group. Starting a fresh row at every valuation would give our policyholder the benefit of passing underwriting again each year.

## Survival to 65

Now we know that the insured is alive at 45, so the first five years of his policy are behind us. We multiply the probabilities of surviving each of the next 20 years, starting with `1 - q[45]` and ending with `1 - q[64]`.

```@example policy
p = MT.survival(q, 45, 65)
d = MT.decrement(q, 45, 65)
@assert p ≈ prod(1 - q[x] for x in 45:64) ≈ 0.8944287522575735 # hide
@assert p + d ≈ 1 # hide
(survive_to_65=p, die_before_65=d)
```

Under this table he has about an **89.44%** chance of reaching 65. We have allowed for mortality alone. To ask whether the policy is still in force at 65, you'd also need an assumption about lapse.

The select period lasts 25 years, so 64 is the last age at which this policy uses a select rate. If we extend the projection past 65, the same vector continues with ultimate rates. We keep the original issue age throughout.

How much of his remaining lifetime falls before 65? The temporary expectation counts time lived during those 20 years, including the part of a year lived by someone who dies. By default we spread deaths uniformly within each year of age.

```@example policy
years = MT.complete_life_expectancy(q, 45; through_age=65)
@assert years ≈ 19.292148665075608 # hide
years
```

The mean is about 19.29 years. A man who reaches 65 contributes all 20 years to that average even if he lives much longer.

## Where to go next

1. [Choosing rates for a policy](Tables.md) explains how to identify a series, use grouped ages and check a rate against the published file. All 3,057 files in the bundled snapshot load, including lapse studies and improvement scales. Rules assigned the types without human review.
2. [Survival and life expectancy](survival.md) works through fractional years and shows when you can calculate a full remaining lifetime.
3. [Mortality improvement](improvement.md) follows a retiree through successive calendar years. A table for everyone alive in 2025 and a table for one generation answer different questions.

To investigate a change of basis, see [Comparing and adjusting rates](examples.md). For signatures and return values use the [API reference](Reference.md). [Design and internals](design.md) explains how the package checks that the right cells reach a calculation.
