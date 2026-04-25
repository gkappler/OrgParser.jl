module OrgParser

export ID
struct ID; id::String; end
ID(x::Number) = ID("$x")
Base.hash(x::ID, a...) = hash(x.id, a...)
import Base: (==)
(==)(x::ID, y::ID) = x.id == y.id
Base.show(io::IO, x::ID) = print(io,"id:",x.id)

using CombinedParsers
using CombinedParsers.Regexp
using CombinedParserTools
import CombinedParserTools: Line

include("parsers.jl")
import .Parsers: planning_parser, properties_parser, logbook_parser, header, body_parser
import .Parsers: OrgLine, orgtoken, tag, title_tags, Link, headline, paragraphs, line_parsers

export OrgEntry, OrgNode

# ∇ Phase B: Type-relaxed domain type that accepts both Pure AST tokens and raw Strings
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

OrgEntry(;level=0,
         prio = "",
         todo = missing,
         title = [],
         tags = Symbol[],
         planning = [],
         properties = [],
         logbook = [],
         body = [],
         kw...) =
             OrgEntry(level,
                      prio,
                      todo,
                      (title isa AbstractVector) ? copy(title) : title,
                      copy(tags),
                      copy(planning),
                      vcat(properties, Pair{Symbol,String}[filter(k->!ismissing(k.second),kw)...]),
                      copy(logbook),
                      (body isa AbstractVector) ? copy(body) : body)

# ∇ Phase B: N-ary Tree replacing Trie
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
    
    for child in node.children
        debug_org_tree(child, indent + 1)
    end
end

import CombinedParserTools: Node

function extract_token(t)
    if t isa Link
        return isempty(t.description) ? "[[$(t.link)]]" : "[[$(t.link)][$(t.description)]]"
    elseif t isa Node
        # Unroll AST Nodes (Drawers and Src Blocks) back into plain text
        if t.name == :drawer && length(t.args) >= 2
            drawer_name = t.args[1][1].value
            content = extract_text(t.args[2])
            return ":$(drawer_name):\n$(content)\n:END:"
        else
            # ∇ FORMATTING FIX: Gracefully handle absent or empty string attributes
            attr_val = (length(t.args) >= 2 && t.args[1] !== nothing) ? strip(string(t.args[1])) : ""
            attr = isempty(attr_val) ? "" : " " * attr_val
            content = extract_text(length(t.args) >= 2 ? t.args[2] : t.args[1])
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
        # Guarantees lists (- item) and indentation survive the round-trip
        prefix_str = join(extract_token(p) for p in line.prefix)
        tokens_str = join(extract_token(t) for t in line.tokens)
        return prefix_str * tokens_str
    end
    return string(line)
end

"""
𝓕: AST Body → String
Safely unrolls the `CombinedParsers` Token array into a clean string.
"""
function extract_text(body)::String
    body isa AbstractString && return strip(body)
    buf = IOBuffer()
    if body isa AbstractArray
        for par in body
            if par isa AbstractArray
                for line in par
                    println(buf, extract_line(line))
                end
            else
                println(buf, extract_line(par))
            end
        end
    else
        # ∇ THE FIX: Accurately process singular Nodes/Tokens when content overrides reduce output
        print(buf, extract_token(body))
    end
    return strip(String(take!(buf)))
end

export PROPERTY_ORDER, write_properties

const PROPERTY_ORDER = [:STATUS, :CREATED_AT, :CREATED_BY, :LAST_UPDATED, :SLUG, :TASK, 
                        :TASK_ID, :RUN_ID, :BRANCH, :TARGET_BRANCH, :AGENT_MODEL, 
                        :PT_TYPE, :AGENT_NAME, :PERSONA, :MECHANIC, :AUDIENCE, :AGENT]

function write_properties(io::IO, properties)
    println(io, ":PROPERTIES:")
    props_dict = Dict{Symbol, Any}()
    
    if properties isa AbstractDict
        merge!(props_dict, properties)
    else
        for kv in properties
            if kv isa Pair
                props_dict[kv.first] = kv.second
            end
        end
    end
    
    for k in PROPERTY_ORDER
        if haskey(props_dict, k)
            println(io, ":$k: $(props_dict[k])")
            delete!(props_dict, k)
        end
    end
    for k in sort(collect(keys(props_dict)))
        println(io, ":$(uppercase(string(k))): $(props_dict[k])")
    end
    println(io, ":END:")
end

# ∇ Phase C: Strict Bidirectional Formatting Isomorphism
function Base.show(io::IO, ::MIME"text/org", node::OrgNode)
    if node.entry.level > 0
        show(io, MIME("text/org"), node.entry)
    end
    for child in node.children
        show(io, MIME("text/org"), child)
    end
end

function Base.show(io::IO, ::MIME"text/org", entry::OrgEntry)
    if entry.level > 0
        print(io, repeat('*', entry.level), " ")
        if !ismissing(entry.todo) && !isnothing(entry.todo) && string(entry.todo) != ""
            print(io, entry.todo, " ")
        end
        
        if entry.title isa AbstractString
            print(io, entry.title)
        elseif entry.title isa AbstractArray
            print(io, join([hasproperty(t, :value) ? string(t.value) : string(t) for t in entry.title]))
        else
            print(io, string(entry.title))
        end
        
        if !isempty(entry.tags)
            print(io, " :", join(entry.tags, ":"), ":")
        end
        println(io)
    end
    
    if !isempty(entry.properties)
        write_properties(io, entry.properties)
    end
        
    body_str = extract_text(entry.body)
    if !isempty(body_str)
        println(io, body_str)
    end
end


