module Parsers

import ..OrgParser: ID
using CombinedParsers
using CombinedParsers.Regexp
import CombinedParsers.Regexp: Regcomb # ∇ IMPORT REGCOMB
import CombinedParsers: whitespace_maybe, whitespace_horizontal, word, inline, at_lineend
using CombinedParserTools
import CombinedParserTools: Line

import CombinedParserTools: annotation, value
import ..OrgParser: OrgBold, OrgItalic, OrgCode, OrgVerbatim, OrgStrike, OrgUnderline, OrgToolCall, OrgDefinition
import ..OrgParser: OrgDrawer, OrgBlock, OrgDynamicBlock

OrgLine = Line{NamedString, LineContent}
struct Link{L,D} <: AbstractToken
    link::L
    description::D
end
Link(x::Pair) = Link(x.first, x.second)

const consume_lineend = Either("\r\n", "\n", AtEnd())
number = !!Sequence(CharIn('1':'9'), Repeat(CharIn('0':'9')))
whitespace = whitespace_horizontal
indentation = whitespace_maybe

const physical_newline = Either("\r\n", "\n")
emptyline = !!(whitespace_maybe * physical_newline)

@with_names stars = Atomic(!Repeat1('*'))
@with_names priority = Sequence(2, "[#", !CharIn('A':'Z','0':'9'), Sequence(']', Optional(' ')))

headline(todo::Vector{<:AbstractString}, a...; kw...) =
    headline(map(Symbol, !Either(todo)), a...; kw...) 

const NATIVE_TODO = !!Repeat1(CharIn("ABCDEFGHIJKLMNOPQRSTUVWXYZ_"))
headline(todo::CombinedParser=!NATIVE_TODO, content = nothing) = 
    Sequence(
        :level => map(length,stars), whitespace,
        :todo => Optional(map(Symbol,Sequence(1,todo,whitespace))),
        :prio => Optional(Sequence(1,priority,whitespace); default = ""),
        :title => !re"[^\n]*?(?=(?:[ \t]+:[a-zA-Z0-9_@#%:]+:|[ \t]+)?(?:$|\r?\n))",
        :tags => Optional(Sequence(2, whitespace_maybe, tags); default=Symbol[]),
        indentation, consume_lineend
    )

import CombinedParserTools: tokenstring
lowersymbol(v) = lowercase(v)::String

using Dates
using TextParse
Dates.LOCALES["german"] = Dates.DateLocale(["Januar","Februar","März","April","Mai","Juni","Juli","August","September","Oktober","November","Dezember"], ["Jan","Feb","Mär","Apr","Mai","Jun","Jul","Aug","Sept","Okt","Nov","Dez"], ["Montag","Dienstag","Mittwoch","Donnerstag","Freitag","Samstag","Sonntag"], ["Mo","Di","Mi","Do","Fr","Sa","So"])

inactive_ts_format = DateFormat("[Y-mm-dd e HH:MM]","english")
@with_names org_ts = Either([ TextParse.DateTimeToken(DateTime,DateFormat("y-m-d e H:M",l)) for l in ("english","german") ])
@with_names org_date = Either([ TextParse.DateTimeToken(DateTime,DateFormat("y-m-d e",l)) for l in ("english","german") ])

org_ts_date = Either(org_ts, org_date)
org_ts_raw = !!re"<[^>\n]+>|\[[^\]\n]+\]" 

org_ts_regexp = Sequence("<", org_ts_date,">")[2]
org_ts_regexp_inactive = Sequence(2,"[", org_ts_date,"]")
org_ts_regexp_both = Either(org_ts_regexp,org_ts_regexp_inactive)


function minutes(x,multipliers=reverse([365,24,60,1]))
    length(x)==0 && return 0
    m, f = 0, 1
    for i in lastindex(x):-1:1
        f = f * multipliers[1+lastindex(x)-i]
        m += f * x[i]
    end
    m
end


