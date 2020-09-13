module OrgParser

using CombinedParsers
using CombinedParsers.Regexp
import CombinedParsers.Regexp: whitespace_maybe, whitespace_horizontal, word, inline, newline

using CombinedParserTools
import CombinedParserTools: enum_label

using CombinedParserTools.Tokens
import CombinedParserTools.Tokens: delimiter
number = !!re"[1-9][0-9]*"
whitespace = whitespace_horizontal
indentation = whitespace_maybe
emptyline = !!(whitespace_horizontal*newline)
using VectorDicts

############################################################
## Org Mode Tuple Types 

export OrgEntry



# This document describes and comments Org syntax as it is currently
# read by its parser (Org Elements) and, therefore, by the export
# framework. It also includes a few comments on that syntax.

# A core concept in this syntax is that only headlines, sections,
# planning lines and property drawers are context-free1, 2. Every
# other syntactical part only exists within specific environments.

# Three categories are used to classify these environments: “Greater
# elements”, “elements”, and “objects”, from the broadest scope to the
# narrowest. The word “element” is used for both Greater and
# non-Greater elements, the context should make that clear.

# The paragraph is the unit of measurement. An element defines
# syntactical parts that are at the same level as a paragraph, i.e.
# which cannot contain or be included in a paragraph. An object is a
# part that could be included in an element. Greater elements are all
# parts that can contain an element.

# Empty lines belong to the largest element ending before them. For
# example, in a list, empty lines between items belong are part of the
# item before them, but empty lines at the end of a list belong to the
# plain list element.

# Unless specified otherwise, case is not significant.


##################################
# Headlines and Sections
# A headline is defined as:
# STARS KEYWORD PRIORITY TITLE TAGS


# STARS is a string starting at column 0, containing at least one
# asterisk (and up to org-inlinetask-min-level if org-inlinetask
# library is loaded) and ended by a space character. The number of
# asterisks is used to define the level of the headline. It’s the sole
# compulsory part of a headline.
@with_names stars       = !re"\*+" ## space handled elsewhere


# KEYWORD is a TODO keyword, which has to belong to the list defined in org-todo-keywords-1. Case is significant.
## TODO function

import CombinedParserTools.Tokens: tokenstring

Link(x::Pair) = Token(Symbol(x.first), x.second)

lowersymbol(v) = lowercase(v)::String


using Dates
using TextParse

Dates.LOCALES["german"] =
    Dates.DateLocale(
        ["Januar","Februar","März","April","Mai","Juni","Juli","August","September","Oktober","November","Dezember"],
        ["Jan","Feb","Mär","Apr","Mai","Jun","Jul","Aug","Sept","Okt","Nov","Dez"],
        ["Montag","Dienstag","Mittwoch","Donnerstag","Freitag","Samstag","Sonntag"],
        ["Mo","Di","Mi","Do","Fr","Sa","So"])

@with_names org_ts = Either(
    [ TextParse.DateTimeToken(DateTime,DateFormat("y-m-d e H:M",l))
      for l in ("english","german") ])

@with_names org_date = Either(
    [ TextParse.DateTimeToken(DateTime,DateFormat("y-m-d e",l))
      for l in ("english","german") ])

org_ts_date = Either(org_ts, org_date)
org_ts_regexp = Sequence("<", org_ts_date,">")[2]
org_ts_regexp_inactive = Sequence(2,"[", org_ts_date,"]")
org_ts_regexp_both = Either(org_ts_regexp,org_ts_regexp_inactive)



pname = !re"[^:]+"
@with_names property = Sequence(
    indentation,re":",
    # 3
    pname, ":", whitespace,
    # 6 
    !inline, newline) do v
        Symbol(v[3])=>(v[6]::String)
    end


global_property = Sequence(
    whitespace_maybe,"#+",
    pname, ":", whitespace,
    !inline, newline) do v
        Symbol(v[3])=>(v[6]::String)
    end

function minutes(x,multipliers=reverse([365,24,60,1]))
    if length(x)==0
        0
    else
        m = 0
        f = 1
        for i in lastindex(x):-1:1
            f=f*multipliers[1+lastindex(x)-i]
            m+=f*x[i]
        end
        m
    end
end

@with_names clockentry = (Sequence(
    indentation,re"CLOCK: "i,
    # 3
    indentation,
    :start => org_ts_regexp_both,
    :stop => Optional(Sequence(2,"--",org_ts_regexp_both)),
    :duration => Optional(Sequence(2,re" * => *",map(minutes,join(Repeat(TextParse.Numeric(Int)),":")))),
    newline;
))

noheadline = re"(?:\*+[^* \n\t][^\n]*|[^\n*][^\n]*|)"


properties_parser =
    Sequence(
        5,
        indentation,re":PROPERTIES:"i, indentation, newline,
        Repeat(property),
        indentation,re":END:"i, indentation, newline)
link=link_label = !!re"[^][]+"
@with_names blink_type = 
    lowersymbol |> 
    !re"(bibtex|cite(?:ay|np|[afy])?|d(?:epends|o(?:cview|i))|elisp|f(?:ile(?:\+(?:(?:emac|sy)s))?|tp)|h(?:elp|ttps?)|i(?:d|n(?:clude|fo))|mailto|n(?:ews|otmuch(?:-search)?)|p|shell|w3m|zotero)"
