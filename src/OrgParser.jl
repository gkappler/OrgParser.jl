module OrgParser

import Nullables: Nullable, isnull
## using Parameters


using ParserAlchemy
import ParserAlchemy: whitespace, word, number, delimiter, inline, newline, emptyline, indentation
import ParserAlchemy: seq_vcat, enum_label

using ParserAlchemy.Tokens
import ParserAlchemy.Tokens: tokenstring

using VectorDicts

############################################################
## Org Mode Tuple Types 

export OrgEntry
OrgEntry = NamedTuple{(:level, :order, :prio, :todo, :title, :tags, :icon, :properties, :planning, :logbook, :body),
                      Tuple{Int64,Int64,String, Union{Missing,Symbol},Array{LineContent,1},Array{Symbol,1},String,VectorDict{Symbol,String},VectorDict{Symbol,String},Array{String,1},Body{Token,LineContent}}}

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
Base.print(io::IO, m::MIME, a...) =
    for x in a
        show(io,m,x)
    end
Base.show(io::IO, x::Type{OrgEntry}) = print(io,"OrgEntry")
function Base.show(io::IO, x::OrgEntry)
    compact = get(io, :compact, false)
    !compact && print(io,repeat('*',x.level)," ")
    isnull(x.todo) || printstyled(io, x.todo === missing ? "" : x.todo, " " ; bold=true,
                                  color=:yellow)
    tags = isempty(x.tags) ? "" : "       :" * join(x.tags, ":") *":"
    print(io, x.title, tags)
    if !compact && !isempty(x.properties)
        print(io,"\n",
              ":PROPERTIES:\n",
              join([ ":" * string(kv.first) * ":  " * string(kv.second)
                     for kv in x.properties],"\n"),
              "\n:END:"
              )
    end
    !compact && print(io,"\n", mapWithIndent(x.body))
end
Base.show(io::IO, m::MIME"text/markdown", x::TokenString) =    print(io,m,x...)
Base.show(io::IO, m::MIME"text/markdown", x::Union{AbstractString,Char,Number}) =    print(io,x)
Base.show(io::IO, m::MIME"text/markdown", x::OrgEntry) =    print(io,m,repeat('#',x.level)," ",x.title, "       ", join(x.tags, " : ") ,"\n",x.body)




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
stars       = r"\*+" ## space handled elsewhere


# KEYWORD is a TODO keyword, which has to belong to the list defined in org-todo-keywords-1. Case is significant.
## TODO function

# PRIORITY is a priority cookie, i.e. a single letter preceded by a hash sign # and enclosed within square brackets.
priority = r".*?(\[#([A-Z0-9])\] ?)"

## emacs_re("org-priority-regexp")

# TITLE can be made of any character but a new line. Though, it will match after every other part have been matched.
title = r"[^\n]*"

# TAGS is made of words containing any alpha-numeric character, underscore, at sign, hash sign or percent sign, and separated with colons.
tag = instance(Symbol, (v,i) -> Symbol(v), r"[[:alnum:]_@#%]+")
tags = seq(":", rep1(seq(tag, ":"; transform=1));
           transform = 2)



import ParserAlchemy.Tokens: tokenstring

Link(x::Pair) = Token(Symbol(x.first), x.second)


# emacs_re("org-planning-line-re")
org_planning_line_re =
    instance(String,(v,i)->v[1],
             r"^[ \t]*((?:CLOSED|DEADLINE|SCHEDULED)):"i)
org_ts_regexp_both =
    instance(
        String, (v,i)->v[1],
        r"[[<]([0-9]{4}-[0-9]{2}-[0-9]{2} ?[^]\n\n>]*?)[]>]")
org_ts_regexp = r"<([0-9]{4}-[0-9]{2}-[0-9]{2} ?[^\n\n>]*?)>"
org_ts_regexp_inactive = r"\[([0-9]{4}-[0-9]{2}-[0-9]{2} ?[^\n\n>]*?)\]"

planning = instance( VectorDict{Symbol,String},
                     rep(
                         seq(Pair{Symbol,String},
                             indentation,
                             org_planning_line_re, r"[ \t\n\r]*",
                             org_ts_regexp_both, r"[ \t\n\r]*";
                             combine=false,
                             transform = (v,i) -> Symbol(v[2])=>v[4]
                             )) )

