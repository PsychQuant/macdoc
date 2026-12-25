import AppKit
import Testing
import MDToPDF
import PagedLayout

/// Tables inside block quotes and list items.
@MainActor
struct IndentedTableTests {
    /// A page as pixels, two per point, measured in points from the content area's corner.
    private struct Page {
        let map: (bytes: [UInt8], width: Int, height: Int)
        let margins: NSEdgeInsets

        init(_ page: Int, of layout: any PagedLayout) {
            map = bitmap(ofPage: page, of: layout)
            let setup = layout.pageSetup.margins
            margins = NSEdgeInsets(top: setup.top, left: setup.left, bottom: setup.bottom, right: setup.right)
        }

        /// The color of the pixel that holds a point.
        func color(x: CGFloat, y: CGFloat) -> [UInt8] {
            let column = Int((margins.left + x) * 2)
            let row = Int((margins.top + y) * 2)
            let offset = (row * map.width + column) * 4
            return Array(map.bytes[offset..<offset + 3])
        }

        /// The parts of a column in the color of a quote bar, as tops and bottoms.
        func bars(x: CGFloat) -> [ClosedRange<CGFloat>] {
            var result: [ClosedRange<CGFloat>] = []
            var start: Int?
            let rows = Int((CGFloat(map.height) / 2 - margins.top) * 2)
            for row in 0...rows {
                let isBar = row < rows && color(x: x, y: CGFloat(row) / 2) == [153, 153, 153]
                if isBar, start == nil { start = row }
                if !isBar, let first = start {
                    result.append(CGFloat(first) / 2...CGFloat(row) / 2)
                    start = nil
                }
            }
            return result
        }

        /// The first and the last x at or after `from` that is not white at a height.
        func ink(y: CGFloat, from: CGFloat) -> ClosedRange<CGFloat>? {
            let columns = stride(from: from, to: CGFloat(map.width) / 2 - margins.left, by: 0.5)
            let inked = columns.filter { color(x: $0, y: y) != [255, 255, 255] }
            guard let first = inked.first, let last = inked.last else { return nil }
            return first...last + 0.5
        }
    }

    private func layout(_ markdown: String, baseDirectory: URL? = nil) -> (text: NSAttributedString, layout: TextKit1PagedLayout) {
        let styled = MarkdownStyler().style(markdown, baseDirectory: baseDirectory)
        return (styled.text, TextKit1PagedLayout(text: styled.text, pageSetup: .a4))
    }

    /// The rectangle of the line that holds a string, from the corner of the content area.
    private func line(_ string: String, in result: (text: NSAttributedString, layout: TextKit1PagedLayout)) throws -> CGRect {
        let index = try #require(result.text.firstIndex(of: string))
        let position = try #require(result.layout.position(ofCharacterAt: index))
        let margins = result.layout.pageSetup.margins
        return position.rect.offsetBy(dx: -margins.left, dy: -margins.top)
    }

    private let table = "| a | b |\n|---|---|\n| 1 | 2 |\n"

    private func quoted(_ markdown: String) -> String {
        markdown.split(separator: "\n", omittingEmptySubsequences: false).map { "> \($0)" }.joined(separator: "\n") + "\n"
    }

    /// spec-example: md-to-pdf-conversion / table in a block quote
    @Test("a table in a quote starts at the quote's text, and the bar beside it has no breaks")
    func tableInQuote() throws {
        let result = layout(quoted("前\n\n\(table)\n後"))
        let page = Page(0, of: result.layout)
        let row = try line("1", in: result)
        let frame = try #require(page.ink(y: row.midY, from: 4))
        #expect(isNear(frame.lowerBound, 13, tolerance: 0.5), "left border at \(frame.lowerBound)")
        #expect(frame.upperBound <= result.layout.pageSetup.contentSize.width + 0.5)

        // One bar, from the first line to the last one.
        let bars = page.bars(x: 1.5)
        #expect(bars.count == 1, "\(bars)")
        let bar = try #require(bars.first)
        #expect(isNear(bar.lowerBound, try line("前", in: result).minY, tolerance: 0.5))
        #expect(bar.upperBound > (try line("後", in: result)).midY)

        // Outside a quote the table starts at the content area.
        let plain = layout(table)
        let plainRow = try line("1", in: plain)
        let plainFrame = try #require(Page(0, of: plain.layout).ink(y: plainRow.midY, from: 0))
        #expect(isNear(plainFrame.lowerBound, 0, tolerance: 0.5))
    }

    /// spec-example: md-to-pdf-conversion / quote that ends with a table
    @Test("the bar of a quote that ends with a table ends at the table's lower border")
    func quoteEndsWithTable() throws {
        let result = layout(quoted(table) + "\n後面\n")
        let page = Page(0, of: result.layout)
        let bars = page.bars(x: 1.5)
        #expect(bars.count == 1, "\(bars)")
        let bar = try #require(bars.first)
        let after = try line("後面", in: result)
        #expect(isNear(bar.upperBound, after.minY - 6, tolerance: 0.5), "bar \(bar), next line \(after)")
        // The border is the last thing painted above that height.
        #expect(page.color(x: 100, y: bar.upperBound - 0.5) != [255, 255, 255])
        #expect(page.color(x: 100, y: bar.upperBound + 0.5) == [255, 255, 255])
    }

