# file: ~/dev/julia/OrgParser/src/OrgParser.jl
module OrgParser

using Markdown
using CombinedParsers
using CombinedParsers.Regexp
using CombinedParserTools
import CombinedParserTools: Line, TokenPair

export ID
struct ID; id::String; end
ID(x::Number) = ID("$x")
Base.hash(x::ID, a...) = hash(x.id, a...)
import Base: (==)
(==)(x::ID, y::ID) = x.id == y.id
Base.show(io::IO, x::ID) = print(io,"id:",x.id)

include("parsers.jl")
import .Parsers: planning_parser, properties_parser, logbook_parser, header, body_parser
import .Parsers: OrgLine, orgtoken, tag, title_tags, Link, headline, paragraphs, line_parsers

export OrgEntry, OrgNode, parse_str

struct OrgEntry
    level::Int64
    prio::String
    todo::Union{Missing,Symbol}
    title::Any
    tags::Vector{Symbol}
    planning::Any
    properties::Any
    logbook::Any
    body::Any
end

OrgEntry(;level=0, prio="", todo=missing, title=[], tags=Symbol[], planning=[], properties=[], logbook=[], body=[], kw...) =
             OrgEntry(level, prio, todo, (title isa AbstractVector) ? copy(title) : title, copy(tags), copy(planning),
                      vcat(properties, Pair{Symbol,String}[filter(k->!ismissing(k.second),kw)...]), copy(logbook),
                      (body isa AbstractVector) ? copy(body) : body)

struct OrgNode
    entry::OrgEntry
    children::Vector{OrgNode}
end
Base.getindex(node::OrgNode, i::Int) = node.children[i]
Base.lastindex(node::OrgNode) = lastindex(node.children)
Base.length(node::OrgNode) = length(node.children)
Base.iterate(node::OrgNode, state...) = iterate(node.children, state...)

export extract_text, debug_org_tree
function debug_org_tree(node::OrgNode, indent::Int=0)
    prefix = "  "^indent * (indent > 0 ? "├─ " : "🟢 ")
    kw = ismissing(node.entry.todo) ? "" : "[$(node.entry.todo)] "
    title = node.entry.title isa AbstractString ? node.entry.title : "ComplexTitle"
    println(prefix * kw * title * " (Level: $(node.entry.level), Props: $(length(node.entry.properties)))")
    for child in node.children; debug_org_tree(child, indent + 1); end
end

import CombinedParserTools: Node

function extract_token(t)
    if t isa Link
        return isempty(t.description) ? "[[$(t.link)]]" : "[[$(t.link)][$(t.description)]]"
    elseif t isa TokenPair
        if t.key in (:bold, :italics, :code, :verbatim, :strike, :underline)
            marker = Dict(:bold => "*", :italics => "/", :code => "=", :verbatim => "~", :strike => "+", :underline => "_")[t.key]
            return marker * extract_text(t.value) * marker
        else
            return extract_text(t.value)
        end
    elseif t isa Node
        if t.name == :drawer && !isempty(t.attributes)
            drawer_name = value(t.attributes[1])
            content = extract_text(t.children)
            return ":$(drawer_name):\n$(content)\n:END:"
        elseif startswith(string(t.name), "dynamic_")
            dyn_name = replace(string(t.name), r"^dynamic_" => "")
            attr_val = isempty(t.attributes) ? "" : strip(string(t.attributes[1]))
            attr = isempty(attr_val) ? "" : " " * attr_val
            content = extract_text(t.children)
            return "#+BEGIN: $(dyn_name)$(attr)\n$(content)\n#+END:"
        elseif t.name in (:bold, :italics, :code, :verbatim, :strike, :underline)
            marker = Dict(:bold => "*", :italics => "/", :code => "=", :verbatim => "~", :strike => "+", :underline => "_")[t.name]
            return marker * extract_text(t.children) * marker
        else
            attr_val = isempty(t.attributes) ? "" : strip(string(t.attributes[1]))
            attr = isempty(attr_val) ? "" : " " * attr_val
            content = extract_text(t.children)
            return "#+BEGIN_$(t.name)$(attr)\n$(content)\n#+END_$(t.name)"
        end
    elseif hasproperty(t, :value)
        return string(t.value)
    elseif hasproperty(t, :string)
        return string(t.string)
    end
    return string(t)
end

