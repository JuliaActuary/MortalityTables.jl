"""
    TableMetaData(; name, id, provider, reference, content_type, description,
                    comments, source_path)

The text that describes a table's source. Every field is optional and defaults to
`nothing`. Use `MortalityTables.tableinfo(t)` for what the numbers mean.

A local file can have the same `id` as a bundled table. This field alone does
not establish a source or apply the catalogue's interpretation.
"""
Base.@kwdef struct TableMetaData    
    name::Union{Nothing,String} = nothing
    id::Union{Nothing,String} = nothing
    provider::Union{Nothing,String} = nothing
    reference::Union{Nothing,String} = nothing
    content_type::Union{Nothing,String} = nothing
    description::Union{Nothing,String} = nothing
    comments::Union{Nothing,String} = nothing
    source_path::Union{Nothing,String} = nothing
end
Base.:(==)(a::TableMetaData,b::TableMetaData) = isequal(_fields(a),_fields(b))
Base.hash(md::TableMetaData,h::UInt) = hash(_fields(md),h)


# A metadata value as a table file gives it (XTbML and CSV alike): `nothing` when the file has no
# such field, otherwise its text without surrounding whitespace, "" when the field is blank (an
# empty XTbML element, or a `missing` CSV cell).
_metadata_text(::Nothing) = nothing
_metadata_text(value) = String(strip(coalesce(value, "")))