    /// spec-example: md-to-pdf-conversion / table in nested containers
    @Test("a table in two quotes stands right of both bars, one in a list item below the item's text")
    func nestedContainers() throws {
        let twice = layout(quoted(quoted("前\n\n\(table)\n後")))
        let page = Page(0, of: twice.layout)
        #expect(page.bars(x: 1.5).count == 1)
        #expect(page.bars(x: 14.5).count == 1)
        let row = try line("1", in: twice)
        let frame = try #require(page.ink(y: row.midY, from: 17))
        #expect(isNear(frame.lowerBound, 26, tolerance: 0.5), "left border at \(frame.lowerBound)")

        let item = layout("- 項目\n\n  | a | b |\n  |---|---|\n  | 1 | 2 |\n")
        let text = try line("項目", in: item)
        let cell = try line("1", in: item)
        let itemFrame = try #require(Page(0, of: item.layout).ink(y: cell.midY, from: 0))
        // The text follows the marker at its natural width, the table stands at that width
        // rounded up.
        #expect(isNear(itemFrame.lowerBound, text.minX, tolerance: 1), "border \(itemFrame.lowerBound), text \(text.minX)")
        #expect(itemFrame.upperBound <= item.layout.pageSetup.contentSize.width + 0.5)
    }

    @Test("the bar covers the whole of a row whose cell has several lines")
    func wrappedCell() throws {
        let long = String(repeating: "這一格的文字很長。", count: 20)
        let result = layout(quoted("前\n\n| a | b |\n|---|---|\n| \(long) | 2 |\n| 3 | \(long) |\n\n後"))
        let page = Page(0, of: result.layout)
        let bars = page.bars(x: 1.5)
        #expect(bars.count == 1, "\(bars)")
        let bar = try #require(bars.first)
        #expect(isNear(bar.lowerBound, try line("前", in: result).minY, tolerance: 0.5))
        #expect(bar.upperBound > (try line("後", in: result)).midY)

        // Alone in the quote, so that the table decides both ends of the bar.
        let alone = layout(quoted("| a | b |\n|---|---|\n| \(long) | 2 |\n| 3 | \(long) |"))
        let map = Page(0, of: alone.layout)
        let border = try #require(map.bars(x: 13.25).first)
        let only = try #require(map.bars(x: 1.5).first)
        #expect(map.bars(x: 1.5).count == 1)
        #expect(isNear(only.lowerBound, border.lowerBound, tolerance: 1), "\(only), \(border)")
        #expect(isNear(only.upperBound, border.upperBound, tolerance: 1), "\(only), \(border)")
    }

    @Test("a table in more quotes than the page is wide keeps half of the width and all of its text")
    func manyQuotes() throws {
        let markdown = table.split(separator: "\n").map { String(repeating: "> ", count: 60) + $0 }.joined(separator: "\n")
        let result = layout(markdown + "\n")
        #expect(result.layout.pageCount == 1)
        #expect(result.layout.overflowPages.isEmpty)
        let width = result.layout.pageSetup.contentSize.width
        for (string, start) in [("1", width / 2), ("2", width * 3 / 4)] {
            let cell = try line(string, in: result)
            #expect(isNear(cell.minX, start, tolerance: 6), "\(string) at \(cell.minX)")
        }
    }

    /// spec-example: md-to-pdf-conversion / quoted table on several pages
    @Test("a quoted table of sixty rows breaks between rows, with the bar beside every row of each page")
    func quotedTableOnSeveralPages() throws {
        let rows = (1...60).map { "| 左\($0)。 | 右\($0)。 |" }.joined(separator: "\n")
        let result = layout(quoted("| a | b |\n|---|---|\n\(rows)"))
        #expect(result.layout.pageCount > 1)
        #expect(result.layout.overflowPages.isEmpty)
        for number in 1...60 {
            let left = try #require(result.text.firstIndex(of: "左\(number)。"))
            let right = try #require(result.text.firstIndex(of: "右\(number)。"))
            #expect(result.layout.position(ofCharacterAt: left)?.page == result.layout.position(ofCharacterAt: right)?.page)
        }
        for number in 0..<result.layout.pageCount {
            let page = Page(number, of: result.layout)
            let bars = page.bars(x: 1.5)
            #expect(bars.count == 1, "page \(number): \(bars)")
            // The left border of the table, painted in the same color, is as high.
            let borders = page.bars(x: 13.25)
            #expect(borders.count == 1, "page \(number): \(borders)")
            if let bar = bars.first, let border = borders.first {
                #expect(isNear(bar.lowerBound, border.lowerBound, tolerance: 1), "page \(number): \(bar), \(border)")
                #expect(isNear(bar.upperBound, border.upperBound, tolerance: 1), "page \(number): \(bar), \(border)")
            }
        }
    }

    /// spec-example: md-to-pdf-conversion / wide image in a quoted table
    @Test("an image in a quoted table is scaled to the narrower cell")
    func imageInQuotedTable() throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "wide.png", width: 2000, height: 1000)
        let result = layout("> | a | b |\n> |---|---|\n> | 1 | ![圖](wide.png) |\n", baseDirectory: directory.url)
        let attachment = try #require(result.text.firstAttachment)
        // Half of what is right of the 13 pt indent, less 4 pt padding and a border on each side.
        let expected = (result.layout.pageSetup.contentSize.width - 13) / 2 - 10
        #expect(isNear(attachment.bounds.width, expected), "\(attachment.bounds.width)")
        #expect(rightmostInk(ofPage: 0, of: result.layout) <= 523.78)
    }
}
