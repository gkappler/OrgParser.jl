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

    @testset "7. Root Properties & Fallback Lines" begin
        content = """
        #+TITLE: Giant Logbook
        #+STATUS: active
        :PROPERTIES:
        :TASK_ID: 20240101--test
        :END:
        
        Some text.
        :STRAY_PROPERTY: stray value
        """
        doc = parse_str(content)
        @test doc.entry.level == 0
        
        # Test Root Properties
        props = Dict(doc.entry.properties)
        @test get(props, :TASK_ID, "") == "20240101--test"
        @test get(props, :STATUS, "") == "active"
        
        # Test Fallback Line Parsing
        body_text = extract_text(doc.entry.body)
        @test occursin(":STRAY_PROPERTY: stray value", body_text)
    end


    @testset "8. Topology Document Syntax (Real-World Resilience)" begin
        topology_doc = """
        #+TITLE: Global Macro Expansions
        #+AUTHOR: MGT Daemon

        * Axioms
        ** biology
        *** organism
        [THE METABOLIC ORGANISM AXIOM]
        You evaluate stimuli (prompts), trigger reflexes (tools), and excrete waste.
        
        ** routing
        *** cross_repository_access
        [THE CROSS-REPOSITORY AXIOM]
        You MUST set =repo_alias= to traverse.
        
        * Global Blocks
        ** SILENT_YIELD_PENALTY                                :TONE:EXPERT:
        [SYSTEM PENALTY: SILENT YIELD]
        Phase ={{target}}= does not exist. 

        ** Mechanic: project_doctor
        *** Node: DiagnoseAndHypothesize
        :PROPERTIES:
        :INHERITS: coder/BaseDiagnose
        :NULL_HYPOTHESIS_PROMPT: [NULL HYPOTHESIS] If searches yield nothing, state dead-end inside =<scratchpad>=.
        :END:
        #+end_src
        **** SYSTEM
        Formulate 1-3 causal hypotheses.

        * Topology Bindings
        ** Manifold: MagitVibesMCPTools
        :PROPERTIES:
        :W_H: /home/gregor/dev/julia/MagitVibesMCPTools.jl
        :END:
        *** Dependencies
        - emacs-dev.d :: admin
        - default_chat :: gemini-flash-latest
        
        # System 1: Fast, reactive, cheap (Triage, MapReduce)
        - default_chat :: gemini-flash-latest
        """

        # 1. Parsing should not hang (catastrophic backtracking prevented)
        local doc
        t_top = @elapsed begin
            doc = parse_str(topology_doc; fast=true)
        end
        @test t_top < 1.0 # Guarantee O(N) PCRE execution speed
        
        # 2. Global Keywords
        props = Dict(doc.entry.properties)
        @test extract_text(doc.entry.title) == "Global Macro Expansions"
        @test get(props, :AUTHOR, "") == "MGT Daemon"
        
        # 3. Trailing Tags on Headings
        penalty_node = doc.children[2].children[1] # Global Blocks -> SILENT_YIELD
        @test "TONE" in string.(penalty_node.entry.tags) || "EXPERT" in string.(penalty_node.entry.tags)
        
        # 4. Long Properties & HTML-like symbols
        diag_node = doc.children[2].children[2].children[1] # Mechanic -> Node: DiagnoseAndHypothesize
        diag_props = Dict(diag_node.entry.properties)
        @test haskey(diag_props, :NULL_HYPOTHESIS_PROMPT)
        @test occursin("<scratchpad>", diag_props[:NULL_HYPOTHESIS_PROMPT])

        # 5. Stray Closure Resilience
        # The =#+end_src= line is untethered. It should be parsed gracefully as standard text.
        sys_node = diag_node.children[1] # **** SYSTEM
        @test sys_node.entry.level == 4
        
        # 6. Description Lists & Comments
        mcp_node = doc.children[3].children[1] # Manifold
        mcp_body = extract_text(mcp_node.children[1].entry.body)
        @test occursin("- emacs-dev.d :: admin", mcp_body)
        @test occursin("# System 1: Fast, reactive, cheap", mcp_body)
    end


    @testset "9. Line Number Tracking (Topological Bounds)" begin
        doc_str = """#+TITLE: Line Tracking
        Root text.
        
        * H1 First
        Body of H1
        ** H2 Child
        Body of H2
        *** H3 Grandchild
        Body of H3
        * H1 Second
        ** H2 Second
        End of doc"""
        
        # Line Map:
        # 1: #+TITLE: Line Tracking
        # 2: Root text.
        # 3: <empty line>
        # 4: * H1 First
        # 5: Body of H1
        # 6: ** H2 Child
        # 7: Body of H2
        # 8: *** H3 Grandchild
        # 9: Body of H3
        # 10: * H1 Second
        # 11: ** H2 Second
        # 12: End of doc
        
        doc = parse_str(doc_str)
        
        @testset "Root Boundaries" begin
            @test doc.entry.line_start == 1
            @test doc.entry.line_end == 12
        end
        
        @testset "Top-Level Heading Bounds" begin
            h1_first = doc.children[1]
            h1_second = doc.children[2]
            
            # H1 First should stop right before H1 Second
            @test h1_first.entry.line_start == 4
            @test h1_first.entry.line_end == 9
            
            # H1 Second spans the rest of the document
            @test h1_second.entry.line_start == 10
            @test h1_second.entry.line_end == 12
        end
        
        @testset "Nested Subheading Bounds" begin
            h1_first = doc.children[1]
            h2_child = h1_first.children[1]
            h3_grandchild = h2_child.children[1]
            
            # H2 stops right before H1 Second (Level 1 <= Level 2)
            @test h2_child.entry.line_start == 6
            @test h2_child.entry.line_end == 9
            
            # H3 stops right before H1 Second (Level 1 <= Level 3)
            @test h3_grandchild.entry.line_start == 8
            @test h3_grandchild.entry.line_end == 9
            
            h1_second = doc.children[2]
            h2_second = h1_second.children[1]
            
            # H2 Second has trailing text, spans to EOF
            @test h2_second.entry.line_start == 11
            @test h2_second.entry.line_end == 12
        end
    end    
end
