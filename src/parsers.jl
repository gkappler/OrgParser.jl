using CombinedParsers
using CombinedParsers.Regexp
import CombinedParsers.Regexp: whitespace_maybe, whitespace_horizontal, word, inline, lineend

using CombinedParserTools
import CombinedParserTools: enum_label

using CombinedParserTools.Tokens
import CombinedParserTools.Tokens: delimiter
number = !!re"[1-9][0-9]*"
whitespace = whitespace_horizontal
indentation = whitespace_maybe
emptyline = !!(whitespace_maybe*lineend)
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

import CombinedParserTools.Tokens: tokenstring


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



pname = !re"[^:]+"
@with_names property = Sequence(
    indentation,re":",
    # 3
    pname, ":", whitespace,
    # 6 
    !inline, lineend) do v
        Symbol(v[3])=>(v[6]::String)
    end


global_property = Sequence(
    whitespace_maybe,"#+",
    pname, ":", whitespace_maybe,
    Sequence(1, !inline, NegativeLookbehind(" ")), whitespace_maybe, lineend) do v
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
    lineend;
))

noheadline = re"(?:\*+[^* \n\t][^\n]*|[^\n*][^\n]*|)"

struct Link{L,D} <: AbstractToken
    link::L
    description::D
end
Link(x::Pair) = Link(x.first, x.second)
import CombinedParserTools.Tokens: variable, value

variable(x::Link) = x.link
value(x::Link) = x.description

properties_parser =
    Sequence(
        5,
        indentation,re":PROPERTIES:"i, indentation, lineend,
        Repeat(property),
        indentation,re":END:"i, indentation, lineend)

export ID
"""
For lookup, methods `id` and `pid` must return `::ID`.
"""
struct ID; id::String; end
Base.hash(x::ID, a...) = hash(x.id, a...)
import Base: (==)
(==)(x::ID, y::ID) = x.id == y.id
Base.string(x::ID) = x.id
Base.show(io::IO, x::ID) = print(io,"id:",x.id)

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
                     lineend),
                 "")) do v
                         Link(v[2], v[4])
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
        map(!!CombinedParserTools.url()) do u
        Token(:href,u) ## todo: Node?
        end,
        org_link,
        org_radio_target,
        org_macro,
        default_tokens(),
        instance(Token,!CharNotIn("\n"),:unknown)
    ))

@with_names content_line = Sequence(
    !!re"[ \t]*", 
    content, !lineend) do v
        Line(NamedString[NamedString(:whitespace,v[1])], v[2], v[3])
    end;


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
    content, !lineend) do v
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
    content, !lineend) do v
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
        drawer_name,":",indentation, lineend,
        # 7 
        Repeat_until(line_parser,indentation*":END:"),
        # Paragraph{Token,LineContent},
        indentation, lineend)) do v
            as_paragraph(
                Node(:drawer,
                     Token[ Token(:whitespace, v[1]),
                            Token(:orgdrawer, v[3]) ],
                     v[7]))
        end


@with_names logbook_parser = Sequence(
    5,
    #Vector{String},
    indentation,re":LOGBOOK:"i,indentation, lineend,
    # 5
    Repeat_until(Either(clockentry, line_parser),indentation*":END:"),
    indentation, lineend)

import CombinedParsers.Regexp: lineend
@with_names planning_parser = 
    Sequence(#Pair{Symbol,String},
             Sequence(
                 2,
                 indentation,
                 map(lowersymbol,
                     caseless(Either("CLOSED","DEADLINE","SCHEDULED","SENT","CREATED"))),
                 ":"
             ), whitespace_maybe,
             org_ts_regexp_both, Repeat(lineend)
             ) do v
    Symbol(v[1])=>v[3]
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

as_paragraph(x) =
    Line{NamedString,LineContent}[ Line(NamedString[],LineContent[x]) ]    

@with_names block = after(
    Sequence(
        # 1
        indentation, 
        re"#\+begin_"i,
        # 3
        !!drawer_name, Optional(Sequence(2,whitespace_horizontal, attributes)),
        indentation, lineend),
    Vector{Line{NamedString,LineContent}}) do prefix
        nam = prefix[3]
        map(Repeat_until(
            line_parser,
            Sequence(
                indentation,
                re"#\+end_"i,
                nam,
                indentation, lineend))
            ) do v
                as_paragraph(Node(nam, prefix[4], v))
            end
    end;


@with_names named =
    map(Sequence(
        # Paragraph{Token,LineContent},
        indentation,
        re"#\+name:"i, indentation,
        map(Symbol,!inline), lineend,
        block)) do v
            [ Line(NamedString[],LineContent[TokenPair(v[4],v[6])]) ]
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


body_parser = # tok(Regex(rep(noheadline*lineend)),
           ## collect not not-headlines
    paragraphs([named, block, drawer],
               line_parsers )



keyword = map(Symbol,!re"[^\| \n]+")
todo_def  = Sequence(
    re"#\+TODO:", whitespace_maybe,
    :todo => join(keyword, re" +"),
    :done => Optional(Sequence(2,re" *\| *", join(keyword, re" +"))),
    lineend)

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

header = map(bykey,
             Repeat(Either(
                 WithFirst(:todo_keywords, todo_def),
                 WithFirst(:planning, planning_parser),
                 WithFirst(:properties, global_property),
                 WithFirst(:body, body_parser))
             ))

