using MortalityTables
using Test
using JSON
using CSV
using QuadGK
using Artifacts

# This is the path to the Artifacts.toml we will manipulate
MT_artifact_toml = joinpath(pkgdir(MortalityTables), "Artifacts.toml")
soa_tbl_dir = artifact_hash("mort.soa.org", MT_artifact_toml) |> artifact_path

@testset "method ambiguities" begin
    @test isempty(Test.detect_ambiguities(MortalityTables; recursive=true))
end

@testset "every export is defined" begin
    for n in names(MortalityTables)
        @test isdefined(MortalityTables, n)
    end
end

if VERSION >= v"1.11"
    @testset "every documented name is public" begin
        documented = [b.var for b in keys(Base.Docs.meta(MortalityTables)) if b.mod === MortalityTables]
        @test length(documented) > 60
        @test isempty(filter(n -> !Base.ispublic(MortalityTables, n), documented))
        @test !Base.ispublic(MortalityTables, :_rate)
    end
end

include("CSV.jl")
include("basic.jl")
include("age_basis.jl")
include("XTbML.jl")
include("parameterized_models.jl")
include("carriere.jl")
include("distribution.jl")
include("life_expectancy.jl")
include("dukes_macdonald.jl")

# load tables to be used in subsequent tests
@test isa(MortalityTables.table(1), MortalityTables.MortalityTable)

include("projection_scale.jl")
include("MortalityTables.jl")
include("get_SOA_tables.jl")
include("architecture.jl")
