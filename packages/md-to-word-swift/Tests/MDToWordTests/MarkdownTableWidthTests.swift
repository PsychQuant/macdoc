#if canImport(XCTest)
import XCTest
import OOXMLSwift
@testable import MDToWord

/// macdoc#402: every column was written 2400 twips wide in a fixed-layout
/// table, so a table of four or more columns was wider than the text area and
/// its right-hand columns fell off the page.
///
/// The tests read the `word/document.xml` of the written file: the grid
/// (`w:gridCol`), the cells (`w:tcW`), the table (`w:tblW`) and the page
/// (`w:pgSz`, `w:pgMar`).
final class MarkdownTableWidthTests: XCTestCase {
    private let converter = MarkdownToWordConverter()

    // MARK: - The written file

    func testTableStaysInsideTheTextAreaForAnyColumnCount() throws {
        for columns in [1, 3, 6, 12] {
            let layout = try tableLayout(table(header: (1...columns).map { "c\($0)" },
                                               rows: [(1...columns).map { "\($0)" }]))
            XCTAssertEqual(layout.grid.count, columns)
            assertConsistentAndInsideTextArea(layout, "\(columns) columns")
        }
    }

    /// The table of the issue: six columns of one character each.
    func testSixShortColumnsNoLongerReachPastTheMargin() throws {
        let layout = try tableLayout("""
        | a | b | c | d | e | f |
        |---|---|---|---|---|---|
        | 1 | 2 | 3 | 4 | 5 | 6 |
        """)
        XCTAssertEqual(layout.grid.count, 6)
        assertConsistentAndInsideTextArea(layout, "issue example")
        XCTAssertEqual(Set(layout.grid).count, 1, "same content, same width. Got: \(layout.grid)")
    }

    /// A table with little content is as wide as its content, not as the page.
    func testSparseTableDoesNotFillTheTextArea() throws {
        let layout = try tableLayout("""
        | a | b |
        |---|---|
        | 1 | 2 |
        """)
        assertConsistentAndInsideTextArea(layout, "sparse")
        XCTAssertLessThanOrEqual(layout.grid.reduce(0, +), layout.textWidth / 4, "Got: \(layout.grid)")
    }

    /// Room goes to the columns with more text; a column that holds one long
    /// word keeps the width that word needs.
    func testLongWordKeepsItsWidthWhileLongTextWraps() throws {
        let word = "Pneumonoultramicroscopicsilicovolcanoconiosis"
        let sentence = Array(repeating: "several short words that can wrap", count: 6).joined(separator: " ")
        let wordAlone = try tableLayout(table(header: ["w"], rows: [[word]]))
        let letterAlone = try tableLayout(table(header: ["w"], rows: [["a"]]))
        XCTAssertGreaterThan(wordAlone.grid[0], letterAlone.grid[0], "a longer word needs a wider column")

        let layout = try tableLayout(table(header: ["id", "term", "note", "more"],
                                           rows: [["1", word, sentence, sentence]]))
        assertConsistentAndInsideTextArea(layout, "long word")
        XCTAssertEqual(layout.grid.reduce(0, +), layout.textWidth, "a full table uses the whole text width")
        XCTAssertGreaterThanOrEqual(layout.grid[1], wordAlone.grid[0], "the long word is not cut. Got: \(layout.grid)")
        XCTAssertLessThan(layout.grid[0], layout.grid[2], "the short column is the narrow one. Got: \(layout.grid)")
        XCTAssertLessThanOrEqual(abs(layout.grid[2] - layout.grid[3]), 1, "equal text, equal share. Got: \(layout.grid)")
    }

