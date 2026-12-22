import MortalityTables as MT
using Dates: Year, Week, Month

@testset "Physical cells, labels and reviewed components" begin
    a, b = MT.table(1118), MT.table(1118)
    @test MT.table(MT.MortalityTable, 1118) == a
    @test_throws ArgumentError MT.table(MT.MortalityTable, 1701)
    @test MT.tableinfo(a).source.blocks == (1, 2)
    @test MT.rates(a; issue_age = 40) == a.select[40]
    @test MT.rates(a; issue_age = 40, select = false)[40] == a.ultimate[40]
    @test MT.covered_through(a; issue_age = 99) == 121
    @test last(MT.rates(a; issue_age = 99)) == 1
    a.ultimate[70] = 0
    @test_throws ArgumentError MT.rates(a; issue_age = 40)
    @test b.ultimate[70] == MT.table(1118).ultimate[70] == 0.02412
    @test MT.rates(a; issue_age = 40, years = 10) == MT.rates(b; issue_age = 40, years = 10)
    raw = MT.rawtable(1118)
    raw.blocks[2].values[1] = 0.5
    @test MT.rawtable(1118).blocks[2].values[1] != 0.5
    @test MT.tableinfo(MT.MortalityTable(raw)).source === nothing
    @test MT.table("RP-2000 - 1992 Base Mortality Table - Male Aggregate – Combined Healthy") == MT.table(987)
    for name in keys(MT.table_source_map)
        length(MT.table_source_map[name]) > 1 && @test_throws ArgumentError MT.table(name)
    end
    @test MT.tableinfo(MT.table(3142)[:disabled_retiree]).source.blocks == (3,)
    set = MT.table(1158)
    @test_throws ArgumentError MT.tableinfo(set)
    @test [MT.tableinfo(set[k]).period for k in keys(set)] == [Week(1), Month(1), Year(1)]
    @test MT.table(2362) isa MT.DataTable
    @test MT.table(3140) isa MT.DataTable
    @test MT.tableinfo(MT.table(1477)).measure == :amount
    @test MT.tableinfo(MT.table(1547)).event == :total_termination
    @test MT.table(3720)[1][22] == MT.rawtable(3720).blocks[1].values[1] / 1000
    @test MT.table(2965)[1] == 0.06549
    @test_throws ArgumentError MT.rawvalues(MT.table(2965))
    @test_throws ArgumentError MT.locate(MT.table(2531), (attained_age = 18,))
    @test MT.table(4).ultimate[99] == 1.00008
    @test length(MT.rates(MT.table(4); issue_age = 98, years = 1)) == 1
    @test_throws DomainError MT.rates(MT.table(4); issue_age = 98, years = 2)
end
@testset "Physical labels and actual policy ages are different domains" begin
    t = MT.table(1702)
    @test t[issue_age = 12, duration = 5] == 0.11
    @test_throws KeyError t[issue_age = 10, duration = 5]
    @test_throws ArgumentError t[issue_age = 12, attained_age = 26]
    c = MT.locate(t, (issue_age = 10, duration = 17, calendar_year = 2020))
    @test c == (ultimate = (attained_age = 26,),)
    @test t[c] == 0.056
    @test_throws ArgumentError MT.locate(t, (issue_age = 10, duraton = 17))
    @test_throws ArgumentError MT.locate(t, (issue_age = 10, duration = 17, attained_age = 27))
    q = MT.rates(MT.table(352); issue_age = 13)
    @test (q[27], q[28]) == (0.00116, 0.00122)
    @test_throws ArgumentError MT.rates(MT.table(352); issue_age = 70)
    @test MT.rates(MT.table(352); issue_age = 70, allow_open_band = true)[70] == 0.01137
    for (w, v) in zip((MT.table(2064)[1], MT.table(2064)[2]), (0.048, 0.071))
        @test w[30] == v
        @test_throws KeyError w[31]
        @test_throws ArgumentError MT.locate(w, (duration = 31,))
        @test w[MT.locate(w, (duration = 31,); allow_open_band = true)] == v
        @test MT.tableinfo(w).basis == MT.ProbabilityBasis.Absolute
    end
    @test MT.table(1504)[issue_age = 30, attained_age = 31] == 0.03354
    @test MT.rates(MT.table(1447); issue_age = 16, years = 15)[16] == MT.rawtable(1447).blocks[1].values[1, 1]
