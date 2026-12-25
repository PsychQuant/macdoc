import AppKit
import PDFKit
import Testing
import PagedLayout

/// Lines are drawn and queried from one CoreText line made from the whole paragraph:
/// alignment with tabs, wrapped mixed-direction paragraphs, justified paragraphs, and the
/// rectangles that follow from them.
@MainActor
struct LineGeometryTests {
    private let left: CGFloat = 72
    private let right: CGFloat = 72 + 451.2756

    private func layout(
        _ string: String, size: CGFloat = 11, direction: NSWritingDirection = .natural,
        _ configure: (NSMutableParagraphStyle) -> Void = { _ in }
    ) -> TextKit1PagedLayout {
        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = direction
        configure(style)
        return TextKit1PagedLayout(
            text: NSAttributedString(string: string, attributes: [
                .font: NSFont.systemFont(ofSize: size), .paragraphStyle: style,
            ]),
            pageSetup: .a4
        )
    }

    /// The rectangle of a character; the null rectangle, which is near nothing, when it has none.
    private func rect(_ index: Int, _ layout: TextKit1PagedLayout) -> CGRect {
        layout.position(ofCharacterAt: index)?.rect ?? .null
    }

    /// The indices whose rectangle has a width and whose center does not lead back to them.
    private func failedRoundTrips(_ layout: TextKit1PagedLayout) -> [Int] {
        let string = layout.text.string as NSString
        return (0..<string.length).filter { index in
            guard let position = layout.position(ofCharacterAt: index), position.rect.width > 0 else { return false }
            let center = CGPoint(x: position.rect.midX, y: position.rect.midY)
            return layout.characterIndex(at: center, onPage: position.page)
                != string.rangeOfComposedCharacterSequence(at: index).location
        }
    }

    // MARK: Tabs

    /// spec-example: paged-layout / tab in an aligned line
    @Test("text after a tab ends at the right edge of a right-aligned line, and no ink passes it",
          arguments: [NSTextAlignment.right, .center])
    func tabInAlignedLine(alignment: NSTextAlignment) throws {
        let layout = layout("aaaa\tcd", size: 12) { $0.alignment = alignment }
        let first = rect(0, layout)
        let last = rect(6, layout)
        if alignment == .right {
            #expect(isNear(last.maxX, right, tolerance: 0.5), "d ends at \(last.maxX)")
        } else {
            #expect(isNear((first.minX + last.maxX) / 2, (left + right) / 2, tolerance: 0.5), "\(first) \(last)")
        }
        let ink = try #require(PageBitmap(drawing: 0, of: layout).inkRangeX(scale: 2))
        #expect(ink.upperBound <= last.maxX + 0.5, "ink ends at \(ink.upperBound), d at \(last.maxX)")
        #expect(ink.upperBound >= last.maxX - 3)
    }

    /// spec-example: paged-layout / right, center and decimal tab stops
    @Test("a paragraph's own right, center and decimal tab stops place the text after them")
    func customTabStops() throws {
        let layout = layout("a\tbcd\tefg\t12.5", size: 12) { style in
            style.firstLineHeadIndent = 20
            style.tabStops = [
                NSTextTab(textAlignment: .right, location: 150),
                NSTextTab(textAlignment: .center, location: 250),
                NSTextTab(type: .decimalTabStopType, location: 330),
            ]
        }
        #expect(isNear(rect(4, layout).maxX, left + 150), "bcd ends at \(rect(4, layout).maxX)")
        let middle = (rect(6, layout).minX + rect(8, layout).maxX) / 2
        #expect(isNear(middle, left + 250), "efg is centered on \(middle)")
        #expect(isNear(rect(12, layout).minX, left + 330), "the point is at \(rect(12, layout).minX)")
        #expect(failedRoundTrips(layout) == [])
    }

