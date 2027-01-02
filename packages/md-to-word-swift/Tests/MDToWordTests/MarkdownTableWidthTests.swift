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

    /// When even the longest words do not fit side by side and no column has
    /// a shorter word than the others, the columns share the page equally and
    /// the table still ends at the margin.
    func testWordsTooLongToFitShareThePageEqually() throws {
        let word = String(repeating: "abcdefghij", count: 4)
        let layout = try tableLayout(table(header: ["a", "b", "c"], rows: [[word, word, word]]))
        assertConsistentAndInsideTextArea(layout, "three long words")
        XCTAssertEqual(layout.grid, Array(repeating: layout.textWidth / 3, count: 3))

        let many = try tableLayout(table(header: (1...40).map { "c\($0)" }, rows: [(1...40).map { "\($0)" }]))
        assertConsistentAndInsideTextArea(many, "40 columns")
        XCTAssertEqual(many.grid.count, 40)
        XCTAssertTrue(many.grid.allSatisfy { $0 > 0 }, "Got: \(many.grid)")
    }

    /// One string that is too long for any column (a bare URL, a path) is
    /// broken by Word whatever the widths are. It used to shrink every other
    /// column in proportion (378, 528 and 8454 twips here), so that words of
    /// two to four letters were broken too. Columns whose longest word fits
    /// keep it, and the long string gets the rest of the page.
    func testOneUnbreakableStringDoesNotSqueezeTheShortColumns() throws {
        let url = "https://example.com/" + String(repeating: "abcdefghi/", count: 9)
        XCTAssertEqual(url.count, 110)
        let narrow = Widths.narrowCharacterWidth, overhead = Widths.columnOverhead
        for link in [url, "<\(url)>"] {
            let layout = try tableLayout(table(header: ["id", "name", "link"], rows: [["7", "item", link]]))
            assertConsistentAndInsideTextArea(layout, link)
            XCTAssertEqual(layout.grid,
                           [2 * narrow + overhead, 4 * narrow + overhead, layout.textWidth - 6 * narrow - 2 * overhead],
                           "\(link): the short columns keep the width of `id` and `name`")
        }
    }

    /// A compound of 78 characters without white space next to three columns
    /// of ordinary words: the compound cannot fit and is the only column that
    /// is cut (it used to take 7261 of the 9360 twips and leave the text
    /// columns about four characters a line).
    func testLongCompoundIsTheOnlyColumnCutNextToOrdinaryText() throws {
        let compound = Array(repeating: "metropolitan", count: 6).joined(separator: "-") + "s"
        XCTAssertEqual(compound.count, 78)
        let sentence = String(repeating: "several short words that can wrap ", count: 10)
        let layout = try tableLayout(table(header: ["term", "a", "b", "c"], rows: [[compound, sentence, sentence, sentence]]))
        assertConsistentAndInsideTextArea(layout, "long compound")
        let longestWord = try tableLayout(table(header: ["w"], rows: [["several"]])).grid[0]
        XCTAssertEqual(Array(layout.grid[1...]), Array(repeating: longestWord, count: 3),
                       "the text columns keep their longest word. Got: \(layout.grid)")
        XCTAssertEqual(layout.grid[0], layout.textWidth - 3 * longestWord, "the compound gets the rest. Got: \(layout.grid)")
        XCTAssertGreaterThan(layout.grid[0], longestWord, "Got: \(layout.grid)")
    }

    /// More columns than the page has room for, even for one character each:
    /// every column is cut to the same width.
    func testSixtyColumnsGetEqualWidths() throws {
        let layout = try tableLayout(table(header: (1...60).map { "c\($0)" }, rows: [(1...60).map { "\($0)" }]))
        assertConsistentAndInsideTextArea(layout, "60 columns")
        XCTAssertEqual(layout.grid, Array(repeating: 156, count: 60))
        XCTAssertEqual(layout.grid.reduce(0, +), layout.textWidth)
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
        let narrow = Widths.narrowCharacterWidth, overhead = Widths.columnOverhead
        let target = "https://example.com/a/very/long/path/that/is/not/shown"
        let plain = try tableLayout(table(header: ["h"], rows: [["label"]]))
        let marked = try tableLayout(table(header: ["h"], rows: [["[**label**](\(target))"]]))
        XCTAssertTrue(marked.tableXML.contains("<w:hyperlink"), "Got: \(marked.tableXML)")
        // Five characters: neither the Markdown around the label nor the address counts.
        XCTAssertEqual(plain.grid, [5 * narrow + overhead])
        XCTAssertEqual(marked.grid, [5 * narrow + overhead])
        // The same address as the text of the cell does count.
        let shown = try tableLayout(table(header: ["h"], rows: [[target]]))
        XCTAssertEqual(shown.grid, [target.count * narrow + overhead])

        let formula = try tableLayout(table(header: ["h"], rows: [["$x$"]]),
                                      converter: MarkdownToWordConverter(mathMode: .omath))
        XCTAssertTrue(formula.tableXML.contains("<m:oMath>"), "Got: \(formula.tableXML)")
        XCTAssertEqual(formula.grid, [narrow + overhead], "one character, not the three of `$x$` or the formula's XML")
    }

    /// Inline code is set in a monospaced font, which is wider than body text.
    func testInlineCodeGetsMoreRoomThanBodyText() throws {
        let layout = try tableLayout(table(header: ["x", "y"], rows: [["--output-directory", "`--output-directory`"]]))
        assertConsistentAndInsideTextArea(layout, "inline code")
        XCTAssertGreaterThan(layout.grid[1], layout.grid[0], "Got: \(layout.grid)")
    }

    /// A cell with a line break is as wide as its widest line, and a word
    /// ends at the break: `aaaa<br>bbbb` needs four characters, not eight.
    func testCellWithALineBreakIsAsWideAsItsWidestLine() throws {
        let narrow = Widths.narrowCharacterWidth, overhead = Widths.columnOverhead
        let broken = try tableLayout(table(header: ["h"], rows: [["aaaa<br>bbbb"]]))
        assertConsistentAndInsideTextArea(broken, "one break")
        XCTAssertTrue(broken.tableXML.contains("<w:br/>"), "Got: \(broken.tableXML)")
        XCTAssertEqual(broken.grid, [4 * narrow + overhead])

        let uneven = try tableLayout(table(header: ["h"], rows: [["aa<br>bbbbbb<br>c cc"], ["ddd"]]))
        XCTAssertEqual(uneven.grid, [6 * narrow + overhead], "the second of three lines is the widest")

        // The same through the measured cells: the longest word stops at the
        // break too, in plain text and in the label of a link.
        var document = try converter.convertMarkdown(table(header: ["h"], rows: [
            ["aaaa<br>bbbb"],
            ["[aa<br>bbb](https://example.com) c"],
            ["**aaa**<br>`bb`"],
        ]))
        let rows = try XCTUnwrap(document.getTables().first).rows
        func measured(_ row: Int) -> Widths.CellWidth { Widths.measure(Widths.layoutRuns(of: rows[row].cells[0])) }
        XCTAssertEqual(measured(1), .init(line: 4 * narrow, word: 4 * narrow))
        XCTAssertEqual(measured(2), .init(line: 5 * narrow, word: 3 * narrow))
        XCTAssertEqual(measured(3), .init(line: 3 * narrow, word: 3 * narrow))
        // Fitting the table again measures the cells the same way.
        XCTAssertFalse(MarkdownToWordConverter.fitTableWidths(in: &document))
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

    // MARK: - Another page after the conversion

    /// A table that fills the text area of the converter's own page, then a
    /// small one, with text around them.
    private var twoTables: String {
        let sentence = String(repeating: "several short words that can wrap ", count: 8)
        return """
        Before the tables.

        \(table(header: ["a", "b", "c"], rows: [[sentence, sentence, "x"]]))

        Between the tables.

        \(table(header: ["k", "v"], rows: [["1", "2"]]))

        After the tables.
        """
    }

    /// A4 with left and right margins of 1800 twips: 8306 twips of text, 1054
    /// less than the page the converter writes.
    private var narrowerPage: SectionProperties {
        SectionProperties(pageSize: .a4, pageMargins: PageMargins(right: 1800, left: 1800))
    }

    /// The layout is fixed, so a table keeps its widths when the page is
    /// changed after the conversion. `fitTableWidths` shares the columns out
    /// again for the page the document has now.
    func testFitTableWidthsFollowsAPageChangedAfterTheConversion() throws {
        var document = try converter.convertMarkdown(twoTables)
        document.sectionProperties.pageSize = narrowerPage.pageSize
        document.sectionProperties.pageMargins = narrowerPage.pageMargins

        let stale = try tableLayout(inDocumentXML: documentXML(of: document))
        XCTAssertEqual(stale.textWidth, 8306)
        XCTAssertEqual(stale.grid.reduce(0, +), 9360, "without the call the table ends past the margin")

        XCTAssertTrue(MarkdownToWordConverter.fitTableWidths(in: &document))
        let xml = try documentXML(of: document)
        let wide = try tableLayout(inDocumentXML: xml)
        XCTAssertEqual(wide.textWidth, 8306)
        assertConsistentAndInsideTextArea(wide, "after the page change")
        XCTAssertEqual(wide.grid.reduce(0, +), 8306, "Got: \(wide.grid)")
        XCTAssertEqual(wide.grid[0], wide.grid[1], "equal text, equal width. Got: \(wide.grid)")
        XCTAssertEqual(wide.grid[2], stale.grid[2], "the short column keeps its width. Got: \(wide.grid)")
        // The small table fitted before and is as it was.
        let small = try tableLayout(inDocumentXML: xml, table: 1)
        assertConsistentAndInsideTextArea(small, "small table")
        XCTAssertEqual(small.grid, try tableLayout(inDocumentXML: documentXML(twoTables, converter: converter), table: 1).grid)

        XCTAssertFalse(MarkdownToWordConverter.fitTableWidths(in: &document), "a second call has nothing left to change")
        XCTAssertEqual(try documentXML(of: document), xml)

        // A wider page gives the room back.
        document.sectionProperties.pageSize = PageSize.letter.landscape
        document.sectionProperties.pageMargins = PageMargins()
        XCTAssertTrue(MarkdownToWordConverter.fitTableWidths(in: &document))
        let landscape = try tableLayout(inDocumentXML: documentXML(of: document))
        XCTAssertEqual(landscape.textWidth, 15840 - 2880)
        assertConsistentAndInsideTextArea(landscape, "landscape")
        XCTAssertGreaterThan(landscape.grid[0], stale.grid[0], "Got: \(landscape.grid)")
    }

    /// The tables already have the widths for the page the converter writes,
    /// so fitting them again for that page changes nothing in the file.
    func testFitTableWidthsLeavesAnUnchangedPageAlone() throws {
        let converted = try converter.convertMarkdown(twoTables)
        var document = converted
        XCTAssertFalse(MarkdownToWordConverter.fitTableWidths(in: &document))
        XCTAssertEqual(document, converted)
        XCTAssertEqual(try documentXML(of: document), try documentXML(of: converted))
        // A document without tables has nothing to fit on any page.
        var text = try converter.convertMarkdown("Only text.")
        XCTAssertFalse(MarkdownToWordConverter.fitTableWidths(in: &text, toPageOf: narrowerPage))
    }

    /// With `toPageOf:` the tables are fitted to a page the document does not
    /// have yet, and the document's own page is left as it is.
    func testFitTableWidthsForAPageTheDocumentDoesNotHaveYet() throws {
        var document = try converter.convertMarkdown(twoTables)
        XCTAssertTrue(MarkdownToWordConverter.fitTableWidths(in: &document, toPageOf: narrowerPage))
        XCTAssertEqual(document.sectionProperties, SectionProperties())
        let layout = try tableLayout(inDocumentXML: documentXML(of: document))
        XCTAssertEqual(layout.textWidth, 9360, "the page of the document is not changed")
        XCTAssertEqual(layout.grid.reduce(0, +), 8306, "Got: \(layout.grid)")
        XCTAssertEqual(layout.tableWidth?.width, 8306)
        XCTAssertTrue(layout.rows.allSatisfy { $0.map(\.width) == layout.grid }, "Got: \(layout.rows)")

        // The same widths as for a document that has that page.
        var other = try converter.convertMarkdown(twoTables)
        other.sectionProperties = narrowerPage
        MarkdownToWordConverter.fitTableWidths(in: &other)
        XCTAssertEqual(try tableLayout(inDocumentXML: documentXML(of: other)).grid, layout.grid)
    }

    /// Only the tables the converter writes are fitted. A table with merged
    /// cells, or with a table in a cell, has no column for every cell, so it
    /// is left as it is; so is the table inside the cell.
    func testFitTableWidthsLeavesOtherTablesAlone() throws {
        func cell(_ text: String, width: Int, span: Int? = nil) -> TableCell {
            var cell = TableCell(text: text)
            cell.properties.width = width
            cell.properties.widthType = .dxa
            cell.properties.gridSpan = span
            return cell
        }
        var properties = TableProperties()
        properties.layout = .fixed
        properties.width = 10000
        properties.widthType = .dxa
        let merged = Table(rows: [
            TableRow(cells: [cell("a", width: 5000), cell("b", width: 5000)]),
            TableRow(cells: [cell("both", width: 10000, span: 2)]),
        ], properties: properties)
        var outer = cell("outer", width: 10000)
        outer.nestedTables = [Table(rows: [TableRow(cells: [cell("inner", width: 9000)])], properties: properties)]
        let nesting = Table(rows: [TableRow(cells: [outer])], properties: properties)

        var document = try converter.convertMarkdown("Text.")
        document.appendTable(merged)
        document.appendTable(nesting)
        let before = document
        XCTAssertFalse(MarkdownToWordConverter.fitTableWidths(in: &document, toPageOf: narrowerPage))
        XCTAssertEqual(document, before)

        // A table of the converter next to them is still fitted.
        var mixed = try converter.convertMarkdown(twoTables)
        mixed.appendTable(merged)
        XCTAssertTrue(MarkdownToWordConverter.fitTableWidths(in: &mixed, toPageOf: narrowerPage))
        XCTAssertEqual(mixed.getTables().map { $0.properties.width }, [8306, 960, 10000])
        XCTAssertEqual(mixed.body.tables, mixed.getTables(), "both lists of tables say the same")
    }

    /// What the macdoc CLI does with `--profile official`: the profile
    /// replaces page size and margins, so the tables are fitted to the page
    /// the profile gives before it is applied. Nothing else in the document
    /// part differs from applying the profile alone.
    func testTablesFitThePageOfAFormattingProfile() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        // A synthetic template with the narrower page.
        var template = try converter.convertMarkdown("Template text.")
        template.sectionProperties.pageSize = narrowerPage.pageSize
        template.sectionProperties.pageMargins = narrowerPage.pageMargins
        let templateURL = directory.appendingPathComponent("template.docx")
        try DocxWriter.write(template, to: templateURL)
        let profile = try DocumentFormattingProfile.importOfficial(from: templateURL)

        let converted = try converter.convertMarkdown(twoTables)
        var profiled = converted
        try profiled.applyFormattingProfile(profile, context: .newDocument)
        XCTAssertEqual(Widths.textWidth(of: profiled.sectionProperties), 8306)
        let profiledXML = try documentXML(of: profiled)
        let stale = try tableLayout(inDocumentXML: profiledXML)
        XCTAssertEqual(stale.textWidth, 8306)
        XCTAssertEqual(stale.grid.reduce(0, +), 9360, "the profile alone leaves the table 1054 twips past the margin")

        var document = converted
        XCTAssertTrue(MarkdownToWordConverter.fitTableWidths(in: &document, toPageOf: profiled.sectionProperties))
        try document.applyFormattingProfile(profile, context: .newDocument)
        let xml = try documentXML(of: document)
        let layout = try tableLayout(inDocumentXML: xml)
        XCTAssertEqual(layout.textWidth, 8306)
        assertConsistentAndInsideTextArea(layout, "profile")
        XCTAssertEqual(layout.grid.reduce(0, +), 8306, "Got: \(layout.grid)")
        assertConsistentAndInsideTextArea(try tableLayout(inDocumentXML: xml, table: 1), "profile, small table")
        func withoutWidths(_ xml: String) -> String {
            xml.replacingOccurrences(of: "<w:(tblW|gridCol|tcW) [^>]*/>", with: "", options: .regularExpression)
        }
        XCTAssertEqual(withoutWidths(xml), withoutWidths(profiledXML), "only the widths differ")

        // Fitting after the profile reaches the written file as well: the
        // document part is marked as modified, so the copy of it that the
        // profile prepared is not written in its place.
        var late = profiled
        XCTAssertTrue(MarkdownToWordConverter.fitTableWidths(in: &late))
        let lateLayout = try tableLayout(inDocumentXML: documentXML(of: late))
        XCTAssertEqual(lateLayout.textWidth, 8306)
        XCTAssertEqual(lateLayout.grid, layout.grid)
        assertConsistentAndInsideTextArea(lateLayout, "fitted after the profile")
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
        // A line feed ends the line and the word: the widest line counts.
        XCTAssertEqual(Widths.measure([("aaaa\nbbbb", false)]), .init(line: 4 * narrow, word: 4 * narrow))
        XCTAssertEqual(Widths.measure([("aa bb", false), ("\n", false), ("cc", false), ("c\n\nd", false)]),
                       .init(line: 5 * narrow, word: 3 * narrow))
        XCTAssertEqual(Widths.measure([("\n", false)]), .init())
        XCTAssertEqual(Widths.measure([]), .init())
    }

    func testTableWithoutCellsHasNoColumns() {
        XCTAssertEqual(Widths.fit([], within: 9360), [])
        XCTAssertEqual(Widths.fit([[]], within: 9360), [])
        // An empty column is as wide as one character.
        XCTAssertEqual(Widths.fit([[.init(), .init()]], within: 9360),
                       Array(repeating: Widths.narrowCharacterWidth + Widths.columnOverhead, count: 2))
    }

    // MARK: - Words that do not fit side by side

    private func column(word: Int, line: Int? = nil) -> Widths.CellWidth {
        .init(line: (line ?? word) * Widths.narrowCharacterWidth, word: word * Widths.narrowCharacterWidth)
    }

    /// The columns are taken from the shortest longest word to the longest.
    /// A column keeps its word while every column still left could have as
    /// much; the others share what is left equally. The twips lost to
    /// rounding go to the first of the cut columns in table order, whatever
    /// the length of their words.
    func testColumnsThatCannotKeepTheirWordShareTheRestEqually() {
        // Longest words of 1, 40 and 20 characters need 480, 5160 and 2760 twips.
        let row = [column(word: 1), column(word: 40), column(word: 20)]
        XCTAssertEqual(Widths.fit([row], within: 2000), [480, 760, 760])
        XCTAssertEqual(Widths.fit([row], within: 2001), [480, 761, 760])
        // With 6000 twips the 20-character word fits as well (2 × 2760 ≤ 5520).
        XCTAssertEqual(Widths.fit([row], within: 6000), [480, 2760, 2760])
        XCTAssertEqual(Widths.fit([row], within: 7000), [480, 3760, 2760])
        // Nobody can keep a word: three equal parts, the odd twip to the first.
        XCTAssertEqual(Widths.fit([row], within: 1000), [334, 333, 333])

        let sixty = Widths.fit([Array(repeating: column(word: 3), count: 60)], within: 9360)
        XCTAssertEqual(sixty, Array(repeating: 156, count: 60))
        XCTAssertEqual(sixty.reduce(0, +), 9360)
    }

    /// A page without room between its margins is treated as one with a twip
    /// for every column, so no column is written with a width of 0, whatever
    /// the words are (in proportion to the words, the 54 short columns here
    /// got 0).
    func testPageWithoutRoomStillGivesEveryColumnATwip() {
        let row = Array(repeating: column(word: 1), count: 54) + [column(word: 2000)]
        for available in [55, 1, 0, -500] {
            XCTAssertEqual(Widths.fit([row], within: available), Array(repeating: 1, count: 55), "available \(available)")
        }
        let widths = Widths.fit([row], within: 100)
        XCTAssertEqual(widths, Array(repeating: 2, count: 45) + Array(repeating: 1, count: 10))
    }

    /// One word takes most of the page, so the other columns cannot start
    /// from half of an equal share (1560 each): 7560 + 1560 + 1560 is more
    /// than 9360. All three start from their longest word instead (7560, 840
    /// and 840), and the 120 twips left are shared by what the two text
    /// columns still lack (23520 and 2160).
    func testLongWordLeavesTheOtherColumnsTheirLongestWordAndTheRest() {
        let row = [column(word: 60), column(word: 4, line: 200), column(word: 4, line: 22)]
        let widths = Widths.fit([row], within: 9360)
        XCTAssertEqual(widths, [7560, 950, 850])
        XCTAssertEqual(widths.reduce(0, +), 9360)
        // The twip lost to rounding goes to the first column that lacks room.
        XCTAssertEqual(Widths.fit([Array(row.reversed())], within: 9360), [851, 949, 7560])
    }

    /// A fixed sequence of pseudo-random numbers (SplitMix64), so that the
    /// test below checks the same tables on every run and on every platform.
    private struct FixedSequence {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        /// A number from `range`.
        mutating func next(in range: ClosedRange<Int>) -> Int {
            range.lowerBound + Int(next() % UInt64(range.count))
        }
    }

    func testWidthRulesHoldForManyTables() {
        var sequence = FixedSequence(state: 402)
        let narrow = Widths.narrowCharacterWidth, overhead = Widths.columnOverhead
        var tablesWithCutColumns = 0, tablesWithCutAndWholeColumns = 0, fullTables = 0, sparseTables = 0
        for table in 0..<400 {
            let count = sequence.next(in: 0...9) == 0 ? sequence.next(in: 13...60) : sequence.next(in: 1...12)
            let row: [Widths.CellWidth] = (0..<count).map { _ in
                switch sequence.next(in: 0...9) {
                case 0:
                    return .init()                                                       // empty cell
                case 1...4:
                    return column(word: sequence.next(in: 1...9))                         // a label
                case 5...7:
                    let word = sequence.next(in: 2...14)
                    return column(word: word, line: word + sequence.next(in: 0...400))    // a sentence
                default:
                    let word = sequence.next(in: 30...200)
                    return column(word: word, line: word + sequence.next(in: 0...60))     // a string without spaces
                }
            }
            let available = [2631, 8306, 9360, 13958, sequence.next(in: max(count, 300)...16000)][sequence.next(in: 0...4)]
            let natural = row.map { max($0.line, narrow) + overhead }
            let minimum = row.map { max($0.word, narrow) + overhead }
            let widths = Widths.fit([row], within: available)
            let label = "table \(table), available \(available), minimum \(minimum), natural \(natural), widths \(widths)"

            XCTAssertEqual(widths, Widths.fit([row], within: available), "same input, same widths. \(label)")
            XCTAssertEqual(widths.count, count, label)
            XCTAssertLessThanOrEqual(widths.reduce(0, +), available, label)
            XCTAssertTrue(widths.allSatisfy { $0 >= 1 }, label)
            XCTAssertTrue(zip(widths, natural).allSatisfy { $0 <= $1 }, "no column is wider than its text. \(label)")
            if natural.reduce(0, +) > available {
                XCTAssertEqual(widths.reduce(0, +), available, "a table that is short of room uses all of it. \(label)")
                fullTables += 1
            } else {
                XCTAssertEqual(widths, natural, label)
                sparseTables += 1
            }
            if minimum.reduce(0, +) <= available {
                XCTAssertTrue(zip(widths, minimum).allSatisfy { $0 >= $1 }, "every longest word fits. \(label)")
                continue
            }
            // The longest words do not fit side by side.
            let cut = widths.indices.filter { widths[$0] < minimum[$0] }
            let whole = widths.indices.filter { widths[$0] >= minimum[$0] }
            XCTAssertFalse(cut.isEmpty, label)
            tablesWithCutColumns += 1
            if !whole.isEmpty { tablesWithCutAndWholeColumns += 1 }
            // A column that is cut is not narrower than one that is not. (The
            // twip is the one a cut column can get from the rounding.)
            if let narrowestCut = cut.map({ widths[$0] }).min(), let widestWhole = whole.map({ widths[$0] }).max() {
                XCTAssertGreaterThanOrEqual(narrowestCut + 1, widestWhole, label)
            }
            // A word that fits in an equal share of the page is never cut.
            for index in widths.indices where minimum[index] <= available / count {
                XCTAssertEqual(widths[index], minimum[index], "column \(index). \(label)")
            }
            // The cut columns differ by the rounding twip at most.
            let cutWidths = cut.map { widths[$0] }
            XCTAssertLessThanOrEqual((cutWidths.max() ?? 0) - (cutWidths.min() ?? 0), 1, label)
        }
        // The sequence reaches every rule.
        XCTAssertGreaterThan(sparseTables, 20)
        XCTAssertGreaterThan(fullTables - tablesWithCutColumns, 20)
        XCTAssertGreaterThan(tablesWithCutAndWholeColumns, 20)
        XCTAssertGreaterThan(tablesWithCutColumns - tablesWithCutAndWholeColumns, 5)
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
        try tableLayout(inDocumentXML: documentXML(markdown, converter: converter ?? self.converter))
    }

    /// The layout of one table (the first, unless `index` says otherwise) of a `word/document.xml`.
    private func tableLayout(inDocumentXML xml: String, table index: Int = 0) throws -> TableLayout {
        let tables = matches("<w:tbl>.*?</w:tbl>", in: xml, group: 0).map { $0[0] }
        guard index < tables.count else {
            XCTFail("no table \(index) in: \(xml)")
            throw CocoaError(.fileReadCorruptFile)
        }
        let tableXML = tables[index]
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
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let input = directory.appendingPathComponent("fixture.md")
        let output = directory.appendingPathComponent("fixture.docx")
        try markdown.write(to: input, atomically: true, encoding: .utf8)
        try converter.convertToFile(input: input, output: output)
        return try documentXML(inFile: output)
    }

    /// Writes `document` to a file and reads its `word/document.xml`.
    private func documentXML(of document: WordDocument) throws -> String {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("fixture.docx")
        try DocxWriter.write(document, to: output)
        return try documentXML(inFile: output)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("md-to-word-table-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func documentXML(inFile output: URL) throws -> String {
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
