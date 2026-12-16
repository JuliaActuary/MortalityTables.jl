# Design and internals

A policy was issued at age 10. The insured is now 26. The lapse study puts ages 10 through 14 in a row labelled **12**. Should we use the select rate of 12.5% or the ultimate rate of 5.6%?

Both numbers are in SOA table 1702. Using 12 as the issue age gives duration 15, the last select year. The policy actually started at 10, so it is in year 17 and uses the ultimate rate.

```@example design
import MortalityTables as MT
w = MT.table(1702)
cell = MT.locate(w, (issue_age=10, attained_age=26))
@assert cell == (ultimate=(attained_age=26,),)
@assert w[cell] == 0.056
@assert w[issue_age=12, duration=15] == 0.125
(cell=cell, lapse=w[cell])
```

**The study** defines the meaning of row 12. **The policy** supplies the actual issue age. **The calculation** must preserve that age even after it finds the row. This is why indexing and `locate` answer different questions.

## From published cells to a policy

```@raw html
<div style="overflow-x:auto">
<svg viewBox="0 0 700 310" style="min-width:570px;width:100%;display:block" role="img" aria-labelledby="mt-title mt-desc" xmlns="http://www.w3.org/2000/svg">
<title id="mt-title">From a published file to a path of rates</title>
<desc id="mt-desc">The registry interprets published cells. Policy coordinates determine which labels to read. A mortality path can then be used for survival.</desc>
<defs><marker id="mt-arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto"><path fill="currentColor" d="M0 0L10 5L0 10Z"/></marker></defs>
<g stroke="currentColor" stroke-width="1.5" fill="none" marker-end="url(#mt-arrow)">
<path d="M210 44H230V78H248"/>
<path d="M210 142H230V108H248"/>
<path d="M450 93H470V139H488"/>
<path d="M450 211H470V165H488"/>
<path d="M590 184V236"/>
</g>
<g text-anchor="middle" fill="currentColor" font-size="15">
<g transform="translate(110 44)">
<rect x="-100" y="-32" width="200" height="64" rx="9" stroke="currentColor" stroke-opacity=".65" fill="currentColor" fill-opacity=".08"/>
<text y="-4" font-weight="600">Published file</text><text y="17" font-size="14">rawtable · cells and labels</text>
</g>
<g transform="translate(110 142)">
<rect x="-100" y="-32" width="200" height="64" rx="9" stroke="currentColor" stroke-opacity=".65" fill="currentColor" fill-opacity=".08"/>
<text y="-4" font-weight="600">Registry</text><text y="17" font-size="14">blocks, units, coverage</text>
</g>
<g transform="translate(350 93)">
<rect x="-100" y="-32" width="200" height="64" rx="9" stroke="#168f83" stroke-opacity=".65" fill="#168f83" fill-opacity=".08"/>
<text y="-4" font-weight="600">Typed component</text><text y="17" font-size="14">table · values and meaning</text>
</g>
<g transform="translate(350 211)">
<rect x="-100" y="-32" width="200" height="64" rx="9" stroke="currentColor" stroke-opacity=".65" fill="currentColor" fill-opacity=".08"/>
<text y="-4" font-weight="600">Policy coordinates</text><text y="17" font-size="14">actual age and duration</text>
</g>
<g transform="translate(590 152)">
<rect x="-100" y="-32" width="200" height="64" rx="9" stroke="#168f83" stroke-opacity=".65" fill="#168f83" fill-opacity=".08"/>
<text y="-4" font-weight="600">Policy lookup</text><text y="17" font-size="14">locate · region and labels</text>
</g>
<g transform="translate(590 270)">
<rect x="-100" y="-32" width="200" height="64" rx="9" stroke="#5586ce" stroke-opacity=".65" fill="#5586ce" fill-opacity=".08"/>
<text y="-4" font-weight="600">Mortality path</text><text y="17" font-size="14">rates · checked vector</text>
</g>
</g>
</svg>
</div>
```

**Reading a file.** `rawtable` preserves the blocks, labels, published values and blanks. A blank at a published coordinate is `missing`. A label outside the grid has no cell. Padding an uneven axis with blanks would make those cases indistinguishable. Reading labels from the cells also matters for MP-2021, whose data include 2037 even though the declared range ends in 2036.

