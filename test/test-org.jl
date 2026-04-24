cd(expanduser("~/dev/julia/"))
using Pkg
Pkg.activate("OrgParser")
using Test
using CombinedParsers
using CombinedParserTools.Tokens
using OrgParser
using VectorDicts

s="""
* Bewertung und Entscheidung
:PROPERTIES:
:CLOCK_LAST: [2020-10-26 Mo 12:02]
:END:
:LOGBOOK:
:CLOCK: NamedTuple{(:start, :stop, :duration),Tuple{Dates.DateTime,Union{Missing, Dates.DateTime},Union{Missing, Int64}}}((Dates.DateTime("2020-10-26T11:59:00"), Dates.DateTime("2020-10-26T12:02:00"), 316))
:END:
a"""


get(parse(orgparser(),s, log=true)[1]).body|>dump


iostring(io->print_org_tree(io,parse(orgparser(),s, log=true)), :verbose => true)

parse(OrgParser.ts_formatf, "2020-10-26T11:59:00")
OrgParser.clockentryj(":CLOCK: NamedTuple{(:start, :stop, :duration),Tuple{Dates.DateTime,Union{Missing, Dates.DateTime},Union{Missing, Int64}}}((Dates.DateTime(\"2020-10-26T11:59:00\"), Dates.DateTime(\"2020-10-26T12:02:00\"), 3))\n")

OrgParser.body_parser("a\nb")

s="""
:LOGBOOK:
:CLOCK: NamedTuple{(:start, :stop, :duration),Tuple{Dates.DateTime,Union{Missing, Dates.DateTime},Union{Missing, Int64}}}((Dates.DateTime("2020-10-26T11:59:00"), Dates.DateTime("2020-10-26T12:02:00"), 3))
:END:
"""
OrgParser.logbook_parser(s)