function extract_line(line)
    if hasproperty(line, :prefix) && hasproperty(line, :tokens)
        prefix_str = join(extract_token(p) for p in line.prefix)
        tokens_str = join(extract_token(t) for t in line.tokens)
        return prefix_str * tokens_str
    end
    return string(line)
end

function extract_text(body)::String
    body isa AbstractString && return strip(body)
    buf = IOBuffer()
    if body isa AbstractArray
        for par in body
            if par isa AbstractArray
                for line in par; println(buf, extract_line(line)); end
            elseif hasproperty(par, :prefix) && hasproperty(par, :tokens)
                println(buf, extract_line(par))
            else
                print(buf, extract_token(par))
            end
        end
    else
        print(buf, extract_token(body))
    end
    return strip(String(take!(buf)))
end

export PROPERTY_ORDER, write_properties
const PROPERTY_ORDER = [:STATUS, :CREATED_AT, :CREATED_BY, :LAST_UPDATED, :SLUG, :TASK, :TASK_ID, :RUN_ID, :BRANCH, :TARGET_BRANCH, :AGENT_MODEL, :PT_TYPE, :AGENT_NAME, :PERSONA, :MECHANIC, :AUDIENCE, :AGENT]

function write_properties(io::IO, properties)
    println(io, ":PROPERTIES:")
    props_dict = Dict{Symbol, Any}()
    if properties isa AbstractDict; merge!(props_dict, properties)
    else; for kv in properties; (kv isa Pair) && (props_dict[kv.first] = kv.second); end; end
    for k in PROPERTY_ORDER
        if haskey(props_dict, k); println(io, ":$k: $(props_dict[k])"); delete!(props_dict, k); end
    end
    for k in sort(collect(keys(props_dict))); println(io, ":$(uppercase(string(k))): $(props_dict[k])"); end
    println(io, ":END:")
end

function Base.show(io::IO, ::MIME"text/org", node::OrgNode)
    (node.entry.level > 0) && show(io, MIME("text/org"), node.entry)
    for child in node.children; show(io, MIME("text/org"), child); end
end

function Base.show(io::IO, ::MIME"text/org", entry::OrgEntry)
    if entry.level > 0
        print(io, repeat('*', entry.level), " ")
        if !ismissing(entry.todo) && !isnothing(entry.todo) && string(entry.todo) != ""; print(io, entry.todo, " "); end
        if entry.title isa AbstractString; print(io, entry.title)
        elseif entry.title isa AbstractArray; print(io, join([hasproperty(t, :value) ? string(t.value) : string(t) for t in entry.title]))
        else print(io, string(entry.title)); end
        
        (!isempty(entry.tags)) && print(io, " :", join(entry.tags, ":"), ":")
        println(io)
    end
    (!isempty(entry.properties)) && write_properties(io, entry.properties)
        
    body_str = extract_text(entry.body)
    (!isempty(body_str)) && println(io, body_str)
end

function org(todo=!re"[A-Z_]+", content=orgtoken())
    todo_p = todo isa AbstractArray ? !Either(todo) : todo
    line = line_parsers(content)
    body_p = Repeat(paragraphs, line)
    map(Sequence(:headline => headline(todo_p, content), :planning => Repeat(planning_parser), :properties => Optional(properties_parser; default=[]), :logbook => Optional(logbook_parser; default=[]), :body => body_p)) do v
        h = v.headline
        OrgEntry(level=h.level, prio=h.prio, todo=h.todo, title=h.title, tags=h.tags, planning=v.planning, properties=v.properties, logbook=v.logbook, body=v.body)
    end
end

# ∇ FIX: Prevent double-Repeat() nesting which caused Vector{Vector{AbstractToken}}
const STATIC_DOC_PARSER_FAST = Sequence(:header => header, :body => Repeat(org(!re"[A-Z_]+", Parsers.simple_content_parser())))
const STATIC_DOC_PARSER_DEEP = Sequence(:header => header, :body => Repeat(org(!re"[A-Z_]+", orgtoken())))

export get_raw_parser
get_raw_parser(; fast::Bool=true) = fast ? STATIC_DOC_PARSER_FAST : STATIC_DOC_PARSER_DEEP

export orgparser, fast_orgparser