@with_names org_link =
    Either(
        Sequence("[[",link,']',
                 Optional(Sequence(2,'[',link_label,']')),
                 "]"),
        Sequence("<",blink_type,':',
                 Optional(!!Sequence(
                     re"[^>\n]*",
                     Repeat(
                         Sequence(
                             re"\n[ \t]*",
                             !!re"[^> \t\n][^>\n]*")))),
                 ">"),
        Sequence("<",blink_type,
                 ':',
                 !!Sequence(
                     !!re"[^][ \t\n\()<>]+",
                     !!Either(re"\([[:word:]0-9_]+\)",
                              re"[^[:punct:] \t\n]|/"),
                     newline),
                 "")) do v
                         Token(v[2], v[4])
                     end


## not starting at ^ for use in splitter!
## org_link = emacs_re("org-any-link-re")
        
@with_names org_radio_target = instance(
    Token, 
    Sequence(2, "<<<", !re"[^<>\r\n \t]|[^<>\r\n \t][^<>\r\n]*[^<>\r\n \t]", ">>>"),
    :id
    #  emacs_re("org-radio-target-regexp")
    )

@with_names org_macro = instance(
    Token,
    Sequence(2, "{{{", !re"[^{}\r\n \t]|[^{}\r\n \t][^{}\r\n]*[^{}\r\n \t]", "}}}"),
    :macro
    #  emacs_re("org-radio-target-regexp")
    )

content = Repeat(
    Either{LineContent}(
        org_link,
        org_radio_target,
        org_macro,
        default_tokens(),
        instance(Token,!CharNotIn("\n"),:unknown)
    ))

@with_names content_line = Sequence(
    !!re"[ \t]*", 
    content, !newline) do v
        Line(NamedString[NamedString(:whitespace,v[1])], v[2], v[3])
    end;

content_line("hello\n")

result_type(content_line)

comm_hash = !re"#[^+]"

@with_names comment = Sequence(
    ## :indent =>
    Sequence(
        indentation,
        comm_hash,
        Optional(whitespace)) do x
    NamedString(:comment,x[1]*x[2]*x[3])
    end,
    ## :tokens =>
    content, !newline) do v
        Line(NamedString[v[1]], v[2], v[3])
    end

list_item =  
        map(!!Sequence(indentation,Either("-","+",enum_label),re"[ \t]+")) do v
            NamedString(:list, v)
        end

@with_names list_line = Sequence(
    # :indent =>
    list_item,
    # :tokens =>
    content, !newline) do v
        Line(NamedString[v[1]], v[2], v[3])
    end;


line_parsers = [ comment, list_line, content_line ];
@syntax line_parser = Either(line_parsers...);
result_type(line_parser)


drawer_name = !!re"[-[:alnum:]_]+"



wrap_line(v::Vector{Line{NamedString,T}},block_indent::NamedString...) where T =
    Line{NamedString,T}[ Line{NamedString,T}(
        NamedString[ block_indent..., x.prefix... ],
        x.tokens)
      for x in v ]

@with_names drawer = map(
    Paragraph{NamedString,LineContent},
    Sequence(
        # Paragraph{Token,LineContent},
        indentation,":",
        # 3
        drawer_name,":",indentation, newline,
        # 7 
        Repeat_until(line_parser,indentation*":END:"),
        # Paragraph{Token,LineContent},
        indentation, newline)) do v
            block_indent = [ NamedString(:whitespace, v[1]),
                             NamedString(:orgdrawer, v[3]) ]
            wrap_line(v[7],block_indent...)
        end


@with_names logbook_parser = Sequence(
    5,
    #Vector{String},
    indentation,re":LOGBOOK:"i,indentation, newline,
    # 5
    Repeat_until(Either(clockentry, line_parser),indentation*":END:"),
    indentation, newline)

@with_names planning_parser = Repeat(
    Sequence(#Pair{Symbol,String},
             Sequence(
                 2,
                 indentation,
                 map(lowersymbol,
                     caseless(Either("CLOSED","DEADLINE","SCHEDULED"))),
                 ":"
             ), re"[ \t\n\r]*",
             org_ts_regexp_both, re"[ \t\n\r]*"
             ) do v
    Symbol(v[1])=>v[3]
    end)

struct OrgEntry
    #order::Int64
    level::Int64
    prio::String
    todo::Union{Missing,Symbol}
    title::Array{AbstractToken,1}
    tags::Array{Symbol,1}
    planning::result_type(planning_parser)
    #    icon::String
    properties::result_type(properties_parser)
    logbook::result_type(logbook_parser)
    body::Array{Array{Line{NamedString,AbstractToken},1},1}
end




# Blocks
# Like greater blocks, pattern for blocks is:

# #+BEGIN_NAME DATA
# CONTENTS
# #+END_NAME
# NAME cannot contain any whitespace character.