nl = Token(:whitespace,"\n")
@testset "parts of org entries" begin 
    #@test parse(Repeat(!OrgParser.noheadline), " a\n* b") == [" a"]
    @test parse(OrgParser.tags,":a:b:c:") == [ :a, :b, :c ]
    @test parse(OrgParser.org_ts_regexp_both, "[2019-04-18 Do 16:01]") ==
        "2019-04-18 Do 16:01"  ## todo: Dates!
    @test parse(OrgParser.planning, "SCHEDULED: [2019-04-18 Do 16:01]") ==
        [ :scheduled => "2019-04-18 Do 16:01" ]

    @test parse(OrgParser.line_parsers(OrgParser.orgtoken()), """#+NAME: present
                    #+begin_quote
                     .... day
                    only
                    #+end_quote
                    """) == [ Line([ NamedString(:name, "present"),
                                     NamedString(:orgblock,"quote"),
                                     NamedString(:whitespace, " ") ],
                                   LineContent[delim".... ", l"day",nl]),
                              Line([ NamedString(:name, "present"),
                                     NamedString(:orgblock,"quote"),
                                     NamedString(:whitespace, "") ],
                                   LineContent[l"only", nl])
                              ]


    @test parse(OrgParser.properties,"""
                            :PROPERTIES:
                            :a: 1
                            :b: 2
                            :END:
                            """) == [ :a => "1", :b => "2" ]

    @test parse(OrgParser.org_link,"[[file:~/tmp][label]]") ==
        Token("file:~/tmp" => "label")
    @test parse(OrgParser.org_radio_target,"<<<abb>>>") ==
        Token(:id, "abb")

    @testset "content" begin 

        @test parse(OrgParser.content,"<<<abb>>>") ==
            [ Token(:id, "abb") ]

        @test (parse(OrgParser.content,"      Das Wichtigste Zuerst ")) isa Vector{LineContent}

        @test parse(OrgParser.content, "a<<<abb>>>b") == [ l"a", Token(:id, "abb"), l"b" ]

        @test parse(OrgParser.content, "ö[[file:~/tmp][label]]a") ==
            [ l"ö", Token("file:~/tmp" => "label"), l"a" ]

        @test parse(OrgParser.content, "ö[[file:~/tmp][label]]a<<<a>>>b")  ==
            [ l"ö", Token("file:~/tmp" => "label"), l"a", Token(:id => "a"), l"b" ]
        

        @test parse(OrgParser.content, "a b c") == [l"a", delim" ", l"b",delim" ",l"c" ]

        @test parse(OrgParser.content_line,"eine Zeile\n") ==
            Line([ NamedString(:whitespace, "") ],
                 LineContent[l"eine", delim" ", l"Zeile", nl])

    end
    test_head= """
                * a

                Text
                """
    x=parse(org().entry, test_head)


    @test parse(OrgParser.todo_def, "#+TODO: TODO | DONE\n") == (todo=[:TODO], done=[:DONE])

    import OrgParser: org_planning_line_re, org_ts_regexp_both
    match(org_planning_line_re,"CLOSED:")
    match(org_ts_regexp_both, "[2019-04-18 Do 16:01]")
    #    match(emacs_re("org-ts-regexp"), "<2019-04-18 Do 16:01>")
    # match(emacs_re("org-ts-regexp-inactive"), "[2019-04-18 Do 16:01]")

    parse(OrgParser.planning,"CLOSED: [2014-09-10 Wed 18:11]")
    x = parse_org(test_head)

    @testset "lines" begin 
        
        @test parse(OrgParser.comment, "# a b\n") ==
        Line([ NamedString(:comment,"# ") ],
             LineContent[l"a", delim" ", l"b", nl ])

        @test parse(OrgParser.list_line, " - ein Punkt\n") ==
            Line([ NamedString(:list, " - ") ],
                 LineContent[l"ein", delim" ", l"Punkt", nl])

        @test parse(OrgParser.list_line, " 1. ein Punkt\n") ==
            Line([ NamedString(:list, " 1. ") ],
                 LineContent[l"ein", delim" ", l"Punkt", nl])
        parse(OrgParser.list_line, "   - 5) geschilderte Gefühle vom/von Fallgeber/in\n")



        @test parse(OrgParser.line_parser,"single\n") ==
            Line(LineContent[ NamedString(:whitespace,"")], LineContent[l"single", nl])

        @test parse(OrgParser.line_parser,"- single\n") ==
            Line(LineContent[ NamedString(:list,"- ")], LineContent[l"single", nl])

        @test parse(OrgParser.line_parser,"# single\n") ==
        Line(LineContent[ NamedString(:comment,"# ")], LineContent[l"single", nl])

        @test parse(OrgParser.line_parser,"eine Zeile\n") ==
            Line([ NamedString(:whitespace, "") ],
                 LineContent[l"eine", delim" ", l"Zeile",nl])

    end

    @testset "body" begin 
        
        mail_reply = """
                    #+begin_quote
                    a

                    b
                    #+end_quote
                    """
        parse(OrgParser.body, mail_reply)

        quot="""
                #+begin_quote
                text
                #+end_quote
                """
        @test (parse(OrgParser.block,quot)) ==
            [ Line([NamedString(:quote, ""), NamedString(:whitespace, "") ],
                   LineContent[ l"text", nl ]) ]

        @test (parse(OrgParser.body,quot)) ==
            [ [ Line([NamedString(:quote, ""), NamedString(:whitespace, "") ],
                     LineContent[ l"text", nl ]) ] ]

        @test parse(OrgParser.body,"eine Zeile\n") ==
            [ [ Line([ NamedString(:whitespace, "") ],
                     LineContent[l"eine", delim" ", l"Zeile", nl]) ] ]

        
        @test parse(OrgParser.body,"eine Zeile\n") isa Vector{<:Vector{<:Line}}


        @test parse(OrgParser.body,"eine Zeile\n") ==
            [ [ Line([ NamedString(:whitespace, "") ]
                     , LineContent[l"eine", delim" ", l"Zeile", nl]) ] ]


        @test parse(OrgParser.body, """
                    #+begin_quote
                     .... day
                    only
                    #+end_quote
                    """) == [[ Line([ NamedString(:quote => ""), NamedString(:whitespace, " ") ],
                                    LineContent[delim".... ", l"day", nl]),
                               Line([ NamedString(:quote => ""), NamedString(:whitespace, "")  ],
                                    LineContent[l"only", nl])
                               ]]

        ######################## untested




        par = """
                ein satz.
                - listen
                + verschiedener
                  * Formate


                ein neuer paragraph
                1. Aufzählungen
                a. von a-z


                Einer geht noch.
                echt.
                """
        ## how are empty paragraphs counted?
        @test ((parse(OrgParser.body, par))[1] |> length) == 5



        # match(Regex(regex_string(rep(alt(named, inline * newline)))),


        @test (parse(OrgParser.body,
                        """
                mit etwas Text
                 - und
                 - listen

                #+NAME: present
                #+begin_quote
                .... Max, die Klasse 7b ...
                #+end_quote


                """)) isa Vector{<:Vector{<:Line}}



        bod = """
                mit etwas Text
                 - und
                 - listen


                #+NAME: present
                #+begin_quote
                .... Max, die Klasse 7b ...
                #+end_quote
                """

        ## empty par handling?
        @test (parse(OrgParser.body, bod) |> length)  == 3

        @test (x=parse(OrgParser.body,
                          """
                Polysem is a pseudonym.
                We are perfectionists,
                fiddlers,    
                a community of writers, programmers, debaters and doubters.


                We live together, condemned to share space and time, a common fate.
                We are confused by this connected world so ostentatively displaying how huge and fast it is moving.
                mit etwas Text

                """)) isa Vector{<:Paragraph}

        # Run the ORG parser.
        records = ("""
                    :LOGBOOK:
                    CLOCK: [2019-04-18 Do 16:01]--[2019-04-23 Di 18:53] => 122:52
                    state changes too
                    CLOCK: [2019-04-11 Do 17:09]--[2019-04-15 Mo 13:12] => 92:03
                    :END:
                    """)
        ## TODO: DATES, parsings
        @test parse(OrgParser.logbook, records) == [
            "CLOCK: [2019-04-18 Do 16:01]--[2019-04-23 Di 18:53] => 122:52\n",
            "state changes too\n",
            "CLOCK: [2019-04-11 Do 17:09]--[2019-04-15 Mo 13:12] => 92:03\n"
        ]



        #@test parse(rep_delim_par(r"[^ ]+", r" +"), "TODO ") == ["TODO"]
        #@test parse(rep_delim_par(r"[^ ]+", r" +"), "TODO DONE") == ["TODO","DONE"]

        parse(OrgParser.body,"a community of writers, programmers,\ndebaters and doubters.\n* not heads\n")

    end
