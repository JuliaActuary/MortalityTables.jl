tbl_dir_test = joinpath(pkgdir(MortalityTables), "test", "data", "CSV")

@testset "CSV blocks go through the raw table" begin
    file(text) = CSV.File(IOBuffer(text); header = false, silencewarnings = true)
    read_csv(text) = MortalityTable(file(text))
    ult = join(("$a,0.$(a - 20),," for a in 40:46), "\n")

    # labels, not positions, place the rates; an interior blank stays missing at its own age
    t = read_csv("Table Name:,probe,,\nRow\\Column,3,1,2\n41,0.3,0.1,\n40,0.03,0.01,0.02\n\nTable # ,2,,\nRow\\Column,1,,\n$ult\n")
    @test isequal(t.select[41][41:45], [0.1, missing, 0.3, 0.24, 0.25])
    @test t.select[40][40:43] == [0.01, 0.02, 0.03, 0.23]

    # skipped ages or durations, repeated labels and a third block are refused, as for XTbML
    @test_throws "consecutive" read_csv("Table Name:,gap\nRow\\Column,Rate\n60,0.1\n62,0.3\n")
    @test_throws "exact issue ages" read_csv("Table Name:,gap,,\nRow\\Column,1,2,4\n40,0.1,0.2,0.4\n\nTable # ,2,,\nRow\\Column,1,,\n$ult\n")
    @test_throws "duplicate" read_csv("Table Name:,twice\nRow\\Column,Rate\n60,0.1\n60,0.3\n")
    @test_throws "3 blocks" read_csv("Table Name:,three\n\nRow\\Column,Rate\n60,0.1\n\nRow\\Column,Rate\n60,0.2\n\nRow\\Column,Rate\n60,0.3\n")

    # two sets of rates by duration, as in the persistency studies, are not one select table
    two_sets = "Table Name:,lapses\nRow\\Column,Rate\n1,0.12\n2,0.10\n\nRow\\Column,Rate\n1,0.09\n2,0.07\n"
    @test_throws "exact issue ages" read_csv(two_sets)
    @test [b.values for b in MortalityTables.rawtable(file(two_sets)).blocks] == [[0.12, 0.10], [0.09, 0.07]]

    # several labelled columns are not ultimate rates, and a rate under a blank header is refused
    @test_throws ArgumentError read_csv("Table Name:,two columns,\nRow\\Column,1,2\n60,0.01,0.90\n61,0.02,0.80\n")
    @test MortalityTables.rawtable(file("Table Name:,late,\nRow\\Column,,2\n60,,0.25\n")).blocks[1].values == [0.25]
    @test_throws "without a label" MortalityTables.rawtable(file("Table Name:,stray,\nRow\\Column,,2\n60,0.5,0.25\n"))
end

@testset "CSV equality" begin
    @testset "CSV and XTbML equality: $id" for id in [17,428,1152,3302]
        xtbml = MortalityTables.table(id)
        csv = MortalityTable(CSV.File(joinpath(tbl_dir_test, "t$id.csv"), header=false, silencewarnings=true))
        
        @test xtbml.ultimate == csv.ultimate
        if typeof(xtbml) <: MortalityTables.SelectUltimateTable
            for issue_age in eachindex(xtbml.select)
                @test xtbml.select[issue_age] == csv.select[issue_age]
            end
        end

        # the metadata is the file's (not a later table block's), stripped as in XTbML
        for f in (:id, :provider, :content_type)
            @test getfield(csv.metadata, f) == getfield(xtbml.metadata, f)
        end
        if id == 17
            # t17.csv is CP-1252 encoded, so its en dash is the byte 0x96 rather than UTF-8 "–"
            @test csv.metadata.name == replace(xtbml.metadata.name, "–" => "\x96")
            @test csv.metadata.description == replace(xtbml.metadata.description, "–" => "\x96")
        else
            @test csv.metadata.name == xtbml.metadata.name
            @test csv.metadata.description == xtbml.metadata.description
        end
    end
end

@testset "CSV metadata" begin
    read_csv(text) = MortalityTable(CSV.File(IOBuffer(text); header = false, silencewarnings = true))
    # the metadata rows end at the first table, so the table's own description does not replace
    # the file's; a blank value is "" (as for an empty XTbML element), and values are stripped
    mt = read_csv("""
    Table Name:, padded name ,
    Table Description:,the file's table,
    Comments:,,

    Table # ,1,
    Table Description:,the block's table,
    Row\\Column,Rate,
    60,0.1,
    61,0.2,
    ,a note after the rates,
    """)
    @test mt.metadata.name == "padded name"
    @test mt.metadata.description == "the file's table"
    @test mt.metadata.comments == ""
    @test mt.metadata.provider === nothing
    # a row with a blank first cell ends the block of rates
    @test mt.ultimate == UltimateMortality([0.1, 0.2], start_age = 60)
end
@testset "Uninterpreted CSV" begin
    csv = CSV.File(IOBuffer("""
    Table Name:,external
    Table Identity:,3142

    Row\\Column,Rate
    40,0.1
    41,
    42,0.3
    """); header=false, silencewarnings=true)
    raw = MortalityTables.rawtable(csv)
    @test isequal(only(raw.blocks).values, [0.1, missing, 0.3])
    t = MortalityTable(raw)
    @test MortalityTables.tableinfo(t).source === nothing
    @test ismissing(t.ultimate[41])
end