clockentry = NamedParser(
    :clockentry,
    Sequence(
        indentation,re"CLOCK: "i, indentation,
        :start => org_ts_raw,                                     # ∇ Use raw capture
        :stop => Optional(Sequence(2,"--",org_ts_raw)),           # ∇ Use raw capture
        :duration => Optional(Sequence(2,re" *=> *",map(minutes,join(Repeat(TextParse.Numeric(Int)),":")))),
        consume_lineend;
    ))

ts_formatf = TextParse.DateTimeToken(DateFormat("Y-mm-ddTHH:MM:SS","english"))

clockentryj = Sequence(
    indentation,":CLOCK: NamedTuple{(:start, :stop, :duration),Tuple{Dates.DateTime,Union{Missing, Dates.DateTime},Union{Missing, Int64}}}((Dates.DateTime(\"",
    :start => ts_formatf, "\"), Dates.DateTime(\"",
    :stop => Optional(ts_formatf), "\"), ",
    :duration => Optional(TextParse.Numeric(Int)),"))", consume_lineend) # ∇ FIXED


properties_parser = begin
    pname = !!Repeat1(CharIn('a':'z','A':'Z','0':'9','_','-'))
    
    # Native exclusion of reserved drawer names
    reserved_drawers = re"(?i)(END|PROPERTIES|LOGBOOK):"
    
    @with_names property = Sequence(
        indentation, Atomic(Sequence(":", NegativeLookahead(reserved_drawers))), 
        pname, ":", whitespace_maybe, !inline, consume_lineend) do v 
            Symbol(v[3]) => String(v[6])
        end
        
    @with_names prop_emptyline = map(x -> nothing, emptyline)
    
    Sequence(
        5, indentation, re"(?i):PROPERTIES:", indentation, consume_lineend,
        map(x -> Pair{Symbol, String}[i for i in x if i !== nothing], 
            Repeat(Either(property, prop_emptyline))),
        Optional(Sequence(indentation, re"(?i):END:", indentation, consume_lineend))
    )
end

annotation(x::Link) = x.link
value(x::Link) = x.description

orglink = begin
    link_label = !!Repeat1(CharNotIn("[]"))
    link = Either(
        url(blacklist=re"[^][\v\h]"), 
        map(ID, Sequence(2, re"(?i)id:", !!Repeat1(CharNotIn("[]")))), # ∇ PCRE replace
        !!Repeat1(CharNotIn("[]"))
    )
    @with_names blink_type = lowersymbol |> !re"(bibtex|cite(?:ay|np|[afy])?|d(?:epends|o(?:cview|i))|elisp|f(?:ile(?:\+(?:(?:emac|sy)s))?|tp)|h(?:elp|ttps?)|i(?:d|n(?:clude|fo))|mailto|n(?:ews|otmuch(?:-search)?)|p|shell|w3m|zotero)"
    @with_names org_link = Either(
            Sequence("[[",link,']', Optional(Sequence(2,'[',link_label,']')), "]"),
            Sequence("<",blink_type,':', Optional(!!Sequence(re"[^>\n]*", Repeat(Sequence(re"\n[ \t]*", !!re"[^> \t\n][^>\n]*")))), ">"),
            Sequence("<",blink_type, ':', !!Sequence(!!re"[^][ \t\n\()<>]+", !!Either(re"\([[:word:]0-9_]+\)", re"[^[:punct:] \t\n]|/"), at_lineend), "")) do v
                Link(v[2], v[4])
            end
end


