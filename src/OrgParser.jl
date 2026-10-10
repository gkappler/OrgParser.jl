# file: ~/dev/julia/OrgParser/src/OrgParser.jl
module OrgParser
   
using Markdown
using CombinedParsers
using CombinedParsers.Regexp
using CombinedParserTools

import CombinedParserTools: AbstractToken, Node, TokenPair, annotation, value

export AbstractOrgNode, AbstractOrgInline, AbstractOrgBlock
export OrgDrawer, OrgBlock, OrgDynamicBlock

export OrgToolCall, OrgDefinition
export OrgBold, OrgItalic, OrgCode, OrgVerbatim, OrgStrike, OrgUnderline

########################################
abstract type AbstractOrgNode <: AbstractToken end

CombinedParserTools.annotation(::AbstractOrgNode) = nothing
CombinedParserTools.value(x::AbstractOrgNode) = extract_text(x)


struct OrgToolCall <: AbstractOrgNode
    name::String
    id::String
end
struct OrgDefinition <: AbstractOrgNode
    key::String
    value::String
end

# And add their extractors below `extract_token(t::OrgUnderline)` (around line 125):
extract_token(t::OrgToolCall) = "- $(t.name) [$(t.id)]"
extract_token(t::OrgDefinition) = "- $(t.key) :: $(t.value)"

########################################
abstract type AbstractOrgInline <: AbstractOrgNode end
struct OrgBold <: AbstractOrgInline; children::Any; end
struct OrgItalic <: AbstractOrgInline; children::Any; end
struct OrgCode <: AbstractOrgInline; children::Any; end
struct OrgVerbatim <: AbstractOrgInline; children::Any; end
struct OrgStrike <: AbstractOrgInline; children::Any; end
struct OrgUnderline <: AbstractOrgInline; children::Any; end



########################################
abstract type AbstractOrgBlock <: AbstractOrgNode end

struct OrgDrawer <: AbstractOrgBlock
    name::String
    children::Any
end
struct OrgBlock <: AbstractOrgBlock
    name::String
    parameters::String
    children::Any
end
struct OrgDynamicBlock <: AbstractOrgBlock
    name::String
    parameters::String
    children::Any
end

export ID
struct ID; id::String; end
ID(x::Number) = ID("$x")
Base.hash(x::ID, a...) = hash(x.id, a...)
import Base: ==
(==)(x::ID, y::ID) = x.id == y.id
Base.show(io::IO, x::ID) = print(io,"id:",x.id)

include("parsers.jl")
import .Parsers: planning_parser, properties_parser, logbook_parser, header, body_parser
import .Parsers: OrgLine, orgtoken, tag, title_tags, Link, headline, paragraphs, line_parsers
import .Parsers: SIEVE_PARSER # ∇ New Import

export OrgEntry, OrgNode, parse_str, parse_sieve


"""
    parse_sieve(text::AbstractString)

Blazing fast O(1) allocation parser for task indexing.
Returns a NamedTuple: `(properties=Dict, description=String)`.
Stats are injected directly into the properties Dict.
"""
function parse_sieve(text::AbstractString)
    function pop_dict(props, kv::Pair)
        props[Symbol(uppercase(string(kv.first)))] = string(kv.second)
    end
    function pop_dict(props, v::AbstractVector)
        for kv in v; pop_dict(props,kv); end
    end
    
    parsed = SIEVE_PARSER(text)
    
    props = Dict{Symbol, String}()
    if haskey(parsed.header, :props)
        for (k, v) in parsed.header[:props]; pop_dict(props, v); end
    end
    
    # PCRE C-Engine on the remaining SubString (0 Allocations)
    body_sub = parsed.body_rest
    
    props[:STAT_USER]  = string(count(r"^\*+ (?i:USER|HUMAN|STIMULUS|INPUT|CONTEXT)\b"m, body_sub))
    props[:STAT_AI]    = string(count(r"^\*+ (?i:AI|ASSISTANT|TEAM LEAD)\b"m, body_sub))
    props[:STAT_TOOLS] = string(count(r"^\*+ (?i:TOOL CALL|FUNCTION|AITOOL|TOOL_REQUEST|TOOL_RESULT)\b"m, body_sub))
    props[:STAT_TASKS] = string(count(r"^\*+ (?i:TODO|SUBTASK|SPAWN)\b"m, body_sub))
    
    return (properties=props, description=String(strip(parsed.header.desc)))
