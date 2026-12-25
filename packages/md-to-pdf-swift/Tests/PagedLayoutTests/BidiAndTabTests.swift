import AppKit
import PDFKit
import Testing
import PagedLayout

/// Lines whose visual order is not their logical order, and lines with tabs: the two
/// cases where a CoreText line placed at "the first glyph" lands in the wrong place.
@MainActor
struct BidiAndTabTests {
    private let hebrew = "שלום עולם"

    private func rightmostInk(of layout: TextKit1PagedLayout, page: Int = 0) -> CGFloat? {
        PageBitmap(drawing: page, of: layout, scale: 1).maxInkX.map { CGFloat($0) }
    }

    /// spec-example: paged-layout / thirty repetitions of a Hebrew phrase
    @Test("a right-to-left paragraph stays inside the content area and keeps its text")
    func rightToLeftParagraph() throws {
        let source = Array(repeating: hebrew, count: 30).joined(separator: " ")
        let text = NSAttributedString(string: source, attributes: [.font: NSFont.systemFont(ofSize: 11)])
        let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)

        // The content area ends at 72 + 451.28 = 523.28 pt.
        let right = try #require(rightmostInk(of: layout))
        #expect(right <= 524, "ink reaches x = \(right)")

        let document = try #require(PDFDocument(data: try PDFWriter.data(for: layout)))
        let extracted = (document.page(at: 0)?.string ?? "").filter { !$0.isWhitespace }
        let letters = source.filter { !$0.isWhitespace }
        #expect(extracted.count == letters.count, "extracted \(extracted.count) of \(letters.count) letters")
    }

    /// spec-example: paged-layout / centers of Hebrew characters
    @Test("the center of a character of a right-to-left line leads back to that character")
    func rightToLeftRoundTrip() throws {
        let text = NSAttributedString(string: hebrew, attributes: [.font: NSFont.systemFont(ofSize: 14)])
        let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)
        for index in 0..<text.length where (text.string as NSString).character(at: index) != 0x20 {
            let position = try #require(layout.position(ofCharacterAt: index))
            #expect(position.rect.width > 0)
            #expect(position.rect.minX >= 72 - 0.5 && position.rect.maxX <= 523.28 + 0.5, "character \(index) at \(position.rect)")
            let center = CGPoint(x: position.rect.midX, y: position.rect.midY)
            #expect(layout.characterIndex(at: center, onPage: 0) == index, "character \(index)")
        }
    }

    /// spec-example: paged-layout / tab after a head indent
    @Test("text after a tab is drawn where the layout placed it, whatever the head indent")
    func tabAfterHeadIndent() throws {
        func xOfF(headIndent: CGFloat) throws -> CGFloat {
            let style = NSMutableParagraphStyle()
            style.firstLineHeadIndent = headIndent
            style.headIndent = headIndent
            let text = NSAttributedString(string: "\tfoo", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular), .paragraphStyle: style,
            ])
            let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)
            return try #require(layout.position(ofCharacterAt: 1)).rect.minX
        }
        // Default tab stops are every 28 pt from the left edge of the content area (x = 72).
        #expect(isNear(try xOfF(headIndent: 0), 100, tolerance: 0.01))
        #expect(isNear(try xOfF(headIndent: 6), 100, tolerance: 0.01))
        #expect(isNear(try xOfF(headIndent: 19), 100, tolerance: 0.01))
        #expect(isNear(try xOfF(headIndent: 30), 128, tolerance: 0.01))
    }

    /// spec-example: paged-layout / text changed after layout
    @Test("a layout keeps the text it was created with")
    func textSnapshot() throws {
        let source = NSMutableAttributedString(string: "見 官方網站 說明", attributes: [.font: NSFont.systemFont(ofSize: 12)])
        source.addAttribute(.link, value: URL(string: "https://example.com")!, range: NSRange(location: 2, length: 4))
        let layout = TextKit1PagedLayout(text: source, pageSetup: .a4)
        source.deleteCharacters(in: NSRange(location: 0, length: source.length))

        #expect(layout.text.string == "見 官方網站 說明")
        #expect(layout.characterRange(onPage: 0) == 0..<9)
        let document = try #require(PDFDocument(data: try PDFWriter.data(for: layout)))
        #expect(document.page(at: 0)?.annotations.filter { $0.type == "Link" }.count == 1)
    }
}
