import AppKit
import CoreGraphics
import Testing
import PagedLayout

@MainActor
struct PagedLayoutTests {

    // MARK: Page setup

    /// spec-example: paged-layout / A4 values in points
    @Test("A4 is 210 × 297 mm with 72 pt margins")
    func a4Values() {
        let a4 = PageSetup.a4
        #expect(isNear(a4.paperSize.width, 595.2756, tolerance: 0.001))
        #expect(isNear(a4.paperSize.height, 841.8898, tolerance: 0.001))
        #expect(a4.margins == PageMargins(all: 72))
        #expect(isNear(a4.contentSize.width, 451.2756, tolerance: 0.001))
        #expect(isNear(a4.contentSize.height, 697.8898, tolerance: 0.001))
    }

    // MARK: Pagination into pages

    /// spec-example: paged-layout / twelve one-line paragraphs on ten-line pages
    @Test("twelve one-line paragraphs fill two ten-line pages")
    func twelveParagraphs() throws {
        let text = Sample.twelveParagraphs
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        #expect(layout.pageCount == 2)
        let first = try #require(layout.characterRange(onPage: 0))
        let second = try #require(layout.characterRange(onPage: 1))
        // Page 0 holds 行1 … 行10, page 1 holds 行11 and 行12.
        #expect(first == 0..<text.index(of: "行11"))
        #expect(second == text.index(of: "行11")..<text.length)
        #expect(layout.characterRange(onPage: 2) == nil)
        #expect(layout.overflowPages.isEmpty)
    }

    /// spec-example: paged-layout / empty attributed string
    @Test("an empty text gives one empty page")
    func emptyText() {
        let layout = TextKit1PagedLayout(text: NSAttributedString(), pageSetup: .a4)
        #expect(layout.pageCount == 1)
        #expect(layout.characterRange(onPage: 0) == 0..<0)
        #expect(layout.overflowPages.isEmpty)
    }

    // MARK: Keep-with-next paragraphs

    private func headingAfterNineLines(marked: Bool) -> NSMutableAttributedString {
        let paragraphs = (1...9).map { "行\($0)" } + ["標題", "內文"]
        return Sample.fixedLines(paragraphs, marked: marked ? [9] : [])
    }

    /// Beyond the spec examples: a marked paragraph long enough to wrap. Its first line
    /// fits at the foot of the page and its second does not; left alone, the heading
    /// would start on one page and what it introduces would be on the next.
    @Test("a keep-with-next paragraph that would be cut by the page end moves as a whole")
    func wrappedMarkedParagraph() throws {
        let text = Sample.fixedLines((1...9).map { "行\($0)" })
        var marked = Sample.fixedLineAttributes()
        marked[PagedLayoutAttribute.keepWithNext] = true
        text.append(NSAttributedString(string: "\n" + String(repeating: "標題很長", count: 8) + "\n", attributes: marked))
        text.append(NSAttributedString(string: "內文", attributes: Sample.fixedLineAttributes()))
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        let headingStart = text.index(of: "標題很長")
        let first = try #require(layout.position(ofCharacterAt: headingStart))
        let last = try #require(layout.position(ofCharacterAt: text.index(of: "內文") - 2))
        #expect(first.rect.minY < last.rect.minY, "the heading does not wrap, so the test checks nothing")
        #expect(first.page == 1)
        #expect(last.page == 1)
        #expect(layout.position(ofCharacterAt: text.index(of: "內文"))?.page == 1)
        #expect(layout.characterRange(onPage: 0) == 0..<headingStart)
        #expect(layout.overflowPages.isEmpty)
    }

    /// spec-example: paged-layout / marked paragraph on the tenth line
    @Test("a keep-with-next paragraph on the last line moves to the next page")
    func markedParagraphOnTenthLine() throws {
        let text = headingAfterNineLines(marked: true)
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        // Page 0 holds 行1 … 行9 only.
        #expect(layout.characterRange(onPage: 0) == 0..<text.index(of: "標題"))
        let heading = try #require(layout.position(ofCharacterAt: text.index(of: "標題")))
        let body = try #require(layout.position(ofCharacterAt: text.index(of: "內文")))
        #expect(heading.page == 1)
        #expect(body.page == 1)
        #expect(heading.rect.minY < body.rect.minY)
    }