    /// When even the longest words do not fit side by side, every column
    /// shrinks and the table still ends at the margin.
    func testWordsTooLongToFitAreScaledDown() throws {
        let word = String(repeating: "abcdefghij", count: 4)
        let layout = try tableLayout(table(header: ["a", "b", "c"], rows: [[word, word, word]]))
        assertConsistentAndInsideTextArea(layout, "three long words")
        XCTAssertEqual(layout.grid, Array(repeating: layout.textWidth / 3, count: 3))

        let many = try tableLayout(table(header: (1...40).map { "c\($0)" }, rows: [(1...40).map { "\($0)" }]))
        assertConsistentAndInsideTextArea(many, "40 columns")
        XCTAssertEqual(many.grid.count, 40)
        XCTAssertTrue(many.grid.allSatisfy { $0 > 0 }, "Got: \(many.grid)")
    }

    /// An East Asian wide character takes the room of two Latin letters, and a
    /// line of them can break anywhere.
    func testEastAsianWideCharactersCountDouble() throws {
        let sparse = try tableLayout(table(header: ["x", "y", "z"], rows: [["abcdef", "一二三四五六", "abcdefabcdef"]]))
        assertConsistentAndInsideTextArea(sparse, "sparse CJK")
        XCTAssertGreaterThan(sparse.grid[1], sparse.grid[0], "Got: \(sparse.grid)")
        XCTAssertEqual(sparse.grid[1], sparse.grid[2], "Got: \(sparse.grid)")

        let word = String(repeating: "abcdefghij", count: 3)
        let wide = String(repeating: "這是一段可以在任何地方換行的中文", count: 5)
        let full = try tableLayout(table(header: ["項目", "說明", "代號"], rows: [["一", wide, word], ["二", wide, word]]))
        let wordAlone = try tableLayout(table(header: ["w"], rows: [[word]]))
        assertConsistentAndInsideTextArea(full, "full CJK")
        XCTAssertEqual(full.grid.reduce(0, +), full.textWidth)
        XCTAssertGreaterThanOrEqual(full.grid[2], wordAlone.grid[0], "Got: \(full.grid)")
        XCTAssertGreaterThan(full.grid[1], full.grid[2], "the long text gets the room that is left. Got: \(full.grid)")
    }

    /// Links, formatting and formulas are measured as the text they show, not
    /// as their Markdown source.
    func testWidthFollowsTheTextShownNotItsMarkdown() throws {
        let plain = try tableLayout(table(header: ["h"], rows: [["label"]]))
        let marked = try tableLayout(table(header: ["h"], rows: [["[**label**](https://example.com/a/very/long/path/that/is/not/shown)"]]))
        XCTAssertEqual(marked.grid, plain.grid)

        let letter = try tableLayout(table(header: ["h"], rows: [["x"]]))
        let formula = try tableLayout(table(header: ["h"], rows: [["$x$"]]),
                                      converter: MarkdownToWordConverter(mathMode: .omath))
        XCTAssertTrue(formula.tableXML.contains("<m:oMath>"), "Got: \(formula.tableXML)")
        XCTAssertEqual(formula.grid, letter.grid)
    }

    /// Inline code is set in a monospaced font, which is wider than body text.
    func testInlineCodeGetsMoreRoomThanBodyText() throws {
        let layout = try tableLayout(table(header: ["x", "y"], rows: [["--output-directory", "`--output-directory`"]]))
        assertConsistentAndInsideTextArea(layout, "inline code")
        XCTAssertGreaterThan(layout.grid[1], layout.grid[0], "Got: \(layout.grid)")
    }

    func testHeaderRowBordersAndFixedLayoutAreKept() throws {
        let layout = try tableLayout("""
        | Name | Value | Unit |
        |------|-------|------|
        | A    | 1     | kg   |
        | B    | 2     | m    |
        """)
        assertConsistentAndInsideTextArea(layout, "three columns")
        let xml = layout.tableXML
        XCTAssertEqual(xml.components(separatedBy: "<w:tblHeader/>").count - 1, 1, "Got: \(xml)")
        XCTAssertEqual(xml.components(separatedBy: "w:fill=\"EFEFEF\"").count - 1, 3, "Got: \(xml)")
        XCTAssertTrue(xml.contains("<w:tblBorders>"), "Got: \(xml)")
        XCTAssertTrue(xml.contains("w:color=\"BDBDBD\""), "Got: \(xml)")
        XCTAssertTrue(xml.contains("<w:tblLayout w:type=\"fixed\"/>"), "Got: \(xml)")
        XCTAssertEqual(layout.rows.count, 3)
    }

