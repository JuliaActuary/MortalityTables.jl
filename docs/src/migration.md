# Migrating from 3.x

If your code takes a row from a mortality table with exact issue ages and passes it to `survival`, start by running it unchanged. For example, `MT.survival(MT.table(1118).select[40], 40, 60)` still works. The changes most likely to affect your results concern **what the file contains**, **where the row starts** and **where the calculation stops**.

The examples below run on version 4 with Julia 1.10 or later. We use `import MortalityTables as MT` in both versions.

## Check assumptions about the return type

In 3.x every successful load gave a `MortalityTable`. On the December 2026 snapshot the old reader could load 2,275 files. Of those, 579 now return another type. In version 4 all 3,057 files load, so a loop that skipped exceptions will include additional studies.

| In 3.x | In 4.x | Why change it? |
|:---|:---|:---|
| `t = MT.table(id)` followed by unconditional use of `t.ultimate` | `t = MT.table(MT.MortalityTable, id)` | Require annual mortality before indexing. `get_SOA_table` follows the same rules as `table`. |
| `MT.table(1701).ultimate[5]` | `MT.table(1701)[5]` | The index is a policy duration and the event is lapse. |
| `MT.table(1504).select[30][31]` | `MT.table(1504)[issue_age=30, attained_age=31]` | Naming the axes distinguishes attained age from duration on this remarriage table. |
| `MT.table(2759).ultimate` | `MT.lives_to_rates(MT.table(2759)).ultimate` for probabilities | The published series counts survivors. Use `MT.table(2759)[age]` for the count itself. |
| Skip a file if it has too many blocks | `MT.table(3142)[:employee]` | A `TableSet` lets you choose the population explicitly. |
| Feed a matrix to a mortality calculation | Pass one age-indexed vector, for example `MT.rates(t; issue_age=40)` | Vector methods now require an `AbstractVector`. A matrix leaves the choice of row and age origin ambiguous. |

If you want to process a mix of files, inspect each result. Here we keep all mortality components, including those in a set. We keep the key so that two populations from the same file stay distinguishable.

```@example upgrade
import MortalityTables as MT

function mortality_components(id)
    t = MT.table(id)
    entries = t isa MT.TableSet ? pairs(t) : (:main => t,)
    [(id=id, key=k, table=v) for (k, v) in entries if v isa MT.MortalityTable]
end

chosen = reduce(vcat, mortality_components.([1118, 1701, 3142]))
@assert length(chosen) == 4 && all(c.id != 1701 for c in chosen) # hide
[(c.id, c.key) for c in chosen]
```

Of the 1,729 previously readable files with mortality-related content codes, 1,696 still give mortality tables. Another 32 now give `DataTable` and table 950 gives remarriage rates. These are the files to check if your code loads them as mortality.

| Tables | What they return now |
|:---|:---|
| 451–456 | `DataTable`. The benefit cost combines death with waiver of premium for disability. |
| 855, 860–862, 2361–2363, 2718, 2745–2746, 2755–2756, 2759–2760, 2763–2764, 2817, 2827, 2829, 2831, 2835, 2855, 2914–2915, 3139–3140 | `DataTable`. The file holds another measure, or its layout or basis is unclear. `MT.tableinfo(id)` shows the measure and any notes. |
| 950 | `DecrementTable` of remarriage probabilities. |

