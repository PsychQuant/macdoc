import XCTest
import BiblatexAPA

final class BibParserDelimiterTests: XCTestCase {
    func testInchMarkIsLiteralInsideBraces() {
        let first = #"""
        @article{old,
          title = {A 5" disk},
        }
        """#
        let second = "@article{next, title = {T}}"
        let input = first + "\n\n" + second
        let file = BibParser.parse(content: input)
        XCTAssertEqual(file.entries.map(\.key), ["old", "next"])
        XCTAssertEqual(file.entries.map(\.lineNumber), [1, 5])
        XCTAssertEqual(file.entries.map(\.rawText), [first, second])
        XCTAssertEqual(file.entry(forKey: "old")?.title, #"A 5" disk"#)
        XCTAssertEqual(file.rawContent, input)
        XCTAssertTrue(file.unreadEntryLines.isEmpty)
    }

    func testQuoteAtNestedDepthAndCommentDoNotHideTheNextRecord() {
        let file = BibParser.parse(content: #"""
        @article{old,
          title = {A
          {5"} disk}, % " {
          date = 2026,
        }
        @article{next, title = {T}}
        """#)
        XCTAssertEqual(file.entries.map(\.key), ["old", "next"])
        XCTAssertEqual(file.entry(forKey: "old")?.title, "A\n  {5\"} disk")
        XCTAssertEqual(file.entry(forKey: "old")?.date, "2026")
        XCTAssertTrue(file.unreadEntryLines.isEmpty)
    }

    func testQuotedValueSpansLinesAndProtectsTeXQuotes() {
        let file = BibParser.parse(content: #"""
        @article{old, title =
          "A {5"} disk
          by M\"uller", date = 2026}
        @article{next, title = {T}}
        """#)
        XCTAssertEqual(file.entries.map(\.key), ["old", "next"])
        XCTAssertEqual(file.entry(forKey: "old")?.title, "A {5\"} disk\n  by M\\\"uller")
        XCTAssertEqual(file.entry(forKey: "old")?.date, "2026")
        XCTAssertTrue(file.unreadEntryLines.isEmpty)
    }

    func testBackslashPairsDoNotEscapeTheClosingQuote() {
        let input = #"@misc{k, title = "A\\", date = 2026}"#
        let file = BibParser.parse(content: input)
        XCTAssertEqual(file.entry(forKey: "k")?.title, #"A\\"#)
        XCTAssertEqual(file.entry(forKey: "k")?.date, "2026")
        XCTAssertTrue(file.unreadEntryLines.isEmpty)
    }

    func testIncompleteRecordsReportStartLineWithoutReturningPartialFields() {
        for bad in [
            "@misc{broken, title = {open", "@misc{broken, title = \"open}", "@misc{broken}",
            "@misc{broken, title}", "@misc{broken, title = , date = 2026}"
        ] {
            let file = BibParser.parse(content: "@misc{ok, title = {T}}\n\n" + bad)
            XCTAssertEqual(file.entries.map(\.key), ["ok"], bad)
            XCTAssertEqual(file.unreadEntryLines, [3], bad)
        }
    }

    func testRecordExamplesInCommentsAndValuesAreLiteral() {
        let file = BibParser.parse(content: #"""
        @comment{
        @article{ignored, title={Example}}
        }
        @misc{real, title={Example
        @article{literal, title={T}}
        }}
        @article{next, title={Good}}
        """#)
        XCTAssertEqual(file.entries.map(\.key), ["real", "next"])
        XCTAssertTrue(file.unreadEntryLines.isEmpty)
    }

    func testRecordAtFieldLevelStillSignalsBrokenInput() {
        for close in ["", "\n}"] {
            let input = "@misc{bad, title={T}\n@article{hidden, title={T}}" + close
            let file = BibParser.parse(content: input)
            XCTAssertEqual(file.unreadEntryLines, [1, 2])
            XCTAssertTrue(file.entries.isEmpty)
        }
    }

    func testDirectivesAreNotReportedAsMissingRecords() {
        let file = BibParser.parse(content: #"""
        @comment{A 5" disk}
        @STRING{abbr = "Journal"}
        @preamble{"\relax"}
        @article{next, title = {T}}
        """#)
        XCTAssertEqual(file.entries.map(\.key), ["next"])
        XCTAssertTrue(file.unreadEntryLines.isEmpty)
    }
}