end

@testset "keyword-customized org parser" begin 
    O = org(["TODO"]);

    @test (parse(org().headline,"** w1 w2 w3 :a:b:c:\n")).title ==
        AbstractToken[ l"w1", delim" ", l"w2", delim" ", l"w3" ]

    @test isequal(
        parse(org().headline,"** a :tag:\n"),
        (level=2, prio="B", todo=missing, title=LineContent[l"a"], tags=[:tag]))

    @test isequal(
        parse(O.headline,"* TODO works :too:well:\n"),
        (level=1, prio="B", todo=:TODO, title=[l"works"], tags=[:too,:well]))


    @test isequal(parse(O.headline,"** simply\n"),
                  (level=2, prio="B", todo=missing,
                   title=[l"simply"],
                   tags=Symbol[]))



parse(OrgParser.content_line,"CLOCK: [2019-04-23 Di 19:02]--[2019-04-23 Di 19:06] =>  0:04\n")

parse(OrgParser.logbook,"""
:LOGBOOK:
CLOCK: [2019-04-23 Di 19:02]--[2019-04-23 Di 19:06] =>  0:04
CLOCK: [2019-04-11 Do 17:04]--[2019-04-11 Do 17:09] =>  0:05
:END:
""")
      
    parse(org(["KORFS_BRILLE"]).entry,
             """
                * KORFS_BRILLE Fallvergleich
                :PROPERTIES:
                :CLOCK_LAST: [2019-04-23 Di 19:06]
                :TREE: QUESTION/CASE/SENTENCE
                :END:
                :LOGBOOK:
                CLOCK: [2019-04-23 Di 19:02]--[2019-04-23 Di 19:06] =>  0:04
                CLOCK: [2019-04-11 Do 17:04]--[2019-04-11 Do 17:09] =>  0:05
                :END:
                bla
                """)


    twoheads="""
                ** TODO Einleitung

                sss ss
                ss ss
                ss

                ** TODO Login oder Pseudonym
                """
    x = parse(rep(org().entry), twoheads)




    @test (parse(rep(org().entry), twoheads) |> length) == 2


    twoheads="""
                ** TODO Einleitung
                ** TODO Login oder Pseudonym
                """
    @test ( parse(rep(org().entry), twoheads) |> length ) == 2

    twoheads="""
                ** TODO Einleitung
                :PROPERTIES:
                :ID: 1
                :END:
                ** TODO Login oder Pseudonym
                """
    @test parse(rep(org().entry), twoheads) |> length == 2

    twoheads="""
                *** About us
                :PROPERTIES:
                :CREATED: [2011-07-17 So 11:51]
                :CREATIONCONTEXT: [[file:~/.notmuch/notmuch-new.sh::notmuch%20search%20--output%3Dfiles%20"tag:mlist%20and%20(tag:new%20or%20tag:movemail)"%20|%20grep%20INBOX%20|%20while%20read%20f][file:~/.notmuch/notmuch-new.sh::notmuch search --output=files "tag:mlist and (tag:new or tag:movemail)" | grep INBOX | while read f]]
                :WHENDOING: [[~/Documents/GregorDokumente/orgmode/diary.org][mal sehen ob ich was tun kann ausser mit großem mund dazusitzen am {2011-07-16 Sa}]]
                :ID: c721aaa1-9b5e-4ee5-8e41-1b8d63db92f7
                :END:
                :LOGBOOK:
                CLOCK: [2015-01-25 So 23:48]--[2015-01-25 So 23:55] =>  0:07
                :END:
                :NOTES:
                [2011-07-17 So 11:51]
                :END:
                Polysem is a pseudonym.
                We are perfectionists,
                fiddlers,
                a community of writers, programmers, debaters and doubters.


                We live together, condemned to share space and time, a common fate.
                We are confused by this connected world so ostentatively displaying how huge and fast it is moving.
                We debate on our direction and doubt whether we want to impact anything at all.
                We discuss all these perspectives we find. 
                # [[id:fc4cdc68-3e26-4eae-a68a-7a2c988c948d][This page is a therapeutic intervention against shame]].
                """

    x=parse(org().entry, twoheads)


    name_only_par="""
                ** QUESTION 2) Ziel
                :PROPERTIES:
                :ID:       6a37932e-e258-4606-9bd1-dc7f075a1c13
                :END:

                - Was wollen sie erreichen?
                - Woran erkennen Sie, wenn das Problem nicht mehr besteht?


                #+NAME: answer
                #+begin_quote
                  ...  Er soll in Zukunft pünktlich kommen! ...
                #+end_quote
                """
    x=parse(org().entry, name_only_par)


    parse(rep_delim_par(org().entry,rep(r"[ \t\r]*\n")), 
             """
                * CASE Eingabe eines Falles
                :PROPERTIES:
                :CLOCK_LAST: [2019-04-23 Di 19:14]
                :END:
                :LOGBOOK:
                CLOCK: [2019-04-29 Mo 22:54]
                CLOCK: [2019-04-23 Di 19:10]--[2019-04-23 Di 19:14] =>  0:04
                CLOCK: [2019-04-23 Di 18:53]--[2019-04-23 Di 18:57] =>  0:04
                CLOCK: [2019-04-11 Do 16:45]--[2019-04-11 Do 17:04] =>  0:19
                CLOCK: [2019-04-11 Do 16:40]--[2019-04-11 Do 16:42] =>  0:02
                CLOCK: [2019-04-11 Do 16:35]--[2019-04-11 Do 16:37] =>  0:02
                :END:

                Bitte beschreiben Sie den Fall, der sie gerade beschäftigt:

                ** QUESTION 1) Ausgangspunkt
                """) 


    