    /// A table in a block quote or a list item is written at the left margin
    /// like any other (it is not indented), so it gets the same width.
    func testTablesInQuotesAndListsStayInsideTheTextArea() throws {
        let cells = (1...8).map { "column \($0) text" }
        let row = "| " + cells.joined(separator: " | ") + " |"
        let rule = "|" + String(repeating: "---|", count: 8)
        for markdown in ["> \(row)\n> \(rule)\n> \(row)", "- item\n\n  \(row)\n  \(rule)\n  \(row)"] {
            let layout = try tableLayout(markdown)
            XCTAssertEqual(layout.grid.count, 8, "Got: \(layout.tableXML)")
            assertConsistentAndInsideTextArea(layout, markdown)
            XCTAssertFalse(layout.tableXML.contains("<w:tblInd"), "Got: \(layout.tableXML)")
        }
    }

    // MARK: - Cell paragraphs

    /// macdoc#402: a cell's paragraph carried the space that follows a
    /// paragraph of body text (200 twips), so every row was that much taller
    /// than its text. An empty cell got it from the document defaults.
    func testCellParagraphsHaveNoSpaceAfter() throws {
        let xml = try documentXML("""
        Before the table.

        | a | b |
        |---|---|
        | 1 |   |

        After the table.
        """, converter: converter)
        let start = try XCTUnwrap(xml.range(of: "<w:tbl>")), end = try XCTUnwrap(xml.range(of: "</w:tbl>"))
        let tableXML = String(xml[start.lowerBound..<end.upperBound])
        let bodyXML = String(xml[..<start.lowerBound]) + String(xml[end.upperBound...])

        let cellSpacing = matches("<w:spacing [^>]*/>", in: tableXML, group: 0).map { $0[0] }
        XCTAssertEqual(tableXML.components(separatedBy: "</w:p>").count - 1, 4, "Got: \(tableXML)")
        XCTAssertEqual(cellSpacing,
                       Array(repeating: "<w:spacing w:after=\"0\" w:line=\"276\" w:lineRule=\"auto\"/>", count: 4),
                       "Got: \(tableXML)")

        // Body text keeps its space after.
        let bodySpacing = matches("<w:spacing [^>]*/>", in: bodyXML, group: 0).map { $0[0] }
        XCTAssertEqual(bodySpacing,
                       Array(repeating: "<w:spacing w:after=\"200\" w:line=\"276\" w:lineRule=\"auto\"/>", count: 2),
                       "Got: \(bodyXML)")
    }

    // MARK: - The width rules

    private typealias Widths = MarkdownTableColumnWidths

    /// The converter writes one page size today. Another page, or other
    /// margins, changes the room a table has.
    func testTextWidthFollowsPageSizeAndMargins() {
        XCTAssertEqual(Widths.textWidth(of: SectionProperties()), 9360)
        XCTAssertEqual(Widths.textWidth(of: SectionProperties(pageSize: .a4, pageMargins: .narrow)), 11906 - 720 - 720)
        XCTAssertEqual(Widths.textWidth(of: SectionProperties(pageSize: .a5, pageMargins: .wide)), 8391 - 2880 - 2880)
        XCTAssertEqual(
            Widths.textWidth(of: SectionProperties(pageMargins: PageMargins(right: 1000, left: 2000, gutter: 360))),
            12240 - 1000 - 2000 - 360
        )
    }