The [file-by-file comparison](https://github.com/JuliaActuary/MortalityTables.jl/blob/master/data/migration.tsv) covers every other file.

## Match the actual issue age

For tables 352–355, replace `t.select[age]` with `MT.rates(t; issue_age=age)`. In 3.x, age 13 could return `missing` even though the study covers ages 10–14. Using `t.select[12]` to get the nearest available row would start selection a year early. Version 4 refuses direct indexing of grouped rows.

```@example upgrade
t = MT.table(352)
q = MT.rates(t; issue_age=13)
@assert q[27] == 0.00116 && q[28] == 0.00122 # hide
(first_age=firstindex(q), last_select=q[27], first_ultimate=q[28])
```

The 1,692 other mortality tables common to the two readers have identical rates on the same snapshot. Tables 1447–1458 previously failed to load. Remove any manual shift you used to turn duration zero into year one. The typed table makes that change, and `rawtable` keeps the original labels.

```@example upgrade
raw = MT.rawtable(1447)
typed = MT.table(1447)
@assert raw.blocks[1].values[1, 1] == MT.rates(typed; issue_age=16)[16] # hide
(file=raw.blocks[1].labels[2], table=MT.axislabels(typed).duration)
```

## Reconcile life expectancies

The old complete expectation stopped at the last rate's starting age. For table 1 that omitted the year from 100 to 101. Under uniform deaths about 0.000092 of those aged 1 reach 100 and each survivor contributes another half-year on average. The complete expectation rises by about 0.000046 years.

```@example upgrade
cso = MT.table(1).ultimate
old_endpoint = MT.omega(cso)
old_value = MT.complete_life_expectancy(cso, 1; through_age=old_endpoint)
full = MT.complete_life_expectancy(cso, 1)
@assert old_endpoint == 100 && round(old_value; digits=5) == 65.96302 # hide
@assert round(full; digits=5) == 65.96307 # hide
@assert full ≈ old_value + MT.survival(cso, 1, 100) / 2 # hide
(; old_value, full)
```

The curtate answer here is unchanged because nobody completes the final year. When the table ends with survivors, both full expectations now raise a `DomainError`. This affects 758 of the 1,717 files returning mortality directly. The error reports the surviving fraction so you can judge how much depends on the missing tail.

| In 3.x | In 4.x | How to choose |
|:---|:---|:---|
| `MT.complete_life_expectancy(q, x)` | Keep the call for a full lifetime with extinction. Use `MT.complete_life_expectancy(q, x; through_age=MT.omega(q))` for the old endpoint. | To use every covered interval in a temporary expectation, set `through_age=MT.omega(q)+1`. |
| `MT.curtate_life_expectancy(q, x)` on an incomplete table | `MT.curtate_life_expectancy(q, x; through_age=MT.omega(q))` | This reproduces the old count of completed years. A later endpoint can include one more year for survivors. |
| `MT.survival(q, x+0.5, x+1, MT.ConstantForce())` where `q[x]==1` | Revisit the timing assumption. Use `MT.UniformDeaths()` only if uniform deaths are appropriate. | Constant force and Balducci give zero probability of reaching the midpoint. Both now reject conditioning there. The same applies to `decrement`. |

If a terminal rate exceeds one, fixing the endpoint alone cannot make that rate valid. For tables 2, 4 and 7 choose a horizon before the defective year or document a replacement assumption. The [survival guide](survival.md) works through a temporary expectation.

## Look up a name or read a file

| In 3.x | In 4.x | Reason |
|:---|:---|:---|
| `id = MT.table_source_map[name]` | `ids = MT.table_source_map[name]`, then `only(ids)` if uniqueness is required | One name may have several IDs. `MT.table(name)` lists the candidates in an error. |
| `MT.table(name; source_map=my_ids)` | `MT.table(my_ids[name])` for a dictionary of integer IDs | Resolve custom aliases before loading. |
| `MT.readXTbML(path)` | `raw = MT.rawtable(path)`, then `MT.MortalityTable(raw)` for a supported mortality file | A local file has no bundled interpretation. Check that the values are annual probabilities per one. |
| `MT.MortalityTable(CSV.File(path; header=false))` on any SOA layout | The same call for consecutive ultimate ages, or exact issue ages and durations followed by ultimate ages. `MT.rawtable(CSV.File(path; header=false))` for the rest | 3.x kept only the first of several rate columns, and read a file with two sets of lapse rates as one select mortality table. Both now raise an `ArgumentError`. |
| `MT.read_tables(dir)[name]` | `MT.read_tables(dir)[relpath(path, dir)]` | Paths distinguish files with duplicate names. External results are unresolved. |
| Mutate `MT.table(id)` and load it again elsewhere | Keep the edited object or pass an adjusted vector explicitly | Each call owns its arrays, so one scenario cannot change another by editing a cached table. |

In 3.0.0, `MT.read_tables()` stopped with an `ArgumentError` when the reader encountered a bundled file with more than two blocks. In 4.x it returns the full catalogue keyed by filename. Use `files["t1118.xml"]` if you've already loaded it as `files`, or `MT.table(1118)` to load just that file.

```@example upgrade
name = "1971-72 LIMRA Lapse Table – High Early Cash Value Insurance"
ids = MT.table_source_map[name]
@assert ids == [1702, 1703] # hide
[(id, MT.tableinfo(id).notes) for id in ids]
```

A shared name can even conflict with a block description. Check the study before choosing the ID. See [Your own tables and files](inputs.md) for supported XML layouts and CSV imports.

## Separate the data refresh from the reader change

If you're coming from the 2020 snapshot, compare the two 3.x columns in the ledger first. This isolates source changes before you compare readers on the 2026 snapshot.

In the Manulife extension tables (3601–3604), the SOA moved the first 90 ultimate rates from ages 0–89 to ages 15–104. Each file lost its old age-90 rate. For example, in 3601 the rates of 0.00068 at age 0 and 0.41557 at age 89 now appear at ages 15 and 104. The old age-90 rate of 0.43536 has no corresponding entry.

Two rates also changed in value. If you're reconciling the shifted series, these are the only differences among the 90 retained entries in each file.

| Table | Age 71 in 2020 | Age 86 in 2026 |
|:---|---:|---:|
| 3602 | 0.09391001 | 0.09391 |
| 3604 | 0.09858001 | 0.09858 |

The SOA also changed the age-20 amount in 2843 from 512 to 5.12. Tables 2, 4 and 7 now end with a rate slightly above one (1.00002, 1.00008 and 1.0000009). The older names of 987 and 991 still work.

The [catalogue guide](Tables.md) explains which classifications still need review. Keep a record of the ID, component key, source and any adjustments when reconciling production results.