end

@testset "Projection and diagonal laws" begin
    base, mp = MT.table(3534), MT.table(3612)
    @test MT.improve(base, mp; year = 2012).ultimate == base.ultimate
    p = MT.improve(base, mp; year = 2025)
    @test p.ultimate[65] ≈ 0.010864720731729
    improved = MT._improver(mp, 2012, 2025, :source)
    @test (@inferred improved(base.ultimate[65], 65, 2025)) === p.ultimate[65]
    @test MT.improve(MT.improve(base, mp; year = 2020), mp; year = 2025).ultimate ≈ p.ultimate
    @test MT.tableinfo(p).base_year == 2025
    @test_throws ArgumentError MT.improve(base, mp; year = 2025, base_year = 2021)
    c = MT.cohort(base, mp; age = 65, year = 2025)
    @test c.ultimate[66] ≈ 0.011550039918868
    @test MT.tableinfo(c).anchor_age == 65
    @test MT.tableinfo(c).source.inputs[2] == MT.tableinfo(mp).source
    @test_throws ArgumentError MT.improve(c, mp; year = 2026)
    for x in (65, 66, 78, 95, 120)
        @test c.ultimate[x] ≈ MT.improve(base, mp; year = 2025 + x - 65).ultimate[x]
    end
    @test_throws ArgumentError MT.improve(base, mp; year = 2038, extrapolation = :error)
    l = MT.table(2759)
    qs = MT.lives_to_rates(l).ultimate
    @test last(qs) == 1
    n = first(MT.rawvalues(l))
    for x in eachindex(qs)
        n *= 1 - qs[x]
        @test n ≈ l[x + 1]
    end
    @test_throws DomainError complete_life_expectancy(MT.table(2013).ultimate, 111)
    @test complete_life_expectancy(MT.table(2013).ultimate, 111; through_age = 125) ≈ 14
end
@testset "Interval composition" begin
    for q in (1.0f-8, 1.0e-20, big"1e-40"), d in (UniformDeaths(), ConstantForce(), Balducci())
        v = [q, q]
        p, r = MT.survival_decrement(v, 1, 2, d)
        @test r == q
        @test p == survival(v, 1, 2)
        a, b = MT.survival_decrement(v, 1, 1.5, d)
        c, e = MT.survival_decrement(v, 1.5, 2, d)
        @test b + a * e ≈ r
        @test a * c ≈ p
    end
end

@testset "Explicit and preassembled select rows" begin
    u = UltimateMortality([0.2, 0.3, 0.4, 1.0]; start_age = 40)
    s = [0.1 0.11; 0.12 0.13]
    t = MortalityTable(s, u; start_age = 40)
    @test MT.locate(t, (issue_age = 40, duration = 3)) == (ultimate = (attained_age = 42,),)
    @test MT.rates(t; issue_age = 40)[42] == 0.4
    projected = MT.improve(t, MT.ImprovementScale(fill(0.01, 4); ages = 40:43); base_year = 2020, year = 2021)
    @test MT.rates(projected; issue_age = 40)[42] ≈ 0.4 * 0.99
    u[42] = 0.5
    @test_throws ArgumentError MT.rates(t; issue_age = 40)
    @test MT.rates(MortalityTable(t.select, u); issue_age = 40)[42] == 0.4
end

@testset "A location can be read, and a path has the type of its rates" begin
    t = MT.table(1118)
    # the row for issue age 99 ends at 120, before its 25 select years do
    @test t[MT.locate(t, (issue_age = 99, duration = 22))] == 1
    @test_throws ArgumentError MT.locate(t, (issue_age = 99, duration = 23))
    for x in 95:99, d in 1:30
        x + d - 1 <= 120 && @test !ismissing(t[MT.locate(t, (issue_age = x, duration = d))])
        x + d - 1 > 120 && @test_throws ArgumentError MT.locate(t, (issue_age = x, duration = d))
    end
    @test (@inferred MT.rates(t; issue_age = 40)) isa AbstractVector{Float64}
    @test (@inferred MT.rates(MT.table(352); issue_age = 13)) isa AbstractVector{Float64}
    @test (@inferred MT.rates(MT.table(1701); issue_age = 40, years = 5)) isa AbstractVector{Float64}
    # two number types in one table: each rate keeps its own
    q = (2^54 - 1) // 2^54   # rounds to one as a Float64
    @test MT.rates(MortalityTable([[q]], [0.25]); issue_age = 1)[1] === q
    w = MT.DecrementTable(Union{Rational{Int}, Float64}[q, 0.25]; event = :lapse)
    @test MT.rates(w; issue_age = 40, years = 1)[40] === q