property = seq(
    Pair{Symbol,String},
    indentation,r":",
    # 3
    r"[^:]+", r":", whitespace,
    # 6 
    inline, newline;
##    log=true,
    transform = (v,i) -> Symbol(v[3])=>String(v[6]))

noheadline = r"(?:\*+[^* \n\t][^\n]*|[^\n*][^\n]*|)"


properties = seq(
    VectorDict{Symbol,String},
    indentation,r":PROPERTIES:"i, indentation, newline,
    rep(property),
    indentation,r":END:"i, indentation, newline;
    combine=true, ## log=true,
    transform = (x,i)-> VectorDict(x[5]))

## not starting at ^ for use in splitter!
## org_link = emacs_re("org-any-link-re")
org_link =
    instance(Token, (v,i) -> v[2] => v[4],
             r"(\[\[([^][]+)\](\[([^][]+)\])?\])|(<(bibtex|cite(?:ay|np|[afy])?|d(?:epends|o(?:cview|i))|elisp|f(?:ile(?:\+(?:(?:emac|sy)s))?|tp)|h(?:elp|ttps?)|i(?:d|n(?:clude|fo))|mailto|n(?:ews|otmuch(?:-search)?)|p|shell|w3m|zotero):([^>
]*(?:
[ 	]*[^> 	
][^>
]*)*)>)|(\<(bibtex|cite(?:ay|np|[afy])?|d(?:epends|o(?:cview|i))|elisp|f(?:ile(?:\+(?:(?:emac|sy)s))?|tp)|h(?:elp|ttps?)|i(?:d|n(?:clude|fo))|mailto|n(?:ews|otmuch(?:-search)?)|p|shell|w3m|zotero):([^][ 	
\()<>]+(?:\([[:word:]0-9_]+\)|([^[:punct:] 	
]|/))))
")

org_radio_target = instance(
    Token, (v,i) -> :id => v[1],
    r"<<<([^<>\r\n \t]|[^<>\r\n \t][^<>\r\n]*[^<>\r\n \t])>>>"
    #  emacs_re("org-radio-target-regexp")
    )

org_macro = instance(
    Token, (v,i) -> :macro => v[1],
    r"\{\{\{([^{}\r\n \t]|[^{}\r\n \t][^{}\r\n]*[^{}\r\n \t])\}\}\}"
    #  emacs_re("org-radio-target-regexp")
    )

content = instance(
    Vector{LineContent},
    (v,i) -> tokenize(splitter(
        org_link,
        splitter(org_radio_target,
                 splitter(org_macro,
                          tokenstring;
                          transform = seq_vcat);
                 transform = seq_vcat), 
        transform = seq_vcat),v),
    parser(inline))

content_line = seq(
    Line{Token,LineContent},
    # :indent =>
    instance(Vector{Token},
             (v,i) -> [Token(:whitespace,v)],
             r"^[ \t]*"),
    # :tokens =>
    content, newline;
    transform = (v,i) -> Line(v[1], v[2], v[3]))

comm_hash = r"#[^+]"
comment = seq(
    Line{Token,LineContent},
    ## :indent =>
    seq(Vector{Token},
        indentation,
        comm_hash,
        opt(whitespace);
        transform = (x,i) -> [ Token(
            :comment,
            x[1]*x[2]*x[3]) ]),
    ## :tokens =>
    content, newline;
    transform = (v,i) -> Line(v[1], v[2], v[3]))

list_item = instance(
    Vector{Token},
    (v,i) -> [ Token(:list, v) ],
    Regex(seq(r"^ *",alt(r"[-+]",enum_label),r"[ \t]+")))

list_line = seq(
    Line{Token,LineContent},
    # :indent =>
    list_item,
    # :tokens =>
    content, newline;
    transform = (v,i) -> Line(v[1], v[2], v[3]))


line_parsers = [ comment, list_line, content_line ]
line_parser = alt(Line{Token,LineContent}, line_parsers...)

clockentry = seq(
    String,
    indentation,r"CLOCK: "i,
    # 3
    inline, indentation, newline;
    ## :from => timstamp, "--",
    ## :to => timstamp,
    ## whitespace,"=>", whitespace,
    ## :duration => inline, newline;
    combine=true,
    transform = (v,i)->v[3])

