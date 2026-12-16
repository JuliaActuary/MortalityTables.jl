# API reference

```@meta
CurrentModule = MortalityTables
```

With `import MortalityTables as MT`, prefix each name below with `MT.`, including `MT.table` and `MT.rates`. In signatures, square brackets mark optional positional arguments. A semicolon separates keyword arguments.

```@contents
Pages = ["Reference.md"]
Depth = 2:2
```

## Load a table

Choose `table` for a classified result and `rawtable` to see the original file. A `TableSet` supports `keys(s)`, `pairs(s)`, `length(s)`, `s[:key]` and one-based file order `s[i]`. Use a named key when the population matters.

```@docs
table
rawtable
read_tables
```

## Inspect the interpretation

`MT.tableinfo(t)` returns one `TableInfo` record. `MT.tableinfo(key)` loads the corresponding bundled table first. For a set, choose a component because its siblings can use different units and clocks.

| Field | How to use it |
|:---|:---|
| `measure`, `event` | Check what the value measures and which event it describes. Treat `:unresolved` as data for inspection. |
| `axes` | Each `TableAxis` gives the coordinate name, labels and coverage. Bounds include the lower endpoint and exclude the upper. An upper bound of `nothing` marks an open band. |
| `period` | Check the time covered by a rate. `nothing` indicates no single recorded period. |
| `basis` | `MT.ProbabilityBasis.Absolute` describes a decrement acting alone, `Dependent` a probability with competing exits present. `Unknown` and `NotApplicable` are distinct. |
| `age_basis` | `:age_nearest`, `:age_last` or `nothing` when unspecified. |
| `time_basis`, `base_year`, `anchor_age` | A period represents a calendar year. A cohort pairs its starting year with its starting age. The time basis can also be `Unspecified`. |
| `source`, `notes` | An `SOASource` identifies the file and blocks. A `Derivation` identifies the operation, input sources and parameters. Hand-built rates can have `nothing` here. Check notes for exceptions. |

| Call | Result |
|:---|:---|
| `MT.axislabels(t)` | Labels by axis name on the typed grid. Defaults to the select region for a two-region table. Use `region=:ultimate` for the tail. |
| `t[i]`, `t[attained_age=x, calendar_year=y]` | Lookup by label on decrement, data and scale tables. Name every axis on a multidimensional grid. |
| `MT.rawvalues(t)` | Stored array **after** normalization. Requires consecutive labels on a value grid. Edits change the table. |
| `MT.rawvalues(t; region=:select)` | Select array on a two-region decrement or data table. Use `region=:ultimate` for its tail. |
| `MT.rawvalues(t; issue_age=x)` | Stored row of an exact-age select mortality table. For grouped ages use `rates`. |

## Follow a policy

Use [`locate`](@ref) to audit one address or [`rates`](@ref) for the vector used by a calculation. See [Choosing rates for a policy](Tables.md) for a worked example.

```@docs
locate
rates
covered_through
```

## Survival, decrement and lifetime

Pass a vector indexed by attained age or a parametric law. A whole table can have several plausible rows, so select one before calculating. For the two lifetime functions the `through_age` keyword specifies the endpoint of the time interval.

```@docs
survival
decrement
survival_decrement
omega
curtate_life_expectancy
complete_life_expectancy
```

### Within-year assumptions

```@docs
DeathDistribution
UniformDeaths
ConstantForce
Balducci
```

## Project and convert

In these projections `through_age` specifies the **last rate label**. A projection through 77 supplies the year ending at 78. See [Mortality improvement](improvement.md).

```@docs
improve
cohort
lives_to_rates
age_nearest_to_age_last
age_last_to_age_nearest
```

## Build tables and assumptions

[Your own tables and files](inputs.md) covers matrix orientation and file layout. Use `MT.MortalityTable(CSV.File(path; header=false))` for direct import of an SOA mortality CSV after loading CSV.jl. For other measures, inspect the raw file first.

```@docs
MortalityTable
UltimateMortality
mortality_vector
SelectMortality
TableMetaData
```

### Other events and improvement scales

`MT.DecrementTable(v; event, axis=:duration, period=Year(1), basis=MT.ProbabilityBasis.Unknown, age_basis=nothing)` constructs one series. Supply a vector of probabilities or blanks. A symbolic axis uses the indices of `v` as labels. Use `MT.TableAxis(name, labels)` to specify other increasing integer labels. The default annual period comes from Dates.

`MT.ImprovementScale(v; ages=axes(v, 1), years=nothing, extrapolation=:error)` accepts a vector by age or a matrix by age and calendar year. Supply `years` for a matrix. Set `extrapolation=:repeat_last_year` only if the last column applies to later years. A positive value denotes a proportional reduction in mortality.

## Dukes–MacDonald adjustments

Use the [numerical comparison](examples.md#Selective-lapses-and-Dukes–MacDonald) to see how the three methods allocate excess lapses. The table forms require direct access to both select rows.

```@docs
dukes_macdonald1
dukes_macdonald2
dukes_macdonald3
```

## Continuous mortality laws

See [Parametric mortality](ParametricMortalityModels.md) for parameter conventions, mixture weights and limits at age zero. The names below link to the individual formulas.

```@docs
hazard
cumhazard
μ
```

### Gompertz, Makeham and related laws

```@docs
Gompertz
Makeham
Gompertz2
Makeham2
InverseGompertz
GammaGompertz
Beard
MakehamBeard
Kannisto
KannistoMakeham
```

### Weibull laws and Carrière mixtures

```@docs
Weibull
InverseWeibull
Carriere1
Carriere2
```

### Heligman–Pollard and related models

```@docs
HeligmanPollard
HeligmanPollard2
HeligmanPollard3
HeligmanPollard4
Kostaki
```

### Other mortality laws

```@docs
Opperman
Thiele
Wittstein
Perks
VanderMaen
VanderMaen2
StrehlerMildvan
Quadratic
Siler
RogersPlanck
Martinelle
```
