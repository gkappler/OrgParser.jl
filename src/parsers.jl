module Parsers

import ..OrgParser: ID
using CombinedParsers
using CombinedParsers.Regexp
import CombinedParsers: whitespace_maybe, whitespace_horizontal, word, inline, at_lineend
using CombinedParserTools
import CombinedParserTools: Line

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
emptyline = !!(whitespace_maybe * consume_lineend)

@with_names stars = !Repeat1('*')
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
        :start => org_ts_regexp_both,
        :stop => Optional(Sequence(2,"--",org_ts_regexp_both)),
        :duration => Optional(Sequence(2,re" * => *",map(minutes,join(Repeat(TextParse.Numeric(Int)),":")))),
        at_lineend;
    ))

ts_formatf = TextParse.DateTimeToken(DateFormat("Y-mm-ddTHH:MM:SS","english"))
clockentryj = Sequence(
    indentation,":CLOCK: NamedTuple{(:start, :stop, :duration),Tuple{Dates.DateTime,Union{Missing, Dates.DateTime},Union{Missing, Int64}}}((Dates.DateTime(\"",
    :start => ts_formatf, "\"), Dates.DateTime(\"",
    :stop => Optional(ts_formatf), "\"), ",
    :duration => Optional(TextParse.Numeric(Int)),"))", at_lineend)


properties_parser = begin
    pname = !!Repeat1(CharIn('a':'z','A':'Z','0':'9','_','-'))
    @with_names property = Sequence(
        indentation, re":", NegativeLookahead(re"(?i)(END|PROPERTIES|LOGBOOK):"), 
        pname, ":", whitespace_maybe, !inline, consume_lineend) do v 
            Symbol(v[4])=>(v[7]::String)
        end
        
    @with_names prop_emptyline = map(x -> nothing, emptyline)
    
    # ∇ FIX: Organic Auto-Sealing. Stops immediately on non-properties.
    Sequence(
        5, indentation, re":PROPERTIES:"i, indentation, consume_lineend,
        map(x -> Pair{Symbol, String}[i for i in x if i !== nothing], 
            Repeat(Either(property, prop_emptyline))),
        Optional(Sequence(indentation, re":END:"i, indentation, consume_lineend))
    )
end

import CombinedParserTools: annotation, value
annotation(x::Link) = x.link
value(x::Link) = x.description

