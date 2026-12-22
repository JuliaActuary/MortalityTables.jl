# Choosing rates for a policy

You know which study you want, but what's its SOA table ID? And if the file gives several rates at the same age, which one applies to your policy?

## Find a table by name

Suppose you need the 2015 VBT for female nonsmokers in the RR100 class. We can search the names in `MT.table_source_map` without loading any files. Start with `"2015 VBT"` to see the whole family or include more of the name to narrow the results.

```@example lookup
import MortalityTables as MT

function find_tables(text)
    catalogue = MT.table_source_map
    matches = sort([name for name in keys(catalogue)
                    if occursin(lowercase(text), lowercase(name))])
    [(name=name, ids=catalogue[name]) for name in matches]
end

matches = find_tables("2015 VBT Female Non-Smoker RR100")
@assert [m.ids for m in matches] == [[3214], [3224]] # hide
matches
```

The two names differ in the age convention. For age last birthday (ALB) use `MT.table(3214)`. For age nearest birthday (ANB) use `MT.table(3224)`.

Each name maps to a vector of IDs because several files can share a name. `MT.table(name)` accepts an exact, unambiguous name. If the name is ambiguous, the error lists the IDs to choose from. If there's no exact match, the error suggests the closest name.

## Choose a series

Now suppose an employee retires at 60 and we want the mortality rate for her first year in retirement. Searching for the RPH-2014 total dataset for women gives one file, but the file contains three series.

```@example lookup
result = only(find_tables("RPH-2014 Rates-Total Dataset-Female"))
id = only(result.ids)
@assert id == 3142 # hide
rph = MT.table(id)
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

For a lapse study, a claim termination table or a table of survivor counts, see [Reading other SOA studies](studies.md). For calculations with the selected mortality rates, continue to [Survival and life expectancy](survival.md).