end

@testset "Rates supplied by hand have their own interpretation" begin
    # reusing a bundled table's metadata copies its description, not its source or ages
    t = MT.table(1)
    halved = MortalityTable(t.ultimate ./ 2; metadata = t.metadata)
    @test halved.metadata == t.metadata
    @test MT.tableinfo(halved).source === nothing
    @test MT.tableinfo(t).source.id == 1
    later = MortalityTable(UltimateMortality([0.25]; start_age = 60); metadata = t.metadata)
    @test MT.axislabels(later) == (attained_age = 60:60,)
    @test later[MT.locate(later, (attained_age = 60,))] == 0.25
    @test_throws ArgumentError MT.locate(later, (attained_age = 1,))
    # the same rates with another interpretation are another table
    base = MT.table(3534)
    unchanged = MT.improve(base, MT.table(3612); year = 2012)
    @test unchanged.ultimate == base.ultimate && unchanged.metadata == base.metadata
    @test unchanged != base
    # a matrix does not say which axis is which, and a label needs a rate
    @test_throws MethodError MortalityTable([0.1 0.2; 0.3 0.4])
    @test_throws ArgumentError MT.DecrementTable(Float64[]; event = :lapse)
    @test_throws ArgumentError MT.ImprovementScale(Float64[])
    @test_throws ArgumentError MortalityTable(zeros(1, 0), [0.1]; start_age = 1)
end

@testset "A source identifies a file and its interpretation" begin
    a, b = MT.tableinfo(1118).source, MT.tableinfo(1118).source
    @test a == b && hash(a) == hash(b)
    @test a.file_sha256 == bytes2hex(open(MT.sha256, MT.table(1118).metadata.source_path))
    # another file, other blocks or another interpretation is another source
    @test a != MT.SOASource(a.id, a.blocks, "0", a.registry_sha256)
    @test a != MT.SOASource(a.id, (1,), a.file_sha256, a.registry_sha256)
    @test a != MT.SOASource(a.id, a.blocks, a.file_sha256, "0")
    # components of one file share its hash and have their own registry rows
    employee, disabled = (MT.tableinfo(MT.table(3142)[k]).source for k in (:employee, :disabled_retiree))
    @test employee.file_sha256 == disabled.file_sha256
    @test employee.registry_sha256 != disabled.registry_sha256
    @test allunique(values(MT._REGISTRY_HASHES))
    @test length(MT._REGISTRY_HASHES) == sum(length, values(MT._REGISTRY))
end

@testset "Independent components and unsupported exits" begin
    for id in (1549, 1926:1936...)
        t = MT.table(id)
        c = t isa MT.TableSet ? t[1] : t
        @test MT.tableinfo(c).event == :total_termination
    end
    @test_throws ArgumentError MT.rates(MT.table(1118); issue_age = -1)
    @test_throws ArgumentError MT.DecrementTable([0.12]; event = :lapse, basis = MT.ProbabilityBasis.NotApplicable)
    @test_throws ArgumentError MT.TableAxis(:duration, 1:3, MT.AxisCoverage(MT.LabelCoverage.Exact, (2 => MT.LabelInterval(2, 4),)))
    copies = fetch.([Threads.@spawn(MT.table(1118)) for _ in 1:8])
    @test all(t -> t == first(copies), copies)
    @test allunique(objectid(t.select[40]) for t in copies)
    for dist in (UniformDeaths(), ConstantForce(), Balducci())
        q = prevfloat(1.0)
        p, d = MT.survival_decrement([q], 1.0, 1.99, dist)
        exact = survival([big(q)], big(1.0), big(1.99), dist)
        @test p ≈ Float64(exact) rtol = 1.0e-13 atol = 0
        @test d ≈ 1 - p
    end