**Interpreting a component.** The [registry](https://github.com/JuliaActuary/MortalityTables.jl/tree/3e58051/data) separates three decisions so a change to any one can be reviewed on its own.

| File | Question | Example |
|:-----|:---------|:--------|
| `components.tsv` | What does this series measure? | Table 950 gives remarriage probabilities despite its mortality content code. |
| `blocks.tsv` | How do we assemble and scale the numbers? | Table 3720 publishes rates per thousand. The typed component divides by 1,000 once. |
| `coverage.tsv` | Which real values does each label represent? | The issue-age label 12 in 1702 covers the half-open interval ``[10,15)``. |

A `TableSet` collects components. Table 1158 contains weekly, monthly and annual claim termination rates. Asking for the file's period would require inventing a common answer.

```@example design
cida = MT.table(1158)
[(key, MT.tableinfo(cida[key]).period) for key in keys(cida)]
```

**Choosing a path.** Indexing asks for a label on the typed grid. `locate` translates actual coordinates and returns the address, so you can inspect the choice before reading the value. For mortality, `rates` checks the requested years and copies a vector indexed by attained age. LifeContingencies supplies policy details and uses that path to build a life. Contracts, competing exits and claim dates belong there.

## Why label spacing cannot tell us coverage

Table 2064 has consecutive duration labels from 1 to 30. Its last band is open. Indexing at 31 fails because no value is labelled 31. A model may explicitly use the last band. It must also choose how the study weighted the lapses.

```@example design
study = MT.table(2064)
function year31(t)
    address = MT.locate(t, (duration=31,); allow_open_band=true)
    t[address]
end
by_count = year31(study[:policy_count])
by_amount = year31(study[:face_amount])
@assert (by_count, by_amount) == (0.048, 0.071)
(; by_count, by_amount)
```

The interval represented by a label and the period of a rate are separate facts. A single annual rate can apply to each age in a band. In the abridged life table 2965, the probability at age 1 covers the entire interval to age 5. Applying it four times would change the probability of surviving to 5. A `DataTable` keeps the value available while leaving the choice of an annual interpolation to the analyst.

## What the types promise

Dispatch follows the calculation the data support. `UltimateTable` and `SelectUltimateTable` describe annual all-cause mortality. `DecrementTable` identifies another exit. `ImprovementScale` supplies changes to mortality. These distinctions prevent passing a lapse series as the base of a mortality improvement calculation.

The registry is rule-based. Human review is incomplete. A successful load says little about whether a study fits a population. Inspect `tableinfo` for the component and check the underlying study. A hand-built table can make the same mathematical promises without an SOA source. Matching a file name or ID cannot establish provenance.

### Why keep plain vectors?

An exact-age row such as `MT.table(1118).select[40]` is already indexed by attained age. A survival loop needs only those numbers and the fractional-age assumption. Wrapping every rate in a description of its study would make the inner calculation responsible for a decision already made at the boundary.

The trade-off is that an extracted vector loses the event, units and source. It also permits mutation. Each load owns its arrays. A select row can contain copies of ultimate rates, so editing `.ultimate` can leave those copies inconsistent. `rates` checks that agreement over the requested path when the select boundary is known. For a scenario, scale a checked path and keep a record of the change. Scaling by 85% also turns a terminal probability of 1 into 0.85.

## Two ways to read an improvement surface

For a period table dated ``b``, hold attained age ``x`` fixed while applying annual improvements ``I`` through year ``y``.

```math
q(x,y) = q(x,b)\prod_{j=b+1}^{y}\left(1-I(x,j)\right).
```

`improve` reads a column of this surface. `cohort` follows a life aged ``a`` in year ``y`` along ``(a+k,y+k)``. Both compute only the cells they need. For the second year of a cohort aged 65 in 2025, start with the base rate at **66** and use improvements at **66** throughout.

```@example design
base, mp = MT.table(3534), MT.table(3612)
period = MT.improve(base, mp; year=2026)
cohort_path = MT.cohort(base, mp; age=65, year=2025)
@assert cohort_path.ultimate[66] ≈ period.ultimate[66]
via2020 = MT.improve(MT.improve(base, mp; year=2020), mp; year=2026)
@assert via2020.ultimate ≈ period.ultimate
cohort_path.ultimate[66]
```

Projecting in two stages works because the products concatenate at the intermediate year. Rounding the intermediate table can break this identity. A cohort has a different year at each age, so `improve` rejects it as a period base. A derived table records its time basis separately from the history of how it was made.

MP-2014 through MP-2021 use the first age row through age 20 and repeat the last column under the published rule. Use `extrapolation=:error` to enforce the stated year range. A trend parameter such as AVÖ lambda in 2963 and 2964 needs a different formula and remains data.

## The laws behind survival

Write an interval's conditional probabilities as ``(p,q)`` for survival and death. A death during two successive intervals happens in the first, or after surviving the first and dying in the second.

```math
(p,q)\star(r,s)=(pr,\ q+ps).
```

This composition is associative and has identity ``(1,0)``. Splitting a year should preserve both answers wherever conditioning is defined. Keeping the death probability explicitly also avoids losing small claims when survival rounds to one.

```@example design
p, q = MT.survival_decrement([1e-20], 1, 2, MT.UniformDeaths())
@assert 1 - p == 0 && q == 1e-20
(; p, q)
```

Annual rates alone cannot determine survival between birthdays. `UniformDeaths`, `ConstantForce` and `Balducci` specify what happens inside the year. With certain death, constant force and Balducci reject conditioning partway through that year. A [parametric law](ParametricMortalityModels.md) supplies its own continuous model. `hazard(m, 65)` is an instantaneous force, whereas `rates[65]` is an annual probability.

The last index `omega(q)` of a vector starts one more year of coverage. That year's end can still have survivors. Table 2013 gives zero rates from 111 through 124, so its temporary complete expectation from 111 through 125 is 14 years. A full expectation requires an assumption about what comes next. For a continuous law, `omega` describes the domain of the formula and can be infinite.

## When adding a table or changing a rule

1. Trace a published cell and a boundary case through the [reader](https://github.com/JuliaActuary/MortalityTables.jl/blob/3e58051/src/XTbML.jl), registry and typed component. Preserve blanks. Check scaling against an independent source value.
2. Exercise [coordinate lookup](https://github.com/JuliaActuary/MortalityTables.jl/blob/3e58051/src/coordinates.jl) on both sides of a band or select boundary. Include a case where the actual value differs from the label. Leave unsupported coverage unknown.
3. Pair a numerical example with a law. The [architecture tests](https://github.com/JuliaActuary/MortalityTables.jl/blob/3e58051/test/architecture.jl) check interval composition, projection in stages, cohort diagonals and published MP-2021 values. Two implementations can agree and still use the wrong convention.
4. Preserve the default type and component keys throughout version 4. Document changed values in the migration ledger. See [Migrating to MortalityTables 4](migration.md) for the user-facing contract.
