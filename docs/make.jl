using Documenter, DocumenterCodeBlocks, MortalityTables

DocMeta.setdocmeta!(MortalityTables, :DocTestSetup, :(using MortalityTables))

makedocs(;
    modules=[MortalityTables],
    format=Documenter.HTML(;
        canonical="https://docs.juliaactuary.org/MortalityTables/stable/",
        collapselevel=2,
    ),
    pages=[
        "Overview" => "index.md",
        "Working with tables" => [
            "Choosing rates for a policy" => "Tables.md",
            "Survival and life expectancy" => "survival.md",
            "Mortality improvement" => "improvement.md",
            "Reading other SOA studies" => "studies.md",
        ],
        "Building assumptions" => [
            "Comparing and adjusting rates" => "examples.md",
            "Your own tables and files" => "inputs.md",
            "Parametric mortality" => "ParametricMortalityModels.md",
        ],
        "Migrating from 3.x" => "migration.md",
        "API reference" => [
            "Tables and calculations" => "Reference.md",
            "Mortality laws" => "laws.md",
        ],
        "Design and internals" => "design.md",
    ],
    plugins=[CodeBlocks()],
    repo=Remotes.GitHub("JuliaActuary", "MortalityTables.jl"),
    sitename="MortalityTables.jl",
    authors="Alec Loudenback"
)

deploydocs(;
    repo="github.com/JuliaActuary/MortalityTables.jl",
    push_preview=true
)