end

@testset "Projection conventions" begin
    for id in 1440:1443
        s = MT.table(id)
        @test s[30] == -only(MT.rawtable(id).blocks).values[31]
    end
    b = MT.table(1439)
    p = MT.improve(b, MT.table(1443); base_year = 2006, year = 2026)
    @test p.ultimate[30] / b.ultimate[30] ≈ (1 - 0.01684)^20
    for id in (2963, 2964)
        @test MT.table(id) isa MT.DataTable
        @test_throws ArgumentError MT.table(MT.ImprovementScale, id)
    end
    b = MT.table(3531)
    for id in (3135, 3136, 3373, 3374, 3385, 3386, 3481, 3482, 3605:3612...)
        mp = MT.table(id)
        stop = last(MT.axislabels(mp).calendar_year)
        @test MT.locate(mp, (attained_age = 0, calendar_year = 2025)).values.attained_age == 20
        @test MT.locate(mp, (attained_age = 21, calendar_year = 2025)).values.attained_age == 21
        p = MT.improve(b, mp; year = 2025)
        @test p.ultimate[18] ≈ b.ultimate[18] * prod(1 - mp[attained_age = 20, calendar_year = y] for y in 2013:2025)
        @test MT.cohort(b, mp; age = 18, year = 2025, last_age = 18).ultimate[18] ≈ p.ultimate[18]
        @test MT.improve(b, mp; year = stop + 1).ultimate[18] ≈
            MT.improve(b, mp; year = stop).ultimate[18] * (1 - mp[attained_age = 20, calendar_year = stop])
        @test_throws ArgumentError MT.improve(b, mp; year = stop + 1, extrapolation = :error)
    end
    generation = MT.cohort(b, MT.table(3611); age = 65, year = 2025)
    q = MT.rates(generation; issue_age = 66)
    @test q == MT.rates(generation; issue_age = 66, issue_year = 2026)
    @test firstindex(q) == 66 && q[66] == generation.ultimate[66]
    @test_throws "aged 66 in 2026" MT.rates(generation; issue_age = 66, issue_year = 2025)
    for id in (2798, 2799)
        s = MT.table(id)
        @test MT.improve(b, s; year = 2031).ultimate[60] ≈
            MT.improve(b, s; year = 2030).ultimate[60] * (1 - s[attained_age = 60, calendar_year = 2030])
    end
    s = MT.table(2953)
    @test MT.axislabels(s).calendar_year == 2004:2123
    @test MT.improve(MT.table(2952), s; year = 2004).ultimate[20] ≈ 0.000260038111928096 * (1 - 0.594061522110723)
end

@testset "Projection of hand-built tables" begin
    # a repeated last year is an open band on its label, for `locate` as for `improve`
    s = MT.ImprovementScale([0.01 0.02]; ages = 60:60, years = 2020:2021, extrapolation = :repeat_last_year)
    @test MT.locate(s, (attained_age = 60, calendar_year = 2022); allow_open_band = true) ==
        (values = (attained_age = 60, calendar_year = 2021),)
    base = MT.MortalityTable(MT.UltimateMortality([0.5]; start_age = 60))
    @test MT.improve(base, s; base_year = 2019, year = 2023).ultimate[60] ≈ 0.5 * 0.99 * 0.98^3
    @test_throws ArgumentError MT.improve(base, s; base_year = 2019, year = 2023, extrapolation = :error)
    once = MT.ImprovementScale([0.01 0.02]; ages = 60:60, years = 2020:2021)
    @test_throws ArgumentError MT.improve(base, once; base_year = 2019, year = 2022)
    @test_throws ArgumentError MT.ImprovementScale([0.01]; extrapolation = :repeat)

    # select rates past the last ultimate age are projected too
    t = MT.MortalityTable([0.01 0.02 0.03], MT.UltimateMortality([0.2, 0.3]; start_age = 40); start_age = 40)
    p = MT.improve(t, MT.ImprovementScale([0.0, 0.0, 0.5]; ages = 40:42); base_year = 2020, year = 2021)
    @test p.select[40] == MT.UltimateMortality([0.01, 0.02, 0.015]; start_age = 40)

    # a projection has the precision of the more precise of rates and scale
    project(q, m, years) = MT.improve(MT.MortalityTable([q]), MT.ImprovementScale([m]); base_year = 2020, year = 2020 + years).ultimate[1]
    @test project(0.5, 2.0f0^-26, 1) == 0.5 * (1 - 2.0^-26)
    @test project(2.0^-65, -1, 64) == 0.5          # 2^64 overflows an Int
    q = (2^54 - 1) // 2^54
    @test project(q, 0.01, 0) === q                # no years, no change
    # the repeated ultimate rates of a select row are still the ultimate's
    t = MT.MortalityTable(reshape([0.1], 1, 1), Float32[0.2, 0.3]; start_age = 1)
    p = MT.improve(t, MT.ImprovementScale(Float32[0.1, 0.1]); base_year = 2020, year = 2021)
    @test MT.rates(p; issue_age = 1)[2] == p.ultimate[2] ≈ 0.27
    @test p.select[1][1] === 0.1 * (1 - Float64(0.1f0))   # and its select rates keep their precision
    # a cohort needs no rate from before its starting age
    t = MT.MortalityTable([missing 0.2], [0.1, 0.2, 0.3]; start_age = 1)
    @test MT.cohort(t, MT.ImprovementScale(zeros(3)); issue_age = 1, age = 2, last_age = 2, base_year = 2020, year = 2020).ultimate[2] == 0.2
