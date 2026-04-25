module Parsers


import ..OrgParser: ID
using CombinedParsers
using CombinedParsers.Regexp
import CombinedParsers: whitespace_maybe, whitespace_horizontal, word, inline, at_lineend

using CombinedParserTools
#import CombinedParserTools: enum_label

import CombinedParserTools: Line

OrgLine = Line{NamedString, LineContent}
struct Link{L,D} <: AbstractToken
    link::L
    description::D
end
Link(x::Pair) = Link(x.first, x.second)

const consume_lineend = Either("\r\n", "\n", AtEnd())

number = !!re"[1-9][0-9]*"
whitespace = whitespace_horizontal
indentation = whitespace_maybe
emptyline = !!(whitespace_maybe * consume_lineend)
############################################################
## Org Mode Tuple Types 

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
@with_names priority = Sequence(2,"[#",!re"[A-Z0-9]",re"\] ?")

headline(todo::Vector{<:AbstractString}, a...; kw...) =
    headline(map(Symbol, !Either(todo)), a...; kw...) 

# ∇ THE HEADLINE FIX: Spec-compliant order, and O(1) title String parsing with Lookahead
headline(todo::CombinedParser=!re"[A-Z_]+", content = nothing) =
    Sequence(
        :level => map(length,stars), whitespace,
        :todo => Optional(map(Symbol,Sequence(1,todo,whitespace))),
        :prio => Optional(Sequence(1,priority,whitespace); default = ""),
        :title => !re"[^\n]*?(?=(?:[ \t]+:[a-zA-Z0-9_@#%:]+:|[ \t]+)?(?:$|\r?\n))",
        :tags => Optional(
            Sequence(2, whitespace_maybe, tags); default=Symbol[]),
        indentation,
        consume_lineend
    )

import CombinedParserTools: tokenstring


lowersymbol(v) = lowercase(v)::String


using Dates
using TextParse

Dates.LOCALES["german"] =
    Dates.DateLocale(
        ["Januar","Februar","März","April","Mai","Juni","Juli","August","September","Oktober","November","Dezember"],
        ["Jan","Feb","Mär","Apr","Mai","Jun","Jul","Aug","Sept","Okt","Nov","Dez"],
        ["Montag","Dienstag","Mittwoch","Donnerstag","Freitag","Samstag","Sonntag"],
        ["Mo","Di","Mi","Do","Fr","Sa","So"])

inactive_ts_format = DateFormat("[Y-mm-dd e HH:MM]","english")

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

clockentry = NamedParser(
    :clockentry,
    Sequence(
        indentation,re"CLOCK: "i,
        # 3
        indentation,
        :start => org_ts_regexp_both,
        :stop => Optional(Sequence(2,"--",org_ts_regexp_both)),
        :duration => Optional(Sequence(2,re" * => *",map(minutes,join(Repeat(TextParse.Numeric(Int)),":")))),
        at_lineend;
    ))

# function Base.show(io::IO, t::Union{result_type(clockentry),result_type(clockentry),NamedTuple{(:start,:stop,:duration)}})
#     print(io, "CLOCK: ",
#           Dates.format(t.start,inactive_ts_format))
#     if t.stop !== missing
#         print(io, "--",
#               Dates.format(t.stop,inactive_ts_format))
#         if t.duration !== missing
#             print(io, " => ",
#                   div(t.duration, 60), ":",
#                   lpad(t.duration % 60, 2, "0"))
#         end
#     end
# end


ts_formatf = TextParse.DateTimeToken(DateFormat("Y-mm-ddTHH:MM:SS","english"))

clockentryj = Sequence(
    indentation,":CLOCK: NamedTuple{(:start, :stop, :duration),Tuple{Dates.DateTime,Union{Missing, Dates.DateTime},Union{Missing, Int64}}}((Dates.DateTime(\"",
    :start => ts_formatf, "\"), Dates.DateTime(\"",
    :stop => Optional(ts_formatf), "\"), ",
    :duration => Optional(TextParse.Numeric(Int)),"))", at_lineend)