drawer_name = r"[-[:alnum:]_]+"


drawer_contents = not(r":END:"i,noheadline*newline)

drawer = seq(
    Paragraph{Token,LineContent},
    indentation,":",
    # 3
    drawer_name,":",indentation, newline,
    # 7 
    rep(Paragraph{Token,LineContent},drawer_contents; 
        transform =
        (v,i) -> [ tokenize(line_parser,x)
                   for x in v ]),
    indentation,":END:",indentation, newline;
    transform = (v,i) -> let  block_indent=Token(Symbol(v[3]*"_drawer"), v[1])
    [ Line{Token,LineContent}([ block_indent, x.indent... ],
                        x.tokens)
      for x in v[7]
      ]
    end)

logbook = seq(
    Vector{String},
    indentation,r":LOGBOOK:"i,indentation, newline,
    # 5
    rep(drawer_contents; transform=seq_vcat),
    indentation,r":END:"i,indentation, newline;
    transform = (x,i)->x[5])


block_contents = not(r"#\+end_"i, noheadline*newline)

named = seq(
    Paragraph{Token,LineContent},
    indentation,
    r"#\+name:"i, indentation,
    # 4
    inline, indentation, newline,
    r"#\+begin_"i,
    # 8
    drawer_name, indentation, newline,
    # 11
    rep(Paragraph{Token,LineContent},
        block_contents;
        ## ## TODO: TokenString for nested lines in blocks!
        transform= (v,i) -> [ tokenize(line_parser,x)
                              for x in v ]),
    r"#\+end_"i, drawer_name, opt(indentation), newline;
    transform = (v,i) -> let block_indent=Token(Symbol(v[4]*"_"*v[8]), v[1])
    [ Line{Token,LineContent}([ block_indent, x.indent... ],
                        x.tokens)
      for x in v[11]
      ]
    end)


# Blocks
# Like greater blocks, pattern for blocks is:

# #+BEGIN_NAME DATA
# CONTENTS
# #+END_NAME
# NAME cannot contain any whitespace character.

# If NAME is “COMMENT”, it will be a “comment block”. If it is “EXAMPLE”, it will be an “example block”. If it is “EXPORT”, it will be an “export block”. If it is “SRC”, it will be a “source block”. If it is “VERSE”, it will be a “verse block”.

# DATA can contain any character but a new line. It can be ommitted, unless the block is either a “source block” or an “export block”.


block = seq(
    Paragraph{Token,LineContent},
    indentation,
    r"#\+begin_"i,
    # 3
    drawer_name, indentation,
    # 5
    r"[^\n]*", newline,
    # 7
    rep(Paragraph{Token,LineContent},
        block_contents;
        ## ## TODO: TokenString for nested lines in blocks!
        transform= (v,i) -> [ tokenize(line_parser,x)
                              for x in v ]),
    r"#\+end_"i, drawer_name, indentation, newline;
    transform = (v,i) -> let block_indent=Token(Symbol(v[3]), v[1]*v[5])
    [ Line{Token,LineContent}([ block_indent, x.indent... ],
                        x.tokens)
      for x in v[7]
      ]
    end)

## todo: remove 
seq_vcat(::Type{T}, x::NamedTuple) where T = seq_vcat(convert(T,x))
seq_vcat(::Type{T}, x::T) where T = T[ x ]
seq_vcat(::Type{T}, x::Vector{T}) where T = seq_vcat.(T, x)
seq_vcat(::Type{T}, x::Vector{S}) where {T,S} = seq_vcat(seq_vcat.(T, x))
seq_vcat(::Type{T}, x::Vector{Vector{S}}) where {T,S} = seq_vcat(seq_vcat.(T, x))

function make_paragraph(v)
    v_ = convert(Vector{Line{Token,LineContent}}, v )
    empty = Line(Token[Token(:whitespace,"")], LineContent[],"\n")
    par_starts =
        [ i+1 for i = 1:(length(v_)-1)
          if v_[i]==empty ] 
    return [ v_[(i==1 ? 1 : par_starts[i-1]):(i>lastindex(par_starts) ? lastindex(v_) : par_starts[i]-1) ]
             for i=1:(lastindex(par_starts)+1)
             ]