end

@testset "Event and layout exceptions" begin
    @test MT.table(950) isa MT.DecrementTable
    @test MT.tableinfo(950).event == :remarriage
    @test MT.table(950)[issue_age = 20, duration = 1] == 0.13493
    for id in (3704, 3705, 3710, 3711), (_, t) in pairs(MT.table(id))
        @test t isa MT.DataTable && MT.tableinfo(t).measure == :factor
    end
    for id in 451:456
        @test MT.table(id) isa MT.DataTable
    end
    for id in (811, 812, 842, 843, 851, 852, 2371, 2372, 2373)
        t = MT.table(id)
        @test t isa MT.SelectUltimateTable
        x = firstindex(t.select)
        @test MT.rates(t; issue_age = x, years = 2)[x] == first(MT.rawtable(id).blocks[1].values)
        @test t.select[x][x + 1] == t.ultimate[x + 1]
        @test MT.locate(t, (issue_age = x, duration = 2)) == (ultimate = (attained_age = x + 1,),)
    end
    for id in 2361:2363
        t = MT.table(id)
        @test_throws ArgumentError t[issue_age = 90, duration = 2]
        @test keys(MT.axislabels(t)) == (:attained_age, :duration)
        @test isequal(t[MT.locate(t, (issue_age = 89, duration = 2))], t[attained_age = 90, duration = 2])
    end
    @test ismissing(MT.table(2361)[attained_age = 91, duration = 1])
    @test !ismissing(MT.table(2361)[attained_age = 91, duration = 2])
    @test MT.table(2362)[attained_age = 94, duration = 5] == 0.153155
    @test MT.locate(MT.table(353), (issue_age = 14, duration = 1)).select.issue_age == 10
    @test MT.locate(MT.table(354), (issue_age = 14, duration = 1)).select.issue_age == 12
end

@testset "Value semantics, component names and diagnostics" begin
    for id in (1701, 1702, 2362, 2953, 3142, 3710)
        a, b = MT.table(id), MT.table(id)
        @test a == b && isequal(a, b)
        @test hash(a) == hash(b)
        @test Dict(a => id)[b] == id
        @test length(repr("text/plain", a)) < 750
    end
    s = MT.table(3142)
    @test length(split(repr("text/plain", s), '\n')) == 4
    @test occursin(":disabled_retiree", repr("text/plain", s))
    s[1].ultimate[firstindex(s[1].ultimate)] = 0.67
    @test s != MT.table(3142)
    for id in (3125:3132..., 3143:3150...)
        t = MT.table(id)
        @test keys(t) == [:employee, :healthy_annuitant]
        @test all(MT.tableinfo(c).base_year == 2014 for (_, c) in pairs(t))
    end
    for id in (1505, 2064, 2180, 2240, 2265)
        @test keys(MT.table(id)) == [:policy_count, :face_amount]
    end
    for id in (1544, 1545, 1626, 2089, 2131, 2185, 2495)
        @test keys(MT.table(id)) == [:block_1, :block_2]
    end
    @test_throws "SOA 1118 issue_age=130 outside supported labels 0:99" MT.rates(MT.table(1118); issue_age = 130)
    @test_throws "SOA 1118 attained_age=300 outside supported labels 25:120" MT.locate(
        MT.table(1118), (issue_age = 5, attained_age = 300)
    )
    @test_throws "SOA 1701 duration=20 outside supported labels 1:19" MT.locate(MT.table(1701), (duration = 20,))
    @test_throws "SOA 3612 calendar_year=2038" MT.improve(MT.table(3534), MT.table(3612); year = 2038, extrapolation = :error)
