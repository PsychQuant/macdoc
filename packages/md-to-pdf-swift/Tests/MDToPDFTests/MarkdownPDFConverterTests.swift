import AppKit
import PDFKit
import Testing
import MDToPDF
import PagedLayout

@MainActor
struct MarkdownPDFConverterTests {
    let converter = MarkdownPDFConverter()

    private func text(of markdown: String) throws -> String {
        let output = try converter.convert(markdown: markdown)
        return try #require(extractedText(of: output.data))
    }

    // MARK: Markdown syntax does not reach the text layer

    /// spec-example: md-to-pdf-conversion / one line per construct
    @Test("content is in the text layer and syntax characters are not", arguments: [
        ("# 標題\n", "標題", ["#"]),
        ("這是**粗體**與*斜體*\n", "這是粗體與斜體", ["*"]),
        ("~~刪除~~\n", "刪除", ["~"]),
        ("[連結](https://example.com)\n", "連結", ["https://example.com", "[", "]"]),
        ("> 引言\n", "引言", [">"]),
    ])
    func oneLinePerConstruct(markdown: String, contains: String, lacks: [String]) throws {
        let extracted = try text(of: markdown)
        #expect(extracted.contains(contains))
        for unwanted in lacks {
            #expect(!extracted.contains(unwanted), "\(unwanted) is in the text layer")
        }
    }

    /// spec-example: md-to-pdf-conversion / code and table constructs
    @Test("code, a thematic break and a table leave their content and no syntax")
    func codeAndTableConstructs() throws {
        let markdown = """
        用 `code` 表示

        ```swift
        let x = 1
        ```

        ---

        | 項目 | 數值 |
        |---|---|
        | 甲 | 1 |

        """
        let extracted = try text(of: markdown)
        let inline = try #require(extracted.range(of: "用code表示"))
        let block = try #require(extracted.range(of: "letx=1"))
        let table = try #require(extracted.range(of: "項目數值甲1"))
        #expect(inline.lowerBound < block.lowerBound)
        #expect(block.lowerBound < table.lowerBound)
        for unwanted in ["`", "|", "---", "swift"] {
            #expect(!extracted.contains(unwanted), "\(unwanted) is in the text layer")
        }
    }

    // MARK: Raw HTML is shown literally

    /// spec-example: md-to-pdf-conversion / line break tag and div
    @Test("raw HTML appears as text")
    func rawHTMLIsLiteral() throws {
        let extracted = try text(of: "文字 <br> 後面\n\n<div>區塊</div>\n")
        #expect(extracted.contains("文字<br>後面"))
        #expect(extracted.contains("<div>區塊</div>"))
    }

    // MARK: Page overflow warning

    /// spec-example: md-to-pdf-conversion / one very long cell
    @Test("a table row taller than a page is reported and the PDF is still returned")
    func oneVeryLongCell() throws {
        let long = String(repeating: "這一格的文字非常長。", count: 400)
        let output = try converter.convert(markdown: "| 甲 | 乙 |\n|---|---|\n| \(long) | 二 |\n")

        #expect(PDFDocument(data: output.data) != nil)
        let overflows = output.warnings.filter {
            if case .pageOverflow = $0 { return true }
            return false
        }
        #expect(overflows.count == 1)
        #expect(output.warnings.count == 1)
    }

    // MARK: Default page setup and theme

