module OrgParser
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
    body::Array{Array{Line{NamedString,AbstractToken},1},1}
end


todo_icons = Dict{Symbol, String}(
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

export org

@with_names tag = map(Symbol, !re"[[:alnum:]_@#%]+")
@with_names tags = Sequence(2,":", join(tag,":"),":")

function org(todo=collect(string.(keys(todo_icons))))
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
                whitespace_horizontal,
                tags)),
        indentation, newline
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
    ( headline    = headline,
      entry       = entry )
end 

export body_fields
body_fields(o) = [ t.name => t.value
                for p in o.body
                for l in p
                for t in l.tokens ## trycatch? assumes all lines!!!
                if t isa Token && !(t.name in [:literal, :delimiter])  ]

using Tries
todo_keywords=collect(string.(keys(todo_icons)))
export orgparser
orgparser = after(header) do head
    todo = if !( haskey(head, :todo_keywords) )
        todo_keywords
    else
        [ replace(kw, r"\(.*\)$"=>"")
          for kw in [head.todo_keywords.todo..., head.todo_keywords.done...]
          ]
    end
    print(head)
    props = get(head,:properties,Pair{Symbol,String}[])
    title_tags = Sequence(
        :title => Lazy(content),
        :tags => Optional(
            Sequence(
                2,
                whitespace_horizontal,
                tags)),
        AtEnd())

    tt = title_tags(@show _getindex(props,:TITLE,""))
    _delete!(props,:TITLE)
    #readline()
    map(Repeat(org(todo).entry)) do hs
        ## head,v
        t = Trie{Int,OrgEntry}(
            OrgEntry(
                0,
                "B",
                missing,
                tt.title,
                tt.tags,
                get(head,:planning,[]),
                props,
                [],
                (vcat(get(head,:body,[[]])...)))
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


    

read(x::String) =
    orgparser(Base.read(x,String))



export print_org_tree
print_org_tree(x) = print_org_tree(stdout,x)

print_org_tree(io::IO, x) =
    print(io,x)
print_org_tree(io::IO, x::AbstractToken) =
    x != Token(:whitespace, "\n") && print(io,x)
function print_org_tree(io::IO, tree::Vector)
    for b in tree
        print_org_tree(io, b)
    end
end
function print_org_tree(io::IO, b::Pair)
    l, inner = b
    print_org_tree(io::IO, NamedString(l), inner)
end
function print_org_tree(io::IO, b::NamedString{:name}, inner)
    print(io, "#+name: ", value(l), "\n")
    print_org_tree(io, inner)
end
function print_org_tree(io::IO, b::NamedString{:orgblock}, inner)
    print(io, "#+begin_", value(l), "\n")
    print_org_tree(io, inner)
    print(io,  "#+end_", value(l), "\n")
end
function print_org_tree(io::IO, b::NamedString{:orgdrawer}, inner)
    print(io, ":", value(l), ":\n")
    print_org_tree(io, inner)
    print(io, ":END:\n" )
end





import Base: copy
Base.copy(x::OrgEntry) =
    let x_ = (; x...)
        modify(x_;
               properties = VectorDict([ kv.first => kv.second
                                       for kv in x.properties
                                       if ! ( kv.first in [ :ID, :CUSTOM_ID ] ) ]))
    end
           
fullfile(x::OrgEntry) = nothing ##string(x.title)

import Base: print
function print_title(io::IO, x)
    printstyled(io, x.todo === missing ? "" : x.todo, " " ; bold=true,
                color=:yellow)    
    for h in x.title
        printstyled(io,h;bold=true)
    end
end

Base.print(io::IO, m::MIME, a...) =
    for x in a
        show(io,m,x)
    end
function Base.show(io::IO, x::OrgEntry)
    compact = get(io, :compact, false)
    verbose = get(io, :verbose, false)
    if get(io, :headline, true)
        !compact && print(io,repeat('*',x.level)," ")
        print_title(io,x)
    end
    tags = isempty(x.tags) ? "" : "       :" * join(x.tags, ":") *":"
    printstyled(io, tags;bold=true,color=:yellow)
    if verbose && !isempty(x.properties)
        print(io,"\n",
              ":PROPERTIES:\n",
              join([ ":" * string(kv.first) * ":  " * string(kv.second)
                     for kv in x.properties],"\n"),
              "\n:END:"
              )
        print(io,"\n",
              ":LOGBOOK:\n",
              join([ ":CLOCK: " * string(kv)
                     for kv in x.logbook],"\n"),
              "\n:END:"
              )
    end
    !compact && print(io,"\n", x.body)
end
Base.show(io::IO, m::MIME"text/markdown", x::TokenString) =    print(io,m,x...)
Base.show(io::IO, m::MIME"text/markdown", x::Union{AbstractString,Char,Number}) =    print(io,x)
Base.show(io::IO, m::MIME"text/markdown", x::OrgEntry) =    print(io,m,repeat('#',x.level)," ",x.title, "       ", join(x.tags, " : ") ,"\n",x.body)


import AbstractTrees
import AbstractTrees: printnode
function AbstractTrees.printnode(io::IO, x::OrgEntry)
    print_title(io,x)
    print(io,"\n", x.body)    ##print(io,"1")
end

using Dates


end # module