plan="""
                *** Thing-org-Strukturen Gerlitzen: OBJECTIVE und RESULT und COMMUN
                CLOSED: [2014-09-10 Wed 18:11]
                :PROPERTIES:
                :CUSTOM_ID: /Users/gregor/Documents/Diktate/Aufnahme_0087.mp3
                :ID:       3F4A2F8D-2882-4DD5-9044-5D000E192A63
                :END:
                :LOGBOOK:
                CLOCK: [2014-08-09 Sat 17:34]--[2014-08-09 Sat 17:47] =>  0:13
                CLOCK: [2014-09-10 Wed 17:28]--[2014-09-10 Wed 18:00] =>  0:32
                - State "FERTIG"     from "FRONT"      [2014-09-10 Wed 18:11]
                CLOCK: [2014-09-14 Sun 01:38]--[2014-09-14 Sun 01:41] =>  0:03
                CLOCK: [2014-09-14 Sun 04:32]--[2014-09-14 Sun 04:34] =>  0:02
                :END:
                # FERTIG  > review > publish: Audio recording [[file:/Users/gregor/Documents/Diktate/Aufnahme_0087.mp3][Aufnahme_0087.mp3]]
                Lieber Gerlitzen Berg, 
                """


plan="""
                *** Thing-org-Strukturen Gerlitzen: OBJECTIVE und RESULT und COMMUN
                CLOSED: [2014-09-10 Wed 18:11]
                :PROPERTIES:
                :CUSTOM_ID: /Users/gregor/Documents/Diktate/Aufnahme_0087.mp3
                :ID:       3F4A2F8D-2882-4DD5-9044-5D000E192A63
                :END:
                :LOGBOOK:
                CLOCK: [2014-08-09 Sat 17:34]--[2014-08-09 Sat 17:47] =>  0:13
                CLOCK: [2014-09-10 Wed 17:28]--[2014-09-10 Wed 18:00] =>  0:32
                - State "FERTIG"     from "FRONT"      [2014-09-10 Wed 18:11]
                CLOCK: [2014-09-14 Sun 01:38]--[2014-09-14 Sun 01:41] =>  0:03
                CLOCK: [2014-09-14 Sun 04:32]--[2014-09-14 Sun 04:34] =>  0:02
                :END:
                # FERTIG  > review > publish: Audio recording [[file:/Users/gregor/Documents/Diktate/Aufnahme_0087.mp3][Aufnahme_0087.mp3]]
                Lieber Gerlitzen Berg, 
                """
