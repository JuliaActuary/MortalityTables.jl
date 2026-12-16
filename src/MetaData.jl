"""
    TableMetaData(; name, id, provider, reference, content_type, description,
                    comments, source_path, info)

Keep the source description on a table. Every field is optional and defaults to
`nothing`. The first eight fields hold text. `info` holds the interpretation of
one component. Use `MortalityTables.tableinfo(t)` to include the defaults for
a hand-built mortality table. For a set, select a component first.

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
    info::Union{Nothing,TableInfo} = nothing
end
TableMetaData(args::Vararg{Any,8}) = TableMetaData(args...,nothing)
_withinfo(md,info) = TableMetaData(; _fields(md)..., info)
Base.:(==)(a::TableMetaData,b::TableMetaData) = isequal(_fields(a),_fields(b))
Base.hash(md::TableMetaData,h::UInt) = hash(_fields(md),h)


# A metadata value as a table file gives it (XTbML and CSV alike): `nothing` when the file has no
# such field, otherwise its text without surrounding whitespace, "" when the field is blank (an
# empty XTbML element, or a `missing` CSV cell).
_metadata_text(::Nothing) = nothing
_metadata_text(value) = String(strip(coalesce(value, "")))