end

paragraphs(blocks, lines) = rep(
    Vector{Paragraph{Token,LineContent}},
    ## make blocks single-entry paragraphs (for now)
    rep(alt(blocks...,
            instance(Vector{Line}, (v,i) -> Line[v], alt(lines...))
            ))
    ; transform = (v,i) -> make_paragraph(vcat(vcat(v...)...)) # , log = true
    ## !! This works nice!
)

body = tok(Regex(rep(noheadline*newline)),
           ## collect not not-headlines
           paragraphs([named, block, drawer],
                      line_parsers ))




# DATA can contain any character but a new line. It can be ommitted, unless the block is either a “source block” or an “export block”.



# In the latter case, it should be constituted of a single word.

# In the former case, it must follow the pattern “LANGUAGE SWITCHES ARGUMENTS”, where SWITCHES and ARGUMENTS are optional.

# LANGUAGE cannot contain any whitespace character.

# SWITCHES is made of any number of “SWITCH” patterns, separated by blank lines.

# A SWITCH pattern is either “-l ”FORMAT“”, where FORMAT can contain any character but a double quote and a new line, “-S” or “+S”, where S stands for a single letter.

# ARGUMENTS can contain any character but a new line.

# CONTENTS can contain any character, including new lines. Though it will only contain Org objects if the block is a verse block. Otherwise, CONTENTS will not be parsed.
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

import DataStructures: SortedDict
import ParserAlchemy: remove_null
export org
function org(a...; default=nothing,
             kw...)
    if default !== nothing
        default_constructor = (;kw... ) -> convert(default,(; kw...))
    else
        @warn "provide default type conversion, e.g. OrgEntry named tuple" maxlog=1
        default_constructor = (;kw... ) -> (; kw...)
    end

    constructors = Dict{Symbol,Function}(
        [ c for c in kw if c.second isa Function ]...,
        ## todo: 
        [ c => default_constructor for c in a if c isa Symbol ]...,
        [ Symbol(c) => default_constructor for c in a if c isa AbstractString ]...,
        [ c => default_constructor for c in keys(todo_icons) ]...,
        [ ( c.first => (;kw...) -> convert(c.second, (;kw...)) )
          for c in kw if c.second isa Type ]...,
    )


    todo = keys(constructors)
    ## @info "parsing with $todo"
    headline = seq(
        NamedTuple, 
        :level => stars, whitespace,
        :prio => instance(String, (v,i) -> isempty(v) ? "B" : v[2],
                          opt(priority, default=String[])),
        :todo => opt(instance(Symbol, (v,i) -> v, alt([ string(x) for x in todo ]...))),
        opt(whitespace),
        :title_tags => alt(seq(NamedTuple, :title => content, opt(whitespace),
                               :tags => tags, indentation, newline; combine=true),
                           seq(NamedTuple, :title => content, opt(whitespace),
                               :tags => opt(tags; default=Symbol[]), newline))
    )

    function merge_org_entry(v,i)
        v_ = (; ([ remove_null(x) for x in v ])...)
        h = v_.headline
        icon = get(v_.properties, :icon) do
            get( todo_icons, h.todo, "" )
        end
        C = get( constructors, h.todo, default_constructor )
        r=C(; icon=icon,
            level=length(h.level), prio=h.prio, todo=h.todo,
            h.title_tags...,
            planning = v_.planning,
            logbook = v_.logbook,
            # [ k =>w for (k,w) in pairs(v_) if k!=:headline ]...,
            # body_fields = Dict(body_fields),
            body= v_.body,
            order = i,
            properties = v_.properties
            )
    end

    entry    = seq(
        OrgEntry, ## transform return type
        :headline => headline,
        :planning => planning,
        :properties => opt(properties),
        :logbook => opt(logbook),
        :body => body
        ; transform=merge_org_entry)
    
    
    (;
     title       = title,
     tags        = tags,
     headline    = headline,
     property    = property,
     properties  = properties,
     comment     = comment,
     list_line   = list_line,
     content     = content,
     line_parser = line_parser,
     named       = named,
     body        = body,
     entry       = entry,planning=planning
     )
