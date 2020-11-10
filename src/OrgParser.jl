module OrgParser
using Tries

export ID
"""
For lookup, methods `id` and `pid` must return `::ID`.
"""
struct ID; id::String; end
ID(x::Number) = ID("$x")
Base.hash(x::ID, a...) = hash(x.id, a...)
import Base: (==)
(==)(x::ID, y::ID) = x.id == y.id
#Base.string(x::ID) = error() # x.id
Base.show(io::IO, x::ID) = print(io,"id:",x.id)

include("parsers.jl")
export OrgEntry
struct OrgEntry
    #order::Int64
    level::Int64
    prio::String
    todo::Union{Missing,Symbol}
    title::Array{AbstractToken,1}
    tags::Array{Symbol,1}
    planning::Vector{result_type(planning_parser)}
    #    icon::String
    properties::result_type(properties_parser)
    logbook::result_type(logbook_parser)
    body::Array{Array{OrgLine,1},1}
end

OrgEntry(x::OrgEntry;
         level=x.level,
         prio=x.prio,
         todo=x.todo,
         title=x.title,
         tags=x.tags,
         planning=x.planning,
         properties=x.properties,
         logbook=x.logbook,
         body=x.body) =
             OrgEntry(level,
                      prio,
                      todo,
                      title,
                      tags,
                      planning,
                      properties,
                      logbook,
                      body)
simple_title = Repeat(orgtoken())
OrgEntry(;level=0,
         prio = "",
         todo = missing,
         title = [],
         tags = [],
         planning = [],
         properties = [],
         logbook = [],
         body = [],
         kw...) =
             OrgEntry(level,
                      prio,
                      todo,
                      (title isa AbstractString) ? parse(simple_title,title) : copy(title),
                      copy(tags),
                      copy(planning),
                      vcat(properties, Pair{Symbol,String}[filter(k->!ismissing(k.second),kw)...]),
                      copy(logbook),
                      (body isa AbstractString) ? parse(body_parser,body) : copy(body))

         
atlevel(x::Missing, l) =
    OrgEntry(level=l)
atlevel(x::OrgEntry, l) =
    OrgEntry(l,
             x.prio,
             x.todo,
             x.title,
             x.tags,
             x.planning,
             #    icon::String
             x.properties,
             x.logbook,
             x.body)    

function relevel(x::SubTrie{Int,OrgEntry}, l=0)
    SubTrie(Tries.path(x), x.value)
end
function relevel(x::Trie{Int,OrgEntry}, l=0)
    r = Trie{Int,OrgEntry}(atlevel(get(x),l))
    for (k,v) in nodes(x)
        nodes(r)[k] = relevel(v,l+1)
    end
    r
end

todo_icons = Dict{Symbol, String}(
    :MESSAGE => "fas:fa-file-alt",
    :CASE => "fas:fa-file-alt",
    :DONE => "far:fa-check-square",
    :TODO => "far:fa-square",
    :START => "fas:fa-exclamation",
    :FRONT => "fas:fa-exclamation-circle",
    :STURM => "fas:fa-exclamation-circle",
    :FERTIG => "fas:fa-check-square",
    :ABBRUCH => "fas:fa-ban",
    :DELEG => "fas:fa-user-ninja",
    :ORDNE => "fas:fa-sitemap",
    :TEXTEN => "fas:fa-keyboard",
    :EINARBEITEN => "far:fa-object-group",
    :VERBESSERN => "fas:fa-broom",
    :PRÜFEN => "far:fa-question-circle",
    :DRAFT => "fas:fa-signature",
    :TRANSCRIBE => "fas:fa-assistive-listening-systems",
    :WIEDER => "fas:fa-redo",
    :SOMEDAY => "far:fa-square",
    :HORIZONT => "far:fa-square",
    :MAYBE => "fas:fa-question",
    
    :RECHERCHIERE => "fab:fa-searchengin",
    :KAUFE => "fas:fa-shopping-bag",
    :LESE => "fas:fa-book-reader",
    :WEITERLESE => "fas:fa-book-reader",
    :QUELLE => "fab:fa-sourcetree",
    :EXCERPT => "far:fa-square",
    
    :COMMUN => "far:fa-comments",
    :WARTEN => "fas:fa-hourglass-half",
    :ENTSCHEIDE => "fas:fa-crosshairs",
    :KLÄREN => "far:fa-comments",
    :FRAGE => "fas:fa-question",
    :ANMERK => "fas:fa-comment",
    
    :PERSON => "fas:fa-user",
    :DOCUMENT => "far:fa-file-alt",
    :PRESENTATION => "far:presentation",
    :REPORT => "far:fa-file-alt",
    :MSTONE => "fas:fa-flag",
    :RESULT => "fas:fa-flag",
    :OBJECTIVE => "fas:fa-flag",
    :PROJECT => "far:fa-square"
)

@with_names tag = map(Symbol, !re"[[:alnum:]_@#%]+")
@with_names tags = Sequence(2,":", join(tag,":"),":")

