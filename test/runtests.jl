cd(expanduser("~/dev/julia/"))
using Pkg
Pkg.activate("OrgParser")

using OrgParser
using Test

using FilingForest
using ParserAlchemy.Tokens
import ParserAlchemy.Tokens: tokenstring
using ParserAlchemy
import ParserAlchemy: word, delimiter, inline

@testset "OrgParser.jl" begin
    # Write your own tests here.
    include("test-org.jl")
end
