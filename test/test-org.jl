# file: ~/dev/julia/OrgParser/test/test-org.jl
using Test
using OrgParser
using CombinedParsers
import AbstractTrees: print_tree

# ∇ DIAGNOSTIC TEST RUNNER
# Evaluates parsing. If it fails, dumps the tracer AST and pinpoint context to stdout.
macro test_parse_or_trace(parser, input)
    quote
        input_str = $(esc(input))
        parser_func = $(esc(parser))
        try
            # 1. Evaluate the Functor closure natively
            ast = parser_func(input_str)
            @test true
            ast
        catch e
            println("\n" * "═"^60)
            println("❌ PARSE FAILED. DIAGNOSTIC TRACE FOR ONE-SHOT FIX:")
            
            # 2. Extract the Raw Static Parser for tracing
            raw_p = OrgParser.get_raw_parser(; fast=true)
            t_parser = tracer(raw_p)
            try t_parser(input_str) catch end
            
            # 3. ∇ OPTIMAL DIAGNOSTIC LOGGING: Pinpoint the exact failure location
            fail_pos = try CombinedParsers.last_failure(t_parser) catch; 0 end
            if fail_pos > 0 && fail_pos <= ncodeunits(input_str)
                ctx_start = max(1, prevind(input_str, fail_pos, 40))
                ctx_end = min(ncodeunits(input_str), nextind(input_str, fail_pos, 40))
                snippet = input_str[ctx_start:ctx_end]
                marker = length(input_str[ctx_start:fail_pos])
                
                println("\n📍 SYNTAX ERROR near index $(fail_pos):")
                println("=text")
                println(replace(snippet, "\n" => "↵\n"))
                println(" "^max(0, marker - 1) * "↑")
                println("=\n")
            end

            print_tree(stdout, t_parser; maxdepth=15)
            println("═"^60 * "\n")
            rethrow(e)
        end
    end
end

@testset "OrgParser Systematic Suite (Org Spec)" begin

    @testset "1. Headlines & Tags" begin
        # Spec: STARS KEYWORD PRIORITY TITLE TAGS
        doc = "** TODO [#A] COMMENT AI Response :tag1:tag2:\n"
        ast = @test_parse_or_trace OrgParser.fast_orgparser() doc
        
        # ∇ THE FIX: ast[1] is an OrgNode. We want its OrgEntry.
        entry = ast[1].entry
        
        @test entry.level == 2
        @test entry.todo === :TODO
        @test entry.prio == "A"
        @test :tag1 in entry.tags && :tag2 in entry.tags
        @test occursin("COMMENT AI Response", OrgParser.extract_text(entry.title))
    end

    @testset "2. Drawers & Properties" begin
        # Spec: :PROPERTIES: ... :END: (Must follow headline directly)
        doc = """
        * SYSTEM
        :PROPERTIES:
        :RUN_ID: 123-ABC
        :PT_TYPE: SystemMessage
        :END:
        Content here
        """
        ast = @test_parse_or_trace OrgParser.fast_orgparser() doc
        props = Dict(ast[1].entry.properties) # ∇ FIX
        
        @test props[:RUN_ID] == "123-ABC"
        @test props[:PT_TYPE] == "SystemMessage"
        @test occursin("Content here", OrgParser.extract_text(ast[1].entry.body)) # ∇ FIX
    end

    @testset "3. Greater Blocks (SRC/QUOTE)" begin
        # Spec: #+BEGIN_NAME ... #+END_NAME
        doc = """
        * AI
        #+BEGIN_SRC json
        {"tool": "execute"}
        #+END_SRC
        """
        ast = @test_parse_or_trace OrgParser.fast_orgparser() doc
        body_text = OrgParser.extract_text(ast[1].entry.body) # ∇ FIX
        
        @test occursin("#+BEGIN_SRC json", body_text)
        @test occursin("{\"tool\": \"execute\"}", body_text)
    end

    @testset "4. Comments & Fixed Width (Human Overrides)" begin
        # Spec: # comment or : fixed width
        doc = """
        * AI
        # This is an org comment
          : This is an inline human comment
        Normal text
        """
        ast = @test_parse_or_trace OrgParser.fast_orgparser() doc
        body_text = OrgParser.extract_text(ast[1].entry.body) # ∇ FIX
        
        @test occursin("# This is an org comment", body_text)
        @test occursin(": This is an inline human comment", body_text)
    end

    @testset "5. Robustness / Sanitizer" begin
        # Tests the LLM UI/UX safeguards
        broken_doc = """
        * USER
        :PROPERTIES:
        :MISSING_END: true
        Some content that broke the drawer
        """
        # ∇ THE HYGIENE FIX: Catch the expected warning so it doesn't pollute the test summary
        fixed = @test_logs (:warn, r"Unclosed drawer") sanitize_and_warn(broken_doc)
        @test occursin(":END:", fixed)
        
        ast = @test_parse_or_trace OrgParser.fast_orgparser() fixed
        @test Dict(ast[1].entry.properties)[:MISSING_END] == "true" # ∇ FIX
    end
end