end 

export body_fields
body_fields(o) = [ t.name => t.value
                for p in o.body
                for l in p
                for t in l.tokens ## trycatch? assumes all lines!!!
                if t isa Token && !(t.name in [:literal, :delimiter])  ]

keyword = r"[^\| \n]+"
todo_def  = seq(NamedTuple,
                r"#\+TODO:", whitespace,
                :todo => rep_delim_par(keyword, r" +"),
                :done => opt(r" *\|",
                             rep_delim_par(keyword, r" +");
                             default=String[],
                             transform_seq=2),
                newline;
                log=false, transform = :instance)
header = instance(NamedTuple, 
                  rep(alt(
                      :todo_keywords => todo_def,
                      :ignored => r"^(?:[^*\n][^\n]*\n|\n)");
                      log=false))
    
target_pattern =
    seq(NamedTuple,
        :file => tok(r".*\.org", content),
        :headline => opt(seq("/* ", content; transform = 2)); combine=true)

export parse_org
function parse_org(s; todo_keywords= Symbol["TODO","DONE",
               "START", "FRONT", "STURM", "TODO", "FERTIG", "ABBRUCH", "DELEG", "DONE",
               "ORDNE", "TEXTEN", "EINARBEITEN", "VERBESSERN", "PRÜFEN", "DRAFT", "TRANSCRIBE",
               "WIEDER", "SOMEDAY", "MAYBE", "HORIZONT",
               "RECHERCHIERE", "KAUFE", "LESE", "WEITERLESE", "QUELLE", "EXCERPT",
               "COMMUN", "WARTEN", "ENTSCHEIDE", "KLÄREN", "FRAGE", "ANMERK",
               "PERSON", "DOCUMENT", "PRESENTATION", "REPORT", "MSTONE", "RESULT", "OBJECTIVE", "PROJECT"
               ], subst=Dict{Symbol, Any}(), kw...)
    n=lastindex(s)
    head, i = tryparsenext(header,s,1,n)
    ## @info "org head start" s[i:min(end, i+100)]
    ## @info "org header" value(head)
    ## println(s[firstindex(s):i])
    todo = if isnull(head) || !( :todo_keywords in propertynames(get(head) ))
        todo_keywords
    else
        head = get(head)
        [ Symbol(replace(kw, r"\(.*\)$"=>""))
                for kw in [head.todo_keywords.todo..., head.todo_keywords.done...]
                ]
    end
    O=org(todo...;kw... )
    ## file     = seq(header, rep(entry))
    
    entries, i = tryparsenext(rep(O.entry), s, i, n)
    entries_ = get(entries)
    if i<n
        print(s[max(1,i-100):i])
        @warn "org parsing stopped here"
        print(s[i:min(n,i+500)])
    end
    entries_
end






"""
preliminary line type implementation with tokens. todo: make structs!!!!
"""
function line_enclosing(x)
    parts = split(string(variable(x)), "_")
    if lastindex(parts)==2
        if parts[2]=="drawer"
            ( typ = :drawer, env=parts[1], variable = nothing, indent = 0 )
        else
            ( typ = :block, env=parts[2], variable = parts[1], indent = 0 )
        end
    elseif lastindex(parts)==1 && ! (parts[1] in ["whitespace", "list"])
        ( typ = :block, env = parts[1], variable = nothing, indent = 0 )
    else
        ( typ = variable(x), env = nothing, variable = nothing, indent = lastindex(value(x)) )
        ## nothing
    end
end

# line_enclosing(x)
function orgLine(is::Vector{Token}, ts::Vector{String})::Vector{String}
    if isempty(is)
        String[ ts..., "\n" ]
    else
        l=first(is)
        inner = orgLine(is[2:end], ts)
        e = line_enclosing(l)
        name = e.variable === nothing ? "" : "#+name: " * e.variable * "\n"
        if e.typ == :block
            String[ name, "#+begin_", e.env, "\n",
                    inner...,  "#+end_", e.env, ""
                    ]
        elseif e.typ == :drawer
            String[ ":", e.env, ":\n", inner..., ":END:" ]
        else
            String[ string(l), inner... ]
            # error(string(is))
        end
    end
end

## todo:


struct Renderer{A}
    f::Function
    make_line::Function
    inter_line::Vector{A}
end



@enum IndentStrategy  NewParagraph NewIndent Append
function indentStrategies(prevli::Token, li::Token, suffix::Vector{Token})
    e = line_enclosing(li)
    pe = line_enclosing(prevli)
    if e.typ === :whitespace
        if pe.typ in [:drawer, :block]
            ( NewParagraph, suffix )
        elseif length(value(li)) == length(value(prevli))
            ( Append, suffix )
        else
            ( NewIndent, suffix )
        end
    elseif e.typ == :list
        if pe.typ == :block
            ( NewParagraph, suffix )
        else
            ( NewIndent, suffix )
        end
    elseif e.typ in [:drawer, :block]
        if li == prevli
            nothing            
        else
            ( NewParagraph, suffix )
        end
    end
end

import BasePiracy
import BasePiracy: modify, ID
CharInOrgTrie{T}=NamedTuple{(:id_path, :par, :line, :token, :char), Tuple{Vector{ID{T}}, Int, Int, Int, Int}}
export mapWithIndent
# function mapWithIndent(par::Int, lines::Vector{Line}, past_lines::Vector{A}, current_indent::TokenString, current_line::Vector{A} ) where A
#     mapWithIndent(
#         Renderer{String}(string,orgLine),
#         (id_path=ID[], par=par, line=0, token=0, char=0),
#         lines, past_lines, current_indent, current_line )
# end
function mapWithIndent(par::T) where {T <: Body}
    join(join.(mapWithIndent(
        Renderer{String}((p,x) -> [ string(x) ], orgLine, []),
        (id_path=ID{String}[], par=i, line=0, token=0, char=0),
        par[i], String[], [Token(:whitespace,"")], String[] )
                for i in 1:length(par)
                ), "\n") * "\n"
end

function mapWithIndent(r::Renderer{A}, here::CharInOrgTrie{Ti}, lines::P, past_lines::Vector{A}, current_indent::Vector{Token}, current_line::Vector{A} ) where {Ti, A, P <: Paragraph }
    @assert past_lines !== nothing
    if (isempty(lines))
        vcat(past_lines,
             r.make_line(current_indent, A[ current_line..., r.inter_line... ])
             )
    else
        line = first(lines)
        differing_indent =
            filter( x -> x!==nothing,
                    [ indentStrategies(current_indent[i], line.indent[i], current_indent)
                      for i in 1:min(lastindex(line.indent),lastindex(current_indent)) ]
                    )


        ( strategy, indent_part ) =
            isempty(differing_indent) ? ( Append, [] )  : ( first(differing_indent) )

        ## todo: foldl with point
        
        line_elements =
            vcat(Vector{A}[ r.f( modify(here; token=i), line.tokens[i])
              for i in 1:lastindex(line.tokens)
              ]...)

        nextline = modify(here; line = here.line + 1 )
        ( lines_, indent_::Vector{Token}, tokens_::Vector{A} ) =
            if strategy==Append
                ( past_lines
                  , current_indent
                  , if isempty(current_line)
                  line_elements
                  else
                  A[ current_line..., r.inter_line..., line_elements... ]
                  end
                  )
            else# if strategy==NewIndent
                currentline = r.make_line(indent_part, current_line)
                ( A[ past_lines..., currentline... ]
                  , line.indent
                  , line_elements
                  )
            # elseif strategy==NewParagraph
            #     if isempty(current_line)
            #         (  past_lines 
            #            , line.indent
            #            , line_elements
            #            )
            #     else
            #         ( A[ past_lines...
            #              , r.inter_line...
            #              , r.make_line(indent_part,
            #                            A[ current_line...,
            #                               r.inter_line...
            #                               ] )... ]
            #            , line.indent
            #            , line_elements
            #           )
            #     end
            end
        ##@info "" current_line lines_ indent_ tokens_
        mapWithIndent(r, nextline, lines[2:end], lines_, indent_, tokens_  )
    end
end

##import Base: join
## export join
## Base.convert(x::TokenString) = Token(:tokenstring, join(x,"\n"))
## Base.join(x::Paragraph) = Token(:paragraph, join(x,"\n"))

end # module