#:CLOCK: NamedTuple{(:start, :stop, :duration),Tuple{Dates.DateTime,Union{Missing, Dates.DateTime},Union{Missing, Int64}}}((Dates.DateTime("2020-10-26T10:18:00"), Dates.DateTime("2020-10-26T10:24:00"), 6))



properties_parser = begin
    pname = !re"[a-zA-Z0-9_$-]+"
    
    # ∇ THE FIX: Prevent `:END:` and `:PROPERTIES:` from being parsed as valid keys
    @with_names property = Sequence(
        indentation, re":",
        NegativeLookahead(re"(?i)(END|PROPERTIES):"), 
        pname, ":", whitespace_maybe,
        !inline, consume_lineend) do v 
            Symbol(v[4])=>(v[7]::String)
        end
        
    # ∇ GARBAGE LINE SIEVE: Gracefully skip corrupted inner lines rather than failing the whole block
    @with_names garbage = Sequence(
        NegativeLookahead(Sequence(indentation, re":END:"i)),
        NegativeLookahead(Sequence(indentation, re"\*+ ")), # ∇ THE FIX: Never swallow subsequent headlines!
        !re"[^\n]*", consume_lineend
    ) do v
        nothing
    end

    Sequence(
        5,
        indentation, re":PROPERTIES:"i, indentation, consume_lineend,
        map(x -> Pair{Symbol, String}[i for i in x if i !== nothing], Repeat(Either(property, garbage))),
        indentation, re":END:"i, indentation, consume_lineend)
end

import CombinedParserTools: variable, value

variable(x::Link) = x.link
value(x::Link) = x.description

## not starting at ^ for use in splitter!
## org_link = emacs_re("org-any-link-re")
orglink = begin
    link_label = !!re"[^][]+"
    link =
        Either(
            url(blacklist=re"[^][\v\h]"),
            map(ID,Sequence(2,caseless("id:"), !!re"[^][]+")),
            !!re"[^][]+"
        )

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
                         at_lineend),
                     "")) do v
                         Link(v[2], v[4])
                     end
end

function orgtoken()
    @with_names org_radio_target = instance(
        Token, 
        Sequence(2, "<<<", !re"[^<>\r\n \t]|[^<>\r\n \t][^<>\r\n]*[^<>\r\n \t]", ">>>"),
        :id
    )
    @with_names org_macro = instance(
        Token,
        Sequence(2, "{{{", !re"[^{}\r\n \t]|[^{}\r\n \t][^{}\r\n]*[^{}\r\n \t]", "}}}"),
        :macro
    )
    orgt = Either{LineContent}(
        map(!!CombinedParserTools.url()) do u
            Link(u,"") 
        end,
        org_link,
        org_radio_target,
        org_macro,
        default_tokens(),
    )
    # ∇ Complete Text Markup
    push!(orgt, open_close(:bold, orgt, "*", "*"))
    push!(orgt, open_close(:italics, orgt, "/", "/"))
    push!(orgt, open_close(:code, orgt, "=", "="))
    push!(orgt, open_close(:verbatim, orgt, "~", "~"))    # Added ~
    push!(orgt, open_close(:strike, orgt, "+", "+"))      # Added +
    push!(orgt, open_close(:underline, orgt, "_", "_"))   # Added _
    push!(orgt, instance(Token, !CharNotIn("\n"), :unknown))
    return orgt
end

simple_content_parser() = instance(Token, !Repeat1(CharNotIn("\n")), :text)