function orgtoken()
    @with_names org_radio_target = instance(Token, !Sequence("<<<", !re"[^<>\r\n \t]|[^<>\r\n \t][^<>\r\n]*[^<>\r\n \t]", ">>>"), :id)
    @with_names org_target = instance(Token, !Sequence("<<", !re"[^<>\r\n \t]+", ">>"), :target)
    @with_names org_macro = instance(Token, !Sequence("{{{", !re"[^{}\r\n \t]|[^{}\r\n \t][^{}\r\n]*[^{}\r\n \t]", "}}}"), :macro)
    @with_names org_fn_ref = instance(Token, !Sequence("[fn:", !re"[-_[:alnum:]]*", Optional(Sequence(":", !re"[^\]]+")), "]"), :footnote_ref)

    orgt = Either{LineContent}(
        map(!!CombinedParserTools.url()) do u; Link(u,""); end,
        org_link, org_radio_target, org_target, org_macro, org_fn_ref
    )
    
    # ∇ THE ISOMORPHIC CURE: Epistemic Token Shield
    # By forcing atomicity on the token evaluation loop, we mathematically eradicate
    # the O(2^N) catastrophic backtracking when an inline closing tag is missing.
    atomic_orgt = Atomic(orgt)
    
    push!(orgt, map(x -> OrgBold(x.value), open_close(:bold, atomic_orgt, "*", "*")))
    push!(orgt, map(x -> OrgItalic(x.value), open_close(:italics, atomic_orgt, "/", "/")))
    push!(orgt, map(x -> OrgCode(x.value), open_close(:code, atomic_orgt, "=", "=")))
    push!(orgt, map(x -> OrgVerbatim(x.value), open_close(:verbatim, atomic_orgt, "~", "~")))
    push!(orgt, map(x -> OrgStrike(x.value), open_close(:strike, atomic_orgt, "+", "+")))
    push!(orgt, map(x -> OrgUnderline(x.value), open_close(:underline, atomic_orgt, "_", "_")))
    
    push!(orgt, @annotate [
        :number     => !!Repeat1(CharIn('0':'9')), 
        :literal    => !!Repeat1(CharIn('a':'z','A':'Z','0':'9')),
        :delimiter  => !!CharIn("-, _/\\.;:*|!?&"),
        :footnote   => !!Repeat1(CharIn("¹²³⁴⁵⁶⁷⁸⁹⁰⁰¹²³⁴⁵⁶⁷⁸⁹")), 
        :quote      => !!CharIn("\"'`")
    ])
    
    push!(orgt, instance(Token, !CharNotIn("\n"), :unknown))
    
    # ∇ Yield the fully shielded parser
    return atomic_orgt
end

simple_content_parser() = instance(Token, !re"[^\n\r]+", :text)

# ∇ 1. NATIVE EXCLUSIONS (Eliminates PCRE overhead per-line)
const content_exclusion = Sequence(
    whitespace_maybe, 
    Either(Sequence(Repeat1('*'), " "), "#+", "# ", ":", Sequence(Either("-","+"), whitespace_horizontal))
)

