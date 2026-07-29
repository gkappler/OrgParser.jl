# file: ~/dev/julia/OrgParser/test/runtests.jl
using OrgParser
using Test
using Markdown

# ----------------------------------------------------------------------
# Helper for Diagnostics
# ----------------------------------------------------------------------
# Recursively searches a node's children for a specific type
function has_node_type(ast, T::Type)
    ast isa T && return true
    if hasproperty(ast, :tokens)
        return any(has_node_type(t, T) for t in ast.tokens)
    elseif ast isa AbstractArray
        return any(has_node_type(t, T) for t in ast)
    elseif hasproperty(ast, :content)
        return any(has_node_type(c, T) for c in ast.content)
    elseif hasproperty(ast, :children)
        return any(has_node_type(c, T) for c in ast.children)
    end
    return false
end

@testset "OrgParser.jl Comprehensive Test Suite" begin

    @testset "1. Core Parsing & Document Topology (Fast Mode)" begin
        doc_str = """
        #+TITLE: Test Doc
        #+KEYWORD: TODO

        Root body text before any heading.

        * TODO Heading 1 :tag1:
        :PROPERTIES:
        :CUSTOM_ID: h1
        :END:
        Text for heading 1.
        
        ** PENDING Subheading 1.1
        Text for subheading.
        
        * DONE Heading 2
        Text for heading 2.
        """
        
        # fast=true is default
        doc = parse_str(doc_str)
        
        @test doc.entry.level == 0
        @test occursin("Root body", extract_text(doc.entry.body))
        @test length(doc.children) == 2
        
        node1 = doc.children[1]
        @test node1.entry.level == 1
        @test node1.entry.todo === :TODO
        @test "tag1" in string.(node1.entry.tags)
        @test length(node1.children) == 1
        
        subnode = node1.children[1]
        @test subnode.entry.level == 2
        @test subnode.entry.todo === :PENDING
        
        node2 = doc.children[2]
        @test node2.entry.level == 1
        @test node2.entry.todo === :DONE
    end

    @testset "2. Deep Parsing: AST Diagnostics (fast=false)" begin
        # If Markdown tests fail, these tests will tell us if the PARSER is to blame.
        inline_str = "*bold*, /italic/, =code=, ~verbatim~, +strike+, _underline_"
        doc = parse_str("* Heading\n" * inline_str; fast=false)
        
        body = doc.children[1].entry.body
        @test has_node_type(body, OrgBold)      || (println("\n--- MISSING OrgBold ---"); debug_org_tree(doc); false)
        @test has_node_type(body, OrgItalic)    || (println("\n--- MISSING OrgItalic ---"); debug_org_tree(doc); false)
        @test has_node_type(body, OrgCode)      || (println("\n--- MISSING OrgCode ---"); debug_org_tree(doc); false)
        @test has_node_type(body, OrgVerbatim)  || (println("\n--- MISSING OrgVerbatim ---"); debug_org_tree(doc); false)
        @test has_node_type(body, OrgStrike)    || (println("\n--- MISSING OrgStrike ---"); debug_org_tree(doc); false)
        @test has_node_type(body, OrgUnderline) || (println("\n--- MISSING OrgUnderline ---"); debug_org_tree(doc); false)
    end

    @testset "3. Markdown Projection: Inline & Links" begin
        inline_str = "*bold*, /italic/, =code=, ~verbatim~, +strike+, _underline_, nothing"
        doc = parse_str("* Heading\n" * inline_str; fast=false)
        
        md_str = sprint(show, MIME("text/markdown"), doc)
        @test occursin("**bold**", md_str)
        @test occursin("*italic*", md_str)
        @test occursin("`code`", md_str)
        @test occursin("`verbatim`", md_str)
        @test occursin("**strike**", md_str)
        @test occursin("**underline**", md_str)

        link_str = "Here is a [[https://julialang.org][Julia]] link and a raw [[https://github.com]]."
        doc_link = parse_str("* Links\n" * link_str; fast=false)
        md_link_str = sprint(show, MIME("text/markdown"), doc_link)
        
        @test occursin("[Julia](https://julialang.org)", md_link_str)
        @test occursin("[https://github.com](https://github.com)", md_link_str)

    end

    @testset "4. Block Extraction & Projection" begin
        block_str = """
        * Code Blocks
        
        #+BEGIN_SRC julia
        function foo(x)
            return x + 1
        end
        #+END_SRC
        
        #+BEGIN: dynamic_table :id 1
        | a | b |
        #+END:
        """
        doc = parse_str(block_str)
        md_ast = to_markdown(doc)
        @test has_node_type(md_ast, Markdown.Code)

        md_str = sprint(show, MIME("text/markdown"), doc)
        # ∇ FIX: Test against projected standard Markdown, not input Org syntax.
        @test occursin("```julia", md_str)
        @test occursin("function foo(x)", md_str)
        @test occursin("```org", md_str)
        @test occursin("#+BEGIN: dynamic_table :id 1", md_str)
    end

    @testset "5. Extensional Serialization (Roundtrip)" begin
        doc_str = """
        #+TITLE: Roundtrip
        
        * Top
        ** Inner
        Text.
        """
        doc = parse_str(doc_str)
        out_str = sprint(show, MIME("text/org"), doc)
        
        @test occursin("* Top", out_str)
        @test occursin("** Inner", out_str)
        @test occursin("Text.", out_str)
        
        mktemp() do path, io
            close(io)
            save(path, doc)
            saved_str = Base.read(path, String)
            @test occursin("* Top", saved_str)
            @test occursin("Text.", saved_str)
        end
    end

    @testset "6. Vulnerability & Timing Checks" begin
        # Ensure deep vs fast parsing timings are sensible and no catastrophic backtracking occurs
        large_str = repeat("* TODO Benchmark Heading\nThis is a simple body text line.\n", 200)
        
        t_fast = @elapsed parse_str(large_str; fast=true)
        t_deep = @elapsed parse_str(large_str; fast=false)
        
        @info "Parser timings (200 headings): Fast = $(round(t_fast, digits=3))s | Deep = $(round(t_deep, digits=3))s"
        
        @test t_fast < 1.0  # Should be extremely quick
        @test t_deep < 5.0  # Allow some overhead, but ensure it scales linearly, not exponentially
    end
end
