# Design and internals

Suppose we add another SOA file to the catalogue. Its first column gives ages and its second column contains numbers between zero and one. What evidence would justify passing that column to `survival`?

A file of annual probabilities of death, a file of lapse probabilities and a file of mortality improvements could all pass those checks. They lead to different calculations. Even when the event is death, the probability might cover five years or apply only to a particular group of policyholders.

The package makes three decisions at different times. We determine **what the source contains** when we build the catalogue. We determine **which observations apply** when we know the policy. Only then do we **calculate probabilities and expectations**. Keeping those decisions separate lets someone inspect a published number even when we can't justify using it in a calculation.

## What earns a type?

A `MortalityTable` represents annual all-cause death probabilities that we can use on their own. `UltimateTable` and `SelectUltimateTable` differ in how we find an age's rate. A `DecrementTable` can also supply a path, but we need to know the exit before deciding how to use it. An `ImprovementScale` changes an existing mortality assumption. Giving each of these a distinct type lets Julia reject a lapse table as an argument to `improve` before doing any arithmetic.

The study population, age convention, base year and provenance can vary without changing the method we call. These belong in the table's record. Data that lack a supported interpretation stay available as a `DataTable`. To decide whether a new type is warranted, identify the calculation it would enable and the invalid calls it would prevent.

A file is a poor unit for assigning meaning. Table 1158 contains three periods of claim termination. Each needs its own record, so a `TableSet` owns a key for each component and `tableinfo` asks you to choose one.

```@example design
import MortalityTables as MT
study = MT.table(1158)
@assert keys(study) == [:weeks, :months, :years] # hide
[(key, MT.tableinfo(study[key]).period) for key in keys(study)]
```

## From a file to a rate vector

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

