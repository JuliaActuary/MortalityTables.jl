module MortalityTablesCSVExt

using MortalityTables, CSV
import MortalityTables: MortalityTable, TableMetaData

"""
    MortalityTable(file::CSV.File)

Read a mortality table from a CSV file in the SOA's layout. Load CSV.jl first and open the
file with `header=false`, because its column labels come after several rows of metadata.

The file must hold ultimate rates at consecutive ages, or select rates by issue age and
duration followed by ultimate rates. Any other layout raises an `ArgumentError`. Read such
a file with `MortalityTables.rawtable(file)` and choose the blocks yourself.

# Examples

```julia-repl
julia> using MortalityTables, CSV

julia> t = MortalityTable(CSV.File("path/to/table.csv"; header=false));

julia> t.metadata.name
"2015 VBT Female Non-Smoker RR50 ALB"
```
"""
MortalityTable(file::CSV.File) = MortalityTable(MortalityTables.rawtable(file))

function MortalityTables.rawtable(file::CSV.File)
    headers = findall(row -> isequal(row[1], "Row\\Column"), file)
    isempty(headers) && throw(ArgumentError("CSV has no table headers"))
    metadata = _metadata(file)
    source = "CSV table $(something(metadata.name, "(unnamed)"))"
    return MortalityTables.RawTable(metadata, nothing, MortalityTables.RawBlock[_block(file, r, source) for r in headers])
end

# The rows before the first table, which starts at its "Table #" row or, in a file without one, at
# its "Row\Column" header. The tables' own rows (such as each table's "Table Description:") would
# otherwise overwrite the file's.
function _metadata(file)
    rows = Iterators.takewhile(r -> !(ismissing(r[1]) || startswith(r[1], "Table #") || r[1] == "Row\\Column"), file)
    text = Dict(row[1] => row[2] for row in rows)
    field(label) = MortalityTables._metadata_text(get(text, label, nothing))
    return TableMetaData(
        name = field("Table Name:"),
        id = field("Table Identity:"),
        provider = field("Provider Name:"),
        reference = field("Table Reference:"),
        content_type = field("Content Type:"),
        description = field("Table Description:"),
        comments = field("Comments:"),
    )
end

# One block of rates: ages in the first column and, when the header labels several columns, durations.
function _block(file, header, source)
    below = (header + 1):length(file)
    stop = findfirst(r -> ismissing(file[r][1]) || startswith(string(file[r][1]), r"Table|Row"), below)
    rows = isnothing(stop) ? below : below[1:(stop - 1)]
    labelled = [c for c in 2:length(file[header]) if !ismissing(file[header][c])]
    all(ismissing(file[r][c]) for r in rows, c in setdiff(2:length(file[header]), labelled)) ||
        throw(ArgumentError("$source has rates in a column without a label"))
    cell(r, c) = ismissing(file[r][c]) ? missing : parsemaybe(Float64, file[r][c])
    age(r) = parsemaybe(Int, file[r][1])
    pairs = if length(labelled) == 1
        Pair{NTuple{1, Int}, Union{Float64, Missing}}[(age(r),) => cell(r, only(labelled)) for r in rows]
    else
        Pair{NTuple{2, Int}, Union{Float64, Missing}}[
            (age(r), parsemaybe(Int, file[header][c])) => cell(r, c) for r in rows for c in labelled
        ]
    end
    values, labels = MortalityTables._compact(pairs, source)
    return MortalityTables.RawBlock(values, labels, MortalityTables.RawAxis[], nothing, nothing)
end

# because of the poor standardization of the CSV formatted tables from mort.SOA.org,
# sometimes the value comes through as a string, sometimes as a number when CSV.jl parses it
# (a numeric column makes the header's duration labels floats, such as `4.0`)
parsemaybe(t,x) = typeof(x) <: AbstractString ? parse(t,x) : convert(t,x)

end # module