end

@testset "RP-2000 combined healthy rates are for 2000" begin
    # 987 and 991 print Tables 4-5 and 4-6 of the RP-2000 report, like 1594:1599. The SOA describes
    # 987 as base year 1992, whose rates are in 985:986 (men) and 989:990 (women).
    for (combined, employee, annuitant, earlier) in ((987, 1594, 1595, 986), (991, 1597, 1598, 990))
        q = MT.table(combined).ultimate
        @test q[1:50] == MT.table(employee).ultimate[1:50]
        @test q[70:120] == MT.table(annuitant).ultimate[70:120]
        @test q[70:120] != MT.table(earlier).ultimate[70:120]
        @test all(id -> MT.tableinfo(id).base_year == 2000, (combined, employee, annuitant))
        @test MT.tableinfo(earlier).base_year == 1992
    end
    # 25 years of Scale AA from 2000, not 33 from 1992
    aa = MT.table(924)
    @test aa[65] == 0.014
    @test MT.improve(MT.table(987), aa; year = 2025).ultimate[65] ≈ 0.012737 * (1 - 0.014)^25
end

@testset "A calculated table says how it was calculated" begin
    text(t) = repr("text/plain", t)
    base, mp = MT.table(3534), MT.table(3612)
    @test occursin("Name:
       Pri-2012 Male Retiree", text(base))
    @test !occursin("Calculation", text(base)) && !occursin("ource table", text(base))
    period = MT.improve(base, mp; year = 2025)
    @test occursin("Calculation:
       improved from 2012 to 2025 with scale SOA 3612
", text(period))
    @test occursin("Source table:
       Pri-2012 Male Retiree", text(period))
    @test occursin("ID of the source table:
       3534", text(period))
    # each step of a staged projection, the first one first
    @test occursin(
        "improved from 2012 to 2020 with scale SOA 3612
       improved from 2020 to 2025 with scale SOA 3612
",
        text(MT.improve(MT.improve(base, mp; year = 2020), mp; year = 2025))
    )
    @test occursin("cohort aged 65 in 2025, improved from 2012 with scale SOA 3612
", text(MT.cohort(base, mp; age = 65, year = 2025)))
    flat = MT.ImprovementScale(fill(0.01, 121); ages = 0:120)
    later = MT.cohort(MT.table(1118), flat; issue_age = 40, age = 45, year = 2025, base_year = 2001)
    @test occursin("cohort issued at 40 and aged 45 in 2025, improved from 2001 with a scale without a recorded source
", text(later))
    @test occursin("annual rates from survivor counts
", text(MT.lives_to_rates(MT.table(2759))))
end

@testset "Lookup errors print as sentences" begin
    message = sprint(showerror, @test_throws(ArgumentError, MT.rates(MT.table(1118); issue_age = 130)).value)
    @test message == "ArgumentError: SOA 1118 issue_age=130 outside supported labels 0:99"
    # indexing with a missing label or name is still a KeyError, as for other collections
    @test_throws KeyError MT.table(1701)[20]
    @test_throws KeyError MT.table(3142)[:widow]
end

@testset "A table set is a collection of its components" begin
    s = MT.table(3142)
    @test collect(s) == values(s) == [s[i] for i in 1:length(s)] == last.(pairs(s))
    @test [t for t in s] == [s[k] for k in keys(s)]
    @test first(s) == s[begin] == s[:employee] && s[end] == s[:disabled_retiree]
    @test !isempty(s) && eltype(s) == MT.ActuarialTable
    @test haskey(s, :employee) && !haskey(s, :widow)
    @test haskey(s, 3) && !haskey(s, 0) && !haskey(s, 4)
    @test get(s, :employee, nothing) == s[:employee] && get(s, :widow, nothing) === nothing
    @test get(() -> 0, s, 4) == 0
end

@testset "One-line printing" begin
    vbt, base, mp = MT.table(1118), MT.table(3534), MT.table(3612)
    @test string(vbt) == "SOA 1118 SelectUltimateTable death (1 year) issue_age 0:99 duration 1:25 attained_age 25:120"
    period = MT.improve(base, mp; year = 2025)
    @test string(period) == string(base) * ", improved from 2012 to 2025 with scale SOA 3612"
    @test string(MT.MortalityTable([0.1, 0.2])) == "UltimateTable death (1 year) attained_age 1:2"
    @test string(MT.table(3142)) == "TableSet SOA 3142 with 3 components"
    @test string(MT.tableinfo(vbt).source) == "SOA 1118 blocks 1, 2"
    @test string(MT.tableinfo(period).source) == "SOA 3534 block 1, improved from 2012 to 2025 with scale SOA 3612"
    raw = MT.rawtable(1118)
    @test string(raw) == "RawTable SOA 1118 with 2 blocks"
    @test repr("text/plain", raw) == string(raw) * "\n  RawBlock with labels 0:99 and 1:25\n  RawBlock with labels 25:120"
    for t in (vbt, base, period, mp, MT.table(1701), MT.table(353), MT.table(1531), raw, MT.tableinfo(vbt).source)
        @test !occursin('\n', string(t)) && length(string(t)) < 200
    end
end

@testset "Any integer is an SOA ID" begin
    for T in (Int32, UInt16, BigInt)
        @test MT.table(T(1118)) == MT.table(1118)
        @test MT.table(MT.MortalityTable, T(1118)) == MT.table(1118)
        @test MT.tableinfo(T(1118)) == MT.tableinfo(1118)
        @test string(MT.rawtable(T(1118))) == string(MT.rawtable(1118))
    end
    @test_throws ArgumentError MT.table(Int32(0))
end

@testset "Rates of an improved select table are inferred" begin
    # 1118 has rows with and without missing rates
    base, scale = MT.table(1118), MT.table(924)
    improved = MT.improve(base, scale; base_year = 2001, year = 2010)
    q = @inferred MT.rates(improved; issue_age = 40)
    @test all(q[a] ≈ r * (1 - scale[a])^9 for (a, r) in pairs(MT.rates(base; issue_age = 40)))
    @test eltype(improved.select) == eltype(base.select)
end

# SOA Research Institute, Mortality Improvement Scale MP-2021 (2021), pp. 18 and 36.
# https://www.soa.org/globalassets/assets/files/resources/experience-studies/2021/2021-mp-scale-report.pdf
@testset "MP-2021 published period rates and cohort expectations" begin
    # Table D.1, unloaded mortality. The female retiree age-50 rate is .00270 in 2012.
    base, scale = MT.table(3533), MT.table(3611)
    expected = [261, 258, 256, 253, 251, 249, 247, 246, 244, 243, 242]
    for (year, rate) in zip(2017:2027, expected)
        q = MT.improve(base, scale; year).ultimate[50]
        @test round(Int, 100000q) == rate
    end
    # Table 4.3, MP-2021 column. Switch from employee to retiree at 62.
    for (offset, published) in (
        (0, [63.46, 52.87, 42.35, 31.92, 22.22, 13.94, 7.48, 3.72]),
        (1, [60.06, 49.58, 39.24, 28.95, 19.59, 12.05, 6.28, 3.13]),
    )
        employee = MT.table(3565 + offset).ultimate
        retiree = MT.table(3567 + offset).ultimate
        rates = [x < 62 ? employee[x] : retiree[x] for x in 25:120]
        base = MT.MortalityTable(MT.UltimateMortality(rates; start_age = 25))
        for (age, expected_years) in zip(25:10:95, published)
            c = MT.cohort(base, MT.table(3611 + offset); age, year = 2021, base_year = 2012)
            @test round(MT.complete_life_expectancy(c.ultimate, age); digits = 2) == expected_years
        end
    end
end