    /// spec-example: paged-layout / same text without the attribute
    @Test("without the attribute the paragraph stays on the last line")
    func sameTextWithoutAttribute() throws {
        let text = headingAfterNineLines(marked: false)
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        let heading = try #require(layout.position(ofCharacterAt: text.index(of: "標題")))
        let body = try #require(layout.position(ofCharacterAt: text.index(of: "內文")))
        #expect(heading.page == 0)
        #expect(body.page == 1)
    }

    /// spec-example: paged-layout / ten marked paragraphs fill a page
    @Test("a run that starts at the top of a page is not moved")
    func tenMarkedParagraphs() throws {
        let paragraphs = (1...10).map { "標\($0)" } + ["內文"]
        let text = Sample.fixedLines(paragraphs, marked: Set(0..<10))
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        #expect(layout.pageCount == 2)
        #expect(layout.characterRange(onPage: 0) == 0..<text.index(of: "內文"))
        let body = try #require(layout.position(ofCharacterAt: text.index(of: "內文")))
        #expect(body.page == 1)
    }

    // MARK: Table cells are not split

    /// spec-example: paged-layout / three-line row after eight lines
    @Test("a row that does not fit in the rest of the page moves as a whole")
    func threeLineRowAfterEightLines() throws {
        let text = Sample.fixedLines((1...8).map { "行\($0)" } + [""])
        text.append(Sample.table(rows: [[["甲一", "甲二", "甲三"], ["乙一", "乙二", "乙三"]]]))
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        // Page 0 holds 行1 … 行8 only.
        #expect(layout.characterRange(onPage: 0) == 0..<text.index(of: "甲一"))
        for index in text.index(of: "甲一")..<text.length {
            let position = try #require(layout.position(ofCharacterAt: index))
            #expect(position.page == 1, "character \(index) is on page \(position.page)")
        }
        #expect(layout.overflowPages.isEmpty)
    }