    /// spec-example: md-to-pdf-conversion / page size and missing font
    @Test("the defaults are A4 and the default theme; both can be replaced")
    func pageSizeAndMissingFont() throws {
        let standard = try #require(PDFDocument(data: try converter.convert(markdown: "內文\n").data))
        #expect(standard.pageCount == 1)
        let a4 = try #require(standard.page(at: 0)).bounds(for: .mediaBox)
        #expect(isNear(a4.width, 595.2756))
        #expect(isNear(a4.height, 841.8898))

        let small = PageSetup(paperSize: CGSize(width: 300, height: 400), margins: PageMargins(all: 20))
        let custom = try #require(PDFDocument(
            data: try MarkdownPDFConverter(pageSetup: small).convert(markdown: "內文\n").data
        ))
        #expect(custom.pageCount == 1)
        let box = try #require(custom.page(at: 0)).bounds(for: .mediaBox)
        #expect(isNear(box.width, 300))
        #expect(isNear(box.height, 400))

        var theme = Theme.default
        theme.bodyFontName = "NoSuchFont-Regular"
        let fallback = try MarkdownPDFConverter(theme: theme).convert(markdown: "內文\n")
        #expect(try #require(extractedText(of: fallback.data)).contains("內文"))
    }

    // MARK: Blocks longer than the rest of the page

    /// spec-example: md-to-pdf-conversion / long listing from the middle of a page
    @Test("a code block that starts in the middle of a page continues on the next pages, every line kept")
    func longListing() throws {
        let paragraphs = (1...10).map { "段落\($0)" }.joined(separator: "\n\n")
        let listing = (1...120).map { String(format: "line%03dofthelisting", $0) }
        let markdown = "# 標題\n\n\(paragraphs)\n\n```\n\(listing.joined(separator: "\n"))\n```\n\n結尾\n"
        let output = try converter.convert(markdown: markdown)
        let pages = extractedPages(of: output.data)

        #expect(output.warnings.isEmpty, "\(output.warnings)")
        #expect(pages.count == 3)
        // The listing starts on the page of the heading: it is not moved as a whole.
        #expect(pages.first?.contains("標題") == true)
        #expect(pages.first?.contains("line001ofthelisting") == true)
        let text = pages.joined()
        let missing = listing.filter { !text.contains($0) }
        #expect(missing.isEmpty, "\(missing.count) lines are missing, first \(missing.first ?? "")")
        #expect(pages.last?.contains("結尾") == true)
    }

    /// spec-example: md-to-pdf-conversion / forty quoted paragraphs
    @Test("a block quote longer than a page continues on the next page, every paragraph kept")
    func longQuote() throws {
        let quoted = (1...40).map {
            String(format: "> 引言%02d段，這一段寫得長一點，讓它佔滿一整行以上的寬度，才看得出引言跨頁時每一行都還在。", $0)
        }
        let output = try converter.convert(markdown: "開頭\n\n\(quoted.joined(separator: "\n>\n"))\n\n結尾\n")
        let pages = extractedPages(of: output.data)

        #expect(output.warnings.isEmpty, "\(output.warnings)")
        #expect(pages.count == 3)
        #expect(pages.first?.contains("開頭") == true)
        #expect(pages.first?.contains("引言01段") == true)
        let text = pages.joined()
        for number in 1...40 {
            #expect(text.contains(String(format: "引言%02d段", number)), "paragraph \(number) is missing")
        }
    }

    /// Beyond the spec examples: wherever a short code block ends relative to the bottom
    /// of the page, nothing hangs over the edge and nothing is reported. Twelve paragraph
    /// counts by eight block lengths put the end of the block at 96 different heights.
    @Test("a code block near the bottom of a page never causes a warning")
    func codeBlockNearThePageBottom() throws {
        for paragraphCount in 20...31 {
            for lineCount in 1...8 {
                let paragraphs = (1...paragraphCount).map { "段落\($0)" }.joined(separator: "\n\n")
                let code = (1...lineCount).map { "code\($0)x" }
                let output = try converter.convert(
                    markdown: "\(paragraphs)\n\n```\n\(code.joined(separator: "\n"))\n```\n\n結尾\n"
                )
                let text = extractedPages(of: output.data).joined()
                #expect(output.warnings.isEmpty, "\(paragraphCount) paragraphs, \(lineCount) lines: \(output.warnings)")
                #expect(code.allSatisfy { text.contains($0) }, "\(paragraphCount) paragraphs, \(lineCount) lines: a line is missing")
            }
        }
    }

    /// Beyond the spec examples: the same sweep for a table, the one construct that is
    /// still a TextKit text block, with the padding and borders the styler gives it. A
    /// row that the page-end correction fails to move would be cut in two without any
    /// warning, so every row is checked for being on one page.
    @Test("a table near the bottom of a page keeps every row whole, with no warning")
    func tableNearThePageBottom() throws {
        let long = String(repeating: "這一格的文字比較長，會換到第二行。", count: 3)
        for paragraphCount in 20...31 {
            for rowCount in 1...8 {
                let paragraphs = (1...paragraphCount).map { "段落\($0)" }.joined(separator: "\n\n")
                let rows = (1...rowCount).map { "| 列\($0)甲\(long)列\($0)尾 | 列\($0)乙 |" }
                let output = try converter.convert(
                    markdown: "\(paragraphs)\n\n| 表頭甲 | 表頭乙 |\n|---|---|\n\(rows.joined(separator: "\n"))\n\n結尾\n"
                )
                let pages = extractedPages(of: output.data)
                let label = "\(paragraphCount) paragraphs, \(rowCount) rows"
                #expect(output.warnings.isEmpty, "\(label): \(output.warnings)")
                #expect(pages.joined().contains("結尾"), "\(label): the text after the table is missing")
                #expect(pages.contains { $0.contains("表頭甲") && $0.contains("表頭乙") }, "\(label): header row is split or missing")
                for row in 1...rowCount {
                    let whole = pages.contains { page in
                        ["列\(row)甲", "列\(row)尾", "列\(row)乙"].allSatisfy { page.contains($0) }
                    }
                    #expect(whole, "\(label): row \(row) is split across pages or missing")
                }
            }
        }
    }

    /// Beyond the spec examples: the thematic break is the one remaining text block that
    /// is not a table cell. Code lines of 12 pt in front of it shift it in small steps.
    @Test("a thematic break near the bottom of a page never causes a warning")
    func thematicBreakNearThePageBottom() throws {
        for paragraphCount in 24...31 {
            for lineCount in 1...12 {
                let paragraphs = (1...paragraphCount).map { "段落\($0)" }.joined(separator: "\n\n")
                let code = (1...lineCount).map { "code\($0)x" }.joined(separator: "\n")
                let output = try converter.convert(markdown: "\(paragraphs)\n\n```\n\(code)\n```\n\n---\n\n結尾\n")
                #expect(output.warnings.isEmpty, "\(paragraphCount) paragraphs, \(lineCount) lines: \(output.warnings)")
                #expect(extractedPages(of: output.data).joined().contains("結尾"))
            }
        }
    }

    /// spec-example: md-to-pdf-conversion / portrait image as tall as the page
    @Test("an image scaled to the full content height takes one page and the text goes on after it")
    func portraitImage() throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "portrait.png", width: 1170, height: 2532)
        let paragraphs = (1...5).map { "段落\($0)" }
        let output = try converter.convert(
            markdown: "前言\n\n![圖](portrait.png)\n\n\(paragraphs.joined(separator: "\n\n"))\n",
            baseDirectory: directory.url
        )
        let pages = extractedPages(of: output.data)

        #expect(output.warnings.isEmpty, "\(output.warnings)")
        #expect(pages.count == 3)
        #expect(pages.first?.contains("前言") == true)
        #expect(paragraphs.allSatisfy { pages.last?.contains($0) == true }, "pages: \(pages)")
    }

    /// spec-example: md-to-pdf-conversion / wide image keeps its pixels
    @Test("an image is stored in the PDF with its own pixels, whatever the display of the machine")
    func imageKeepsItsPixels() throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "wide.png", width: 2000, height: 1000)
        let output = try converter.convert(markdown: "![圖](wide.png)\n", baseDirectory: directory.url)

        let sizes = imageSizes(inFirstPageOf: output.data)
        #expect(sizes.count == 1)
        #expect(sizes.first?.width == 2000)
        #expect(sizes.first?.height == 1000)
    }

    // MARK: Files

    /// spec-example: md-to-pdf-conversion / Latin-1 file
    @Test("a file that is not valid UTF-8 fails with an error naming the file")
    func notUTF8() throws {
        let directory = try TemporaryDirectory()
        let file = directory.url.appendingPathComponent("latin1.md")
        try Data([0x63, 0x61, 0x66, 0xE9, 0x0A]).write(to: file)

        #expect(throws: MarkdownPDFError.notUTF8(path: file.path)) {
            try converter.convert(input: file)
        }
    }

    /// spec-example: md-to-pdf-conversion / file with a byte order mark
    @Test("a leading byte order mark is dropped, and positions count from the character after it")
    func byteOrderMark() throws {
        let directory = try TemporaryDirectory()
        let file = directory.url.appendingPathComponent("bom.md")
        try (Data([0xEF, 0xBB, 0xBF]) + Data("# 標題\n".utf8)).write(to: file)

        let output = try converter.convert(input: file)
        let extracted = try #require(extractedText(of: output.data))
        #expect(extracted == "標題")

        // The same text through the styler, as the converter hands it over: 標 is at
        // column 3 of line 1, as it is in a file without the mark.
        let styled = MarkdownStyler().style("# 標題\n")
        let index = try #require(styled.text.firstIndex(of: "標題"))
        #expect(styled.sourceMap.position(ofCharacterAt: index) == SourcePosition(line: 1, column: 3))
    }

    /// Beyond the spec examples: `convert(input:)` resolves images against the file's directory.
    @Test("converting a file embeds an image that sits beside it")
    func imageBesideTheFile() throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "small.png", width: 100, height: 50)
        let file = directory.url.appendingPathComponent("note.md")
        try Data("圖片：\n\n![圖](small.png)\n".utf8).write(to: file)

        let output = try converter.convert(input: file)
        #expect(output.warnings.isEmpty)
        #expect(PDFDocument(data: output.data)?.pageCount == 1)
    }
}