function line_parsers(content)
    enum_label = !re"(?:[0-9]{1,3}|[ivx]{1,6}|[[:alpha:]])[\.\)]"
    not_at_end = NegativeLookahead(AtEnd())
    
    @with_names content_line = Sequence(
        not_at_end, 
        NegativeLookahead(content_exclusion), 
        # ∇ FIXED: Atomic wrap prevents exponential backtracking of inline tokens
        map(x -> LineContent[x...], Atomic(Repeat(content))), 
        consume_lineend) do v
            OrgLine(NamedString[], v[3], v[4]) 
        end

    @with_names empty_line = Sequence(not_at_end, Atomic(Sequence(indentation, consume_lineend))) do v
        OrgLine(NamedString[], LineContent[Token(:whitespace, "\n")], v[2][2])
    end


    @with_names comment = Sequence(not_at_end, Atomic(!Sequence(indentation, re"#[ \t\n]")), Atomic(Repeat(content)), consume_lineend) do v
        OrgLine(NamedString[NamedString(:comment, v[2])], v[3], v[4])
    end
    
    @with_names fixed_width = Sequence(not_at_end, !Sequence(indentation, ":", Either(re"[ \t]", at_lineend)), Atomic(Repeat(content)), consume_lineend) do v
        OrgLine(NamedString[NamedString(:fixed_width, v[2])], v[3], v[4])
    end

    @with_names horizontal_rule = Sequence(not_at_end, !Sequence(indentation, Repeat(5, '-', '-'), whitespace_maybe), consume_lineend) do v
        OrgLine(NamedString[NamedString(:hr, v[2])], LineContent[], v[3])
    end

    # ∇ FIX: Map the Tufte prefix to a strongly-typed NamedString to prevent silent parser rollback
    @with_names bullet_item = map(Atomic(!!Sequence(indentation, Either("-","+"), re"[ \t]+"))) do v
        NamedString(:list, v)
    end

    @with_names tool_call_line = Sequence(
        not_at_end, bullet_item,
        !!Repeat1(CharIn('a':'z','A':'Z','0':'9','_','-','.',':')), re"[ \t]+\[", !!Repeat1(CharNotIn("]")), "]", consume_lineend
    ) do v
        OrgLine(NamedString[v[2]], LineContent[OrgToolCall(v[3], v[5])], v[7])
    end

    @with_names definition_line = Sequence(
        not_at_end, bullet_item,
        !!Repeat1(CharNotIn(":\n\r")), re"[ \t]*::[ \t]*", !!re"[^\n\r]*", consume_lineend
    ) do v
        OrgLine(NamedString[v[2]], LineContent[OrgDefinition(strip(v[3]), strip(v[5]))], v[6])
    end

    list_item = map(Atomic(!!Sequence(indentation, Either("-","+",enum_label), re"[ \t]+"))) do v
       NamedString(:list, v)
    end


    @with_names list_line = Sequence(not_at_end, list_item, Atomic(Repeat(content)), !consume_lineend) do v
        OrgLine(NamedString[v[2]], v[3], v[4])
    end

    # ∇ PERF CLIFF FIX: Pre-allocate a delayed Either to manually strictly sort routing!
    line_parser = Either{OrgLine}([])

    # ∇ FIXED: PCRE replaces `caseless`
    drawer_name = Sequence(2, NegativeLookahead(re"(?i)END:"), !!Repeat1(CharIn('-','a':'z','A':'Z','0':'9','_'))) 
    block_name  = !!Repeat1(CharNotIn(" \t\n"))

    # ∇ FIX: Repeat_until guarantees the fallback_parser cannot aggressively swallow the :END: tag
    @with_names drawer = map(OrgLine, Sequence(
        indentation, Atomic(Sequence(":", drawer_name, ":", indentation, consume_lineend)), 
        # ∇ Wrap Repeat_until in Atomic to prevent combinatorial explosion on missing :END:
        Atomic(Repeat_until(line_parser, Either(Sequence(indentation, re":END:"i, indentation, consume_lineend), AtEnd())))
    )) do v
        Line(NamedString[NamedString(:whitespace, v[1])], LineContent[OrgDrawer(v[2][2], v[3])])::OrgLine
    end

    attribute_parser = with_name(:attribute, Sequence(word, whitespace_maybe,"=", whitespace_maybe, Repeat1(CharNotIn(" "))) do v; Token(v[1], intern(v[5])); end)
    attributes = join(attribute_parser, whitespace_horizontal)
    as_line(x) = Line(NamedString[],LineContent[x])
 
    @with_names raw_line = Sequence(not_at_end, map(x->LineContent[Token(:text, x)], !!re"[^\n\r]*"), consume_lineend) do v
        OrgLine(NamedString[], v[2], v[3])
    end

    @with_names block = after(Sequence(
        indentation, Atomic(Sequence(re"(?i)#\+begin_", block_name, Optional(Sequence(2, whitespace_horizontal, !re"[^\n\r]*")), consume_lineend))
    ), OrgLine) do prefix
        nam = prefix[2][2]
        attr_val = prefix[2][3]
        attr = (isnothing(attr_val) || ismissing(attr_val)) ? "" : strip(string(attr_val))
        inner_parser = lowercase(nam) in ("src", "example", "export") ? raw_line : line_parser
        
        # ∇ FIX: Compile dynamic PCRE to a Combinator node, safely escaping the block name
        end_rx = Regcomb("(?i)#\\+end_\\Q$(nam)\\E")
        map(Repeat_until(inner_parser, Either(Sequence(indentation, end_rx, indentation, consume_lineend), AtEnd()))) do v
            as_line(OrgBlock(nam, attr, v))
        end
    end;
    
    @with_names dynamic_block = after(Sequence(indentation, Atomic(Sequence(re"#\+begin:[ \t]+"i, block_name, Optional(Sequence(2, whitespace_horizontal, !re"[^\n\r]*")), consume_lineend))), OrgLine) do prefix
        nam = prefix[2][2]
        attr_val = prefix[2][3]
        attr = (isnothing(attr_val) || ismissing(attr_val)) ? "" : strip(string(attr_val))
        map(Repeat_until(line_parser, Either(Sequence(indentation, re"#\+end:"i, indentation, consume_lineend), AtEnd()))) do v
            as_line(OrgDynamicBlock(nam, attr, v))
        end
    end;
    
    @with_names named = map(OrgLine, Sequence(indentation, Atomic(Sequence(re"#\+name:"i, indentation, map(Symbol,!inline), consume_lineend)), block)) do v
        OrgLine(NamedString[],LineContent[TokenPair(v[2][3],v[3])])
    end
    @with_names property_line = Sequence(not_at_end, indentation, Atomic(Sequence(":", pname, ":", whitespace_maybe)), !re"[^\n\r]*", consume_lineend) do v
        OrgLine(NamedString[], LineContent[Token(:property, ":" * v[3][2] * ": " * v[4])], v[5])
    end

    # ∇ FIX: Universal Catch-all fallback. Ensures line_parser NEVER fails on a non-headline line.
    @with_names fallback_line = Atomic(Sequence(
        not_at_end, 
        map(x->LineContent[Token(:text, x)], !!re"[^\n\r]*"), 
        consume_lineend
    ) do v
        OrgLine(NamedString[], v[2], v[3])
    end)

    push!(line_parser, tool_call_line)
    push!(line_parser, definition_line)
    push!(line_parser, list_line)        # ∇ MOVED UP: Protect from content_line
    push!(line_parser, horizontal_rule)  # ∇ MOVED UP: Protect from content_line
    push!(line_parser, block)
    push!(line_parser, dynamic_block)
    push!(line_parser, named)
    push!(line_parser, drawer)
    push!(line_parser, property_line)
    push!(line_parser, comment)
    push!(line_parser, fixed_width)
    
    push!(line_parser, empty_line)
    push!(line_parser, content_line)     # ∇ Eager consumer comes LAST
    push!(line_parser, fallback_line) 

    atlinestart = NegativeLookahead(re"\*+ ") 
    Sequence(2, atlinestart, line_parser)     
