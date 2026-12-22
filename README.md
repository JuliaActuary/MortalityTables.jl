# MortalityTables.jl

[![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://docs.juliaactuary.org/MortalityTables/stable/)
[![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://docs.juliaactuary.org/MortalityTables/dev/)
[![CI](https://github.com/JuliaActuary/MortalityTables.jl/workflows/CI/badge.svg)](https://github.com/JuliaActuary/MortalityTables.jl/actions?query=workflow%3ACI)
[![codecov](https://codecov.io/gh/JuliaActuary/MortalityTables.jl/branch/master/graph/badge.svg)](https://codecov.io/gh/JuliaActuary/MortalityTables.jl)

MortalityTables.jl calculates survival probabilities and life expectancies from published tables, your own rates or a parametric law. You can also project mortality for a calendar year or follow one generation as it ages.

## Quickstart

How many of 1,000 lives aged 65 would reach 75 under the 1941 CSO Basic Table? With Julia 1.10 or later and MortalityTables 4 installed, use the SOA table ID to get ten annual probabilities of death.

```julia
import MortalityTables as MT

cso = MT.table(1)
q = MT.rates(cso; issue_age=65, years=10)
1_000 * MT.survival(q, 65, 75)  # about 580 lives
```

[Start with a select policy](docs/src/index.md) · [Project mortality improvement](docs/src/improvement.md) · [Migrate from 3.x](docs/src/migration.md) · [API reference](docs/src/Reference.md)

All 3,057 files in the 2026-12-12 [SOA snapshot](https://github.com/JuliaActuary/Artifacts/tree/v2026-12-12/mort.soa.org) load in version 4. Rules assigned the table types without human review. Check the [catalogue limits](docs/src/Tables.md) and [SOA terms of use](https://mort.soa.org/TermsOfUse.aspx) before using a table.