    func testFullTableIsExactlyAsWideAsTheRoomItIsGiven() {
        let text = Widths.measure([(String(repeating: "word ", count: 200), false)])
        let label = Widths.measure([("label", false)])
        let row = [label, text, label, text, text, label]
        for available in [2631, 9360, 10466, 13958] {
            let widths = Widths.fit([row, row], within: available)
            XCTAssertEqual(widths.reduce(0, +), available, "Got: \(widths)")
            XCTAssertTrue(widths.allSatisfy { $0 > 0 }, "Got: \(widths)")
        }
        // With room to spare, a short column keeps its whole width.
        let widths = Widths.fit([row], within: 9360)
        XCTAssertEqual(widths[0], label.line + Widths.columnOverhead)
        XCTAssertEqual(widths[0], widths[2])
        XCTAssertLessThanOrEqual(abs(widths[1] - widths[3]), 1)
    }

    /// Longer text gets more room, and no column is wider than its text needs.
    func testRoomIsSharedByTheLengthOfTheText() {
        let short = Widths.measure([(String(repeating: "word ", count: 40), false)])
        let long = Widths.measure([(String(repeating: "word ", count: 120), false)])
        let widths = Widths.fit([[short, long]], within: 9360)
        XCTAssertEqual(widths.reduce(0, +), 9360)
        XCTAssertGreaterThan(widths[1], widths[0], "Got: \(widths)")
        XCTAssertGreaterThanOrEqual(widths[0], 9360 / 4, "no less than half an equal share. Got: \(widths)")

        let three = Widths.fit([[short, long, long]], within: 30000)
        XCTAssertEqual(three.reduce(0, +), 30000)
        XCTAssertLessThanOrEqual(three[0], short.line + Widths.columnOverhead, "Got: \(three)")
        XCTAssertLessThanOrEqual(abs(three[1] - three[2]), 1, "Got: \(three)")
    }

    func testMeasureCountsWordsAndWideCharacters() {
        let narrow = Widths.narrowCharacterWidth, wide = Widths.wideCharacterWidth
        XCTAssertEqual(Widths.measure([("two words", false)]), .init(line: 9 * narrow, word: 5 * narrow))
        XCTAssertEqual(Widths.measure([("中文字", false)]), .init(line: 3 * wide, word: wide))
        XCTAssertEqual(Widths.measure([("ab中cd", false)]), .init(line: 4 * narrow + wide, word: 2 * narrow))
        // A word goes on from one run into the next.
        XCTAssertEqual(Widths.measure([("ab", false), ("cd ef", false)]), .init(line: 7 * narrow, word: 4 * narrow))
        XCTAssertEqual(Widths.measure([("ab", true)]).word, 2 * Widths.monospaceCharacterWidth)
        // A combining mark takes no room of its own.
        XCTAssertEqual(Widths.measure([("e\u{301}", false)]).line, narrow)
        XCTAssertEqual(Widths.measure([]), .init())
    }

    func testTableWithoutCellsHasNoColumns() {
        XCTAssertEqual(Widths.fit([], within: 9360), [])
        XCTAssertEqual(Widths.fit([[]], within: 9360), [])
        // An empty column is as wide as one character.
        XCTAssertEqual(Widths.fit([[.init(), .init()]], within: 9360),
                       Array(repeating: Widths.narrowCharacterWidth + Widths.columnOverhead, count: 2))
    }

    // MARK: - Helpers

    private struct TableLayout {
        let tableXML: String
        /// `w:gridCol` widths.
        let grid: [Int]
        /// `w:tcW` widths and their types, by row.
        let rows: [[(width: Int, type: String)]]
        /// `w:tblW`, when written.
        let tableWidth: (width: Int, type: String)?
        /// Page width minus the left and right margins of the written file.
        let textWidth: Int
    }