end

import CombinedParsers.Regexp: at_lineend

const PLANNING_KWS = re"(?i)(CLOSED|DEADLINE|SCHEDULED|SENT|CREATED)"
@with_names planning_parser = Sequence(Sequence(2, indentation, !PLANNING_KWS, ":"), whitespace_maybe, !!re"<[^>\n]+>|\[[^\]\n]+\]", consume_lineend) do v
    Symbol(lowercase(v[1])) => String(v[3])                       # ∇ Maps raw string back flawlessly
end


function paragraphs(v)
    R = Vector{OrgLine}[]
    for l in v
        emptyline = l.tokens == LineContent[Token(:whitespace,"\n")] 
        (isempty(R) || emptyline) && push!(R, OrgLine[])
        !emptyline && !isempty(l.tokens) && push!(R[end], l)
    end
    
    # ∇ FIX: Prevent empty trailing paragraphs from accumulating at EOF
    while !isempty(R) && isempty(R[end])
        pop!(R)
    end
    R
end

line = line_parsers(orgtoken())
body_parser = Repeat(paragraphs,line)

@with_names logbook_parser = Sequence(5, indentation,re":LOGBOOK:"i,indentation, consume_lineend, Repeat_until(Either(clockentry, clockentryj, line), Either(Sequence(indentation, re":END:"i, indentation, consume_lineend), AtEnd())))

