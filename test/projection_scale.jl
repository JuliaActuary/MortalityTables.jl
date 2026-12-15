@testset "projection scales" begin
    # inspired by Statutory Valuation of Life Insurance Liabilities, vol 5 chapter 21
    @testset "basic values" begin
        imp = MortalityTables.table("Projection Scale G2 – Male, ANB")
        @test imp[0] == 0.01
        @test imp[105] == 0.000
        @test imp[65] == 0.015
    end

    @testset "improved mortality" begin
        imp = MortalityTables.table("Projection Scale G2 – Male, ANB")
        mort = MortalityTables.table("2012 IAM Period Table – Male, ANB")

        @test MortalityTables.improve(mort,imp;year=2013,through_age=105).ultimate[66] ≈ 8.41978 / 1000
        @test isapprox(MortalityTables.improve(mort,imp;year=2032,through_age=105).ultimate[85], 0.059855*(1-0.011)^20)

    end
end 