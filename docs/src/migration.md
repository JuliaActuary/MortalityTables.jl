# Migrating to MortalityTables 4

## Choose the series and its meaning

```@example mtfour
import MortalityTables as MT
vbt = MT.table(1118)
q = MT.rates(vbt; issue_age=40)
@assert q == vbt.select[40]
@assert MT.table(MT.MortalityTable, 1118) == vbt
MT.survival(q, 40, 60)
```

`table(id)` returns the default interpretation for the major version. The optional first argument requests a specific supported interpretation. Unknown IDs and ambiguous names throw. A table owns its arrays. A fresh load is independent of edits. Use `tableinfo(t)` to inspect the source blocks, period, basis, coverage and notes. The source records the original interpretation even after local mutation. Construct a new assumption for edited rates.

- Annual standalone mortality retains `.ultimate` and exact issue-age rows retain `.select`. Use `rates(t; issue_age, select=false)` for the ultimate path. For a grouped table use the actual age, for example `0.85 .* MT.rates(MT.table(352); issue_age=13)`. This scales the terminal rate too. A full expectation then needs an explicit continuation.
- `DecrementTable` contains probabilities for a named event. Construct one with `MT.DecrementTable([.12,.10,.08]; event=:lapse, basis=MT.ProbabilityBasis.Absolute)`. Use `MT.table(1701)[5]` for the fifth published year. Study basis can be unknown.
- `ImprovementScale` supplies changes at a fixed age. `DataTable` holds other measures, including unresolved data. Check the interpretation before doing arithmetic.
- `TableSet` holds named components in file order. Use `keys(t)`, then inspect an individual component such as `MT.table(3142)[:employee]`. Components can have different rate periods.

## Coordinates and support

```@example mtfour
w = MT.table(1702)
@assert w[issue_age=12, duration=5] == .11
cell = MT.locate(w, (issue_age=10, duration=17))
@assert w[cell] == .056
cell
```

Named indexing uses the table labels. `locate` maps actual policy coordinates to a region and labels. Duration 1 begins at issue. The select label 12 covers 10 through 14, while the policy starts at 10. An unknown band cannot be used. To extend an explicitly open band past its label, supply `allow_open_band=true`. On 2064 also choose `:policy_count` or `:face_amount`. `rawvalues` exposes stored arrays with consecutive labels. A vector loses the interpretation.

The last rate at age `x` covers the interval ending at `x+1`. `omega(q)` gives the last index. `covered_through(t; issue_age)` gives the endpoint. Full expectations require extinction. For example, use `MT.complete_life_expectancy(MT.table(2013).ultimate, 111; through_age=125)` for a temporary expectation of 14. Constant force and Balducci reject conditioning partway through a year with certain death. Pass vectors to survival and decrement functions.

## Improvement and input files

```@example mtfour
base, mp = MT.table(3534), MT.table(3612)
p = MT.improve(base, mp; year=2025)
c = MT.cohort(base, mp; age=65, year=2025)
@assert c.ultimate[65] ≈ p.ultimate[65]
MT.tableinfo(c).anchor_age
```

For projection, `through_age` is the last rate label to return. A period projection can be projected again. A cohort already follows a diagonal. Supply `base_year` for an undated period table. Set `extrapolation=:error` to forbid using a published tail rule. `MT.lives_to_rates(MT.table(2759))` converts consecutive survivor counts and supplies no invented final rate.

Replace `readXTbML(path)` with `MT.rawtable(path)`. Use `MT.MortalityTable(raw)` only when declaring supported annual mortality in unscaled, consecutive-age form. With CSV loaded, `MT.rawtable(CSV.File(path; header=false))` preserves published blanks. External files acquire no bundled source by matching an ID. `read_tables(dir)` returns unresolved data keyed by relative path. `read_tables()` returns classified bundled tables under their filenames. Filter by type instead of counting successful reads as mortality.

The distribution includes a file-by-file comparison in `data/migration.tsv`. See `data/README.md` for caveats.
