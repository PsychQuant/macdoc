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
}
