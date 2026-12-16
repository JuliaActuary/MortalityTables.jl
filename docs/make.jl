using Documenter, MortalityTables

makedocs(;
    modules=[MortalityTables],
    format=Documenter.HTML(; canonical="https://docs.juliaactuary.org/MortalityTables/stable/"),
    pages=[
        "Home" => "index.md",
        "Manual" => [
            "Usage and Examples" => "examples.md",
            "Migrating to 4" => "migration.md",
            "Tables" => "Tables.md",
            "Parametric Models" => "ParametricMortalityModels.md",
            "Comparison Tool" => "ComparisonTool.md",
        ],
        "Design and internals" => "design.md",
        "Reference" => "Reference.md",
    ],
    repo=Remotes.GitHub("JuliaActuary", "MortalityTables.jl"),
    sitename="MortalityTables.jl",
    authors="Alec Loudenback"
)

deploydocs(;
    repo="github.com/JuliaActuary/MortalityTables.jl",
    push_preview=true
)