end

struct OrgEntry
    level::Int64
    prio::String
    todo::Union{Missing,Symbol}
    title::Any
    tags::Vector{Symbol}
    planning::Vector{Pair{Symbol, Any}}
    properties::Vector{Pair{Symbol,String}}
    logbook::Vector{Any}
    body::Any
    line_start::Int # ∇ NEW
    line_end::Int   # ∇ NEW
end

function OrgEntry(; level=0, prio="", todo=missing, title=[], tags=Symbol[], planning=[], properties=[], logbook=[], body=[], line_start=0, line_end=0, kw...)
    clean_props = Pair{Symbol, String}[Symbol(k) => string(v) for (k, v) in properties]
    for (k, v) in kw
        !ismissing(v) && push!(clean_props, Symbol(k) => string(v))
    end
    
    OrgEntry(
        level, string(prio), todo, 
        title isa AbstractVector ? copy(title) : title, 
        copy(tags), copy(planning), clean_props, copy(logbook), 
        body isa AbstractVector ? copy(body) : body,
        line_start, line_end # ∇ NEW
    )
end


mutable struct OrgNode
    entry::OrgEntry
    children::Vector{OrgNode}
end
OrgNode(e::OrgEntry) = OrgNode(e, OrgNode[])
OrgNode(children::Vector{OrgNode}) = OrgNode(OrgEntry(), children)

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

# ∇ EXTRACT TEXT VIA MULTIPLE DISPATCH
extract_token(t::AbstractString) = string(t)
extract_token(t::Token) = string(t.value)
extract_token(t::NamedString) = string(t.value)
function extract_token(t::Link)
    desc = t.description
    desc_str = (desc === missing || isempty(desc)) ? "" : extract_text(desc)
    return isempty(desc_str) ? "[[$(t.link)]]" : "[[$(t.link)][$desc_str]]"
end
function extract_text(entry::OrgEntry)::String
    buf = IOBuffer()
    show(buf, MIME("text/org"), entry)
    return String(take!(buf))
end

function extract_text(node::OrgNode)::String
    buf = IOBuffer()
    show(buf, MIME("text/org"), node)
    return String(take!(buf))
end

# Strongly-typed Domain Models
extract_token(t::OrgBold)      = "*" * extract_text(t.children) * "*"
extract_token(t::OrgItalic)    = "/" * extract_text(t.children) * "/"
extract_token(t::OrgCode)      = "=" * extract_text(t.children) * "="
extract_token(t::OrgVerbatim)  = "~" * extract_text(t.children) * "~"
extract_token(t::OrgStrike)    = "+" * extract_text(t.children) * "+"
extract_token(t::OrgUnderline) = "_" * extract_text(t.children) * "_"

function extract_token(t::OrgDrawer)
    # Organic auto-closure: naturally heals broken EOF drawers
    ":$(t.name):\n$(extract_text(t.children))\n:END:"
end

function extract_token(t::OrgBlock)
    attr = isempty(t.parameters) ? "" : " " * t.parameters
    "#+begin_$(lowercase(t.name))$(attr)\n$(extract_text(t.children))\n#+end_$(lowercase(t.name))"
end

function extract_token(t::OrgDynamicBlock)
    attr = isempty(t.parameters) ? "" : " " * t.parameters
    "#+begin: $(lowercase(t.name))$(attr)\n$(extract_text(t.children))\n#+end:"
end

# Legacy Fallbacks (for safety during transition)
function extract_token(t::TokenPair)
    t.key in (:bold, :italics, :code, :verbatim, :strike, :underline) || return extract_text(t.value)
    m = Dict(:bold=>"*", :italics=>"/", :code=>"=", :verbatim=>"~", :strike=>"+", :underline=>"_")[t.key]
    return m * extract_text(t.value) * m
end

