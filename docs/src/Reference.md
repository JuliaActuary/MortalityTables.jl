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

Choose [`table`](@ref) for a classified result and [`rawtable`](@ref) to see the original file. See [Reading other SOA studies](studies.md) for examples of weights, periods and units.

```@docs
table
get_SOA_table
rawtable
read_tables
```

### Table types

```@docs
UltimateTable
SelectUltimateTable
DecrementTable
ImprovementScale
DataTable
TableSet
```

## Inspect the interpretation

```@docs
tableinfo
```

| Field | How to use it |
|:---|:---|
| `measure`, `event` | Check what the value measures and which event it describes. Treat `:unresolved` as data for inspection. |
| `axes` | Each `TableAxis` gives the coordinate name, labels and coverage. Bounds include the lower endpoint and exclude the upper. An upper bound of `nothing` marks an open band. |
| `period` | Check the time covered by a rate. `nothing` indicates no single recorded period. |
| `basis` | Check [`ProbabilityBasis`](@ref) to see whether other exits are already reflected in the rate. |
| `age_basis` | `:age_nearest`, `:age_last` or `nothing` when unspecified. |
| `time_basis`, `base_year`, `anchor_age` | A period represents a calendar year. A cohort pairs its starting year with its starting age. The time basis can also be `Unspecified`. |
| `source`, `notes` | An `SOASource` identifies the file, its blocks and the registry rows that interpret them. A `Derivation` identifies the operation, input sources and parameters. Hand-built rates can have `nothing` here. Check notes for exceptions. |

```@docs
ProbabilityBasis
```

### Labels and values

For a decrement, data or scale table, use `t[i]` on a single axis. On a multidimensional grid, name every axis, for example `t[attained_age=65, calendar_year=2025]`.

```@docs
axislabels
rawvalues
```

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

In these projections `last_age` is the last rate label to include. A projection with `last_age=77` supplies the year ending at 78. See [Mortality improvement](improvement.md).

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

For other events and improvement scales, see [`DecrementTable`](@ref) and [`ImprovementScale`](@ref).

## Dukes–MacDonald adjustments

Use the [numerical comparison](examples.md#Selective-lapses-and-Dukes–MacDonald) to see how the three methods allocate excess lapses. The table forms require direct access to both select rows.

```@docs
dukes_macdonald1
dukes_macdonald2
dukes_macdonald3
```

## Continuous mortality laws

See [Parametric mortality](ParametricMortalityModels.md) for parameter conventions, mixture weights and limits at age zero. The [mortality law reference](laws.md) lists each formula and its parameters.

```@docs
hazard
cumhazard
μ
```
