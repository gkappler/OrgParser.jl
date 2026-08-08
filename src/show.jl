export iostring

function iostring(f::Function, a...)
    b = IOBuffer()
    f(IOContext(b, a...))
    String(take!(b))
end

"""
    Base.show(x::Trie)
    Base.show(x::SubTrie)

Display `x` with `AbstractTrees.print_tree`.
"""
function Base.show(io::IO, mime::Union{MIME"text/org",MIME"text/md2"}, x::AbstractTrie{Int,OrgEntry})
    show(io, mime, get(x))
    for c in children(x)
        show(io, mime, c)
    end
end


function Base.show(io::IO, m::MIME"text/org", x::AbstractToken)
    if annotation(x) in [:literal, :delimiter, :whitespace, :quote, :number, :unknown,:list]
        print(io, value(x))
    elseif value(x) == ""
        print(io, "[[",annotation(x),"]]")
    else
        print(io, "[[",annotation(x),"][",value(x),"]]")
    end
end

function Base.show(io::IO, m::MIME"text/org", x::TokenPair)
    print(io, "#+NAME: ")
    print(io, x.key)
    println(io)
    show(io, m, x.value)
end



function Base.show(io::IO, m::MIME"text/org", x::CombinedParserTools.Node)
    if x.name==:drawer
        println(io, ":", _getindex(x.attributes, :orgdrawer), ":")
        show(io, m, x.children)
        println(io, ":END:")
    else
        print(io, "#+begin_", x.name)
        isempty(x.attributes) || print(io, " ")
        for a in x.attributes
            print(io, annotation(a),"=",value(a)," ")
        end
        println(io)
        for c in x.children
            show(io, m, c)
        end
        println(io, "#+end_", x.name)
    end
end
     

Base.show(io::IO, m::MIME"text/plain", x::OrgEntry) =
    print_org(io,m,x)
Base.show(io::IO, m::MIME, x::OrgEntry) =
    print_org(io,m,x)


function print_org(io::IO, m::MIME, x::OrgEntry; kw...)
    compact = get(io, :compact, false)
    verbose = get(io, :verbose, false)
    if get(io, :headline, true)
        print_title(io,m,x; kw...)
    end
    print_tags(io,m,x)
    # print_from(io,m,_getindex(x.properties,:FROM,nothing))
    print_planning(io,m,x.planning)
    if verbose
        print_properties(io,m,x)
        print_logbook(io,m,x.logbook)
    end
    !compact && print_body(io,m,x)
end


# function print_body(io::IO, m::MIME, x::Vector{<:Line})
#     for l in x
#         print_line(io,m, l)
#     end
# end

# function print_body(io::IO, m::MIME, x::Vector{<:Vector})
#     for p in x
#         print_body(io,m, p)
#     end
# end

function print_body(io::IO, m::MIME, x::OrgEntry)
    #print(io,".")
    for (i,p) in enumerate(x.body)
        for l in p
            print_line(io,m, l)
        end
        i<lastindex(x.body) && println(io)
    end
    #print(io,".")
end

Base.show(io::IO, x::OrgEntry) =
    show(io, MIME("text/org"), x)


function Base.show(io::IO, x::AbstractTrie{Int,OrgEntry})
    x=relevel(x)
    show(io, get(x))
    for c in children(x)
        show(io, c)
    end
end

Base.show(io::IO, m::MIME"text/org", x::Line{NamedString,LineContent}) =
    print_line(io, m, x)

Base.show(io::IO, m::MIME"text/md2", x::Line{NamedString,LineContent}) =
    print_line(io, m, x)


# remove_newline_tail(x) =
#     if isempty(x)
#         x
#     elseif isempty(x[end].tokens)
#         x
#     elseif value(x[end].tokens[end])=="\n"
#         remove_newline_tail([
#             x[1:end-1]...,
#             Line(x[end].prefix, x[end].tokens[1:end-1] )])
#     else
#         x
#     end

function print_line(io::IO, m::MIME, x::Line{NamedString,LineContent})
    for c in x.prefix
        show(io, m, c)
    end
    n = lastindex(x.tokens)
    for (i,c) in enumerate(x.tokens)
        if i < n || !isa(c, Token) || value(c)!="\n"
            show(io, m, c)
        end
    end
    println(io)
end

export print_org
print_org(v) = print_org(stdout, v)

print_org(io::IO, v) =
    show(IOContext(io, :verbose=>true), MIME("text/org"), OrgParser.relevel(v))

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


function Base.show(io::IO, m::MIME, x::Vector{<:LineContent})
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
    print_body(io,MIME("text/org"), x)    ##print(io,"1")
end




export print_org_tree
print_org_tree(x;kw...) = print_org_tree(IOContext(stdout, kw...),x)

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


print_title(io::IO, m::MIME"text/plain", x, level=x.level) =
    print_title(io, MIME("text/org"), x, level)

function print_title(io::IO, m::MIME"text/org", x, level=x.level)
    if level==0
        x.todo !== missing && println(io, "#+KEYWORD: ",x.todo)
        !isempty(x.title) && print(io,"#+TITLE: ")
    else
        level>0 && print(io,repeat('*',level)," ")
        x.todo !== missing && printstyled(io, x.todo, " " ; bold=true,
                                          color=:yellow)
    end
    for h in x.title
        show(io,m,h)
    end
end

function print_properties(io::IO, m::MIME, x)
    isempty(x.properties) && return
    if x.level>0 && ! isempty(x.properties)
        println(io,
                ":PROPERTIES:\n" *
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

function print_logbook(io::IO, m::MIME, x)
    isempty(x) && return
    println(io,":LOGBOOK:")
    join(io, x, "\n")
    println(io,"\n:END:")
end

function print_tags(io::IO, m::MIME, x)
    !isempty(x.tags) && printstyled(io, " :" * join(x.tags, ":") *":";bold=true,color=:yellow)
    (!isempty(x.title) || !isempty(x.tags) || x.level>0) && println(io)
end

function print_planning(io::IO, m::MIME, x; format=inactive_ts_format, suffix="\n")
    isempty(x) && return
    for t in x
        print(io, t.first,": ", 
              Dates.format(t.second,format),
              suffix)
    end
end


# print_from(io,m,from::Nothing) = nothing
# function print_from(io,m::MIME,from::AbstractString)
# end