function line_parsers(content)
    enum_label = !re"(?:[0-9]{1,3}|[ivx]{1,6}|[[:alpha:]])[\.\)]"
    
    @with_names content_line = Sequence(
        OrgLine,
        !!re"[ \t]*", 
        Repeat(content), consume_lineend) do v
            OrgLine(NamedString[NamedString(:whitespace, v[1])], v[2], v[3])
        end

    # ∇ Strict Org Comment line: Hash followed by space or newline
    @with_names comment = Sequence(
        OrgLine,
        !Sequence(indentation, re"#[ \t\n]"),
        Repeat(content), consume_lineend) do v
            OrgLine(NamedString[NamedString(:comment, v[1])], v[2], v[3])
        end

    # ∇ FIXED-WIDTH / INLINE COMMENTS
    @with_names fixed_width = Sequence(
        OrgLine,
        # THE FIX: Use native `at_lineend` instead of `PositiveLookahead(consume_lineend)`
        !Sequence(indentation, ":", Either(re"[ \t]", at_lineend)),
        Repeat(content), consume_lineend) do v
            OrgLine(NamedString[NamedString(:fixed_width, v[1])], v[2], v[3])
        end
    
    # ∇ HORIZONTAL RULE: 5+ hyphens
    @with_names horizontal_rule = Sequence(
        OrgLine,
        !Sequence(indentation, re"-----+", whitespace_maybe),
        consume_lineend) do v
            OrgLine(NamedString[NamedString(:hr, v[1])], LineContent[], v[3])
        end
    
    list_item = map(!!Sequence(indentation, Either("-","+",enum_label), re"[ \t]+")) do v
        NamedString(:list, v)
    end

    @with_names list_line = Sequence(
        OrgLine,
        list_item,
        Repeat(content), !consume_lineend) do v
            OrgLine(NamedString[v[1]], v[2], v[3])
        end

    # Prioritize specialized lines over standard content lines
    line_parser = Either{OrgLine}(comment, fixed_width, horizontal_rule, list_line, content_line)

    drawer_name = !!re"[-[:alnum:]_]+"
    block_name  = !!re"[^\t \n]+" # ∇ FIX: Strict Org spec compatibility for blocks

    @with_names drawer =
        map(
    OrgLine,
        Sequence(
            # Paragraph{Token,LineContent},
            indentation,":",
            # 3
            drawer_name,":",indentation, consume_lineend,
            # 7 
            Repeat_until(line_parser,indentation*":END:"),
            # Paragraph{Token,LineContent},
            indentation, consume_lineend)) do v
                Line(
                    NamedString[ NamedString(:whitespace, v[1]) ],
                    LineContent[ Node(:drawer,
                                      Token[ Token(:orgdrawer, v[3]) ],
                                      v[7]) ])::OrgLine
            end
    @show result_type(drawer)
    pushfirst!(line_parser, drawer)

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
    attribute_parser =
        with_name(
            :attribute,
            Sequence(
                word, whitespace_maybe,"=", whitespace_maybe,
                Repeat1(CharNotIn(" "))
            ) do v
            Token(v[1], intern(v[5]))
            end
        )

    attributes = join(attribute_parser, whitespace_horizontal)

    as_line(x) =
        Line(NamedString[],LineContent[x])
 
    
    @with_names block = after(
        Sequence(
            indentation, 
            re"#\+begin_"i,
            block_name, # ← Use block_name instead of drawer_name
            # ∇ PARSER FIX: Accept anything up to the end of the line as an attribute string
            Optional(Sequence(2, whitespace_horizontal, !re"[^\n\r]*")),
            at_lineend),
        OrgLine) do prefix
            nam = prefix[3]
            attr = prefix[4] !== nothing ? strip(prefix[4]) : nothing
            map(Repeat_until(
                line_parser,
                Sequence(
                    indentation,
                    re"#\+end_"i,
                    nam,
                    indentation, at_lineend))
                ) do v
                    as_line(Node(nam, attr, v))
                end
        end;
    pushfirst!(line_parser, block)


    @with_names named =
        map(OrgLine, Sequence(
            indentation,
            re"#\+name:"i, indentation,
            map(Symbol,!inline), at_lineend,
            block)) do v
                OrgLine(NamedString[],LineContent[TokenPair(v[4],v[6])])
            end
    pushfirst!(line_parser, named)

    # ∇ 4. AT_LINESTART FIX
    atlinestart = NegativeLookahead(re"\*+ ") # ← FRUGAL: Simply lookahead for Org Headers
    Sequence(2, atlinestart, line_parser)     # ← FIX: use the variable `line_parser`, not the function `line_parsers`
end