function orgparser(; todo_keywords=String["TODO", "DONE", "PENDING", "ACTIVE", "COMPLETED", "FAILED"], fast::Bool=true)
    return function(text::String)
        parser = get_raw_parser(; fast=fast)
        parsed_doc = parser(text)
        head = parsed_doc.header
        
        todo_allowlist = String[]
        if haskey(head, :todo_keywords)
            for tk in head[:todo_keywords]
                append!(todo_allowlist, replace.(tk.todo, r"\(.*\)$" => ""))
                append!(todo_allowlist, replace.(tk.done, r"\(.*\)$" => ""))
            end
        else
            todo_allowlist = copy(todo_keywords)
        end
            
        props = copy(get(head, :properties, Pair{Symbol,String}[]))
        tt = title_tags(_getindex(props, :TITLE, ""))
        _delete!(props, :TITLE)
        kw = _getindex(props, :KEYWORD, missing)
        _delete!(props, :KEYWORD)

        root_entry = OrgEntry(
            level=0, todo=ismissing(kw) ? missing : Symbol(kw),
            title=tt.title, tags=tt.tags,
            planning=get(head, :planning, []), properties=props,
            body=paragraphs(get(head, :line, []))
        )
        
        root = OrgNode(root_entry, OrgNode[])
        stack = [(0, root)]

        for o in parsed_doc.body
            if !ismissing(o.todo) && string(o.todo) in todo_allowlist
                valid_todo = o.todo
                final_title = o.title
            elseif !ismissing(o.todo)
                valid_todo = missing
                prefix = string(o.todo)
                if o.title isa AbstractString; final_title = isempty(o.title) ? prefix : prefix * " " * o.title
                elseif o.title isa AbstractArray; final_title = vcat([prefix * " "], o.title)
                else; final_title = prefix * " " * string(o.title); end
            else
                valid_todo = missing
                final_title = o.title
            end
            
            clean_entry = OrgEntry(
                level=o.level, prio=o.prio, todo=valid_todo, title=final_title, tags=o.tags, 
                planning=o.planning, properties=o.properties, logbook=o.logbook, body=o.body
            )
            
            lvl = clean_entry.level
            node = OrgNode(clean_entry, OrgNode[])
            
            while !isempty(stack) && stack[end][1] >= lvl; pop!(stack); end
            
            parent = isempty(stack) ? root : stack[end][2]
            push!(parent.children, node)
            push!(stack, (lvl, node))
        end
        return root
    end
end

fast_orgparser(; kw...) = orgparser(; fast=true, kw...)
parse_str(x::String; a...) = orgparser(; a...)(x)
read(x::String; a...) = parse_str(Base.read(x, String); a...)

include("properties.jl")

export substitute
function substitute(x::OrgNode, dkw)
    OrgNode(substitute(x.entry, dkw), [substitute(c, dkw) for c in x.children])
end
function substitute(x::OrgEntry, kw::Dict)
    todo = pop!(kw, :todo, x.todo)
    OrgEntry(x.level, x.prio, todo, substitute(x.title, kw), substitute(x.tags, kw), 
             x.planning, x.properties, x.logbook, substitute(x.body, kw))
end
function substitute(::Missing, a...); missing; end
function substitute(x::Symbol, kw); haskey(kw,x) ? Symbol(kw[x]) : x; end
function substitute(x::Vector, kw); eltype(x)[ substitute(e, kw) for e in x ]; end
function substitute(x::Link{String,String}, kw); k = Symbol(variable(x)); haskey(kw,k) ? Link(variable(x), kw[k]) : x; end
function substitute(x::TokenPair, kw::Dict); haskey(kw,x.key) ? TokenPair(x.key, substitute(x.value, kw[x.key])) : x; end
function substitute(x::Token, kw); haskey(kw,variable(x)) ? Token(variable(x), kw[variable(x)]) : x; end
substitute(x::NamedString, kw) = x
substitute(x::LinePrefix, kw) = LinePrefix(substitute(x.prefix,kw))

export sanitize_and_warn

export sanitize_and_warn
function sanitize_and_warn(text::String)
    # ∇ FIX: Organic Error Recovery implemented in parser combinators.
    # The sanitizer now strictly serves as a fast-pass logger for human overrides.
    lines = split(text, "\n")
    for (i, line) in enumerate(lines)
        if occursin(r"^[ \t]*:[ \t]+", line)
            @info "Human inline comment extracted safely at line $i: $(strip(line))"
        end
    end
    return text
end

export to_markdown