The [XTbML reader](https://github.com/JuliaActuary/MortalityTables.jl/blob/master/src/XTbML.jl) takes labels from the cells. In MP-2021 this recovers 2037 even though the declared year range ends in 2036. We sort each axis, check that its Cartesian product has the right number of cells, then reject duplicate coordinates as we fill the block. This prevents a duplicate and an omission from cancelling in a count.

A rectangle here means a rectangle **in the labels present**. If ages 17 and 22 are adjacent labels, padding ages 18 through 21 with `missing` would give us four apparent observations that the study never published. A blank in an actual cell carries different evidence. Keeping the raw blocks lets us revisit that distinction after assembly.

### How the registry controls assembly

The [registry](https://github.com/JuliaActuary/MortalityTables.jl/tree/master/data) stores the interpretation separately from the reader. A change to how we interpret one study should be visible as a change to that study's records.

| Record | Question it answers | A case that defeats a simpler rule |
|:---|:---|:---|
| `components.tsv` | What series are we constructing? | Table 950 describes remarriage despite a mortality content code. |
| `blocks.tsv` | Which blocks belong together and how do we transform them? | Tables 1440–1443 use a negative change for a reduction in mortality. Reading that as a negative improvement would increase mortality. |
| `coverage.tsv` | Which actual values can a label represent? | Consecutive durations on 2064 hide an open final band. Gaps alone cannot identify grouping. |

Each file's digest ties these instructions to the version we classified. The [loader](https://github.com/JuliaActuary/MortalityTables.jl/blob/master/src/get_SOA_table.jl) verifies the digest and block assignments before caching the private raw file. It normalizes the sign and divisor, adjusts labels and joins blocks. For a select table, the ultimate block remains a separate region. The duration labels determine when to switch, so a blank within the select period cannot silently shorten it.

This matters near the top of table 1118. An issue age of 99 and a 25-year select period would reach beyond the table. Ages 99 through 120 require only 22 rates. We can omit three cells from the assembled row because they are blank and **past the end of coverage**.

```@example design
raw = MT.rawtable(1118)
vbt = MT.table(1118)
row = MT.rates(vbt; issue_age=99)
block = raw.blocks[1]
i = findfirst(==(99), block.labels[1])
@assert length(row) == 22 && all(ismissing, block.values[i, 23:25]) # hide
(published_columns=size(block.values, 2), rates=length(row),
 last_age=lastindex(row), end_of_coverage=MT.covered_through(vbt; issue_age=99))
```

### What the source record proves

A bundled component's `SOASource` records its ID, its blocks, the SHA-256 of its file and the SHA-256 of its rows in the registry. Two sources are equal if all four match. Refreshing an unrelated file leaves this component's source equal. A correction anywhere in the component's own file, or in the registry rows that interpret it, gives it a new source. In a file with several components, a correction to one block therefore changes the source of every component. A computed result instead carries a `Derivation` with the operation, input sources and parameters. This keeps a link to the calculation without retaining every input table in memory.

A local file can have the same ID as a bundled one. Looking up its interpretation by ID would incorrectly certify any edits. We keep its supplied metadata and leave the source unset. Conversely, editing an array in a loaded table leaves the original source record intact. The record describes what we loaded and cannot certify later mutations.

The classification itself is rule-based and awaits human review. A matching digest tells us that the inputs to a decision are unchanged. It says nothing about the quality of the decision.

## Why an address and a value are separate

Consider the lapse study in table 1702. A life issued at 10 belongs to the row labelled 12, covering ages 10–14. At 26 the policy is in year 17 and beyond the 15-year select period. If we replace the actual age with its label **before** calculating duration, we get year 15.

```@example design
w = MT.table(1702)
cell = MT.locate(w, (issue_age=10, attained_age=26))
@assert cell == (ultimate=(attained_age=26,),) # hide
@assert w[cell] == 0.056 && w[issue_age=12, duration=15] == 0.125 # hide
(address=cell, actual=w[cell], starting_at_label=w[issue_age=12, duration=15])
```

Both answers are plausible probabilities. A range check would accept the wrong one. Mapping actual ages to labels loses information because several ages share a label. We therefore calculate duration on actual coordinates first, then choose the region and look up its labels. Returning the address lets a reviewer see the switch to ultimate even if the two rates happen to coincide. The conflicting study descriptions on 1702 make this a useful layout test without establishing that the study fits a particular portfolio.

[LifeContingencies](https://github.com/JuliaActuary/LifeContingencies.jl) supplies issue age, calendar year and policy horizon. It can use the same interface for exact and grouped tables. Having the policy package interpret age bands would require two implementations of this ordering rule.

## Why keep plain vectors?

With consecutive exact ages we already have the layout that a survival loop needs. The outer vector indexes issue ages and the inner one indexes attained ages. The [fast path](https://github.com/JuliaActuary/MortalityTables.jl/blob/master/src/coordinates.jl) checks the requested range and copies it in one pass. Resolving every label separately would repeat work on every age of the policy. For grouped labels `rates` does follow the individual addresses.

This choice has costs. A plain vector can't tell us that someone passed lapse rates to a mortality calculation. Select rows also hold copies of ultimate rates. Editing `.ultimate` in isolation can make those copies disagree, so checked extraction compares the overlap when the splice point is known.

```@example design
trial = MT.table(1118)
trial.ultimate[70] = 0.0
@assert trial.select[40][70] == vbt.ultimate[70] == 0.02412 # hide
@assert try MT.rates(trial; issue_age=40); false catch e; e isa ArgumentError end # hide
(edited=trial.ultimate[70], copied_tail=trial.select[40][70],
 independent_load=vbt.ultimate[70])
```

`rates(trial; issue_age=40)` now rejects the inconsistent tail. A ten-year path starting at 40 still works because it needs neither copy at 70. Sharing a validated path across policies is a decision for the caller, who knows which lives are meant to use the same assumption.

## Mathematical checks for a change

### Joining intervals

For a life alive at the beginning of an interval, write ``(p,q)`` for survival and death probabilities. Suppose the next interval has probabilities ``(r,s)`` conditional on reaching it. Death in the combined interval happens in the first or after surviving to the second.

```math
(p,q)\star(r,s)=(pr,\ q+ps).
```

The operation is associative and has identity ``(1,0)``. A change that splits a calculation at birthdays must preserve both components wherever the conditional probabilities exist. A check of survival alone is weak for very small rates. In floating point, survival can round to one while the death probability is still representable.

```@example design
tiny = [1e-20]
p, q = MT.survival_decrement(tiny, 1, 2)
a, b = MT.survival_decrement(tiny, 1, 1.5)
r, s = MT.survival_decrement(tiny, 1.5, 2)
@assert a*r ≈ p && b + a*s ≈ q && q == 1e-20 # hide
(from_survival=1 - p, from_intervals=b + a*s)
```

### Projecting in stages

At a fixed age, annual improvement factors multiply over successive years. Splitting 2012–2025 at 2020 should therefore preserve the projected rates. This requires the intermediate table to carry 2020 as its new base year and forbids rounding at the split.

```@example design
base, mp = MT.table(3534), MT.table(3612)
mid = MT.improve(base, mp; year=2020)
direct = MT.improve(base, mp; year=2025)
staged = MT.improve(mid, mp; year=2025)
@assert MT.tableinfo(mid).base_year == 2020 && staged.ultimate ≈ direct.ultimate # hide
maximum(abs.(staged.ultimate .- direct.ultimate))
```

The [projection code](https://github.com/JuliaActuary/MortalityTables.jl/blob/master/src/improvement.jl) computes one age-year cell at a time. Period and cohort calculations choose different cells from the same conceptual surface, avoiding a full matrix allocation. An age on a cohort diagonal must agree with the period table for the year that cohort reaches it. The time basis belongs in the interpretation because even a hand-built table with no source can describe a period.

## How to extend the catalogue

1. Start with the published cell and its economic meaning. If a new scale supplies a formula parameter, check whether the annual-factor calculation actually applies. AVÖ tables 2963–2964 remain data because applying their trend parameter as a percentage reduction would implement a different formula.
2. Follow a cell through the block recipe and check its label, sign and divisor by hand. Add a blank and a boundary case to the checks where relevant. The [catalogue checks](https://github.com/JuliaActuary/MortalityTables.jl/blob/master/test/XTbML.jl) compare source cells with their destinations.
3. Pair an invariant with an independent result. Period and cohort calculations could agree while sharing the same faulty index. The [projection tests](https://github.com/JuliaActuary/MortalityTables.jl/blob/master/test/architecture.jl) compare against period rates in Table D.1 and cohort life expectancies in Table 4.3 of the [MP-2021 report](https://www.soa.org/globalassets/assets/files/resources/experience-studies/2021/2021-mp-scale-report.pdf).
4. Keep the default type and component keys stable within version 4. Offer a later interpretation of a different kind through a typed load. Record changed numbers in the [migration ledger](https://github.com/JuliaActuary/MortalityTables.jl/blob/master/data/migration.tsv) so users can separate source changes from reader changes.