# wrap_line(v::Vector{Line{NamedString,T}},block_indent::NamedString...) where T =
#     Line{NamedString,T}[ Line{NamedString,T}(
#         NamedString[ block_indent..., x.prefix... ],
#         x.tokens)
#       for x in v ]


import CombinedParsers.Regexp: at_lineend
@with_names planning_parser = 
    Sequence(#Pair{Symbol,String},
             Sequence(
                 2,
                 indentation,
                 map(lowersymbol,
                     caseless(Either("CLOSED","DEADLINE","SCHEDULED","SENT","CREATED"))),
                 ":"
             ), whitespace_maybe,
             org_ts_regexp_both, Repeat(at_lineend)
             ) do v
    Symbol(v[1])=>v[3]
    end



# blocks = [named, block, drawer];

# function make_paragraph(v)
#     dump(v)
#     L = OrgLine
#     v_ = convert(Vector{L}, v )
#     empty = Line([NamedString(:whitespace,"")], LineContent[],"\n")
#     par_starts =
#         [ i+1 for i = 1:(length(v_)-1)
#           if v_[i]==empty ]
#     return Vector{L}[ v_[(i==1 ? 1 : par_starts[i-1]):(i>lastindex(par_starts) ? lastindex(v_) : par_starts[i]-1) ]
#              for i=1:(lastindex(par_starts)+1)
#              ]
# end

# paragraphs(blocks, line_parsers) =
#     map(
#         Vector{Paragraph{NamedString,LineContent}},
#         Repeat(
#             ## make blocks single-entry paragraphs (for now)
#             Repeat(
#                 Sequence(
#                     2,
#                     atlinestart,
#                     Either(blocks...,
#                            map(v -> [v], Either(line_parsers...))
#                            ))))
#     ) do v
#         dump(v)
#         make_paragraph(filter(x->x!=Line([NamedString(:whitespace,"")], LineContent[]), vcat(vcat(v...)...)))
#         # , log = true
#         ## !! This works nice!
#     end

function paragraphs(v)
    R = Vector{OrgLine}[]
    for l in v
        ## dump(l)
        emptyline = l.tokens==LineContent[Token(:whitespace,"\n")] 
        (isempty(R) || emptyline) && push!(R, OrgLine[])
        !emptyline && !isempty(l.tokens) && push!(R[end], l)
    end
    # error()
    R
end

# noheadline = re"(?:\*+[^* \n\t][^\n]*|[^\n*][^\n]*|)"
line = line_parsers(orgtoken())
body_parser = Repeat(paragraphs,line)

@with_names logbook_parser = Sequence(
    5,
    #Vector{String},
    indentation,re":LOGBOOK:"i,indentation, at_lineend,
    # 5
    Repeat_until(Either(clockentry, clockentryj, line),indentation*":END:"),
    indentation, at_lineend)

keyword = map(Symbol,!re"[^\| \n]+")
todo_def  = Sequence(
    re"#\+TODO:", whitespace_maybe,
    :todo => join(keyword, re" +"),
    :done => Optional(Sequence(2,re" *\| *", join(keyword, re" +")); default=[]),
    at_lineend)

WithFirst(first::Symbol, second) =
    map(with_name(first,second)) do v
        first => v
    end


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

noproperty = ["NAME"]
global_property = Sequence(
    whitespace_maybe,"#+",
    NegativeLookahead(caseless(Either(noproperty))*":"),
    pname, ":", whitespace_maybe,
    Sequence(1, !inline, NegativeLookbehind(" ")), whitespace_maybe, at_lineend) do v
        Symbol(v[4])=>(v[7]::String)
    end

header = map(bykey,
             Repeat(Either(
                 WithFirst(:todo_keywords, todo_def),
                 WithFirst(:planning, planning_parser),
                 WithFirst(:properties, global_property),
                 WithFirst(:line, line))
             ))


@with_names tag = map(Symbol, !re"[[:alnum:]_@#%]+")
@with_names tags = Sequence(2,":", join(tag,":"),":")

title_tags = Sequence(
    :title => Lazy(Repeat(orgtoken())),
    :tags => Optional(
        Sequence(
            2,
            whitespace_horizontal,
            tags); default = []),
    AtEnd())



end