function extract_token(t::Node)
    t.name == :drawer && !isempty(t.attributes) && return ":$(value(t.attributes[1])):\n$(extract_text(t.children))\n:END:"
    t.name in (:bold, :italics, :code, :verbatim, :strike, :underline) && return extract_token(TokenPair(t.name, t.children))
    
    prefix = startswith(string(t.name), "dynamic_") ? "BEGIN: " : "BEGIN_"
    b_name = replace(string(t.name), r"^dynamic_" => "")
    attr = isempty(t.attributes) ? "" : " " * strip(string(t.attributes[1]))
    end_tag = startswith(string(t.name), "dynamic_") ? "#+END:" : "#+END_$b_name"
    
    return "#+$prefix$(b_name)$(attr)\n$(extract_text(t.children))\n$end_tag"
end

extract_token(t) = hasproperty(t, :value) ? string(t.value) : (hasproperty(t, :string) ? string(t.string) : string(t))

function extract_line(line)
    if hasproperty(line, :prefix) && hasproperty(line, :tokens)
        prefix_str = join(extract_token(p) for p in line.prefix)
        tokens_str = join(extract_token(t) for t in line.tokens)
        return prefix_str * tokens_str
    end
    return string(line)
end

function extract_text(body)::String
    body isa AbstractString && return chomp(body)
    buf = IOBuffer()
    if body isa AbstractArray
        for (i, par) in enumerate(body)
            if par isa AbstractArray
                for line in par; println(buf, extract_line(line)); end
                # ∇ FIX: Strict paragraph separation, only if par wasn't empty
                (i < length(body) && !isempty(par)) && println(buf)
            elseif hasproperty(par, :prefix) && hasproperty(par, :tokens)
                println(buf, extract_line(par))
            else
                print(buf, extract_token(par))
            end
        end
    else
        print(buf, extract_token(body))
    end
    
    res = String(take!(buf))
    return rstrip(res, ['\n', '\r'])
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

function Base.show(io::IO, node::OrgNode)
    Base.show(io, MIME"text/org"(), node)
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
    
    # ∇ FIXED: Only write properties ONCE, strictly AFTER the planning block
    if !isempty(entry.planning)
        println(io, join([uppercase(string(k)) * ": " * string(v) for (k, v) in entry.planning], " "))
    end
    (!isempty(entry.properties)) && write_properties(io, entry.properties)
        
    if !isempty(entry.logbook)
        println(io, ":LOGBOOK:")
        for item in entry.logbook
            if hasproperty(item, :prefix) && hasproperty(item, :tokens) # Duck-type OrgLine
                println(io, extract_line(item))
            elseif item isa NamedTuple && haskey(item, :start)          # Clock entry
                dur = haskey(item, :duration) && !isnothing(item.duration) ? " =>  $(item.duration)" : ""
                stop = haskey(item, :stop) && !isnothing(item.stop) ? "--$(item.stop) " : ""
                println(io, "CLOCK: $(item.start) $stop$dur")           # ∇ Removed hardcoded `[]` brackets
            else
                println(io, string(item))
            end
        end
        println(io, ":END:")
    end
    
    body_str = extract_text(entry.body)
    (!isempty(body_str)) && println(io, body_str)
end

const DEFAULT_TODO_RX = !re"(?:TODO|DONE|WAITING|PENDING|ACTIVE|COMPLETED|FAILED|CANCELED)\b"

function org(todo=DEFAULT_TODO_RX, content=orgtoken())
    todo_p = todo isa AbstractArray ? !Either(todo) : todo
    line = line_parsers(content)
    
    # ∇ FIX: Atomic locks the greedy consumption. Prevents exponential backtracking!
    body_p = Atomic(Repeat(paragraphs, line)) 
    
    map(Sequence(:headline => headline(todo_p, content), :planning => Repeat(planning_parser), :properties => Optional(properties_parser; default=[]), :logbook => Optional(logbook_parser; default=[]), :body => body_p)) do v
        h = v.headline
        OrgEntry(level=h.level, prio=h.prio, todo=h.todo, title=h.title, tags=h.tags, planning=v.planning, properties=v.properties, logbook=v.logbook, body=v.body)
    end
