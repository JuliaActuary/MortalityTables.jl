# Your own tables and files

Suppose your company sends two years of select rates for policies issued at 60 and 61, followed by one set of ultimate rates. Which ultimate rate follows the second select year? That depends on the age at issue.

## A table from company rates

We'll start with the ultimate assumptions. Our first value applies at 62, so we give it that index. Without an age adjustment a plain Julia vector starts at 1. `UltimateMortality` wraps the vector without copying it and defaults to age zero.

```@example company
import MortalityTables as MT

ultimate = MT.UltimateMortality([0.05, 0.06, 0.07]; start_age=62)
description = MT.TableMetaData(name="Company study", provider="Pricing team")
ultimate_only = MT.MortalityTable(ultimate; metadata=description)
@assert MT.tableinfo(ultimate_only).source === nothing # hide
(ages=firstindex(ultimate):lastindex(ultimate), first_rate=ultimate_only.ultimate[62])
```

Use a matrix with one row per issue age and one column per select year. The `start_age` on this constructor is the first **issue** age. The ultimate vector already knows which attained ages it covers.

```@example company
select = [0.01 0.02
          0.02 0.03]
company = MT.MortalityTable(select, ultimate; start_age=60, metadata=description)
a = MT.rates(company; issue_age=60)
b = MT.rates(company; issue_age=61)
@assert a[62] == 0.05 && b[62] == 0.03 && a[63] == b[63] == 0.06 # hide
(at_62=(a[62], b[62]), at_63=(a[63], b[63]))
```

At 62 the first policy has reached ultimate mortality and the second still has one select year. At 63 both use 0.06. The matrix tells the package exactly where selection ends. If you already have complete rows assembled with `MT.SelectMortality`, `MT.MortalityTable(rows, ultimate)` accepts them, but the resulting table cannot infer the boundary from the rates.

These constructors declare that you're supplying annual probabilities of death per life. Divide rates quoted per thousand by 1,000 before construction. If you have survivor counts, see [converting counts to rates](studies.md#Convert-survivor-counts-to-rates).

## A company improvement scale

Suppose the ultimate rates describe 2020 and we assume a reduction of 1% per year at 62 and 63, falling to zero at 64. A one-dimensional scale repeats the same changes each year. We need to supply the base year because our company table has no recorded year.

```@example company
scale = MT.ImprovementScale([0.01, 0.01, 0.0]; ages=62:64)
later = MT.improve(ultimate_only, scale; base_year=2020, year=2025)
@assert later.ultimate[62] ≈ 0.05 * 0.99^5 # hide
later.ultimate[62]
```

For changes that vary by calendar year, use a matrix with ages down the rows and years across columns. Give `years` the year **ending** each improvement step. See [Mortality improvement](improvement.md) for the calculation.

## Lapse rates by policy year

The first lapse rate below applies in policy year 1 regardless of issue age. We assume each probability describes lapse acting alone, which the package calls an absolute probability.

```@example company
w = MT.DecrementTable([0.12, 0.10, 0.08];
    event=:lapse, basis=MT.ProbabilityBasis.Absolute)
lapse = MT.rates(w; issue_age=60, years=3)
@assert w[2] == lapse[61] == 0.10 # hide
(policy_year_2=w[2], at_age_61=lapse[61])
```

For a decrement table specify `years` so the package knows how long to follow the policy. If a study gives probabilities in the presence of competing exits, its basis may be `Dependent`. Leave the default `Unknown` when you lack the evidence to decide. Combining lapse and death requires assumptions about the order or timing of the exits. See [LifeContingencies.jl](https://github.com/JuliaActuary/LifeContingencies.jl) for valuation with competing risks.

## SOA CSV files

Install CSV.jl with `add CSV` in package mode. Loading it activates the CSV reader. SOA exports have metadata above a row labelled `Row\Column`, so we ask CSV.jl to read the first line as data. Here we use a short file in memory. For a file on disk use `CSV.File(path; header=false)`.

```@example company
using CSV

text = """
Table Name:,Example
Table Identity:,999

Row\\Column,Rate
60,0.01
61,0.02
62,0.03
"""
file = CSV.File(IOBuffer(text); header=false)
raw = MT.rawtable(file)
block = only(raw.blocks)
@assert only(block.labels) == 60:62 && block.values[1] == 0.01 # hide
(labels=block.labels, values=block.values)
```

For an ordinary company CSV with just age and rate columns, read those columns with CSV.jl and check that the ages are consecutive before using `UltimateMortality`. The SOA reader expects the layout shown above.

## SOA XML files

The SOA calls its XML format XTbML. To try reading a local file, we can use the path to one of the bundled XML files. Replace `path` with your own file's path when you're ready.

```@example company
path = MT.table(1).metadata.source_path
xml = MT.rawtable(path)
@assert length(xml.blocks) == 1 # hide
(name=xml.metadata.name, ages=only(xml.blocks).labels)
```

Reading a path or CSV preserves published cells without applying the bundled registry. Check the units, axis labels, blank cells and event before asking for a mortality table. `MT.MortalityTable(raw)` accepts a single block of consecutive ultimate ages, or an exact issue-age by duration block followed by ultimate ages. Durations must start at one. The constructor assumes the rates are already per one. For any other layout it raises an `ArgumentError`, so that no rate is dropped or moved to another age. `MT.MortalityTable(file)` on a CSV file applies the same rules.

```@example company
from_xml = MT.MortalityTable(xml)
from_csv = MT.MortalityTable(raw)
@assert from_xml.ultimate[65] == MT.table(1).ultimate[65] # hide
@assert from_csv.ultimate[60] == 0.01 # hide
(xml_source=MT.tableinfo(from_xml).source, csv_source=MT.tableinfo(from_csv).source)
```

Both sources are `nothing`. We still have each file's name and ID in `metadata`. A matching ID alone cannot tell us whether someone changed the cells or whether the bundled interpretation applies.

For a directory, `MT.read_tables(dir)` walks the subdirectories and returns unresolved data keyed by relative path. Files with several blocks give a `TableSet` with keys such as `:block_1`. Here we copy one XML file into a temporary directory to show the difference between a file path and a registered ID.

```@example company
mktempdir() do dir
    cp(path, joinpath(dir, "company.xml"))
    files = MT.read_tables(dir)
    t = files["company.xml"]
    @assert MT.tableinfo(t).measure == :unresolved # hide
    (files=collect(keys(files)), measure=MT.tableinfo(t).measure)
end
```
