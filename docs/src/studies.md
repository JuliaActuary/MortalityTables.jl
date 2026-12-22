# Reading other SOA studies

A portfolio has reached its 31st policy year. The lapse study ends with a row labelled 30 and gives two different rates there. Can we use either one to estimate next year's lapses?

## Weights, periods and open bands

A persistency study may give a rate by number of policies and another by face amount. For the expected number of lapses, use the count series. For the amount of insurance lost to lapse, use the amount series. The difference in table 2064 is material even in the last published year.

```@example studies
import MortalityTables as MT

study = MT.table(2064)
counts = study[:policy_count]
amounts = study[:face_amount]
@assert counts isa MT.DecrementTable && MT.tableinfo(counts).event == :lapse # hide
@assert (counts[30], amounts[30]) == (0.048, 0.071) # hide
(by_count=counts[30], by_amount=amounts[30])
```

The study combines years 30 and over in one band. `counts[31]` would ask for a separate year 31 observation. To use the pooled rate in year 31, give `locate` permission to extend the documented band.

```@example studies
address = MT.locate(counts, (duration=31,); allow_open_band=true)
@assert address == (values=(duration=30,),) && counts[address] == 0.048 # hide
(address=address, rate=counts[address])
```

This option works only where the table records an open band. If coverage is unknown, you can inspect the labelled cells but the package cannot match a policy to them. When a table has multiple axes, name the labels, for example `MT.table(1702)[issue_age=12, duration=5]`. For an actual issue age, use `locate`.

Each lapse series is a `DecrementTable`. Before combining a decrement with mortality, check how the study treated other exits. Table 2064 records an absolute basis, meaning the assumption describes lapse acting alone. Table 1701 gives us probabilities by policy duration but leaves the basis unknown.

```@example studies
linton = MT.table(1701)
@assert MT.tableinfo(counts).basis == MT.ProbabilityBasis.Absolute # hide
@assert MT.tableinfo(linton).basis == MT.ProbabilityBasis.Unknown # hide
(by_count=MT.tableinfo(counts).basis, linton=MT.tableinfo(linton).basis)
```

The package can still return either series. You have to decide whether the study supports your assumption before combining the rates with another exit.

Check `tableinfo(t).period` separately. In table 1158 the components `:weeks`, `:months` and `:years` describe different periods of claim termination. In abridged table 2965 the probability at age 1 covers the entire interval to age 5. Applying that probability in each of four years would count the same interval four times.

## Check a number against the file

The first block of table 3720 quotes rates per thousand. `rawtable` returns the published numbers. Its arrays use positions starting at 1, and `labels` identifies the age at each position. The first typed component is indexed by its age labels.

```@example studies
block = MT.rawtable(3720).blocks[1]
age = first(only(block.labels))
series = MT.table(3720)[1]
@assert age == 22 && series[age] == block.values[1] / 1000 # hide
(age=age, published=block.values[1], per_one=series[age],
 measure=MT.tableinfo(series).measure)
```

We know the divisor here even though the measure remains unresolved. A number between zero and one is insufficient evidence that we have a one-year death probability. A published blank stays `missing` in the raw block, while an absent label has no position at all.

## Convert survivor counts to rates

If the table contains survivor counts at consecutive ages, we can obtain the annual probability of death from the fall in the count. In table 2759, 431 of the original 513 lives remain at age 1.

```@example studies
lives = MT.table(2759)
mortality = MT.lives_to_rates(lives)
@assert mortality.ultimate[0] ≈ (513 - 431) / 513 # hide
@assert mortality.ultimate[96] == 1 && lives[97] == 0 # hide
(first_rate=mortality.ultimate[0], last_rate_age=MT.omega(mortality.ultimate))
```

The last count is zero at 97, so the last rate is one at 96. Even if the last count were positive, we couldn't calculate a rate at 97 without another observation. That distinction matters when calculating [life expectancy](survival.md).