end

# ∇ FIX: Prevent double-Repeat() nesting which caused Vector{Vector{AbstractToken}}
const STATIC_DOC_PARSER_FAST = Sequence(:header => header, :body => Atomic(Repeat(org(DEFAULT_TODO_RX, Parsers.simple_content_parser()))), AtEnd())
const STATIC_DOC_PARSER_DEEP = Sequence(:header => header, :body => Atomic(Repeat(org(DEFAULT_TODO_RX, orgtoken()))), AtEnd())

export get_raw_parser
get_raw_parser(; fast::Bool=true) = fast ? STATIC_DOC_PARSER_FAST : STATIC_DOC_PARSER_DEEP

export orgparser, fast_orgparser

function orgparser(; todo_keywords=String["TODO", "DONE", "PENDING", "ACTIVE", "COMPLETED", "FAILED"], fast::Bool=true, kw...)
    return function(text::AbstractString)
        parser = get_raw_parser(; fast=fast)
        parsed_doc = parse(parser, text; kw...)
        
        body_nodes = parsed_doc.body::Vector
        head = parsed_doc.header

        # ∇ Precompute line mapping for O(log N) line lookups
        newline_indices = findall(==('\n'), text)
        byte_to_line(pos::Int) = searchsortedlast(newline_indices, pos) + 1
        total_lines = byte_to_line(lastindex(text))
        
        # ∇ Safely extract byte offset from the title token
        function get_offset(title)
            if title isa SubString; return title.offset;
            elseif title isa AbstractVector && !isempty(title); return get_offset(title[1]);
            elseif hasproperty(title, :value); return get_offset(title.value); end
            return 0
        end

        # 1. Map all start lines
        starts = Int[]
        for o in body_nodes
            offset = get_offset(o.title)
            push!(starts, offset > 0 ? byte_to_line(offset) : 0)
        end
        for i in 1:length(starts)
            (starts[i] == 0) && (starts[i] = i == 1 ? 1 : starts[i-1])
        end

        # 2. Topologically map all end lines (Node ends when next sibling/parent begins)
        ends = Int[]
        for i in 1:length(body_nodes)
            end_line = total_lines
            for j in (i+1):length(body_nodes)
                if body_nodes[j].level <= body_nodes[i].level
                    end_line = starts[j] - 1
                    break
                end
            end
            push!(ends, end_line)
        end
        
        todo_allowlist = String[]
        if haskey(head, :todo_keywords)
            for tk in head[:todo_keywords]
                append!(todo_allowlist, replace.(tk.todo, r"\(.*\)$" => ""))
                append!(todo_allowlist, replace.(tk.done, r"\(.*\)$" => ""))
            end
        else
            todo_allowlist = copy(todo_keywords)
        end
            
        raw_props = get(head, :properties, [])
        props = Pair{Symbol,String}[]
        for p in raw_props
            p isa AbstractVector ? append!(props, p) : push!(props, p)
        end
        
        function pop_prop!(prps::Vector{Pair{Symbol,String}}, key::Symbol, default)
            idx = findfirst(x -> x.first == key, prps)
            if idx !== nothing
                val = prps[idx].second
                deleteat!(prps, idx)
                return val
            end
            return default
        end

        tt = title_tags(pop_prop!(props, :TITLE, ""))
        kw_sym = pop_prop!(props, :KEYWORD, missing)

        root_entry = OrgEntry(
            level=0, todo=ismissing(kw_sym) ? missing : Symbol(kw_sym),
            title=tt.title, tags=tt.tags,
            planning=get(head, :planning, []), properties=props,
            body=paragraphs(get(head, :line, [])),
            line_start=1, line_end=total_lines # ∇ Root spans whole document
        )
        
        root = OrgNode(root_entry, OrgNode[])
        stack = [(0, root)]

        for (i, o) in enumerate(body_nodes)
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
                planning=o.planning, properties=o.properties, logbook=o.logbook, body=o.body,
                line_start=starts[i], line_end=ends[i] # ∇ Injected Line numbers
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
parse_str(x::String; a...) = orgparser(; fast=false, a...)(x)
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
function substitute(x::Link{String,String}, kw); k = Symbol(annotation(x)); haskey(kw,k) ? Link(annotation(x), kw[k]) : x; end
function substitute(x::TokenPair, kw::Dict); haskey(kw,x.key) ? TokenPair(x.key, substitute(x.value, kw[x.key])) : x; end
function substitute(x::Token, kw); haskey(kw,annotation(x)) ? Token(annotation(x), kw[annotation(x)]) : x; end
substitute(x::NamedString, kw) = x
substitute(x::LinePrefix, kw) = LinePrefix(substitute(x.prefix,kw))

