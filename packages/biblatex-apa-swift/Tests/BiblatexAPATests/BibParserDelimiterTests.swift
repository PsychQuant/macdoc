import XCTest
import BiblatexAPA

final class BibParserDelimiterTests: XCTestCase {
    func testOriginalParseAPIProducesTheSameEntriesWithoutMetadata() {
        let source = "% note\r\n@misc{old, title={A 5\" disk}} @misc{next, title={T}}"
        let original = BibParser.parse(content: source, filePath: "fixture.bib")
        let parsed = BibParser.parseWithRanges(content: source, filePath: "fixture.bib")
        XCTAssertEqual(original.entries, parsed.file.entries)
        XCTAssertEqual(original.comments, parsed.file.comments)
        XCTAssertEqual(original.rawContent, parsed.file.rawContent)
        XCTAssertEqual(original.filePath, parsed.file.filePath)
        XCTAssertEqual(original.entries.map(\.key), ["old", "next"])
        XCTAssertEqual(parsed.entryRanges.count, original.entries.count)
    }

    func testInchMarkIsLiteralInsideBraces() {
        let first = #"""
        @article{old,
          title = {A 5" disk},
        }
        """#
        let second = "@article{next, title = {T}}"
        let input = first + "\n\n" + second
        let parsed = BibParser.parseWithRanges(content: input)
        XCTAssertEqual(parsed.file.entries.map(\.key), ["old", "next"])
        XCTAssertEqual(parsed.file.entries.map(\.lineNumber), [1, 5])
        XCTAssertEqual(parsed.file.entries.map(\.rawText), [first, second])
        XCTAssertEqual(parsed.file.entry(forKey: "old")?.title, #"A 5" disk"#)
        XCTAssertEqual(parsed.file.rawContent, input)
        XCTAssertTrue(parsed.unreadEntryLines.isEmpty)
    }

    func testQuoteAtNestedDepthAndCommentDoNotHideTheNextRecord() {
        let parsed = BibParser.parseWithRanges(content: #"""
        @article{old,
          title = {A
          {5"} disk}, % " {
          date = 2026,
        }
        @article{next, title = {T}}
        """#)
        XCTAssertEqual(parsed.file.entries.map(\.key), ["old", "next"])
        XCTAssertEqual(parsed.file.entry(forKey: "old")?.title, "A\n  {5\"} disk")
        XCTAssertEqual(parsed.file.entry(forKey: "old")?.date, "2026")
        XCTAssertTrue(parsed.unreadEntryLines.isEmpty)
    }

    func testQuotedValueSpansLinesAndProtectsTeXQuotes() {
        let parsed = BibParser.parseWithRanges(content: #"""
        @article{old, title =
          "A {5"} disk
          by M\"uller", date = 2026}
        @article{next, title = {T}}
        """#)
        XCTAssertEqual(parsed.file.entries.map(\.key), ["old", "next"])
        XCTAssertEqual(parsed.file.entry(forKey: "old")?.title, "A {5\"} disk\n  by M\\\"uller")
        XCTAssertEqual(parsed.file.entry(forKey: "old")?.date, "2026")
        XCTAssertTrue(parsed.unreadEntryLines.isEmpty)
    }

    func testBackslashPairsDoNotEscapeTheClosingQuote() {
        let input = #"@misc{k, title = "A\\", date = 2026}"#
        let parsed = BibParser.parseWithRanges(content: input)
        XCTAssertEqual(parsed.file.entry(forKey: "k")?.title, #"A\\"#)
        XCTAssertEqual(parsed.file.entry(forKey: "k")?.date, "2026")
        XCTAssertTrue(parsed.unreadEntryLines.isEmpty)
    }

    func testIncompleteRecordsReportStartLineWithoutReturningPartialFields() {
        for bad in [
            "@misc{broken, title = {open", "@misc{broken, title = \"open}", "@misc{broken}",
            "@misc{broken, title}", "@misc{broken, title = , date = 2026}"
        ] {
            let parsed = BibParser.parseWithRanges(content: "@misc{ok, title = {T}}\n\n" + bad)
            XCTAssertEqual(parsed.file.entries.map(\.key), ["ok"], bad)
            XCTAssertEqual(parsed.unreadEntryLines, [3], bad)
        }
    }

    func testRecordExamplesInCommentsAndValuesAreLiteral() {
        let parsed = BibParser.parseWithRanges(content: #"""
        @comment{
        @article{ignored, title={Example}}
        }
        @misc{real, title={Example
        @article{literal, title={T}}
        }}
        @article{next, title={Good}}
        """#)
        XCTAssertEqual(parsed.file.entries.map(\.key), ["real", "next"])
        XCTAssertTrue(parsed.unreadEntryLines.isEmpty)
    }

    func testRecordAtFieldLevelStillSignalsBrokenInput() {
        for close in ["", "\n}"] {
            let input = "@misc{bad, title={T}\n@article{hidden, title={T}}" + close
            let parsed = BibParser.parseWithRanges(content: input)
            XCTAssertEqual(parsed.unreadEntryLines, [1, 2])
            XCTAssertTrue(parsed.file.entries.isEmpty)
        }
    }

    func testPhysicalLineEndingsAndInlineCommentsPreserveSource() {
        for newline in ["\n", "\r\n", "\r"] {
            let first = [
                "@article{old,", #"title = {A 5" disk}, % " {"#, "date = 2025,", "}"
            ].joined(separator: newline)
            let second = "@article{next, title = {T}}"
            let input = ["% Intro", first, "", second, "@misc{broken, title = {open"].joined(separator: newline)
            let parsed = BibParser.parseWithRanges(content: input)
            XCTAssertEqual(parsed.file.entries.map(\.key), ["old", "next"])
            XCTAssertEqual(parsed.file.entries.map(\.lineNumber), [2, 7])
            XCTAssertEqual(parsed.file.entries.first?.date, "2025")
            XCTAssertEqual(parsed.unreadEntryLines, [8])
            XCTAssertEqual(parsed.file.entries.map(\.rawText), [first, second])
            XCTAssertEqual(parsed.entryRanges.map { String(input[$0]) }, [first, second])
            XCTAssertEqual(parsed.file.comments, ["% Intro"])
        }
    }

    func testRecordsSharingALineHaveSeparateSourceRanges() {
        let first = #"@article{old, title = {A 5" disk}}"#
        let second = "@article{next, title={T}}"
        let third = "@misc{last,\r\n title={End}} % @misc{ignored, title={comment}}"
        let input = first + " \t" + second + third
        let parsed = BibParser.parseWithRanges(content: input)
        XCTAssertEqual(parsed.file.entries.map(\.key), ["old", "next", "last"])
        XCTAssertEqual(parsed.file.entries.map(\.lineNumber), [1, 1, 1])
        XCTAssertEqual(parsed.file.entries.map(\.rawText), [first, second, third])
        XCTAssertEqual(parsed.file.entries.last?.fields.keys, ["title"])
        XCTAssertEqual(parsed.entryRanges.map { String(input[$0]) }, [first, second, third])
        XCTAssertTrue(parsed.unreadEntryLines.isEmpty)
    }

    func testTruncatedSecondRecordOnSameLineReportsItsActualStart() {
        let parsed = BibParser.parseWithRanges(content: "@article{ok,\r title={T}} @misc{broken, title={open")
        XCTAssertEqual(parsed.file.entries.map(\.key), ["ok"])
        XCTAssertEqual(parsed.file.entries.first?.rawText, "@article{ok,\r title={T}}")
        XCTAssertEqual(parsed.unreadEntryLines, [2])
    }

    func testDirectivesAreNotReportedAsMissingRecords() {
        let parsed = BibParser.parseWithRanges(content: #"""
        @comment{A 5" disk}
        @STRING{abbr = "Journal"}
        @preamble{"\relax"}
        @article{next, title = {T}}
        """#)
        XCTAssertEqual(parsed.file.entries.map(\.key), ["next"])
        XCTAssertTrue(parsed.unreadEntryLines.isEmpty)
    }

    func testDirectivesDoNotHideTheRecordsBehindThem() {
        for directive in [
            "@comment{exported 100% complete}",
            "@Comment{jabref-meta: fileDirectory:/data/50%/x;}",
            "@comment{\n  a % }\n",
            #"@comment{title = "open}"#,
            #"@preamble{"\newcommand{\x}{y} % note"}"#,
            #"@preamble{"a = "}"#,
            #"@preamble{"\providecommand{\x}{y}%"} % { note"#,
            #"@string{j = "50% {J}"} % { note"#,
            "@ comment{hello, a = b}", "@ string{j = \"Journal, A\"}", "@\tPREAMBLE {\"x\"}"
        ] {
            let parsed = BibParser.parseWithRanges(content: directive + "\n@misc{a, title={T}}\n@misc{b, title={T}}")
            XCTAssertEqual(parsed.file.entries.map(\.key), ["a", "b"], directive)
            XCTAssertEqual(parsed.unreadEntryLines, [], directive)
        }
    }

    func testPercentInAKeyIsText() {
        let parsed = BibParser.parseWithRanges(content: "@misc{doi%2Fabc, title={T}} % {\n@misc{b, title={T}}")
        XCTAssertEqual(parsed.file.entries.map(\.key), ["doi%2Fabc", "b"])
        XCTAssertEqual(parsed.unreadEntryLines, [])
    }

    func testCommentBesideAnUnbracedValueIsNotPartOfIt() {
        for (year, value) in [
            ("2020 % old, was {2019", "2020"), ("2020\n% TODO: check, verify", "2020"),
            ("2020, % was = 2019, }", "2020"), ("% note, {\n 2020", "2020"),
            (##"jul # ", 2020""##, ##"jul # ", 2020""##), ("jul # {, 2020},", "jul # {, 2020}")
        ] {
            let input = "@misc{k, title={T},\n year = " + year + "\n}\n@misc{b, title={T}}"
            let parsed = BibParser.parseWithRanges(content: input)
            XCTAssertEqual(parsed.file.entries.map(\.key), ["k", "b"], year)
            XCTAssertEqual(parsed.file.entries.first?.fields.pairs.map(\.key), ["title", "year"], year)
            XCTAssertEqual(parsed.file.entries.first?.fields["year"], value)
            XCTAssertEqual(parsed.unreadEntryLines, [], year)
        }
    }

    func testCommentBetweenEqualsSignAndValue() {
        let parsed = BibParser.parseWithRanges(content: "@misc{k, title = % } note\n {A, B}, year = 2020}")
        XCTAssertEqual(parsed.file.entries.first?.fields.pairs.map(\.value), ["A, B", "2020"])
    }

    func testDelimitersBesideJoinersAndCombiningMarks() {
        // Each brace or quote forms one Character with the mark behind it.
        let title = "\u{301}ت {DNA}\u{200C}ها {x}\u{301}"
        let input = "@misc{k, title = {" + title + "}, note = \"\u{301}A {5\"\u{200C}}\"}\u{301}\n@misc{b, title={T}}"
        let parsed = BibParser.parseWithRanges(content: input)
        XCTAssertEqual(parsed.file.entries.map(\.key), ["k", "b"])
        XCTAssertEqual(parsed.file.entries.first?.title, title)
        XCTAssertEqual(parsed.file.entries.first?.fields["note"], "\u{301}A {5\"\u{200C}}")
        XCTAssertEqual(parsed.unreadEntryLines, [])
    }

    func testOnlyBibTeXLineBreaksCountAsLines() {
        let title = "A\u{2028}B\u{0B}C\u{0C}D\u{85}E"
        let parsed = BibParser.parseWithRanges(content: "@misc{k, title={" + title + "}}\n@misc{b, title={T}}\n@misc{c, title={")
        XCTAssertEqual(parsed.file.entries.map(\.lineNumber), [1, 2])
        XCTAssertEqual(parsed.file.entries.first?.title, title)
        XCTAssertEqual(parsed.unreadEntryLines, [3])
    }

    func testByteOrderMarkDoesNotHideTheFirstRecord() {
        let input = "\u{FEFF}@misc{k, title={T}}\n@misc{b, title={T}}"
        let parsed = BibParser.parseWithRanges(content: input)
        XCTAssertEqual(parsed.file.entries.map(\.key), ["k", "b"])
        XCTAssertEqual(parsed.entryRanges.map { String(input[$0]) }, ["@misc{k, title={T}}", "@misc{b, title={T}}"])
        XCTAssertEqual(parsed.file.rawContent, input)
    }

    private func read(_ content: String) -> (keys: [String], unread: [Int]) {
        let parsed = BibParser.parseWithRanges(content: content)
        XCTAssertEqual(parsed.entryRanges.map { String(content[$0]) }, parsed.file.entries.map(\.rawText), content)
        return (parsed.file.entries.map(\.key), parsed.unreadEntryLines)
    }

    func testRecordBehindOtherTextOnTheLineIsRead() {
        for gap in ["", ",", ", ", " ;", "}", "} ", " and ", "\n},", "\nnote: "] {
            let first = "@misc{a, title={T}}", second = "@misc{b,\n title={U}\n}"
            let parsed = BibParser.parseWithRanges(content: first + gap + second + "\n@misc{c, title={V}}")
            XCTAssertEqual(parsed.file.entries.map(\.key), ["a", "b", "c"], gap)
            XCTAssertEqual(parsed.file.entries.prefix(2).map(\.rawText), [first, second], gap)
            XCTAssertEqual(parsed.unreadEntryLines, [], gap)
        }
        XCTAssertEqual(read("@misc{a, title={T}}, % @misc{b, title={U}}").keys, ["a"])
    }

    func testFieldsThatCannotBeReadAreReported() {
        for bad in [
            "@misc{a, title = \"A 5\" disk\",\n year = {2020}}", "@misc{a, title = \"A 5\", disk\", year = 2020}",
            "@misc{a, title = \"A,\n author = \"B\", year = {2020}}", "@misc{a, title = {A} B, year = 2020}",
            "@misc{a, title, date = {2026}}", "@misc{a, date added = {2026}}", "@misc{a, \u{200B}title = {T}}",
            "@misc{a\n title = {A, B},\n year = 2020}", "@misc{title = {A, B}}", "@misc{title = {T}, year = 2020}", "@misc{a year = 2020, title = {T}}", "@misc{a, title = {T} #\n year = 2020}",
            "@misc{a, title = \"50\" \\% of it\", year = 2020}",
            "@misc{a, month = jan # , year = 2020}", "@misc{a, month = # jan}", "@misc{a, title = {A} # }",
            "@misc{a, title={T}, @misc{b, title={U}}}", "@misc{a, year = 2020 @misc{b, title={U}}}", "@misc{, title={T}}"
        ] {
            let result = read("@misc{ok, title={T}}\n" + bad + "\n@misc{last, title={T}}")
            XCTAssertEqual(result.keys, ["ok", "last"], bad)
            XCTAssertEqual(result.unread, [2], bad)
        }
    }

    func testTextThatFallsOutOfAnEntryIsReported() {
        for (content, keys, lines) in [
            ("@misc{a, title={T}},\n year = {2020},\n}\n@misc{b, title={T}}", ["a", "b"], [2]),
            ("@misc{a, title={T}}, year=2020}", ["a"], [1]),
            ("@misc{a, title={T}},\n year = {2020}", ["a"], [2]),
            ("@misc{a,\n title={A} } of B},\n}", ["a"], [2]),
            ("@misc{a, title={T}},\n note\n = {x}\n}", ["a"], [3]),
            ("@misc a, title={T}}", [], [1]), ("misc{a,\n year\n = 2020\n}", [], [3]), ("@misc{a, title={T}},\n year =\n 2020", ["a"], [2]), ("@misc\na,\n title={T}\n}", [], [3])
        ] {
            let result = read(content)
            XCTAssertEqual(result.keys, keys, content)
            XCTAssertEqual(result.unread, lines, content)
        }
    }

    func testNotesOutsideEntriesAreNotReported() {
        for note in [
            "@todo check these entries (all of them)", "Exported by name@host.example (see the manual), a {b} c",
            "Sent by name@host (x = y), rate 5 = five", "@comment foo } title = {T}", "@misc{z, title={T}}} ", "@ 5"
        ] {
            let result = read(note + "\n@misc{a, title={T}}")
            XCTAssertEqual(result.keys.last, "a", note)
            XCTAssertEqual(result.unread, [], note)
        }
    }

    func testJoinedValuesDoNotTakeTheNextField() {
        for (source, value) in [
            (##""10~" # jan"##, ##""10~" # jan"##), (##"jan # "~10""##, ##"jan # "~10""##), (##"{A, } # "B""##, "A, B"),
            (##"12 # "a, b""##, "12a, b"), ("\"A\" % note, \"\n # {B}", "AB"), ("jan % note\n # {B}", "jan # {B}"),
            (##"{C#}"##, "C#"), (#"50\% of it"#, #"50\% of it"#), ("\"x } y\"", "x } y")
        ] {
            let parsed = BibParser.parseWithRanges(content: "@misc{a, month = " + source + ",\n year = {2020}}")
            XCTAssertEqual(parsed.file.entries.first?.fields.pairs.map(\.key), ["month", "year"], source)
            XCTAssertEqual(parsed.file.entries.first?.fields.pairs.map(\.value), [value, "2020"], source)
            XCTAssertEqual(parsed.unreadEntryLines, [], source)
        }
    }

    func testMissingCommaDoesNotHideTheNextField() {
        for year in ["2020", "{2020}", "\"2020\""] {
            let parsed = BibParser.parseWithRanges(content: "@misc{a, year = " + year + "\n note = {x}, url = http://h/?id=5}")
            XCTAssertEqual(parsed.file.entries.first?.fields.pairs.map(\.value), ["2020", "x", "http://h/?id=5"], year)
            XCTAssertEqual(parsed.unreadEntryLines, [], year)
        }
    }

    func testPercentSignInsideAnUnbracedValueLosesNothing() {
        let url = "http://x.org/a%20b"
        for (source, pairs) in [
            ("url = " + url + ", year=2020,", ["url", url, "year", "2020"]), ("url = " + url, ["url", url]),
            ("url = http://x.org/%E4%B8%AD?q=5%2C6, year=2020", ["url", "http://x.org/%E4%B8%AD?q=5%2C6", "year", "2020"]),
            ("doi = 10.1/a%3Cb% c", []), ("url = http://x.org/a% b, year = 2020", []), ("url = http://x.org/a%, year = 2020", []),
            ("note = 50% off, year = 2020", []), ("note = 50 % off, year = 2020", []), ("note = 50%, year = 2020", []),
            ("note = 50% off,\n year = 2020", []), ("note = 5%20b", []), ("note = 50% off,", []), ("note = a%20b", []),
            ("url = http://x.org/a,%20b,", []), ("url = http://x.org/a %20b,", []), ("url = http://x.org/a,%added\n year = 2020", ["url", "http://x.org/a", "year", "2020"]),
            ("title = about 50% of it\n, year = 2020", []), ("title = about 50 % of it\n, year = 2020", [])
        ] {
            let parsed = BibParser.parseWithRanges(content: "@misc{k, " + source + "\n}\n@misc{b, title={T}}")
            XCTAssertEqual(parsed.file.entries.map(\.key), pairs.isEmpty ? ["b"] : ["k", "b"], source)
            if !pairs.isEmpty { XCTAssertEqual(parsed.file.entries.first?.fields.pairs.flatMap { [$0.key, $0.value] }, pairs, source) }
            XCTAssertEqual(parsed.unreadEntryLines, pairs.isEmpty ? [1] : [], source)
        }
        XCTAssertEqual(read("@misc{k, url = " + url + "}\n@misc{b, title={T}}").keys, ["k", "b"])
        XCTAssertEqual(read("@misc{k, note = 50% off, year = 2020}\n@misc{b, title={T}}").unread, [1])
    }

    func testCommentBehindANumberOrAnAbbreviationStaysAComment() {
        for (source, value) in [
            ("2020 % comment\n", "2020"), ("2020% c\n", "2020"), ("2020%c\n", "2020"), ("2020% a, b = c?\n", nil), ("2020% a, b\n,", "2020"),
            ("2020 % a, b\n % c\n,", "2020"), ("jan, % c, d = e\n", "jan"), ("jan% c\n,", "jan"), ("2020-05-01% c\n,", "2020-05-01"),
            ("http://x.org/a % c\n,", "http://x.org/a"), ("{50}% off, d = 1\n", "50"), ("2020% c\n note = {x},", "2020"), ("2020% {a,\n,", "2020")
        ] as [(String, String?)] {
            let parsed = BibParser.parseWithRanges(content: "@misc{k, year = " + source + "}\n@misc{b, title={T}}")
            XCTAssertEqual(parsed.file.entries.map(\.key), value == nil ? ["b"] : ["k", "b"], source)
            if let value { XCTAssertEqual(parsed.file.entry(forKey: "k")?.fields["year"], value, source) }
            XCTAssertEqual(parsed.unreadEntryLines, value == nil ? [1] : [], source)
        }
    }

    func testEqualsSignInsideAnUnbracedTextDoesNotSplitIt() {
        for source in [
            "title = a study of x = 5", "note = where p = .05", "note = p = .05", "note =\n year = 2020", "note = some text year = {2020}",
            "month = jan year = 2020", "title = a b date_added\n = \"x\"", "year = 2020 1st = {x}"
        ] {
            let result = read("@misc{ok, title={T}}\n@misc{k, " + source + ", publisher = {P}}\n@misc{b, title={T}}")
            XCTAssertEqual(result.keys, ["ok", "b"], source)
            XCTAssertEqual(result.unread, [2], source)
        }
        for (source, values) in [
            ("year = 2020 note = x", ["2020", "x"]), ("month = jan year = {2020}", ["jan", "2020"]),
            ("url = http://h/?a=1&b=2", ["http://h/?a=1&b=2"]), ("url = http://h/?q={x}", ["http://h/?q={x}"]), ("url = http://h/?q=\"x, year = {2020}, note = \"y\"", ["http://h/?q=\"x", "2020", "y"]), ("note = see http://h/?a=1", ["see http://h/?a=1"]),
            ("year = 2020\n url = http://h/a%20b\n note = {x}", ["2020", "http://h/a%20b", "x"])
        ] {
            let parsed = BibParser.parseWithRanges(content: "@misc{k, " + source + "}")
            XCTAssertEqual(parsed.file.entries.first?.fields.pairs.map(\.value), values, source)
            XCTAssertEqual(parsed.unreadEntryLines, [], source)
        }
    }

    func testLongUnbracedValuesAreReadInLinearTime() {
        for part in ["a/?b=", "a/%20", "x = ", "/=", "% ", "a% "] {
            let start = Date()
            _ = BibParser.parseWithRanges(content: "@misc{k, url = http://h/?" + String(repeating: part, count: 40_000) + "\n}")
            XCTAssertLessThan(Date().timeIntervalSince(start), 10, part)
        }
    }

    func testTextOutsideEntriesThatLooksLikeAFieldOrAnEntryIsReported() {
        for text in ["Version = 3", "@todo (check)", "by me@host {x}"] {
            XCTAssertEqual(read(text + "\n@misc{a, title={T}}").unread, [1], text)
            XCTAssertEqual(read("% " + text + "\n@misc{a, title={T}}").unread, [], text)
        }
        XCTAssertEqual(read("@misc{smith=2020, title={T}}").unread, [1])
    }

    func testDirectiveThatSwallowsAnEntryIsReported() {
        for directive in ["@string{j = \"J\"", "@string{j = \"J\",", "@preamble{\"x\""] {
            XCTAssertEqual(read(directive + "\n@misc{a, title={T}}\n}").unread, [1, 2], directive)
            XCTAssertEqual(read(directive + " @misc{a, title={T}}}").unread, [1], directive)
        }
        XCTAssertEqual(read("@comment{ note\n@misc{a, title={T}}").unread, [1, 2])
    }

    func testRecordsInParenthesesAndWithTheBraceOnTheNextLine() {
        let parsed = BibParser.parseWithRanges(content: """
        @string(
          j = "J (1)"
        )
        @misc(a, title = {T) U}, note = "(x)")
        @misc
          {b, title = {T}}
        """)
        XCTAssertEqual(parsed.file.entries.map(\.key), ["a", "b"])
        XCTAssertEqual(parsed.file.entries.first?.fields.pairs.map(\.value), ["T) U", "(x)"])
        XCTAssertEqual(parsed.file.entries.map(\.lineNumber), [4, 5])
        XCTAssertEqual(parsed.unreadEntryLines, [])
    }
}