    /// spec-example: paged-layout / row whose padding does not fit
    @Test("a row whose lines fit but whose padding and border do not moves as a whole", arguments: [8, 9])
    func rowWithFrameAfterLines(lines: Int) throws {
        let text = Sample.fixedLines((1...lines).map { "行\($0)" } + [""])
        let table = Sample.table(rows: [[["甲"], ["乙"]]])
        table.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: table.length)) { value, _, _ in
            for block in (value as? NSParagraphStyle)?.textBlocks ?? [] {
                block.setWidth(4, type: .absoluteValueType, for: .padding)
                block.setWidth(0.5, type: .absoluteValueType, for: .border)
                block.setBorderColor(.black)
            }
        }
        text.append(table)
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        // The row needs 16 pt and 5 pt on each side; 37 pt are left after eight lines, 21
        // after nine.
        let page = lines == 8 ? 0 : 1
        #expect(layout.position(ofCharacterAt: text.index(of: "甲"))?.page == page)
        #expect(layout.position(ofCharacterAt: text.index(of: "乙"))?.page == page)
        #expect(layout.overflowPages.isEmpty)
        for page in 0..<layout.pageCount {
            let ink = try #require(PageBitmap(drawing: page, of: layout).inkRangeY(scale: 2))
            #expect(ink.upperBound <= 185.5, "ink down to \(ink.upperBound) on page \(page)")
        }
    }

    // MARK: Oversized content is reported

    /// spec-example: paged-layout / long cell beside a short cell
    @Test("a row with several cells that is taller than the page is reported and layout ends")
    func longCellBesideShortCell() throws {
        let text = Sample.table(rows: [[[String(repeating: "長", count: 150)], ["短"]]])
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        for index in 0..<text.length {
            #expect(layout.position(ofCharacterAt: index) != nil, "character \(index) has no page")
        }
        #expect(layout.overflowPages == [0])
    }

    /// Beyond the spec examples: a first row that TextKit itself cuts. Every page that
    /// holds a part of the row is reported.
    @Test("a row with several cells that is spread over pages is reported on each of them")
    func rowSpreadOverPages() throws {
        let long = String(repeating: "長", count: 400)
        let text = Sample.table(rows: [[[String(repeating: "首", count: 60)], [long], ["尾"]], [["甲"], ["乙"], ["丙"]]])
        // Ten lines fill the page exactly, so that no line hangs over its bottom.
        let setup = PageSetup(paperSize: CGSize(width: 200, height: 200), margins: PageMargins(all: 20))
        let layout = TextKit1PagedLayout(text: text, pageSetup: setup)
        let last = try #require(layout.position(ofCharacterAt: text.index(of: "尾"))).page
        #expect(last > 0)
        #expect(layout.overflowPages == Array(0...last), "尾 is on page \(last)")
    }

    /// spec-example: paged-layout / fifteen-line cell in a one-column table
    @Test("a single cell taller than the page continues on the next page")
    func fifteenLineSingleCell() throws {
        let text = Sample.table(rows: [[(1...15).map { "列\($0)" }]])
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        #expect(layout.pageCount == 2)
        // Page 0 holds 列1 … 列10, page 1 holds 列11 … 列15.
        #expect(layout.characterRange(onPage: 0) == 0..<text.index(of: "列11"))
        #expect(layout.characterRange(onPage: 1) == text.index(of: "列11")..<text.length)
        #expect(layout.overflowPages.isEmpty)
    }

    /// spec-example: paged-layout / fifteen-line cell after a paragraph
    @Test("a single cell taller than the page is reported when it does not start the text")
    func fifteenLineCellAfterParagraph() throws {
        let text = Sample.fixedLines(["前", ""])
        text.append(Sample.table(rows: [[(1...15).map { "列\($0)" }]]))
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        #expect(layout.position(ofCharacterAt: text.index(of: "列1"))?.page == 1)
        #expect(layout.position(ofCharacterAt: text.index(of: "列15"))?.page == 1)
        #expect(layout.overflowPages == [1])
    }

    /// spec-example: paged-layout / first line taller than the page
    @Test("a first line that fits no page takes one page, and the lines after it are paginated", arguments: [true, false])
    func firstLineTallerThanPage(inBlock: Bool) throws {
        let text = NSMutableAttributedString()
        if inBlock {
            // A block with 300 pt of space above its line: TextKit places nothing at all
            // in a container of the content height.
            let block = NSTextBlock()
            block.setValue(100, type: .percentageValueType, for: .width)
            block.setWidth(300, type: .absoluteValueType, for: .padding, edge: .minY)
            text.append(NSAttributedString(string: "甲\n", attributes: Sample.fixedLineAttributes(blocks: [block])))
        } else {
            text.append(NSAttributedString(string: "甲\n", attributes: [.font: NSFont.systemFont(ofSize: 300)]))
        }
        text.append(Sample.twelveParagraphs)
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        #expect(layout.pageCount == 3)
        #expect(layout.characterRange(onPage: 0) == 0..<2)
        #expect(layout.characterRange(onPage: 1) == 2..<text.index(of: "行11"))
        #expect(layout.overflowPages == [0])
    }

    /// spec-example: paged-layout / image that TextKit squeezes into the rest of the page
    @Test("a table row with an image that does not fit below the rows above it moves to the next page")
    func imageRowMovesToNextPage() throws {
        let text = Sample.table(rows: [[["甲"], ["乙"]], [["圖"], ["丙"]]])
        let attachment = NSTextAttachment()
        attachment.image = NSImage(size: NSSize(width: 40, height: 155))
        attachment.bounds = CGRect(x: 0, y: 0, width: 40, height: 155)
        let index = text.index(of: "圖")
        let style = try #require(text.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle)
        let free = try #require(style.mutableCopy() as? NSMutableParagraphStyle)
        free.maximumLineHeight = 0
        text.replaceCharacters(in: NSRange(location: index, length: 1), with: NSAttributedString(attachment: attachment))
        text.addAttribute(.paragraphStyle, value: free, range: NSRange(location: index, length: 2))
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        // The row above takes 16 of the 165 pt.
        let image = try #require(layout.position(ofCharacterAt: index))
        #expect(image.page == 1)
        #expect(image.rect.height >= 155)
        #expect(layout.position(ofCharacterAt: text.index(of: "丙"))?.page == 1)
        #expect(layout.overflowPages.isEmpty)
    }

    /// spec-example: paged-layout / margins larger than the paper
    @Test("margins larger than the paper still end with every character placed")
    func marginsLargerThanPaper() {
        let setup = PageSetup(paperSize: CGSize(width: 100, height: 100), margins: PageMargins(all: 80))
        let text = Sample.fixedLines(["甲", "乙"])
        let layout = TextKit1PagedLayout(text: text, pageSetup: setup)

        #expect(setup.contentSize == .zero)
        #expect(layout.pageCount >= 1)
        for index in 0..<text.length {
            #expect(layout.position(ofCharacterAt: index) != nil)
        }
    }

    // MARK: Position of a character

    /// spec-example: paged-layout / positions in the twelve-paragraph text
    @Test("positions are in page space and nothing is returned out of range")
    func positionsInTwelveParagraphs() throws {
        let text = Sample.twelveParagraphs
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        let first = try #require(layout.position(ofCharacterAt: 0))
        #expect(first.page == 0)
        #expect(isNear(first.rect.minX, 20))
        #expect(isNear(first.rect.minY, 20))
        #expect(isNear(first.rect.height, 16))

        let second = try #require(layout.position(ofCharacterAt: text.index(of: "行2")))
        #expect(second.page == 0)
        #expect(isNear(second.rect.minX, 20))
        #expect(isNear(second.rect.minY, 36))

        let eleventh = try #require(layout.position(ofCharacterAt: text.index(of: "行11")))
        #expect(eleventh.page == 1)
        #expect(isNear(eleventh.rect.minX, 20))
        #expect(isNear(eleventh.rect.minY, 20))

        #expect(layout.position(ofCharacterAt: -1) == nil)
        #expect(layout.position(ofCharacterAt: text.length) == nil)
    }

    // MARK: Character at a point

    /// spec-example: paged-layout / mixed CJK and Latin line
    @Test("the center of a character's rectangle leads back to the character")
    func roundTripOverMixedLine() throws {
        let font = try #require(NSFont(name: "PingFangTC-Regular", size: 14))
        let string = "一文用 abc 生力"
        let text = NSAttributedString(string: string, attributes: [.font: font])
        let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)

        for (index, unit) in Array(string.utf16).enumerated() where unit != 0x20 {
            let position = try #require(layout.position(ofCharacterAt: index))
            let center = CGPoint(x: position.rect.midX, y: position.rect.midY)
            #expect(layout.characterIndex(at: center, onPage: position.page) == index)
        }
    }

    /// spec-example: paged-layout / points off the text
    @Test("a point on no line resolves inside the page, an unknown page to nothing")
    func pointsOffTheText() throws {
        let layout = TextKit1PagedLayout(text: Sample.twelveParagraphs, pageSetup: Sample.smallPage)
        let range = try #require(layout.characterRange(onPage: 0))

        let inMargin = try #require(layout.characterIndex(at: CGPoint(x: 100, y: 199), onPage: 0))
        #expect(range.contains(inMargin))
        #expect(layout.characterIndex(at: CGPoint(x: 100, y: 30), onPage: 7) == nil)
    }

    // MARK: Page drawing

    /// spec-example: paged-layout / same page drawn twice
    @Test("drawing a page twice gives identical bitmaps with ink")
    func samePageDrawnTwice() {
        let layout = TextKit1PagedLayout(text: Sample.twelveParagraphs, pageSetup: Sample.smallPage)
        let first = PageBitmap(drawing: 0, of: layout)
        let second = PageBitmap(drawing: 0, of: layout)

        #expect(first.width == 400)
        #expect(first.height == 410)
        #expect(first == second)
        #expect(first.hasInk)
    }

    /// spec-example: paged-layout / page 5 of a two-page layout
    @Test("a page number outside the layout draws nothing")
    func pageOutOfRangeDrawsNothing() {
        let layout = TextKit1PagedLayout(text: Sample.twelveParagraphs, pageSetup: Sample.smallPage)
        #expect(!PageBitmap(drawing: 5, of: layout).hasInk)
        #expect(!PageBitmap(drawing: -1, of: layout).hasInk)
    }

    /// spec-example: paged-layout / long Latin and CJK paragraphs
    @Test("drawn lines stay inside the content width")
    func linesStayInsideContentWidth() throws {
        let font = try #require(NSFont(name: "PingFangTC-Regular", size: 10))
        let latin = Array(repeating: "layout", count: 40).joined(separator: " ")
        let cjk = String(repeating: "文", count: 200)
        let text = NSAttributedString(string: latin + "\n" + cjk, attributes: [.font: font])
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)

        #expect(layout.pageCount > 1)
        for page in 0..<layout.pageCount {
            let bitmap = PageBitmap(drawing: page, of: layout)
            #expect(bitmap.hasInk)
            // The content area ends at 180 pt; 0.5 pt beyond it is pixel 361 at scale 2.
            #expect((bitmap.maxInkX ?? 0) <= 361, "page \(page) has ink at x \(bitmap.maxInkX ?? -1)")
        }
    }

    // MARK: Supported attributes

    private func bitmapOfSample(adding extra: [NSAttributedString.Key: Any]) throws -> PageBitmap {
        let font = try #require(NSFont(name: "PingFangTC-Regular", size: 14))
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        attributes.merge(extra) { _, new in new }
        let text = NSAttributedString(string: "測試", attributes: attributes)
        return PageBitmap(drawing: 0, of: TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage))
    }

    /// spec-example: paged-layout / one attribute at a time
    @Test("each supported drawing attribute changes the bitmap, an unsupported one does not")
    func oneAttributeAtATime() throws {
        let plain = try bitmapOfSample(adding: [:])
        #expect(plain.hasInk)

        let strikethrough = try bitmapOfSample(adding: [.strikethroughStyle: NSUnderlineStyle.single.rawValue])
        #expect(strikethrough != plain)

        let underline = try bitmapOfSample(adding: [.underlineStyle: NSUnderlineStyle.single.rawValue])
        #expect(underline != plain)

        let yellow = NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1)
        let background = try bitmapOfSample(adding: [.backgroundColor: yellow])
        #expect(background != plain)
        #expect(background.pixelCount(red: 255, green: 255, blue: 0) > 0)

        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let foreground = try bitmapOfSample(adding: [.foregroundColor: red])
        #expect(foreground != plain)

        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 3, height: -3)
        shadow.shadowBlurRadius = 2
        shadow.shadowColor = .black
        let shadowed = try bitmapOfSample(adding: [.shadow: shadow])
        #expect(shadowed == plain, "shadow: \(shadowed.difference(from: plain))")

        // Beyond the example table: attributes outside the closed list that TextKit and
        // CoreText would both honor must not reach layout or drawing either.
        let kerned = try bitmapOfSample(adding: [.kern: 6])
        #expect(kerned == plain, "kern: \(kerned.difference(from: plain))")
        let raised = try bitmapOfSample(adding: [.baselineOffset: 5])
        #expect(raised == plain, "baseline offset: \(raised.difference(from: plain))")
    }

    /// spec-example: paged-layout / red square attachment
    @Test("an attachment's image is drawn where the layout reserved space")
    func redSquareAttachment() throws {
        let side = 20
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            pixels[offset] = 255
            pixels[offset + 3] = 255
        }
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let image = try #require(CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
        let attachment = NSTextAttachment()
        attachment.image = NSImage(cgImage: image, size: NSSize(width: side, height: side))
        attachment.bounds = CGRect(x: 0, y: 0, width: side, height: side)

        let text = NSAttributedString(attachment: attachment)
        let layout = TextKit1PagedLayout(text: text, pageSetup: Sample.smallPage)
        let bitmap = PageBitmap(drawing: 0, of: layout)

        #expect(bitmap.pixelCount(red: 255, green: 0, blue: 0) >= 1500)
    }
}
