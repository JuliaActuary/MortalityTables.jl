

function open_and_read(path)
    bytes = read(path)
    if bytes[1:3] == [0xef, 0xbb, 0xbf]
        # Why skip the first three bytes of the response?

        # From https://docs.python.org/3/library/codecs.html
        # To increase the reliability with which a UTF-8 encoding can be detected,
        # Microsoft invented a variant of UTF-8 (that Python 2.5 calls "utf-8-sig")
        # for its Notepad program: Before any of the Unicode characters is written
        # to the file, a UTF-8 encoded BOM (which looks like this as a byte sequence:
        # 0xef, 0xbb, 0xbf) is written.
        return String(bytes[4:end])
    else
        return String(bytes)
    end
end

### XTbML node helpers

_by_tag(node, name) = filter(e -> XML.tag(e) == name, XML.elements(node))
_child(node, name) = only(_by_tag(node, name))

# Text of an element's Text/CData children. Attributes are allowed, so
# `<ContentType tc="85">CSO/CET</ContentType>` works; XML.jl's `simple_value`
# rejects elements with attributes. The `replace` is XML 1.0 §2.11 line-end
# normalization, which libxml2 used to do for us and XML.jl 0.4.6 does not yet
# (merged upstream in JuliaData/XML.jl #133 and #136, not yet released).
_content(e) = replace(
    join(XML.value(c) for c in XML.children(e) if XML.nodetype(c) in (XML.Text, XML.CData)),
    "\r\n" => "\n", "\r" => "\n")

# Metadata field: `nothing` when absent, "" when present but empty.
_text(parent, name) = (es = _by_tag(parent, name); isempty(es) ? nothing : _content(first(es)))

# A rate cell: `<Y t="3">0.00260</Y>` is a rate; an empty or blank `<Y t="3"></Y>` is `missing`.
function _rate(y)
    s = strip(_content(y))
    return isempty(s) ? missing : parse(Float64, s)
end

function _content_classification(root, path)
    md = _child(root, "ContentClassification")
    field(name) = _metadata_text(_text(md, name))
    return TableMetaData(
        name = field("TableName"),
        id = field("TableIdentity"),
        provider = field("ProviderName"),
        reference = field("TableReference"),
        content_type = field("ContentType"),
        description = field("TableDescription"),
        comments = field("Comments"),
        source_path = path,
    )
end

struct RawAxis
    id::String
    name::String
    scale_type::Union{Nothing,String}
    scale_code::Union{Nothing,Int}
    declared_min::Union{Nothing,String}
    declared_max::Union{Nothing,String}
    increment::Union{Nothing,String}
end
struct RawBlock{A,L}
    values::A
    labels::L
    definitions::Vector{RawAxis}
    description::Union{Nothing,String}
    scaling_factor::Union{Nothing,Float64}
end
struct RawTable
    metadata::TableMetaData
    content_code::Union{Nothing,Int}
    blocks::Vector{RawBlock}
end

_optional(T,x) = isnothing(x) ? nothing : parse(T,x)
_attr(n,k) = !isnothing(XML.attributes(n)) && haskey(XML.attributes(n),k) ? n[k] : nothing
function _definition(a)
    st = _by_tag(a,"ScaleType")
    RawAxis(something(_attr(a,"id"),""),something(_text(a,"AxisName"),""),
        _text(a,"ScaleType"),isempty(st) ? nothing : _optional(Int,_attr(first(st),"tc")),
        _text(a,"MinScaleValue"),_text(a,"MaxScaleValue"),_text(a,"Increment"))
end

function _compact(pairs::Vector{Pair{NTuple{N,Int},Union{Float64,Missing}}},context) where N
    isempty(pairs) && throw(ArgumentError("$context has no cells"))
    labels = ntuple(i -> sort!(unique!([p.first[i] for p in pairs])),N)
    count = foldl(Base.checked_mul, length.(labels); init=1)
    count==length(pairs) || throw(ArgumentError("$context has duplicate or absent cells"))
    dims = length.(labels)
    vals = Array{Union{Float64,Missing}}(undef,dims)
    seen = falses(dims)
    for (c,v) in pairs
        I = ntuple(j->searchsortedfirst(labels[j],c[j]),N)
        seen[I...] && throw(ArgumentError("$context repeats $c"))
        seen[I...] = true
        vals[I...] = v
    end
    vals, map(_labels,labels)
end
function _rawblock(t,context)
    meta = _child(t,"MetaData")
    rows = _by_tag(_child(t,"Values"),"Axis")
    if length(rows)==1 && isempty(_by_tag(first(rows),"Axis"))
        outer = first(rows)
        ps = Pair{NTuple{1,Int},Union{Float64,Missing}}[]
        for y in _by_tag(outer,"Y")
            push!(ps,(parse(Int,y["t"]),)=>_rate(y))
        end
    else
        ps = Pair{NTuple{2,Int},Union{Float64,Missing}}[]
        for row in rows
            x = parse(Int,row["t"])
            for y in _by_tag(_child(row,"Axis"),"Y")
                push!(ps,(x,parse(Int,y["t"]))=>_rate(y))
            end
        end
    end
    values,labels = _compact(ps,context)
    RawBlock(values,labels,_definition.(_by_tag(meta,"AxisDef")),_text(meta,"TableDescription"),
             _optional(Float64,_text(meta,"ScalingFactor")))
end

function _parse_raw(str,path)
    root = _child(XML.parse(str, XML.Node),"XTbML")
    cc = _child(root,"ContentClassification")
    types = _by_tag(cc,"ContentType")
    code = isempty(types) ? nothing : _optional(Int,_attr(first(types),"tc"))
    blocks = RawBlock[_rawblock(t,"$path block $i") for (i,t) in enumerate(_by_tag(root,"Table"))]
    isempty(blocks) && throw(ArgumentError("no tables in $path"))
    RawTable(_content_classification(root,path),code,blocks)
end
rawtable(path::AbstractString) = _parse_raw(open_and_read(path),path)