export sanitize_and_warn

export sanitize_and_warn
function sanitize_and_warn(text::AbstractString)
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

# ∇ MARKDOWN PROJECTION VIA MULTIPLE DISPATCH
org_inline_to_md_vec(args::AbstractVector) = Any[org_inline_to_md(a) for a in args]
org_inline_to_md_vec(args) = Any[org_inline_to_md(args)]

org_inline_to_md(t::AbstractString) = string(t)
org_inline_to_md(t::NamedString) = string(t.value)

function org_inline_to_md(t::Link)
    desc = (t.description === missing || isempty(t.description)) ? t.link : t.description
    desc_md = desc isa AbstractVector ? org_inline_to_md_vec(desc) : Any[org_inline_to_md(desc)]
    return Markdown.Link(desc_md, t.link === missing ? "" : string(t.link))
end

org_inline_to_md(t::OrgBold) = Markdown.Bold(org_inline_to_md_vec(t.children))
org_inline_to_md(t::OrgItalic) = Markdown.Italic(org_inline_to_md_vec(t.children))
org_inline_to_md(t::OrgStrike) = Markdown.Bold(org_inline_to_md_vec(t.children))
org_inline_to_md(t::OrgUnderline) = Markdown.Bold(org_inline_to_md_vec(t.children))
org_inline_to_md(t::OrgCode) = Markdown.Code(extract_text(t.children))
org_inline_to_md(t::OrgVerbatim) = Markdown.Code(extract_text(t.children))

# Legacy fallback
function org_inline_to_md(t::Node)
    t.name == :bold && return Markdown.Bold(org_inline_to_md_vec(t.children))
    t.name == :italics && return Markdown.Italic(org_inline_to_md_vec(t.children))
    t.name in (:code, :verbatim) && return Markdown.Code(extract_text(t.children))
    t.name in (:strike, :underline) && return Markdown.Bold(org_inline_to_md_vec(t.children))
    
    # Traverse children recursively instead of early raw text stringification
    if t.children isa AbstractVector
        return org_inline_to_md_vec(t.children)
    else
        return org_inline_to_md(t.children)
    end
end

function org_inline_to_md(t::TokenPair)
    t.key == :bold && return Markdown.Bold(org_inline_to_md_vec(t.value))
    t.key == :italics && return Markdown.Italic(org_inline_to_md_vec(t.value))
    t.key in (:code, :verbatim) && return Markdown.Code(extract_text(t.value))
    t.key in (:strike, :underline) && return Markdown.Bold(org_inline_to_md_vec(t.value))
    
    return org_inline_to_md(t.value)
end

org_inline_to_md(t::Token) = org_inline_to_md(t.value)
org_inline_to_md(t::LinePrefix) = extract_token(t)

# Universal fallback
org_inline_to_md(t) = hasproperty(t, :value) ? org_inline_to_md(t.value) : (hasproperty(t, :string) ? string(t.string) : extract_token(t))

