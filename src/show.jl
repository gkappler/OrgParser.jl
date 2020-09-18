
escape_md2(x) =
    replace(x, r"([][_*()~>#+=|{}.!-])" => s"\\\1")

function Base.show(io::IO, m::MIME"text/md2", x::Union{NamedString,Token})
    print(io, escape_md2(value(x)))
end

function Base.show(io::IO, m::MIME"text/org", x::AbstractToken)
    if variable(x) in [:literal, :delimiter, :whitespace, :quote, :number, :unknown,:list]
        print(io, value(x))
    elseif value(x) == ""
        print(io, "[[",variable(x),"]]")
    else
        print(io, "[[",variable(x),"][",value(x),"]]")
    end
end

function Base.show(io::IO, m::MIME"text/org", x::TokenPair)
    print(io, "#+NAME: ")
    show(io, x.key)
    println(io)
    show(io, m, x.value)
end

function Base.show(io::IO, m::MIME"text/md2", x::TokenPair)
    # print(io, "#+NAME: ")
    print(io,"__")
    show(io, m, x.key)
    println(io,"__:")
    show(io, m, x.value)
end


function Base.show(io::IO, m::MIME"text/org", x::CombinedParserTools.Tokens.Node)
    if x.name==:drawer
        println(io, ":", _getindex(x.attributes, :orgdrawer), ":")
        show(io, m, x.children)
        println(":END:")
    else
        print(io, "#+begin_", x.name)
        isempty(x.attributes) || print(io, " ")
        for a in x.attributes
            print(io, variable(a),"=",value(a)," ")
        end
        println(io)
        show(io, m, x.children)
        println(io, "#+end_", x.name)
    end
end

remove_newline_tail(x) =
    if isempty(x)
        x
    elseif isempty(x[end].tokens)
        x
    elseif value(x[end].tokens[end])=="\n"
        remove_newline_tail([
            x[1:end-1]...,
            Line(x[end].prefix, x[end].tokens[1:end-1] )])
    else
        x
    end
        

function Base.show(io::IO, m::MIME"text/md2", x::CombinedParserTools.Tokens.Node)
    if x.name==:drawer
        show(io, m, x.children)
    elseif x.name==:quote
        print(io,"_")
        for l in x.children
            show(io, m, l)
        end
        println(io,"_")
    elseif x.name==:dev
        print(io,"_")
        for l in remove_newline_tail(x.children)
            show(io, m, l)
        end
        print(io, escape_md2(" is a feature in the making -- "),
              escape_md2(" if you can, please support OrGitBot development https://t.me/OrGiTestBot?start=development."))
        println(io,"_")
    else
        print(io, "```", x.name, " ")
        for a in x.attributes
            print(io, variable(a),"=",value(a)," ")
        end
        println(io)
        show(io, m, x.children)
        println(io, "```")
    end
end


function Base.show(io::IO, m::MIME, x::OrgEntry)
    compact = get(io, :compact, false)
    verbose = get(io, :verbose, false)
    if get(io, :headline, true) && !isempty(x.title)
        print_title(io,m,x)
    end
    print_tags(io,m,x.tags)
    println(io)
    print_from(io,m,_getindex(x.properties,:FROM,nothing))
    print_planning(io,m,x.planning)
    if verbose
        print_properties(io,m,x)
        print_logbook(io,m,x.logbook)
    end
    if !compact
        show(io,m, x.body)
    end
end

Base.show(io::IO, x::OrgEntry) =
    show(io, MIME("text/org"), x)




function Base.show(io::IO, m::MIME, x::AbstractTrie{Int,OrgEntry})
    x=relevel(x)
    show(io, m, get(x))
    for c in children(x)
        show(io, m, c)
    end
end

function Base.show(io::IO, m::MIME, x::Line{NamedString,LineContent})
    for c in x.prefix
        show(io, m, c)
    end
    for c in x.tokens
        show(io, m, c)
    end
end

function Base.show(io::IO, m::MIME, x::Body{NamedString,LineContent})
    for c in x
        show(io, m, c)
    end
end

function Base.show(io::IO, m::MIME, x::Paragraph{NamedString,LineContent})
    for c in x
        show(io, m, c)
    end
end


import AbstractTrees
import AbstractTrees: printnode
function AbstractTrees.printnode(io::IO, x::OrgEntry)
    print_title(io,MIME("text/org"),x,-1)
    println(io)
    print_planning(io,MIME("text/org"),x.planning)
    show(io,MIME("text/org"), x.body)    ##print(io,"1")
end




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
# function print_org_tree(io::IO, b::NamedString{:inline}, inner)
#     print(io, ":", value(l), ":\n")
#     print_org_tree(io, inner)
# end
# function print_org_tree(io::IO, b::NamedString{:inline}, inner)
#     print_org_tree(io, inner)
# end

function print_title(io::IO, m::MIME"text/md2", x)
    print(io,"*")
    # x.todo !== missing && printstyled(io, x.todo, " " ; bold=true,
    #                                   color=:yellow)
    for h in x.title
        show(io,m,h)
    end
    print(io,"*")
end

function print_title(io::IO, m::MIME"text/org", x, level=x.level)
    if level==0
        x.todo !== missing && println(io, "#+KEYWORD: ",x.todo)
        print(io,"#+TITLE: ")
    else
        level>0 && print(io,repeat('*',level)," ")
        x.todo !== missing && printstyled(io, x.todo, " " ; bold=true,
                                          color=:yellow)
    end
    for h in x.title
        show(io,m,h)
    end
end

function print_properties(io::IO, m::MIME"text/org", x)
    isempty(x.properties) && return
    if x.level>0
        println(io,
              ":PROPERTIES:\n",
              join([ ":" * string(kv.first) * ": " * string(kv.second)
                     for kv in x.properties],"\n"),
              "\n:END:"
              )
    else
        for kv in x.properties
            println(io, "#+", string(kv.first), ": ", string(kv.second))
        end
    end
end

function print_logbook(io::IO, m::MIME"text/org", x)
    isempty(x) && return
    println(io,
          ":LOGBOOK:\n",
          join([ ":CLOCK: " * string(kv)
                 for kv in x],"\n"),
          "\n:END:"
          )
end

function print_tags(io::IO, m::MIME"text/org", x)
    isempty(x) && return
    printstyled(io, " :" * join(x, ":") *":";bold=true,color=:yellow)
end


function print_tags(io::IO, m::MIME"text/md2", x)
    isempty(x) && return
    print(io, "      ")
    for t in x
        printstyled(io, "\\#$t ";bold=true,color=:yellow)
    end
end


function print_planning(io::IO, m::MIME"text/org", x)
    isempty(x) && return
    for t in x
        println(io, t.first,": ", 
              Dates.format(t.second,inactive_ts_format))
    end
end


function print_planning(io::IO, m::MIME"text/md2", x)
    for t in x
        println(io, "_", t.first," ", 
              escape_md2(Dates.format(t.second,md2_ts_format)),"_")
    end
    !isempty(x) && println(io)
end

print_from(io,m,from::Nothing) = nothing
function print_from(io,m::MIME"text/org",from::AbstractString)
end
function print_from(io,m::MIME"text/md2",from::AbstractString)
    l = org_link(from) ## 
    l = Sequence("[[id:user-",:id=>!Repeat(CharNotIn("]")),"][",:name=>!Repeat(CharNotIn("]")),"]]")(from)
    print(io,"[$(escape_md2(l.name))](tg://user?id=$(l.id))")
    print(io," ")
end


