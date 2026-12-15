import MortalityTables as MT
using Dates: Year, Week, Month

@testset "Physical cells, labels and reviewed components" begin
    a,b = MT.table(1118),MT.table(1118)
    @test MT.table(MT.MortalityTable,1118)==a
    @test_throws ArgumentError MT.table(MT.MortalityTable,1701)
    @test MT.tableinfo(a).source.blocks==(1,2)
    @test MT.rates(a;issue_age=40)==a.select[40]
    @test MT.rates(a;issue_age=40,select=false)[40]==a.ultimate[40]
    @test MT.covered_through(a;issue_age=99)==121
    @test last(MT.rates(a;issue_age=99))==1
    a.ultimate[70]=0
    @test_throws ArgumentError MT.rates(a;issue_age=40)
    @test b.ultimate[70]==MT.table(1118).ultimate[70]==0.02412
    @test MT.rates(a;issue_age=40,years=10)==MT.rates(b;issue_age=40,years=10)
    raw = MT.rawtable(1118)
    raw.blocks[2].values[1]=0.5
    @test MT.rawtable(1118).blocks[2].values[1]!=0.5
    @test MT.tableinfo(MT.MortalityTable(raw)).source===nothing
    @test MT.table("RP-2000 - 1992 Base Mortality Table - Male Aggregate – Combined Healthy")==MT.table(987)
    for name in keys(MT.table_source_map)
        length(MT.table_source_map[name])>1 && @test_throws ArgumentError MT.table(name)
    end
    @test MT.tableinfo(MT.table(3142)[:disabled_retiree]).source.blocks==(3,)
    set = MT.table(1158)
    @test_throws ArgumentError MT.tableinfo(set)
    @test [MT.tableinfo(set[k]).period for k in keys(set)]==[Week(1),Month(1),Year(1)]
    @test MT.table(2362) isa MT.DataTable
    @test MT.table(3140) isa MT.DataTable
    @test MT.tableinfo(MT.table(1477)).measure==:amount
    @test MT.tableinfo(MT.table(1547)).event==:total_termination
    @test MT.table(3720)[1][22]==MT.rawtable(3720).blocks[1].values[1]/1000
    @test MT.table(2965)[1]==.06549
    @test_throws ArgumentError MT.rawvalues(MT.table(2965))
    @test_throws ArgumentError MT.locate(MT.table(2531),(attained_age=18,))
    @test MT.table(4).ultimate[99]==1.00008
    @test length(MT.rates(MT.table(4);issue_age=98,years=1))==1
    @test_throws DomainError MT.rates(MT.table(4);issue_age=98,years=2)
end
@testset "Physical labels and actual policy ages are different domains" begin
    t = MT.table(1702)
    @test t[issue_age=12,duration=5]==0.11
    @test_throws KeyError t[issue_age=10,duration=5]
    @test_throws ArgumentError t[issue_age=12,attained_age=26]
    c = MT.locate(t,(issue_age=10,duration=17,calendar_year=2020))
    @test c==(ultimate=(attained_age=26,),)
    @test t[c]==.056
    @test_throws ArgumentError MT.locate(t,(issue_age=10,duraton=17))
    @test_throws ArgumentError MT.locate(t,(issue_age=10,duration=17,attained_age=27))
    q=MT.rates(MT.table(352);issue_age=13)
    @test (q[27],q[28]) == (.00116,.00122)
    @test_throws ArgumentError MT.rates(MT.table(352);issue_age=70)
    @test MT.rates(MT.table(352);issue_age=70,allow_open_band=true)[70]==.01137
    for (w,v) in zip((MT.table(2064)[1],MT.table(2064)[2]),(.048,.071))
        @test w[30]==v
        @test_throws KeyError w[31]
        @test_throws ArgumentError MT.locate(w,(duration=31,))
        @test w[MT.locate(w,(duration=31,);allow_open_band=true)]==v
        @test MT.tableinfo(w).basis==MT.ProbabilityBasis.Absolute
    end
    @test MT.table(1504)[issue_age=30,attained_age=31]==.03354
    @test MT.rates(MT.table(1447);issue_age=16,years=15)[16]==MT.rawtable(1447).blocks[1].values[1,1]
end

@testset "Projection and diagonal laws" begin
    base,mp = MT.table(3534),MT.table(3612)
    @test MT.improve(base,mp;year=2012).ultimate==base.ultimate
    p = MT.improve(base,mp;year=2025)
    @test p.ultimate[65]≈0.010864720731729
    @test MT.improve(MT.improve(base,mp;year=2020),mp;year=2025).ultimate≈p.ultimate
    @test MT.tableinfo(p).base_year==2025
    @test_throws ArgumentError MT.improve(base,mp;year=2025,base_year=2021)
    c = MT.cohort(base,mp;age=65,year=2025)
    @test c.ultimate[66]≈0.011550039918868
    @test MT.tableinfo(c).anchor_age==65
    @test MT.tableinfo(c).source.inputs[2]==MT.tableinfo(mp).source
    @test_throws ArgumentError MT.improve(c,mp;year=2026)
    for x in (65,66,78,95,120)
        @test c.ultimate[x]≈MT.improve(base,mp;year=2025+x-65).ultimate[x]
    end
    @test_throws KeyError MT.improve(base,mp;year=2038,extrapolation=:error)
    l = MT.table(2759)
    qs=MT.lives_to_rates(l).ultimate
    @test last(qs)==1
    n = first(MT.rawvalues(l))
    for x in eachindex(qs)
        n *= 1-qs[x]
        @test n≈l[x+1]
    end
    @test_throws DomainError complete_life_expectancy(MT.table(2013).ultimate,111)
    @test complete_life_expectancy(MT.table(2013).ultimate,111;through_age=125)≈14
end
@testset "Interval composition" begin
    for q in (1f-8,1e-20,big"1e-40"), d in (UniformDeaths(),ConstantForce(),Balducci())
        v=[q,q]
        p,r=MT.survival_decrement(v,1,2,d)
        @test r==q
        @test p==survival(v,1,2)
        a,b=MT.survival_decrement(v,1,1.5,d)
        c,e=MT.survival_decrement(v,1.5,2,d)
        @test b+a*e≈r
        @test a*c≈p
    end
end

@testset "Explicit and preassembled select rows" begin
    u=UltimateMortality([.2,.3,.4,1.];start_age=40)
    s=[.1 .11; .12 .13]
    t=MortalityTable(s,u;start_age=40)
    @test MT.locate(t,(issue_age=40,duration=3))==(ultimate=(attained_age=42,),)
    @test MT.rates(t;issue_age=40)[42]==.4
    projected=MT.improve(t,MT.ImprovementScale(fill(.01,4);ages=40:43);base_year=2020,year=2021)
    @test MT.rates(projected;issue_age=40)[42]≈.4*.99
    u[42]=.5
    @test_throws ArgumentError MT.rates(t;issue_age=40)
    @test MT.rates(MortalityTable(t.select,u);issue_age=40)[42]==.4
end
