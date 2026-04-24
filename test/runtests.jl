cd(expanduser("~/dev/julia/"))
using Pkg
Pkg.activate("OrgParser")

using OrgParser
using Test

using CombinedParserTools
CombinedParserTools.url()("https://youtu.be/4a20GXBct5U")
OrgParser.body_parser("https://youtu.be/4a20GXBct5U")

OrgParser.content("[[id:123][idlink]]")
OrgParser.content("[[https://youtu.be/4a20GXBct5U][weblink]]")|>dump

import OrgParser: block
block("""
#+begin_some
text

#+end_some
""", log=true)

Node(:drawer, [ NamedString(:whitespace, v[1]),
                NamedString(:orgdrawer, v[3]) ],
     v[7])


OrgParser.atlinestart

parse(OrgParser.orgparser,"""
* TODO bla
""")[2].properties|>TelegramForest.id


parse(OrgParser.org().entry,"""
* TODO bla [[name]]
""")|>dump 


using FilingForest
using ParserAlchemy.Tokens
import ParserAlchemy.Tokens: tokenstring
using ParserAlchemy
import ParserAlchemy: word, delimiter, inline

@testset "OrgParser.jl" begin
    # Write your own tests here.
    include("test-org.jl")
end

using Tries
t = Trie{Int,OrgEntry6}()

orgtrie(x)=
    orgtrie(Trie{Int,eltype(x)}(x[1]),x[2:end])
using StructTypes
StructTypes.idproperty(OrgEntry6)
id(x[1])
ideas
function orgtrie(t,x)
    @show get(t).level, x[1].level
    if get(t).level<x[1].level
        t[x[1].order]=x[1]
        lastindex(x)>1 && orgtrie(t[x[1].order],x[2:end])
    end
    t
end

x=(OrgParser.read("/home/gregor/dev/julia/TelegramForest/templates/default/_orgit.org"))

path=Any[]
using Tries
hs = OrgParser.read("/home/gregor/dev/julia/TelegramForest/templates/default/_orgit.org")
t=Trie{Int,eltype(hs)}(hs[1])
for o in hs[2:end]
    @show o.level, o.order, path
    @show !isempty(path) && ( path=path[@show 1:min(end,o.level)] )
    push!(path, id(o))
    t[path...] = o
end
SortedTree(t,v->get(v).order)

OrgParser.content

using Telegram






OrgParser.planning_parser("SCHEDULED: <2020-08-29 Sa>\n")

s=read("/home/gregor/dev/julia/TelegramForest/templates/default/_orgit.org",String)

orgparser(s)

head=OrgParser.header("""
Organize your Communications!
You are free to change the content structure for use in OrGitBot to archive Telegram chats or mails organized.
OrGitBot features are documented inline.
You can do even more by defining your custom bot in Julia programming language.
""")