function org_inline_to_md(t)
    if t isa Node
        if t.name == :bold; return Markdown.Bold(org_inline_to_md_vec(t.children))
        elseif t.name == :italics; return Markdown.Italic(org_inline_to_md_vec(t.children))
        elseif t.name == :code || t.name == :verbatim; return Markdown.Code(extract_text(t.children))
        elseif t.name == :strike || t.name == :underline; return Markdown.Bold(org_inline_to_md_vec(t.children))
        else; return extract_token(t); end
    elseif t isa TokenPair
        if t.key == :bold; return Markdown.Bold(org_inline_to_md_vec(t.value))
        elseif t.key == :italics; return Markdown.Italic(org_inline_to_md_vec(t.value))
        elseif t.key == :code || t.key == :verbatim; return Markdown.Code(extract_text(t.value))
        elseif t.key == :strike || t.key == :underline; return Markdown.Bold(org_inline_to_md_vec(t.value))
        else; return extract_text(t.value); end
    elseif t isa Link
        desc = isempty(t.description) ? t.link : t.description
        return Markdown.Link(Any[desc], t.link)
    elseif hasproperty(t, :value); return string(t.value)
    elseif hasproperty(t, :string); return string(t.string)
    end
    return string(t)
end

function org_inline_to_md_vec(args)
    args isa AbstractVector ? Any[org_inline_to_md(a) for a in args] : Any[org_inline_to_md(args)]
end

function org_body_to_md_blocks(body)
    blocks = Any[]
    body isa AbstractArray || return Any[Markdown.Paragraph(Any[extract_text(body)])]
    
    for par in body
        par isa AbstractArray || begin; push!(blocks, Markdown.Paragraph(Any[extract_text(par)])); continue; end
        
        inline_els = Any[]
        
        for line in par
            is_block = false
            if hasproperty(line, :tokens) && !isempty(line.tokens)
                t1 = line.tokens[1]
                if t1 isa Node && !(t1.name in (:bold, :italics, :code, :verbatim, :strike, :underline))
                    is_block = true
                    
                    if !isempty(inline_els)
                        !isempty(inline_els) && inline_els[end] == "\n" && pop!(inline_els)
                        push!(blocks, Markdown.Paragraph(copy(inline_els)))
                        empty!(inline_els)
                    end
                    
                    if t1.name == :SRC || t1.name == :src
                        lang = isempty(t1.attributes) ? "text" : strip(string(t1.attributes[1]))
                        code = extract_text(t1.children)
                        push!(blocks, Markdown.Code(lang, code))
                    elseif t1.name == :QUOTE || t1.name == :quote
                        push!(blocks, Markdown.BlockQuote(Any[Markdown.Paragraph(Any[extract_text(t1.children)])]))
                    else
                        push!(blocks, Markdown.Code("org", extract_token(t1)))
                    end
                end
            end
            
            if !is_block
                if hasproperty(line, :prefix) && !isempty(line.prefix) && line.prefix[1].name == :list
                    push!(inline_els, extract_token(line.prefix[1]))
                end
                if hasproperty(line, :tokens)
                    for t in line.tokens
                        el = org_inline_to_md(t)
                        if !isempty(inline_els) && el isa String && inline_els[end] isa String
                            inline_els[end] *= el
                        else
                            push!(inline_els, el)
                        end
                    end
                end
                push!(inline_els, "\n")
            end
        end
        
        if !isempty(inline_els)
            !isempty(inline_els) && inline_els[end] == "\n" && pop!(inline_els)
            push!(blocks, Markdown.Paragraph(inline_els))
        end
    end
    return blocks
end

function to_markdown(node::OrgNode; nested=true)
    elements = Any[]
    if node.entry.level > 0
        t_str = extract_text(node.entry.title)
        todo_str = ismissing(node.entry.todo) ? "" : "**$(node.entry.todo)** "
        tags_str = isempty(node.entry.tags) ? "" : " `:" * join(node.entry.tags, ":") * ":`"
        push!(elements, Markdown.Header{min(6, node.entry.level)}(Any["$(todo_str)$(t_str)$(tags_str)"]))
    end
    if !isempty(node.entry.properties)
        push!(elements, Markdown.Code("org-properties", strip(sprint(write_properties, node.entry.properties))))
    end
    append!(elements, org_body_to_md_blocks(node.entry.body))
    
    if nested
        for child in node.children; append!(elements, to_markdown(child; nested=true).content); end
    end
    return Markdown.MD(elements)
end

Base.show(io::IO, ::MIME"text/markdown", node::OrgNode) = show(io, MIME("text/markdown"), to_markdown(node))
Base.show(io::IO, ::MIME"text/plain", node::OrgNode) = show(io, MIME("text/plain"), to_markdown(node))

end # module