# ∇ THE STATIC GRAMMAR FIX: Fall back to allowing any uppercase keyword format purely statically
function org(todo=!re"[A-Z_]+", content=Repeat(orgtoken()))
    todo_p = todo isa AbstractArray ? !Either(todo) : todo
    line = line_parsers(content)
    body_p = Repeat(paragraphs, line)
    map(
        Sequence(
            :headline => headline(todo_p, content),
            :planning => Repeat(planning_parser),
            :properties => Optional(properties_parser; default=[]),
            :logbook => Optional(logbook_parser; default=[]),
            :body => body_p)) do v
                h = v.headline
                OrgEntry(
                    level=h.level,
                    prio=h.prio,
                    todo=h.todo,
                    title=h.title,
                    tags=h.tags,
                    planning=v.planning,
                    properties=v.properties,
                    logbook=v.logbook,
                    body=v.body
                )
            end
end

const STATIC_DOC_PARSER_FAST = Sequence(:header => header, :body => Repeat(org(!re"[A-Z_]+", Parsers.simple_content_parser())))
const STATIC_DOC_PARSER_DEEP = Sequence(:header => header, :body => Repeat(org(!re"[A-Z_]+", Repeat(orgtoken()))))

export get_raw_parser
"""
    get_raw_parser(; fast::Bool=true) -> CombinedParser
Exposes the raw, unmapped Abstract Syntax Tree parser specifically for the Diagnostic Tracer.
"""
get_raw_parser(; fast::Bool=true) = fast ? STATIC_DOC_PARSER_FAST : STATIC_DOC_PARSER_DEEP


export orgparser, fast_orgparser

"""
    orgparser(; todo_keywords=..., fast::Bool=true) -> Function
Returns a mapping function that runs the static parser and applies semantic validation.
"""
function orgparser(; todo_keywords=String["TODO", "DONE", "PENDING", "ACTIVE", "COMPLETED", "FAILED"], fast::Bool=true)
    return function(text::String)
        # 1. Execute instantaneous static parse
        parser = get_raw_parser(; fast=fast)
        parsed_doc = parser(text)
        head = parsed_doc.header
        
        # 2. Semantic Metadata Resolution (Dict Access Fix)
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

        # 3. AST Tree Building (Purely Semantic)
        root_entry = OrgEntry(
            level=0, todo=ismissing(kw) ? missing : Symbol(kw),
            title=tt.title, tags=tt.tags,
            planning=get(head, :planning, []), properties=props,
            body=paragraphs(get(head, :line, []))
        )
        
        root = OrgNode(root_entry, OrgNode[])
        stack = [(0, root)]
        

        for o in parsed_doc.body
            # ∇ SEMANTIC SIEVE: Demote unrecognized keywords strictly dynamically, prepend safely back to title
            if !ismissing(o.todo) && string(o.todo) in todo_allowlist
                valid_todo = o.todo
                final_title = o.title
            elseif !ismissing(o.todo)
                valid_todo = missing
                prefix = string(o.todo)
                if o.title isa AbstractString
                    final_title = isempty(o.title) ? prefix : prefix * " " * o.title
                elseif o.title isa AbstractArray
                    final_title = vcat([prefix * " "], o.title)
                else
                    final_title = prefix * " " * string(o.title)
                end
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
            
            while !isempty(stack) && stack[end][1] >= lvl
                pop!(stack)
            end
            
            parent = isempty(stack) ? root : stack[end][2]
            push!(parent.children, node)
            push!(stack, (lvl, node))
        end
        return root
    end
end

fast_orgparser(; kw...) = orgparser(; fast=true, kw...)
read(x::String; a...) = orgparser(; a...)(Base.read(x, String))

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
function substitute(x::Symbol, kw)
    haskey(kw,x) ? Symbol(kw[x]) : x
end
function substitute(x::Vector, kw)
    eltype(x)[ substitute(e, kw) for e in x ]
end
function substitute(x::Link{String,String}, kw)
    k = Symbol(variable(x))
    haskey(kw,k) ? Link(variable(x), kw[k]) : x
end
function substitute(x::TokenPair, kw::Dict)
    haskey(kw,x.key) ? TokenPair(x.key, substitute(x.value, kw[x.key])) : x
end
function substitute(x::Token, kw)
    haskey(kw,variable(x)) ? Token(variable(x), kw[variable(x)]) : x
end
substitute(x::NamedString, kw) = x
substitute(x::LinePrefix, kw) = LinePrefix(substitute(x.prefix,kw))


export sanitize_and_warn
"""
    sanitize_and_warn(text::String) -> String

Detects misplaced human inline comments (`  : comment`), unclosed drawers, 
and logs diagnostic warnings to stdout for one-shot fixes.
"""
function sanitize_and_warn(text::String)
    lines = split(text, "\n")
    sanitized = String[]
    in_drawer = false
    
    for (i, line) in enumerate(lines)
        # Check for start/end of drawers and properties
        if occursin(r"^[ \t]*:[a-zA-Z0-9_-]+:[ \t]*$", line)
            in_drawer = true
        elseif occursin(r"^[ \t]*:END:[ \t]*$"i, line)
            if !in_drawer
                @warn "Diagnostic: Orphaned :END: at line $i. Ignored."
                continue # Skip orphaned END
            end
            in_drawer = false
        end

        # Identify Human Inline Comments outside of Drawers
        if !in_drawer && occursin(r"^[ \t]*:[ \t]+", line)
            @info "Human inline comment detected at line $i: $(strip(line))"
            # It's valid Org (fixed-width), so we pass it through, 
            # but we explicitly log it so the LLM pipeline knows humans touched it.
        end
        
        push!(sanitized, line)
    end
    
    if in_drawer
        @warn "Diagnostic: Unclosed drawer detected. Auto-closing at end of file."
        push!(sanitized, ":END:")
    end
    
    return join(sanitized, "\n")
end

end # module