    private func assertConsistentAndInsideTextArea(
        _ layout: TableLayout,
        _ label: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let total = layout.grid.reduce(0, +)
        XCTAssertGreaterThan(layout.textWidth, 0, label, file: file, line: line)
        XCTAssertLessThanOrEqual(total, layout.textWidth,
                                 "\(label): the table is wider than the text area. Grid: \(layout.grid)",
                                 file: file, line: line)
        XCTAssertFalse(layout.rows.isEmpty, label, file: file, line: line)
        for row in layout.rows {
            XCTAssertEqual(row.map(\.width), layout.grid, "\(label): each cell is as wide as its grid column",
                           file: file, line: line)
            XCTAssertTrue(row.allSatisfy { $0.type == "dxa" }, label, file: file, line: line)
        }
        XCTAssertEqual(layout.tableWidth?.width, total, "\(label): w:tblW is the sum of the columns",
                       file: file, line: line)
        XCTAssertEqual(layout.tableWidth?.type, "dxa", label, file: file, line: line)
    }

    private func table(header: [String], rows: [[String]]) -> String {
        func line(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
        return ([line(header), line(header.map { _ in "---" })] + rows.map(line)).joined(separator: "\n")
    }

    /// Converts `markdown` to a file and reads the layout of its one table.
    private func tableLayout(_ markdown: String, converter: MarkdownToWordConverter? = nil) throws -> TableLayout {
        let xml = try documentXML(markdown, converter: converter ?? self.converter)
        guard let start = xml.range(of: "<w:tbl>"), let end = xml.range(of: "</w:tbl>") else {
            XCTFail("no table in: \(xml)")
            throw CocoaError(.fileReadCorruptFile)
        }
        let tableXML = String(xml[start.lowerBound..<end.upperBound])
        let gridXML = try XCTUnwrap(firstMatch("<w:tblGrid>(.*?)</w:tblGrid>", in: tableXML)?.first)
        let grid = matches("<w:gridCol w:w=\"(\\d+)\"/>", in: gridXML).compactMap { Int($0[0]) }
        let rows = matches("<w:tr>(.*?)</w:tr>", in: tableXML).map { row in
            matches("<w:tcW w:w=\"(\\d+)\" w:type=\"(\\w+)\"/>", in: row[0]).map { (width: Int($0[0]) ?? -1, type: $0[1]) }
        }
        let tableWidth = firstMatch("<w:tblW w:w=\"(\\d+)\" w:type=\"(\\w+)\"/>", in: tableXML)
            .map { (width: Int($0[0]) ?? -1, type: $0[1]) }

        let pageWidth = try XCTUnwrap(firstMatch("<w:pgSz[^>]*\\bw:w=\"(\\d+)\"", in: xml).flatMap { Int($0[0]) })
        let margins = try XCTUnwrap(firstMatch("<w:pgMar[^>]*>", in: xml, group: 0)?.first)
        let left = try XCTUnwrap(firstMatch("\\bw:left=\"(\\d+)\"", in: margins).flatMap { Int($0[0]) })
        let right = try XCTUnwrap(firstMatch("\\bw:right=\"(\\d+)\"", in: margins).flatMap { Int($0[0]) })
        return TableLayout(tableXML: tableXML, grid: grid, rows: rows, tableWidth: tableWidth,
                           textWidth: pageWidth - left - right)
    }

    /// The capture groups of every match of `pattern`; with `group: 0`, the whole match.
    private func matches(_ pattern: String, in text: String, group: Int? = nil) -> [[String]] {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            XCTFail("bad pattern: \(pattern)")
            return []
        }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            let groups = group.map { [$0] } ?? Array(1..<match.numberOfRanges)
            return groups.map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        }
    }

    private func firstMatch(_ pattern: String, in text: String, group: Int? = nil) -> [String]? {
        matches(pattern, in: text, group: group).first
    }

    private func documentXML(_ markdown: String, converter: MarkdownToWordConverter) throws -> String {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("md-to-word-table-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let input = directory.appendingPathComponent("fixture.md")
        let output = directory.appendingPathComponent("fixture.docx")
        try markdown.write(to: input, atomically: true, encoding: .utf8)
        try converter.convertToFile(input: input, output: output)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", output.path, "word/document.xml"]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        try process.run()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "unzip failed for \(output.path)")
        return String(decoding: data, as: UTF8.self)
    }
}
#endif