# If NAME is “COMMENT”, it will be a “comment block”. If it is “EXAMPLE”, it will be an “example block”. If it is “EXPORT”, it will be an “export block”. If it is “SRC”, it will be a “source block”. If it is “VERSE”, it will be a “verse block”.

# DATA can contain any character but a new line. It can be ommitted, unless the block is either a “source block” or an “export block”.


# DATA can contain any character but a new line. It can be ommitted, unless the block is either a “source block” or an “export block”.
# In the latter case, it should be constituted of a single word.
# In the former case, it must follow the pattern “LANGUAGE SWITCHES ARGUMENTS”, where SWITCHES and ARGUMENTS are optional.
# LANGUAGE cannot contain any whitespace character.
# SWITCHES is made of any number of “SWITCH” patterns, separated by blank lines.
# A SWITCH pattern is either “-l ”FORMAT“”, where FORMAT can contain any character but a double quote and a new line, “-S” or “+S”, where S stands for a single letter.
# ARGUMENTS can contain any character but a new line.
# CONTENTS can contain any character, including new lines. Though it will only contain Org objects if the block is a verse block. Otherwise, CONTENTS will not be parsed.

@with_names block = after(
    Sequence(
        # 1
        indentation, 
        re"#\+begin_"i,
        # 3
        !!drawer_name, indentation, newline),
    Vector{Line{NamedString,LineContent}}) do prefix
        nam = prefix[3]
        map(Repeat_until(
            line_parser,
            Sequence(
                indentation,
                re"#\+end_"i,
                nam,
                indentation, newline))
            ) do v
                wrap_line(v, NamedString(:orgblock,nam))
            end
    end;


@with_names named =
    map(Paragraph{NamedString,LineContent},
        Sequence(
        # Paragraph{Token,LineContent},
        indentation,
        re"#\+name:"i, indentation,
        !!inline, newline,
            block)) do v
                            wrap_line(v[6], NamedString(:name,v[4]))
        end




function make_paragraph(v)
    L = Line{NamedString,LineContent}
    v_ = convert(Vector{L}, v )
    empty = Line([NamedString(:whitespace,"")], LineContent[],"\n")
    par_starts =
        [ i+1 for i = 1:(length(v_)-1)
          if v_[i]==empty ]
    return Vector{L}[ v_[(i==1 ? 1 : par_starts[i-1]):(i>lastindex(par_starts) ? lastindex(v_) : par_starts[i]-1) ]
             for i=1:(lastindex(par_starts)+1)
             ]
end

atlinestart = NegativeLookahead(CombinedParsers.Regexp.at_linestart*"*")
paragraphs(blocks, line_parsers) =
    map(
        Vector{Paragraph{NamedString,LineContent}},
        Repeat(
            ## make blocks single-entry paragraphs (for now)
            Repeat(
                Sequence(
                    2,
                    atlinestart,
                    Either(blocks...,
                           map(v -> [v], Either(line_parsers...))
                           ))))
    ) do v
        make_paragraph(vcat(vcat(v...)...))
        # , log = true
        ## !! This works nice!
    end

blocks = [named, block, drawer];


body_parser = # tok(Regex(rep(noheadline*newline)),
           ## collect not not-headlines
    paragraphs([named, block, drawer],
               line_parsers )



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

function org(todo=collect(string.(keys(todo_icons))))
    ## @info "parsing with $todo"
    
    # PRIORITY is a priority cookie, i.e. a single letter preceded by a hash sign # and enclosed within square brackets.
    @with_names priority = Sequence(2,"[#",!re"[A-Z0-9]",re"\] ?")

    ## emacs_re("org-priority-regexp")

    # TITLE can be made of any character but a new line. Though, it will match after every other part have been matched.
    # @with_names title = !re"[^\n]*"

    # TAGS is made of words containing any alpha-numeric character, underscore, at sign, hash sign or percent sign, and separated with colons.
    @with_names tag = map(Symbol, !re"[[:alnum:]_@#%]+")
    @with_names tags = Sequence(":", join(tag,":"),":")[2]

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
            :planning => planning_parser,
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

keyword = map(Symbol,!re"[^\| \n]+")
todo_def  = Sequence(
    re"#\+TODO:", whitespace_maybe,
    :todo => join(keyword, re" +"),
    :done => Optional(Sequence(2,re" *\| *", join(keyword, re" +"))),
    newline)

function bykey(x::AbstractVector{<:Pair{Symbol,<:Any}})
    r = Dict{Symbol,Vector}()
    for (k,v) in x
        if haskey(r,k)
            push!(r[k],v)
        else
            r[k] = [v]
        end
    end
    r
end

WithFirst(first::Symbol, second) =
    map(with_name(first,second)) do v
        first => v
    end

header = map(bykey,
             Repeat(Either(
                 WithFirst(:todo_keywords, todo_def),
                 WithFirst(:properties, global_property),
                 WithFirst(:body, body_parser))
             ))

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
    map(Repeat(org(todo).entry)) do hs
        ## head,v
        t = Trie{Int,OrgEntry}(
            OrgEntry(
                0,
                "B",
                missing,
                [],
                [],
                [],
                get(head,:properties,[]),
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