export org
function org(todo=collect(string.(keys(todo_icons))), content=Repeat(orgtoken()))
    ## @info "parsing with $todo"
    
    # PRIORITY is a priority cookie, i.e. a single letter preceded by a hash sign # and enclosed within square brackets.
    @with_names priority = Sequence(2,"[#",!re"[A-Z0-9]",re"\] ?")

    ## emacs_re("org-priority-regexp")

    # TITLE can be made of any character but a new line. Though, it will match after every other part have been matched.
    # @with_names title = !re"[^\n]*"

    # TAGS is made of words containing any alpha-numeric character, underscore, at sign, hash sign or percent sign, and separated with colons.

    headline = Sequence(
        # NamedTuple, 
        :level => map(length,stars), whitespace,
        :prio => Optional(Sequence(1,priority,whitespace), default="B"),
        :todo => Optional(Sequence(1,map(Symbol, !Either(todo)),whitespace)),
        :title => Lazy(content),
        :tags => Optional(
            Sequence(
                2,
                whitespace_maybe,
                tags)),
        indentation, lineend
    )
    entry    = map(
        Sequence(
            ## OrgEntry, ## transform return type
            :index => MatchRange(Always()),
            :headline => headline,
            :planning => Repeat(planning_parser),
            :properties => Optional(properties_parser),
            :logbook => Optional(logbook_parser),
            :body => body_parser)) do v
                h = v.headline
                v.index.start => OrgEntry(
                    h.level,
                    h.prio,
                    h.todo,
                    h.title,
                    h.tags,
                    v.planning,
                    v.properties,
                    v.logbook,
                    v.body
                )
            end
end 

title_tags = Sequence(
    :title => Lazy(Repeat(orgtoken())),
    :tags => Optional(
        Sequence(
            2,
            whitespace_horizontal,
            tags)),
    AtEnd())

export orgparser
orgparser(; todo_keywords=collect(string.(keys(todo_icons)))) =
    after(header) do head
        todo = if !( haskey(head, :todo_keywords) )
            todo_keywords
        else
            [ replace(kw, r"\(.*\)$"=>"")
              for kw in [head.todo_keywords.todo..., head.todo_keywords.done...]
              ]
        end
        props = get(head,:properties,Pair{Symbol,String}[])
        tt = title_tags(_getindex(props,:TITLE,""))
        _delete!(props,:TITLE)
        kw = _getindex(props,:KEYWORD,missing)
        _delete!(props,:KEYWORD)
        #readline()
        map(Repeat(org(todo))) do hs
            ## head,v
            t = Trie{Int,OrgEntry}(
                OrgEntry(
                    0,
                    "B",
                    kw === missing ? missing : Symbol(kw),
                    tt.title,
                    tt.tags,
                    get(head,:planning,[]),
                    props,
                    [],
                    (paragraphs(get(head,:line,[]))))
            )
            path = []
            ##st = subtrie!(t,fskey...)
            for o in hs
                #@show o.level, o.order, path
                !isempty(path) && ( path=path[1:min(end,o.second.level-1)] )
                push!(path, o.first)
                t[path...] = o.second
            end
            t
        end
    end

read(x::String;a...) =
    orgparser(;a...)(Base.read(x,String))



import Base: copy
Base.copy(x::OrgEntry) =
    let x_ = (; x...)
        modify(x_;
               properties = VectorDict([ kv.first => kv.second
                                       for kv in x.properties
                                       if ! ( kv.first in [ :ID, :CUSTOM_ID ] ) ]))
    end
           




include("show.jl")
include("properties.jl")

export substitute

substitute(x; kw...) =
    substitute(x, Dict(kw...)) # SubTrie(Tries.path(x), substitute(x.value; kw...))

substitute(::Missing, a...) = missing

function substitute(x::Symbol, kw)
    if haskey(kw,x)
        Symbol(kw[x])
    else
        x
    end
end

function substitute(x::Vector, kw)
    eltype(x)[ substitute(e, kw) for e in x ]
end


function substitute(x::Link, kw)
    x
end

function substitute(x::Link{String,String}, kw)
    k = Symbol(variable(x))
    if haskey(kw,k)
        if kw[k] isa Link || kw[k] isa TokenPair
            kw[k]
        else
            Link(variable(x), kw[k])
        end
    else
        x
    end
end

function substitute(x::TokenPair, kw::Dict)
    if haskey(kw,x.key)
        TokenPair(x.key, substitute(x.value, kw[x.key]))
    else
        x
    end
end

function substitute(x::Token, kw)
    if haskey(kw,variable(x))
        Token(variable(x), kw[variable(x)])
    else
        x
    end
end

substitute(x::NamedString, kw) =
    x

function substitute(x::AbstractTrie{Int,OrgEntry}, dkw)
    id = get(dkw, :id, nothing)
    x_ = substitute(get(x), dkw)
    if id !== nothing
        x_[:ID] = "$id"
        delete!(dkw, :id)
    end
    Trie(x_,
         Dict{Int,Trie{Int,OrgEntry}}(
             ( k => substitute(v, dkw)
               for (k,v) in nodes(x) )...
         ))
end

function substitute(x::OrgEntry; id, kw...)
    x_ = substitute(x,Dict(kw...))
    x_[:ID] = id
    x_
end

function substitute(x::OrgEntry, kw::Dict)
    todo = pop!(kw, :todo, x.todo)
    OrgEntry(x;
             todo = todo,
             title=substitute(x.title, kw),
             tags=title=substitute(x.tags, kw),
             body=substitute(x.body, kw))
end


substitute(x::LinePrefix, kw) =
    LinePrefix(substitute(x.prefix,kw))


function substitute(x::Node{Token, Line{NamedString, LineContent}}, text::String)
    Node(x.name, x.attributes, body_parser(text))
end

function substitute(x::Node{Token, Vector{Line{NamedString, LineContent}}}, text::String)
    Node(x.name, x.attributes, body_parser(text))
end

function substitute(x::Line{I,T}, kw) where {I,T}
    Line{I,T}(substitute(x.prefix.prefix, kw),
              substitute(x.tokens, kw) )
end

end # module
