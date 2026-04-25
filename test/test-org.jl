using Test
using OrgParser
using CombinedParsers
using CombinedParserTools
import AbstractTrees: print_tree

macro test_parse_or_trace(parser, input)
    quote
        input_str = $(esc(input))
        parser_func = $(esc(parser))
        try
            ast = parser_func(input_str)
            @test true
            ast
        catch e
            println("\n" * "═"^60)
            println("❌ PARSE FAILED. ZERO-SPAM PINPOINT TRACE:")
            raw_p = OrgParser.get_raw_parser(; fast=true)
            t_parser = tracer(raw_p)
            try t_parser(input_str) catch end
            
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
            println("═"^60 * "\n")
            rethrow(e)
        end
    end
end

@testset "OrgParser Systematic Suite (Org Spec)" begin
    
    @testset "1. Headlines & Tags" begin
        # ∇ FIX: Standard org headers MUST use *, not /
        doc = "* TODO [#A] COMMENT AI Response :tag1:tag2:\n"
        ast = @test_parse_or_trace OrgParser.fast_orgparser() doc
        dump(ast)
        entry = ast[1].entry
        @test entry.level == 1
        @test entry.todo === :TODO
        @test entry.prio == "A"
        @test :tag1 in entry.tags && :tag2 in entry.tags
        @test occursin("COMMENT AI Response", OrgParser.extract_text(entry.title))
    end
    
    @testset "2. Drawers & Properties" begin
        doc = """
        * SYSTEM
        :PROPERTIES:
        :RUN_ID: 123-ABC
        :PT_TYPE: SystemMessage
        :END:
        Content here
        """
        ast = @test_parse_or_trace OrgParser.fast_orgparser() doc
        props = Dict(ast[1].entry.properties) 
        
        @test props[:RUN_ID] == "123-ABC"
        @test props[:PT_TYPE] == "SystemMessage"
        @test occursin("Content here", OrgParser.extract_text(ast[1].entry.body)) 
    end

    @testset "3. Greater Blocks (SRC/QUOTE)" begin
        doc = """
        * AI
        #+BEGIN_SRC python :results output
        print("Hello")
        #+END_SRC
        """
        ast = @test_parse_or_trace OrgParser.fast_orgparser() doc
        body_text = OrgParser.extract_text(ast[1].entry.body)
        
        @test occursin("#+BEGIN_SRC python :results output", body_text)
        @test occursin("print(\"Hello\")", body_text)
    end

    @testset "4. Comments & Fixed Width (Human Overrides)" begin
        doc = """
        * AI
        # This is an org comment
          : This is an inline human comment
        Normal text
        """
        ast = @test_parse_or_trace OrgParser.fast_orgparser() doc
        body_text = OrgParser.extract_text(ast[1].entry.body)
        @test occursin("# This is an org comment", body_text)
        @test occursin(": This is an inline human comment", body_text)
    end
    
    @testset "5. Robustness / Sanitizer" begin
        broken_doc = """
        * USER
        :PROPERTIES:
        :MISSING_END: true
        Some content that broke the drawer
        """
        # ∇ FIX: Rely on native parser recovery (AtEnd()), not regex pre-passes.
        ast = @test_parse_or_trace OrgParser.fast_orgparser() broken_doc

        dump(ast)
        
        props = Dict(ast[1].entry.properties)
        @test props[:MISSING_END] == "true"
        @test occursin("Some content that broke the drawer", OrgParser.extract_text(ast[1].entry.body))
    end

    @testset "6. Strict Syntax & AST Token Isomorphism" begin
        doc_inline = "* AI\nHere is *bold* and /italic/ text.\n"
        ast_inline = @test_parse_or_trace OrgParser.orgparser(; fast=false) doc_inline
        
        body_lines = ast_inline[1].entry.body[1] 
        # ∇ FIX: The text is immediately on line 1, not line 2.
        line_tokens = body_lines[1].tokens 
        
        bold_idx = findfirst(t -> t isa OrgBold, line_tokens)
        italic_idx = findfirst(t -> t isa OrgItalic, line_tokens)

        @test bold_idx !== nothing
        @test italic_idx !== nothing
        
        if bold_idx !== nothing
            @test OrgParser.extract_text(line_tokens[bold_idx].children) == "bold" 
        end
        if italic_idx !== nothing
            @test OrgParser.extract_text(line_tokens[italic_idx].children) == "italic"
        end

        # Block Attributes Identity Check
        doc_src = "* AI\n#+BEGIN_SRC python :results output\nprint(\"Hello\")\n#+END_SRC\n"
        ast_src = @test_parse_or_trace OrgParser.orgparser(; fast=false) doc_src
        block_line = ast_src[1].entry.body[1][1] 
        src_node = block_line.tokens[1]
        
        # ∇ FIX: Assert against the strongly-typed domain properties
        @test uppercase(src_node.name) == "SRC"
        @test src_node.parameters == "python :results output" 
        
        # List Prefix parsing
        doc_list = "* AI\n- [ ] Todo item\n- [X] Done item\n"
        ast_list = @test_parse_or_trace OrgParser.orgparser(; fast=false) doc_list
        list_lines = ast_list[1].entry.body[1]
        @test list_lines[1].prefix[1].name == :list
        @test occursin("-", list_lines[1].prefix[1].value)
        @test occursin("[ ]", OrgParser.extract_text(list_lines[1].tokens))
    end
    
    @testset "7. Missing Spec Features: Tables & Timestamps" begin
        doc_table = """
        * DATA
        | ID | Name  |
        |----+-------|
        |  1 | Alice |
        """
        ast_table = @test_parse_or_trace OrgParser.fast_orgparser() doc_table
        table_text = OrgParser.extract_text(ast_table[1].entry.body)
        @test occursin("| ID | Name  |", table_text)
        @test occursin("|----+-------|", table_text)

        doc_time = """
        * TASK
        DEADLINE: <2023-10-31 Tue> SCHEDULED: <2023-10-25 Wed>
        """
        ast_time = @test_parse_or_trace OrgParser.fast_orgparser() doc_time
        planning = ast_time[1].entry.planning
        
        @test length(planning) > 0
        @test any(p -> p.first == :deadline, planning)
        @test any(p -> p.first == :scheduled, planning)
    end
end