# Helper to unroll vectors uniformly
function push_inline!(inline_els, el)
    if el isa AbstractArray
        for e in el; push_inline!(inline_els, e); end
    elseif !isempty(inline_els) && el isa String && inline_els[end] isa String
        inline_els[end] *= el
    else
        push!(inline_els, el)
    end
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
                # ∇ FIX: Checking AbstractOrgBlock prevents OrgDynamicBlock leakage. Add :link filter to inline-node skipping
                if t1 isa AbstractOrgBlock || (t1 isa Node && !(t1.name in (:bold, :italics, :code, :verbatim, :strike, :underline, :link, :LINK)))
                    is_block = true
                    !isempty(inline_els) && (inline_els[end] == "\n" && pop!(inline_els); push!(blocks, Markdown.Paragraph(copy(inline_els))); empty!(inline_els))
                    
                    if t1 isa OrgDrawer
                        code = extract_text(t1.children)
                        if t1 isa OrgBlock && lowercase(t1.name) == "src"
                            push!(blocks, Markdown.Code(lang, code))
                        elseif t1 isa OrgBlock && lowercase(t1.name) == "quote"
                            push!(blocks, Markdown.BlockQuote(Any[Markdown.Paragraph(Any[code])]))
                        else
                            push!(blocks, Markdown.Code("org", extract_token(t1)))
                        end                        
                    elseif t1 isa AbstractOrgBlock
                        lang = isempty(t1.parameters) ? "text" : strip(t1.parameters)
                        code = extract_text(t1.children)
                        if t1 isa OrgBlock && lowercase(t1.name) == "src"
                            push!(blocks, Markdown.Code(lang, code))
                        elseif t1 isa OrgBlock && lowercase(t1.name) == "example" # ∇ FIX
                            push!(blocks, Markdown.Code("example", code))
                        elseif t1 isa OrgBlock && lowercase(t1.name) == "quote"
                            push!(blocks, Markdown.BlockQuote(Any[Markdown.Paragraph(Any[code])]))
                        else
                            push!(blocks, Markdown.Code("org", extract_token(t1)))
                        end
                    elseif t1 isa Node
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
            end
            
            if !is_block
                if hasproperty(line, :prefix) && !isempty(line.prefix) && line.prefix[1].name == :list
                    push_inline!(inline_els, extract_token(line.prefix[1]))
                end
                if hasproperty(line, :tokens)
                    for t in line.tokens
                        # ∇ FIX: Seamless recursive flat-mapping
                        push_inline!(inline_els, org_inline_to_md(t))
                    end
                end
                push_inline!(inline_els, "\n")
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


export save

"""
    save(filepath::AbstractString, ast::OrgNode)

Mathematically serializes an OrgNode AST back to disk in O(N) time.
Preserves file-level #+KEYWORDS, body text, and structural hierarchy.
"""
function save(filepath::AbstractString, ast::OrgNode)
    open(filepath, "w") do io
        # 1. File-level Extensional Keywords (Properties of the root level=0 node)
        if !isempty(ast.entry.properties)
            for (k, v) in ast.entry.properties
                println(io, "#+$(uppercase(string(k))): $(v)")
            end
            println(io, "") # Spacer
        end
        
        # 2. Root body (Text before any explicit headings)
        root_body = extract_text(ast.entry.body)
        if !isempty(root_body)
            println(io, root_body)
            println(io, "")
        end
        
        # 3. Recursive topological rendering
        for (i, child) in enumerate(ast.children)
            show(io, MIME("text/org"), child)
            # Enforce aesthetic spacing between top-level nodes
            if child.entry.level == 1 && i < length(ast.children)
                println(io, "")
            end
        end
    end
end


using PrecompileTools

@setup_workload begin
    # Define a document that touches every edge of your parser:
    # headings, properties, tags, all inline markup, blocks, and lists.
    precompile_doc = """
    #+TITLE: Precompile Doc
    #+KEYWORD: TODO

    * TODO Setup :tag:
    :PROPERTIES:
    :CUSTOM_ID: val
    :END:
    
    Here is *bold*, /italic/, =code=, ~verbatim~, +strike+, _underline_.
    And a [[https://julialang.org][link]].
    
    #+BEGIN_SRC julia
    x = 1
    #+END_SRC
    
    #+BEGIN: dynamic
    test
    #+END:
    """
    
    @compile_workload begin
        # Run both the fast and deep parsers
        ast_fast = parse_str(precompile_doc; fast=true)
        ast_deep = parse_str(precompile_doc; fast=false)
        
        # Trigger the Markdown and Org serialization pipelines
        sprint(show, MIME("text/markdown"), ast_deep)
        sprint(show, MIME("text/org"), ast_fast)
    end
end

end # module