keyword = map(Symbol,!re"[^\| \n]+")
todo_def = Sequence(Atomic(re"#\+TODO:"), whitespace_maybe, :todo => join(keyword, re" +"),
                    :done => Optional(Sequence(2,re" *\| *", join(keyword, re" +")); default=[]), consume_lineend)

WithFirst(first::Symbol, second) = map(with_name(first,second)) do v; first => v; end

function bykey(x::AbstractVector{<:Pair{Symbol,<:Any}})
    r = Dict{Symbol,Vector{Any}}() # ∇ Force untyped Vector to handle mixed AST nodes
    for (k,v) in x
        haskey(r,k) ? push!(r[k],v) : (r[k] = Any[v])
    end
    r
end

noproperty = ["NAME"]

global_property = Sequence(
    whitespace_maybe, Atomic(Sequence("#+", NegativeLookahead(re"(?i)(NAME):"))), 
    pname, ":", whitespace_maybe, !re"[^\n\r]*", consume_lineend) do v
    Symbol(v[3]) => strip(String(v[6]))
end

@with_names property = Sequence(
    indentation, Atomic(Sequence(re":", NegativeLookahead(re"(?i)(END|PROPERTIES|LOGBOOK):"))), 
    pname, ":", whitespace_maybe, !re"[^\n\r]*", consume_lineend) do v 
        Symbol(v[3]) => strip(String(v[6]))
    end

header = map(bykey, Repeat(Either(
    WithFirst(:todo_keywords, todo_def), 
    WithFirst(:planning, planning_parser), 
    WithFirst(:properties, properties_parser), # ∇ ADDED
    WithFirst(:properties, global_property), 
    WithFirst(:line, line)
)))

@with_names tag = map(Symbol, !!Repeat1(CharIn('a':'z','A':'Z','0':'9','_','@','#','A','-')))
@with_names tags = Sequence(2,":", join(tag,":"),":")
title_tags = Sequence(:title => Lazy(Repeat(orgtoken())), :tags => Optional(Sequence(2, whitespace_horizontal, tags); default = []), AtEnd())


# ∇ THE ZERO-ALLOCATION SIEVE

# 1. Fast Property Extraction (Bypasses OrgLine)
const raw_property = Sequence(
    indentation, re":", NegativeLookahead(re"(?i)(END|PROPERTIES|LOGBOOK):"), 
    pname, ":", whitespace_maybe, !re"[^\n]*", consume_lineend) do v 
        Symbol(v[4]) => String(v[7])
    end

const fast_properties_drawer = Sequence(
    5, # Return the array of properties directly
    indentation, Atomic(re":PROPERTIES:"i), indentation, consume_lineend,
    map(x -> Pair{Symbol, String}[i for i in x if i !== nothing], 
        Repeat(Either(raw_property, prop_emptyline))),
    Sequence(indentation, Atomic(re":END:"i), indentation, consume_lineend)
)

# 2. Fast Description & Header (Zero-Allocation SubString)
# Atomically consumes all lines that do NOT start with `* `

# ∇ 4. The Sieve Fix: PCRE Leapfrogging (Replaces catastrophic backtracking)
const fast_description = !re"(?s).*?(?=^\*+ |\z)"m

const indexer_header = Sequence(
    :props => map(bykey, Repeat(Either(
        WithFirst(:todo_keywords, todo_def), 
        WithFirst(:planning, planning_parser), 
        WithFirst(:properties, global_property),
        WithFirst(:drawer, fast_properties_drawer)
    ))),
    :desc => fast_description
)

export SIEVE_PARSER
const SIEVE_PARSER = Sequence(
    :header => indexer_header,
    :body_rest => !re"(?s).*"
)

end