orglink = begin
    link_label = !!Repeat1(CharNotIn("[]"))
    link = Either(
        url(blacklist=re"[^][\v\h]"), 
        map(ID, Sequence(2, caseless("id:"), !!Repeat1(CharNotIn("[]")))), 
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

import ..OrgParser: OrgBold, OrgItalic, OrgCode, OrgVerbatim, OrgStrike, OrgUnderline
import ..OrgParser: OrgDrawer, OrgBlock, OrgDynamicBlock

function orgtoken()
    @with_names org_radio_target = instance(Token, !Sequence("<<<", !re"[^<>\r\n \t]|[^<>\r\n \t][^<>\r\n]*[^<>\r\n \t]", ">>>"), :id)
    @with_names org_target = instance(Token, !Sequence("<<", !re"[^<>\r\n \t]+", ">>"), :target)
    @with_names org_macro = instance(Token, !Sequence("{{{", !re"[^{}\r\n \t]|[^{}\r\n \t][^{}\r\n]*[^{}\r\n \t]", "}}}"), :macro)
    @with_names org_fn_ref = instance(Token, !Sequence("[fn:", !re"[-_[:alnum:]]*", Optional(Sequence(":", !re"[^\]]+")), "]"), :footnote_ref)

    orgt = Either{LineContent}(
        map(!!CombinedParserTools.url()) do u; Link(u,""); end,
        org_link, org_radio_target, org_target, org_macro, org_fn_ref
    )
    
    push!(orgt, map(x -> OrgBold(x.value), open_close(:bold, orgt, "*", "*")))
    push!(orgt, map(x -> OrgItalic(x.value), open_close(:italics, orgt, "/", "/")))
    push!(orgt, map(x -> OrgCode(x.value), open_close(:code, orgt, "=", "=")))
    push!(orgt, map(x -> OrgVerbatim(x.value), open_close(:verbatim, orgt, "~", "~")))
    push!(orgt, map(x -> OrgStrike(x.value), open_close(:strike, orgt, "+", "+")))
    push!(orgt, map(x -> OrgUnderline(x.value), open_close(:underline, orgt, "_", "_")))
    
    # ∇ ELEGANT FIX: Re-define default fallbacks to exclude `_` from `:literal`.
    # This prevents the inner parser from greedily swallowing the closing underline.
    push!(orgt, @annotate [
        :number     => !!Repeat1(CharIn('0':'9')), 
        :literal    => !!Repeat1(CharIn('a':'z','A':'Z','0':'9')),
        :delimiter  => !!CharIn("-, _/\\.;:*|!?&"),
        :footnote   => !!Repeat1(CharIn("¹²³⁴⁵⁶⁷⁸⁹⁰⁰¹²³⁴⁵⁶⁷⁸⁹")), 
        :quote      => !!CharIn("\"'`")
    ])
    
    push!(orgt, instance(Token, !CharNotIn("\n"), :unknown))
    return orgt
end

simple_content_parser() = instance(Token, !Repeat1(CharNotIn("\n")), :text)

function line_parsers(content)
    enum_label = !re"(?:[0-9]{1,3}|[ivx]{1,6}|[[:alpha:]])[\.\)]"
    
    # ∇ FIX: Prevent 0-byte consumption infinite loops at EOF!
    not_at_end = NegativeLookahead(AtEnd())
    
    @with_names content_line = Sequence(OrgLine, not_at_end, !!re"[ \t]*", Repeat(content), consume_lineend) do v
        OrgLine(NamedString[NamedString(:whitespace, v[2])], v[3], v[4])
    end
    @with_names comment = Sequence(OrgLine, not_at_end, !Sequence(indentation, re"#[ \t\n]"), Repeat(content), consume_lineend) do v
        OrgLine(NamedString[NamedString(:comment, v[2])], v[3], v[4])
    end
    @with_names fixed_width = Sequence(OrgLine, not_at_end, !Sequence(indentation, ":", Either(re"[ \t]", at_lineend)), Repeat(content), consume_lineend) do v
        OrgLine(NamedString[NamedString(:fixed_width, v[2])], v[3], v[4])
    end
    @with_names horizontal_rule = Sequence(OrgLine, not_at_end, !Sequence(indentation, Repeat(5, '-', '-'), whitespace_maybe), consume_lineend) do v
        OrgLine(NamedString[NamedString(:hr, v[2])], LineContent[], v[3])
    end
    list_item = map(!!Sequence(indentation, Either("-","+",enum_label), re"[ \t]+")) do v; NamedString(:list, v); end
    @with_names list_line = Sequence(OrgLine, not_at_end, list_item, Repeat(content), !consume_lineend) do v
        OrgLine(NamedString[v[2]], v[3], v[4])
    end

    line_parser = Either{OrgLine}(comment, fixed_width, horizontal_rule, list_line, content_line)

    drawer_name = !!Repeat1(CharIn('-','a':'z','A':'Z','0':'9','_')) # Native bounds check is 10x faster than PCRE
    block_name  = !!Repeat1(CharNotIn(" \t\n"))

    @with_names drawer = map(OrgLine, Sequence(indentation, ":", drawer_name, ":", indentation, consume_lineend, Repeat(line_parser), Optional(Sequence(indentation, re":END:"i, indentation, consume_lineend)))) do v
        Line(NamedString[NamedString(:whitespace, v[1])], LineContent[OrgDrawer(v[3], v[7])])::OrgLine
    end
    pushfirst!(line_parser, drawer)

    attribute_parser = with_name(:attribute, Sequence(word, whitespace_maybe,"=", whitespace_maybe, Repeat1(CharNotIn(" "))) do v; Token(v[1], intern(v[5])); end)
    attributes = join(attribute_parser, whitespace_horizontal)
    as_line(x) = Line(NamedString[],LineContent[x])
 
    @with_names raw_line = Sequence(not_at_end, map(x->LineContent[Token(:text, x)], !!re"[^\n\r]*"), consume_lineend) do v
        OrgLine(NamedString[], v[2], v[3])
    end

    @with_names block = after(Sequence(indentation, re"#\+begin_"i, block_name, Optional(Sequence(2, whitespace_horizontal, !re"[^\n\r]*")), consume_lineend), OrgLine) do prefix
        nam = prefix[3]
        attr_val = prefix[4]
        attr = (isnothing(attr_val) || ismissing(attr_val)) ? "" : strip(string(attr_val))
        inner_parser = lowercase(nam) in ("src", "example", "export") ? raw_line : line_parser
        
        # ∇ FIX: Dynamically construct a `caseless` matcher for the end tag to prevent SRC / src mismatches!
        map(Repeat_until(inner_parser, Either(Sequence(indentation, re"#\+end_"i, caseless(string(nam)), indentation, consume_lineend), AtEnd()))) do v
            as_line(OrgBlock(nam, attr, v))
        end
    end;
    pushfirst!(line_parser, block)
    
    @with_names dynamic_block = after(Sequence(indentation, re"#\+begin:[ \t]+"i, block_name, Optional(Sequence(2, whitespace_horizontal, !re"[^\n\r]*")), consume_lineend), OrgLine) do prefix
        nam = prefix[3]
        attr_val = prefix[4]
        attr = (isnothing(attr_val) || ismissing(attr_val)) ? "" : strip(string(attr_val))
        map(Repeat_until(line_parser, Either(Sequence(indentation, re"#\+end:"i, indentation, consume_lineend), AtEnd()))) do v
            as_line(OrgDynamicBlock(nam, attr, v))
        end
    end;
    pushfirst!(line_parser, dynamic_block)
    
    @with_names named = map(OrgLine, Sequence(indentation, re"#\+name:"i, indentation, map(Symbol,!inline), consume_lineend, block)) do v
        OrgLine(NamedString[],LineContent[TokenPair(v[4],v[6])])
    end
    pushfirst!(line_parser, named)

    atlinestart = NegativeLookahead(re"\*+ ") 
    Sequence(2, atlinestart, line_parser)     
end

import CombinedParsers.Regexp: at_lineend
const PLANNING_KWS = caseless(Either("CLOSED","DEADLINE","SCHEDULED","SENT","CREATED"))
@with_names planning_parser = Sequence(Sequence(2, indentation, map(lowersymbol, PLANNING_KWS), ":"), whitespace_maybe, org_ts_regexp_both, Repeat(at_lineend)) do v
    Symbol(v[1])=>v[3]
end

function paragraphs(v)
    R = Vector{OrgLine}[]
    for l in v
        emptyline = l.tokens==LineContent[Token(:whitespace,"\n")] 
        (isempty(R) || emptyline) && push!(R, OrgLine[])
        !emptyline && !isempty(l.tokens) && push!(R[end], l)
    end
    R
end

line = line_parsers(orgtoken())
body_parser = Repeat(paragraphs,line)

@with_names logbook_parser = Sequence(5, indentation,re":LOGBOOK:"i,indentation, consume_lineend, Repeat_until(Either(clockentry, clockentryj, line), Either(Sequence(indentation, re":END:"i, indentation, consume_lineend), AtEnd())))

keyword = map(Symbol,!re"[^\| \n]+")
todo_def  = Sequence(re"#\+TODO:", whitespace_maybe, :todo => join(keyword, re" +"), :done => Optional(Sequence(2,re" *\| *", join(keyword, re" +")); default=[]), at_lineend)
WithFirst(first::Symbol, second) = map(with_name(first,second)) do v; first => v; end

function bykey(x::AbstractVector{<:Pair{Symbol,<:Any}})
    r = Dict{Symbol,Vector}()
    for (k,v) in x; haskey(r,k) ? push!(r[k],v) : (r[k] = [v]); end
    r
end

noproperty = ["NAME"]
global_property = Sequence(whitespace_maybe,"#+", NegativeLookahead(caseless(Either(noproperty))*":"), pname, ":", whitespace_maybe, Sequence(1, !inline, NegativeLookbehind(" ")), whitespace_maybe, at_lineend) do v
    Symbol(v[4])=>(v[7]::String)
end

header = map(bykey, Repeat(Either(WithFirst(:todo_keywords, todo_def), WithFirst(:planning, planning_parser), WithFirst(:properties, global_property), WithFirst(:line, line))))

@with_names tag = map(Symbol, !!Repeat1(CharIn('a':'z','A':'Z','0':'9','_','@','#','A','-')))
@with_names tags = Sequence(2,":", join(tag,":"),":")
title_tags = Sequence(:title => Lazy(Repeat(orgtoken())), :tags => Optional(Sequence(2, whitespace_horizontal, tags); default = []), AtEnd())

end