    /// spec-example: paged-layout / underline across a tab
    @Test("an underline runs through a tab, also in a right-to-left paragraph")
    func underlineAcrossTab() throws {
        for (string, direction) in [("ab\tcd", NSWritingDirection.leftToRight), ("אב\tגד", .rightToLeft)] {
            let style = NSMutableParagraphStyle()
            style.baseWritingDirection = direction
            style.tabStops = [NSTextTab(textAlignment: .right, location: 200)]
            let text = NSAttributedString(string: string, attributes: [
                .font: NSFont.systemFont(ofSize: 14), .paragraphStyle: style,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ])
            let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)
            let tab = rect(2, layout)
            #expect(tab.width > 20, "tab of \(string) at \(tab)")
            let bitmap = PageBitmap(drawing: 0, of: layout)
            let columns = Int((tab.minX * 2).rounded(.up))..<Int((tab.maxX * 2).rounded(.down))
            #expect(columns.allSatisfy(bitmap.hasInk(inColumn:)), "gap in the underline of \(string)")
        }
    }

    // MARK: Direction

    /// spec-example: paged-layout / second line that starts with Hebrew
    @Test("a wrapped line keeps the base direction of its paragraph when it starts with the other direction")
    func leftToRightParagraphSecondLine() throws {
        let words = Array(repeating: "layout", count: 10).joined(separator: " ") + " שלום עולם שלום עולם tail"
        let wrapped = layout(words, size: 14)
        let start = (words as NSString).range(of: "tail").location
        let lineTop = rect(start, wrapped).minY
        #expect(lineTop > 80, "the paragraph does not wrap")
        let phrase = (words as NSString).range(of: "שלום").location
        #expect(rect(phrase, wrapped).minY == lineTop && rect(phrase - 2, wrapped).minY < lineTop, "the second line does not start with Hebrew")
        let before = (0..<start).filter { rect($0, wrapped).minY == lineTop && rect($0, wrapped).width > 0 }
        #expect(!before.isEmpty)
        for index in before {
            #expect(rect(index, wrapped).midX < rect(start, wrapped).minX, "character \(index)")
        }
        #expect(failedRoundTrips(wrapped) == [])
    }

    /// spec-example: paged-layout / Latin line of a Hebrew paragraph
    @Test("a Latin-only line of a right-to-left paragraph ends, on its left, with its full stop")
    func rightToLeftParagraphLatinLine() throws {
        // Enough Hebrew to fill the first line, so that the Latin words wrap to the second.
        let string = Array(repeating: "שלום", count: 13).joined(separator: " ") + " hello wonderful world."
        let layout = layout(string, size: 14)
        let latin = (string as NSString).range(of: "hello")
        let h = rect(latin.location, layout), stop = rect(layout.text.length - 1, layout)
        #expect(h.minY > 80 && h.minY == stop.minY, "the Latin words are not a line of their own")
        #expect(rect(latin.location - 2, layout).minY < h.minY)
        #expect(stop.maxX <= h.minX + 0.01, "the full stop at \(stop), h at \(h)")
        #expect(isNear(stop.minX, left), "the full stop at \(stop)")

        // The drawing agrees: the leftmost ink of the second line belongs to the full stop.
        let line = PageBitmap(drawing: 0, of: layout).inkRangeX(scale: 2, rows: stop.minY...stop.maxY)
        let ink = try #require(line)
        #expect(stop.minX - 0.5 <= ink.lowerBound && ink.lowerBound <= stop.maxX, "ink from \(ink.lowerBound), the full stop at \(stop)")
    }

    /// spec-example: paged-layout / sentence with a Hebrew phrase
    @Test("every character of a mixed-direction line leads back to itself")
    func mixedDirectionRoundTrip() throws {
        let layout = layout("hello שלום עולם world (1) end.", size: 14)
        #expect(failedRoundTrips(layout) == [])
        // The rectangles tile the line: none overlaps another.
        let rects = (0..<layout.text.length).map { rect($0, layout) }.sorted { $0.minX < $1.minX }
        for (a, b) in zip(rects, rects.dropFirst()) {
            #expect(a.maxX <= b.minX + 0.01, "\(a) overlaps \(b)")
        }
    }

    /// spec-example: paged-layout / link that ends inside a right-to-left phrase
    @Test("link rectangles and strikethrough cover the characters of the range, no others")
    func linkAndStrikethroughAcrossDirections() throws {
        let string = "ab שלום עולם cd"
        // ab, the space and the first Hebrew word: visually two pieces.
        let range = NSRange(location: 0, length: 7)
        let plain = NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: 20)])

        let linked = NSMutableAttributedString(attributedString: plain)
        linked.addAttribute(.link, value: URL(string: "https://example.com/doc")!, range: range)
        let linkLayout = TextKit1PagedLayout(text: linked, pageSetup: .a4)
        let document = try #require(PDFDocument(data: try PDFWriter.data(for: linkLayout)))
        let annotations = document.page(at: 0)?.annotations.filter { $0.type == "Link" }.map(\.bounds) ?? []
        #expect(annotations.count == 2, "\(annotations)")
        for index in 0..<plain.length where (string as NSString).character(at: index) != 0x20 {
            let x = rect(index, linkLayout).midX
            let covered = annotations.contains { $0.minX <= x && x <= $0.maxX }
            #expect(covered == NSLocationInRange(index, range), "character \(index)")
        }

        let struck = NSMutableAttributedString(attributedString: plain)
        struck.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        let struckLayout = TextKit1PagedLayout(text: struck, pageSetup: .a4)
        let before = PageBitmap(drawing: 0, of: laidOut(plain)), after = PageBitmap(drawing: 0, of: struckLayout)
        let changed = Set((0..<before.width).filter { before.column($0) != after.column($0) })
        for index in 0..<plain.length {
            let box = rect(index, struckLayout)
            let columns = Int((box.minX * 2).rounded(.up)) + 1..<Int((box.maxX * 2).rounded(.down)) - 1
            let hits = columns.filter(changed.contains).count
            if NSLocationInRange(index, range) {
                #expect(hits > 0, "character \(index) is not struck")
            } else {
                #expect(hits == 0, "character \(index) is struck")
            }
        }
    }

    /// spec-example: paged-layout / background of a range
    @Test("the background color covers the rectangles of its characters, and nothing else", arguments: [
        ("ab cdef gh", NSRange(location: 3, length: 4), NSTextAlignment.natural),
        ("ab שלום עולם cd", NSRange(location: 0, length: 7), .natural),
        ("aaaa\tcdef", NSRange(location: 5, length: 4), .right),
        (Array(repeating: "layout", count: 30).joined(separator: " "), NSRange(location: 70, length: 12), .justified),
    ])
    func background(string: String, range: NSRange, alignment: NSTextAlignment) throws {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.minimumLineHeight = 22
        let text = NSMutableAttributedString(string: string, attributes: [
            .font: NSFont.systemFont(ofSize: 14), .paragraphStyle: style, .foregroundColor: NSColor.clear,
        ])
        text.addAttribute(.backgroundColor, value: NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1), range: range)
        let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)
        let bitmap = PageBitmap(drawing: 0, of: layout)

        let painted = Set((0..<bitmap.width).filter(bitmap.hasInk(inColumn:)))
        for index in 0..<text.length {
            let box = rect(index, layout)
            let columns = Int((box.minX * 2).rounded(.up)) + 1..<max(Int((box.maxX * 2).rounded(.down)) - 1, Int((box.minX * 2).rounded(.up)) + 1)
            // Lines above and below share columns in the wrapped paragraph.
            guard alignment != .justified || NSLocationInRange(index, range) else { continue }
            #expect(columns.allSatisfy { painted.contains($0) == NSLocationInRange(index, range) }, "character \(index) at \(box)")
        }
        let first = rect(range.location, layout), last = rect(NSMaxRange(range) - 1, layout)
        let rows = try #require(bitmap.inkRangeY(scale: 2))
        #expect(isNear(rows.lowerBound, first.minY, tolerance: 0.6), "from \(rows.lowerBound), the line from \(first.minY)")
        #expect(isNear(rows.upperBound, last.maxY, tolerance: 0.6), "to \(rows.upperBound), the line to \(last.maxY)")
    }

    private func laidOut(_ text: NSAttributedString) -> TextKit1PagedLayout {
        TextKit1PagedLayout(text: text, pageSetup: .a4)
    }

    // MARK: Justified text

    /// spec-example: paged-layout / justified paragraph
    @Test("a justified paragraph is drawn justified: every line but the last ends at the right edge",
          arguments: ["layout", "排版", "עולם"])
    func justified(word: String) throws {
        let string = Array(repeating: word, count: 120).joined(separator: " ")
        let layout = layout(string) { $0.alignment = .justified }
        let bitmap = PageBitmap(drawing: 0, of: layout)
        var tops: [CGFloat] = []
        for index in 0..<layout.text.length {
            let top = rect(index, layout).minY
            if tops.last != top { tops.append(top) }
        }
        #expect(tops.count >= 3)
        for (top, next) in zip(tops, tops.dropFirst()) {
            let ink = try #require(bitmap.inkRangeX(scale: 2, rows: top...(next - 1)))
            #expect(isNear(ink.upperBound, right, tolerance: 1.5), "line at \(top) ends at \(ink.upperBound)")
            #expect(isNear(ink.lowerBound, left, tolerance: 1.5), "line at \(top) starts at \(ink.lowerBound)")
        }
        #expect(failedRoundTrips(layout) == [])
    }

    /// spec-example: paged-layout / common ideographs in justified text and beside a moved tab
    @Test("justified lines and lines cut at their tabs keep plain Han characters in the text layer")
    func textLayerOfPlacedLines() throws {
        // Every one of these has a Kangxi radical that looks the same.
        let han = "一文用生力人大小山日月水火土金木"
        let justified = layout(String(repeating: han, count: 6)) { $0.alignment = .justified }
        let tabbed = layout("一文\t用生\t力人\n", size: 12) { style in
            style.headIndent = 20
            style.firstLineHeadIndent = 20
            style.tabStops = [NSTextTab(textAlignment: .right, location: 150), NSTextTab(textAlignment: .center, location: 250)]
        }
        for layout in [justified, tabbed] {
            let document = try #require(PDFDocument(data: try PDFWriter.data(for: layout)))
            let extracted = (document.page(at: 0)?.string ?? "").filter { !$0.isWhitespace }
            #expect(extracted == layout.text.string.filter { !$0.isWhitespace })
        }
    }

    // MARK: Properties

    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// spec-example: paged-layout / generated paragraphs
    @Test("generated paragraphs: every rectangle leads back to its character, all ink is inside the content area")
    func generatedParagraphs() throws {
        let setup = PageSetup(paperSize: CGSize(width: 300, height: 260), margins: PageMargins(all: 30))
        let latin = ["word", "layout", "fine", "end.", "(x)", "3.14", "A-B", "e\u{301}t"]
        let hebrew = ["שלום", "עולם", "ספר", "(אב)"]
        let han = ["文字", "排版，", "一二三", "頁。", "👩‍👩‍👧"]
        let arabic = ["السلام", "عليكم"]
        let pools = [latin, hebrew, latin + hebrew, hebrew + latin + han, latin + han, latin + arabic]
        let alignments: [NSTextAlignment] = [.natural, .left, .center, .right, .justified]
        var generator = SeededGenerator(state: 305)

        for sample in 0..<120 {
            let pool = pools[sample % pools.count]
            let style = NSMutableParagraphStyle()
            style.alignment = alignments[sample % alignments.count]
            style.baseWritingDirection = [.natural, .leftToRight, .rightToLeft].randomElement(using: &generator)!
            if Bool.random(using: &generator) {
                style.firstLineHeadIndent = CGFloat(Int.random(in: 0...30, using: &generator))
                style.headIndent = CGFloat(Int.random(in: 0...30, using: &generator))
            }
            let tabs = sample % 3 == 0
            if tabs, Bool.random(using: &generator) {
                style.tabStops = [
                    NSTextTab(textAlignment: .right, location: 90), NSTextTab(textAlignment: .center, location: 150),
                ]
            }
            var string = ""
            for _ in 0..<Int.random(in: 1...40, using: &generator) {
                string += pool.randomElement(using: &generator)!
                switch Int.random(in: 0..<20, using: &generator) {
                case 0..<4 where tabs: string += "\t"
                case 4: string += "\u{2028}"
                case 5: string += "  "
                default: string += " "
                }
            }
            let layout = TextKit1PagedLayout(
                text: NSAttributedString(string: string, attributes: [
                    .font: NSFont.systemFont(ofSize: 11), .paragraphStyle: style,
                ]),
                pageSetup: setup
            )
            let context = "sample \(sample): \(string.debugDescription), alignment \(style.alignment.rawValue), direction \(style.baseWritingDirection.rawValue)"
            #expect(failedRoundTrips(layout) == [], "\(context)")
            for index in 0..<layout.text.length {
                let box = try #require(layout.position(ofCharacterAt: index)).rect
                #expect(box.minX >= 30 - 0.5 && box.maxX <= 270 + 0.5, "character \(index) at \(box) of \(context)")
            }
            for page in 0..<layout.pageCount {
                guard let ink = PageBitmap(drawing: page, of: layout).inkRangeX(scale: 2) else { continue }
                #expect(ink.lowerBound >= 30 - 0.5 && ink.upperBound <= 270 + 0.5, "ink \(ink) of \(context)")
            }
        }
    }
}
