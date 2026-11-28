import AppKit
import Testing
import PagedLayout

@MainActor
struct ParagraphDecorationTests {
    private let yellow = NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1)
    private let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)

    /// One-line paragraphs in the fixed-line style, indented 30 pt so that no glyph
    /// touches the columns the examples count, all carrying `decoration`.
    private func decorated(
        _ paragraphs: [String], _ decoration: ParagraphDecoration, spacing: CGFloat = 0
    ) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = 16
        style.maximumLineHeight = 16
        style.paragraphSpacing = spacing
        style.firstLineHeadIndent = 30
        style.headIndent = 30
        return NSAttributedString(string: paragraphs.joined(separator: "\n"), attributes: [
            .font: NSFont.systemFont(ofSize: 10),
            .paragraphStyle: style,
            PagedLayoutAttribute.paragraphDecoration: decoration,
        ])
    }

    /// spec-example: paged-layout / twelve decorated lines on two pages
    @Test("decorated paragraphs break across pages like plain ones, and each page paints its own lines")
    func twelveDecoratedLines() {
        let decoration = ParagraphDecoration(
            fill: yellow, fillLeft: 10, bars: [ParagraphDecoration.Bar(x: 0, width: 4, color: red)]
        )
        let text = decorated((1...12).map { "行\($0)" }, decoration)
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        // The same pages as the twelve undecorated paragraphs.
        #expect(layout.pageCount == 2)
        #expect(layout.characterRange(onPage: 0) == text.range(of: "行1").lowerBound..<text.index(of: "行11"))
        #expect(layout.characterRange(onPage: 1) == text.index(of: "行11")..<text.length)
        #expect(layout.overflowPages.isEmpty)

        // The content area starts at x = 20; the fill at 30, the bar covers 20 to 24.
        // Ten 16 pt lines on the first page, two on the second.
        for (page, pixels) in [(0, 160), (1, 32)] {
            let bitmap = PageBitmap(drawing: page, of: layout, scale: 1)
            #expect(bitmap.pixelCount(red: 255, green: 255, blue: 0, inColumn: 179) == pixels, "fill on page \(page)")
            #expect(bitmap.pixelCount(red: 255, green: 0, blue: 0, inColumn: 21) == pixels, "bar on page \(page)")
            // Nothing is painted left of the fill, apart from the bar, or outside the content area.
            #expect(bitmap.pixelCount(red: 255, green: 255, blue: 0, inColumn: 27) == 0)
            #expect(bitmap.pixelCount(red: 255, green: 255, blue: 0, inColumn: 180) == 0)
        }
    }

    /// spec-example: paged-layout / gap below the last line
    @Test("a gap below is left unpainted, and comes out of the paragraph spacing only")
    func gapBelow() {
        // 行1 ends with a paragraph separator: its line fragment is the 16 pt line plus
        // 8 pt of paragraph spacing. 行2 ends the text without one: 16 pt, no spacing.
        func pixels(fillGap: CGFloat, barsGap: CGFloat) -> (fill: Int, bar: Int) {
            let decoration = ParagraphDecoration(
                fill: yellow, fillLeft: 10, fillGapBelow: fillGap,
                bars: [ParagraphDecoration.Bar(x: 0, width: 4, color: red)], barsGapBelow: barsGap
            )
            let text = decorated(["行1", "行2"], decoration, spacing: 8)
            let bitmap = PageBitmap(
                drawing: 0, of: TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage), scale: 1
            )
            return (
                bitmap.pixelCount(red: 255, green: 255, blue: 0, inColumn: 179),
                bitmap.pixelCount(red: 255, green: 0, blue: 0, inColumn: 21)
            )
        }
        #expect(pixels(fillGap: 0, barsGap: 0) == (40, 40))
        // 行1 loses its 8 pt of spacing; 行2 has none to lose and keeps its line.
        #expect(pixels(fillGap: 8, barsGap: 0) == (32, 40))
        #expect(pixels(fillGap: 0, barsGap: 8) == (40, 32))
        // A gap larger than the spacing still takes the spacing only.
        #expect(pixels(fillGap: 20, barsGap: 20) == (32, 32))
    }
}