parse(org().entry,plan)



quot="""
                *** Thing-org-Strukturen Gerlitzen: OBJECTIVE und RESULT und COMMUN
                das soll ich ausrichten:
                #+begin_quote
                Liebe Kärntner Berge, ich bestelle euch Grüße, 
                #+end_quote
                """
parse(org().entry,quot)


@test (parse(org().entry,"** [#A] A :b:\n")).prio == "A"




parse(org().entry,
         read("/mnt/hgfs/Desktop/anne-gregor/Prototype Baum_Schule/responses/COMMENT/2019-06-10 Mo 16:08.org",String),
         )

parse(org().entry,
         read("/mnt/hgfs/Desktop/anne-gregor/Prototype Baum_Schule/COMMENT/2019-06-10 Mo 00:57.org",String))


parse(org().entry,
         """
                *** 3) Zielstellung:
                :PROPERTIES:
                :ID:       6bd136fb-aae1-4ea9-881b-750e38b0fdff
                :END:
                a
                #+begin_quote
                b
                #+end_quote
                """) 

using OrgParser: drawer

note="""
                * Drawers
                SCHEDULED: [2019-04-23 Di 19:10] DEADLINE: [2019-04-24 Di 19:10] CLOSED: [2019-04-24 Di 19:10]
                :PROPERTIES:
                :ID: org-id
                :CUSTOM-ID: used in my org setting, possibly mail-id
                :SHA: todo git sha
                :END:
                :NOTES:
                Auf der Gerlitze
                :END:
                #+name: i
                #+begin_quote
                Liebe 
                Kärntner Berge, 
                - ich bestelle euch Grüße, 
                  erinnernd an Sanftheit im Wahnsinn
                #+end_quote
                """
x=convert(OrgEntry, parse(org().entry,note))

print_org_tree( pushtail_nested.(x.body) )
parse(org().entry, "* Drawer\n")

end


import BasePiracy: _convert
entry=_convert(OrgEntry,(level = 3, prio="B", todo=:DONE, title=[l"write to file"],
                         tags=[:milestone], icon="", properties= [], order=0, planning=[], logbook=[],
                         body=[ [ Line([ NamedString(:whitespace, "") ], [l"body"]) ] ]))



open("tmp.org","w") do io
    print(io, entry)
end
print(entry)


OrgEntry


T="""
                ** QUESTION 1) Ausgangspunkt :a:
                :PROPERTIES:
                :ID: 1
                :END:
                Wo und mit wem fand die Situation statt?
                #+NAME: present
                #+begin_quote
                 .... Max, die Klasse 7b ...
                #+end_quote

                - Was ist das Problem bzw. die aktuelle Herausforderung?
                - Verhalten der beteiligten Personen
                - Wie hat die Situation geendet?

                #+NAME: answer
                #+begin_quote
                  ...  In der ersten Stunde kam Max zu spät ...
                  ... und der Lotta ist dann der Schuh verloren gegangen
                #+end_quote

                """

x = parse(org().entry, T)
x.body[1] ## |> dump



T="""
                ** QUESTION 1) Ausgangspunkt
                :NOTES:
                a
                :END:

                #+begin_quote
                b
                #+end_quote

                #+NAME: answer
                #+begin_quote
                c
                #+end_quote
                """


T="""
                ** QUESTION 1) Ausgangspunkt
                :NOTES:
                a
                drawer
                :END:

                b
                """

x = parse(org().entry, T)
x.body ## |> dump



mapWithIndent(x.body)

using BenchmarkTools
mapWithIndent_(x.body) |>print 


if false ## move from OrgParser into work package
    using TableAlchemy
    r = TypeDB()
    db_name!(r, OrgEntry, :OrgEntry)
    db, k = push_pkeys!(r, x)
    r[db,k...]
end
