import AppKit
import CoreGraphics
import CoreText

/// Paginates with TextKit 1: one text container per page.
///
/// TextKit decides where lines break, the rectangle of each line fragment, where its text
/// starts and ends, and which page it is on. The drawing of a line and the positions of
/// its characters both come from the CoreText lines of `LaidOutLine`, so a query and the
/// drawing cannot disagree.
///
/// The whole text is laid out when the initializer returns. An instance is not safe to
/// use from several threads at once.
public final class TextKit1PagedLayout: PagedLayout {
    public let pageSetup: PageSetup
    public let text: NSAttributedString
    public private(set) var overflowPages: [Int] = []

    /// The characters of `text`. Everything reads them from here: `storage.string` can be a
    /// copy of the whole text each time it is asked for, and every line keeps its string.
    let string: NSString
    let storage: NSTextStorage
    let layoutManager: NSLayoutManager
    private(set) var pages: [Page] = []
    private var lineCache: [Int: [LaidOutLine]] = [:]
    /// The typesetter of the paragraph whose lines were built last (see `LineBuilder.swift`).
    var lastTypesetter: ParagraphTypesetter?

    /// One laid-out page.
    struct Page {
        let container: NSTextContainer
        let glyphRange: NSRange
        let characterRange: Range<Int>
    }

    /// A page tall enough for any content; used only when TextKit places nothing on a
    /// page of the requested height.
    private static let unboundedHeight: CGFloat = 10_000_000

    public init(text: NSAttributedString, pageSetup: PageSetup) {
        // An immutable copy: the caller may hand in a mutable string and change it later,
        // and queries, drawing and the PDF writer must all see the text that was laid out.
        self.text = NSAttributedString(attributedString: text)
        string = self.text.string as NSString
        self.pageSetup = pageSetup
        storage = NSTextStorage(attributedString: Self.keepingSupportedAttributes(of: self.text))
        layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        layOut()
    }

    /// The attributes TextKit and CoreText get to see. Every other attribute is dropped
    /// before layout, so it can affect neither the line breaking nor the drawing of the
    /// glyphs. The background color is honored too, but painted from `text`
    /// (see `drawBackgrounds`).
    private static let storedAttributes: Set<NSAttributedString.Key> = [
        .font, .foregroundColor, .underlineStyle, .strikethroughStyle,
        .link, .paragraphStyle, .attachment,
        PagedLayoutAttribute.keepWithNext, PagedLayoutAttribute.paragraphDecoration,
        PagedLayoutAttribute.imageOrientation,
    ]

    private static func keepingSupportedAttributes(of text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text.string)
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            result.setAttributes(attributes.filter { storedAttributes.contains($0.key) }, range: range)
        }
        return result
    }

    public var pageCount: Int { pages.count }

    public func characterRange(onPage page: Int) -> Range<Int>? {
        pages.indices.contains(page) ? pages[page].characterRange : nil
    }

    // MARK: - Layout

    /// The size of every text container: the content size, never below one point so
    /// that a page setup whose margins exceed the paper still lays out.
    var containerSize: CGSize {
        let content = pageSetup.contentSize
        return CGSize(width: max(content.width, 1), height: max(content.height, 1))
    }

    private func makeContainer() -> NSTextContainer {
        let container = NSTextContainer(size: containerSize)
        container.lineFragmentPadding = 0
        return container
    }

    private func layOut() {
        guard storage.length > 0 else {
            let container = makeContainer()
            layoutManager.addTextContainer(container)
            pages = [Page(container: container, glyphRange: NSRange(location: 0, length: 0), characterRange: 0..<0)]
            return
        }

        let glyphCount = layoutManager.numberOfGlyphs
        var placed = 0
        while placed < glyphCount {
            let container = makeContainer()
            layoutManager.addTextContainer(container)
            var glyphs = layoutManager.glyphRange(for: container)
            if glyphs.length == 0 {
                // TextKit places nothing on this page: the first line has more space above
                // it, inside its text block, than the page is high. An unbounded page
                // takes everything; it is then ended after that line (or its table row),
                // so that the rest is paginated. The page is reported below.
                container.size = CGSize(width: containerSize.width, height: Self.unboundedHeight)
                glyphs = layoutManager.glyphRange(for: container)
                if glyphs.length == 0 {
                    glyphs = NSRange(location: placed, length: glyphCount - placed)
                } else if let next = endOfFirstLine(of: glyphs) {
                    glyphs = endPage(container, before: next, glyphs: glyphs) ?? glyphs
                }
            } else {
                glyphs = settlePageEnd(of: container, glyphs: glyphs, glyphCount: glyphCount)
            }
            let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            pages.append(Page(
                container: container,
                glyphRange: glyphs,
                characterRange: characters.location..<NSMaxRange(characters)
            ))
            placed = NSMaxRange(glyphs)
        }

        overflowPages = pages.indices.filter {
            firstOverflowingLine(in: pages[$0].glyphRange) != nil || cutsRowOfSeveralCells(pages[$0])
        }
    }

    /// Whether a page ends inside a table row with several cells. `settlePageEnd` moves
    /// such a row to the next page unless it is taller than a page.
    private func cutsRowOfSeveralCells(_ page: Page) -> Bool {
        let end = page.characterRange.upperBound
        guard end > page.characterRange.lowerBound, end < storage.length,
              let row = tableRow(containing: end - 1) else { return false }
        return row.cellCount > 1 && NSMaxRange(row.range) > end
    }

    /// The character after the first line fragment of a glyph range, or after the table
    /// row that holds it; nil when nothing follows inside the range.
    private func endOfFirstLine(of glyphs: NSRange) -> Int? {
        var line = NSRange()
        layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: &line)
        let characters = layoutManager.characterRange(forGlyphRange: line, actualGlyphRange: nil)
        let end = tableRow(containing: characters.location).map { NSMaxRange($0.range) } ?? NSMaxRange(characters)
        let last = NSMaxRange(layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
        return end > characters.location && end < last ? end : nil
    }

    // MARK: - Page ends

    /// The characters of the first line fragment of a page that does not fit the content
    /// height, or nil when every line fits.
    ///
    /// TextKit 1 lays lines of a text block (a table cell, a code block) out as long as
    /// the top of the line is inside the container, so the last one can hang over the
    /// bottom edge; it squeezes what is left of a table row that is taller than a page
    /// into a line fragment of height zero; and it cuts the fragment of the last line of a
    /// text block to the height that is left, while the line is drawn at its full height.
    /// It does not count the padding and the border below the last line of a block either.
    /// The used rectangle of the container does not show these cases reliably, the line
    /// fragments do.
    private func firstOverflowingLine(in glyphs: NSRange) -> NSRange? {
        let limit = containerSize.height + 0.5
        var result: NSRange?
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, glyphRange, stop in
            let characters = self.layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            guard characters.length > 0,
                  rect.maxY + self.frameBelow(characters) > limit || rect.height <= 0
                    || self.isCut(rect, limit: limit, glyphs: glyphRange, characters: characters) else { return }
            result = characters
            stop.pointee = true
        }
        return result
    }

    /// The height of what is painted below a line because it is the last one of its text
    /// blocks: their padding and borders. TextKit gives a border whole points.
    private func frameBelow(_ characters: NSRange) -> CGFloat {
        let end = NSMaxRange(characters)
        let blocks = textBlocks(at: characters.location)
        guard !blocks.isEmpty else { return 0 }
        if end < storage.length {
            guard Self.isParagraphEnding(string.character(at: end - 1)) else { return 0 }
        }
        let next = end < storage.length ? textBlocks(at: end) : []
        return blocks.filter { block in !next.contains { $0 === block } }.reduce(0) { sum, block in
            sum + block.width(for: .padding, edge: .maxY) + block.width(for: .border, edge: .maxY).rounded(.up)
        }
    }

    private func textBlocks(at index: Int) -> [NSTextBlock] {
        (storage.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle)?.textBlocks ?? []
    }

    /// Whether the last fragment of a page is less high than its line: the baseline, or
    /// what hangs below it, lies outside the fragment.
    private func isCut(_ fragment: CGRect, limit: CGFloat, glyphs: NSRange, characters: NSRange) -> Bool {
        guard fragment.maxY > limit - 1 else { return false }
        let style = storage.attribute(.paragraphStyle, at: characters.location, effectiveRange: nil) as? NSParagraphStyle
        guard let style, !style.textBlocks.isEmpty else { return false }
        var descent: CGFloat = 0
        storage.enumerateAttribute(.font, in: characters) { value, _, _ in
            descent = max(descent, -((value as? NSFont)?.descender ?? 0))
        }
        // A paragraph that limits its line height accepts lines less high than their font.
        if style.maximumLineHeight > 0 { descent = 0 }
        return layoutManager.location(forGlyphAt: glyphs.location).y + descent > fragment.height + 0.5
    }

    /// Corrects where a page ends, then applies the keep-with-next rule.
    ///
    /// Three corrections, each of which ends the page earlier:
    /// - a table row that hangs over the bottom edge, or is cut by the page end, and does
    ///   not start at the top of the page, moves to the next page as a whole;
    /// - a row with a single cell that starts at the top of the page and is taller than
    ///   the page continues on the next page from the first line that does not fit, where
    ///   TextKit can do that: only for a row that starts the text;
    /// - any other line that hangs over the bottom edge moves to the next page.
    /// Any other row that is taller than a page cannot be continued by TextKit; it is left
    /// as it is and reported in `overflowPages`.
    private func settlePageEnd(of container: NSTextContainer, glyphs: NSRange, glyphCount: Int) -> NSRange {
        var glyphs = glyphs
        for _ in 0..<4 {
            guard let breakIndex = correctedPageEnd(glyphs: glyphs),
                  let corrected = endPage(container, before: breakIndex, glyphs: glyphs) else { break }
            glyphs = corrected
        }
        if NSMaxRange(glyphs) < glyphCount {
            glyphs = keepRunWithNextParagraph(in: container, glyphs: glyphs)
        }
        return glyphs
    }

    /// The character before which the page has to end instead, or nil when the page end
    /// TextKit chose stands.
    private func correctedPageEnd(glyphs: NSRange) -> Int? {
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        guard characters.length > 0 else { return nil }
        let pageStart = characters.location

        if let overflowing = firstOverflowingLine(in: glyphs) {
            if let row = tableRow(containing: overflowing.location) {
                if row.range.location > pageStart { return row.range.location }
                if row.cellCount == 1, overflowing.location > pageStart { return overflowing.location }
                return nil
            }
            return overflowing.location > pageStart ? overflowing.location : nil
        }

        // No line hangs over the edge, but the page end cuts a table row in two.
        if NSMaxRange(characters) < storage.length,
           let row = tableRow(containing: NSMaxRange(characters) - 1),
           NSMaxRange(row.range) > NSMaxRange(characters),
           row.range.location > pageStart {
            return row.range.location
        }
        return nil
    }

    /// The table cell block of the paragraph at a character index, if any.
    private func tableBlock(at index: Int) -> NSTextTableBlock? {
        let style = storage.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle
        return style?.textBlocks.lazy.compactMap { $0 as? NSTextTableBlock }.first
    }

    /// The characters of the table row that holds a character, and its number of cells.
    private func tableRow(containing index: Int) -> (range: NSRange, cellCount: Int)? {
        guard let block = tableBlock(at: index) else { return nil }
        func sameRow(_ paragraph: NSRange) -> NSTextTableBlock? {
            guard paragraph.length > 0, let other = tableBlock(at: paragraph.location),
                  other.table === block.table, other.startingRow == block.startingRow else { return nil }
            return other
        }
        var range = string.paragraphRange(for: NSRange(location: index, length: 0))
        var cells: Set<ObjectIdentifier> = [ObjectIdentifier(block)]
        while range.location > 0 {
            let previous = string.paragraphRange(for: NSRange(location: range.location - 1, length: 0))
            guard let cell = sameRow(previous) else { break }
            cells.insert(ObjectIdentifier(cell))
            range = NSUnionRange(previous, range)
        }
        while NSMaxRange(range) < string.length {
            let next = string.paragraphRange(for: NSRange(location: NSMaxRange(range), length: 0))
            guard let cell = sameRow(next) else { break }
            cells.insert(ObjectIdentifier(cell))
            range = NSUnionRange(range, next)
        }
        return (range, cells.count)
    }

    /// Shortens a container so that its page ends just before `character`, which must be
    /// the first character of a line fragment of that page, not at its top.
    ///
    /// The height that makes TextKit end the page there depends on whether the lines
    /// around it are in a text block, so a few heights between the content above and the
    /// line are tried, and one is kept only when the page then ends exactly there.
    /// Returns the glyph range of the shortened page, or nil with the container restored.
    private func endPage(_ container: NSTextContainer, before character: Int, glyphs: NSRange) -> NSRange? {
        let firstGlyph = layoutManager.glyphIndexForCharacter(at: character)
        guard firstGlyph > glyphs.location, firstGlyph < NSMaxRange(glyphs) else { return nil }

        let top = layoutManager.lineFragmentRect(forGlyphAt: firstGlyph, effectiveRange: nil).minY
        var bottomAbove: CGFloat = 0
        let above = NSRange(location: glyphs.location, length: firstGlyph - glyphs.location)
        layoutManager.enumerateLineFragments(forGlyphRange: above) { rect, _, _, _, _ in
            bottomAbove = max(bottomAbove, rect.maxY)
        }

        var heights: [CGFloat] = []
        if bottomAbove < top { heights.append((bottomAbove + top) / 2) }
        heights += [top, top + 0.01, top - 0.01, bottomAbove]

        let original = container.size
        for height in heights where height > 0 {
            container.size = CGSize(width: original.width, height: height)
            let shortened = layoutManager.glyphRange(for: container)
            if shortened.length > 0, NSMaxRange(shortened) == firstGlyph {
                return shortened
            }
        }
        container.size = original
        _ = layoutManager.glyphRange(for: container)
        return nil
    }

    /// Applies the keep-with-next rule to a page that is followed by more text.
    ///
    /// When the page ends with a run of marked paragraphs, and that run does not start
    /// at the top of the page, the container is shortened so that the run moves to the
    /// next page. Returns the glyph range the page holds afterwards.
    private func keepRunWithNextParagraph(in container: NSTextContainer, glyphs: NSRange) -> NSRange {
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        guard characters.length > 0 else { return glyphs }

        let lastParagraph = string.paragraphRange(for: NSRange(location: NSMaxRange(characters) - 1, length: 0))
        // A marked paragraph that ends this page moves to the next one. So does a marked
        // paragraph the page end cuts in two (a heading long enough to wrap): its first
        // lines would otherwise stay behind, away from what the heading introduces.
        guard isKeptWithNext(lastParagraph) else { return glyphs }

        var runStart = lastParagraph.location
        while runStart > characters.location {
            let previous = string.paragraphRange(for: NSRange(location: runStart - 1, length: 0))
            guard previous.location >= characters.location, isKeptWithNext(previous) else { break }
            runStart = previous.location
        }
        // A run that starts at the top of the page (or before it) stays: moving it would
        // leave an empty page and never end.
        guard runStart > characters.location else { return glyphs }

        return endPage(container, before: runStart, glyphs: glyphs) ?? glyphs
    }

    private func isKeptWithNext(_ paragraph: NSRange) -> Bool {
        guard paragraph.length > 0 else { return false }
        let value = storage.attribute(PagedLayoutAttribute.keepWithNext, at: paragraph.location, effectiveRange: nil)
        return (value as? Bool) ?? (value as? NSNumber)?.boolValue ?? false
    }

    // MARK: - Lines

    /// The line fragments of a page, each with its CoreText lines. Built once per page.
    func lines(onPage page: Int) -> [LaidOutLine] {
        if let cached = lineCache[page] { return cached }
        guard pages.indices.contains(page) else { return [] }
        var lines: [LaidOutLine] = []
        layoutManager.enumerateLineFragments(forGlyphRange: pages[page].glyphRange) { rect, used, _, glyphs, _ in
            if let line = self.makeLine(fragment: rect, used: used, glyphs: glyphs) { lines.append(line) }
        }
        lineCache[page] = lines
        return lines
    }

    /// The size TextKit reserved for the attachment at a character index.
    func attachmentSize(atCharacter index: Int) -> CGSize {
        layoutManager.attachmentSize(forGlyphAt: layoutManager.glyphIndexForCharacter(at: index))
    }

    // MARK: - Queries

    private func pageIndex(containing index: Int) -> Int? {
        var low = 0
        var high = pages.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let range = pages[middle].characterRange
            if index < range.lowerBound {
                high = middle - 1
            } else if index >= range.upperBound {
                low = middle + 1
            } else {
                return middle
            }
        }
        return nil
    }

    public func position(ofCharacterAt index: Int) -> PagePosition? {
        guard index >= 0, index < storage.length, let page = pageIndex(containing: index) else { return nil }
        let margins = pageSetup.margins
        guard let line = lines(onPage: page).first(where: { NSLocationInRange(index, $0.characterRange) }) else {
            // Every character belongs to a line fragment; this is a guard, not a path
            // the layout is expected to take.
            return PagePosition(page: page, rect: CGRect(x: margins.left, y: margins.top, width: 0, height: 0))
        }
        let composed = string.rangeOfComposedCharacterSequence(at: index)
        let extent = line.extent(of: composed)
        return PagePosition(page: page, rect: CGRect(
            x: margins.left + extent.lowerBound,
            y: margins.top + line.fragmentRect.minY,
            width: extent.upperBound - extent.lowerBound,
            height: line.fragmentRect.height
        ))
    }

    public func characterIndex(at point: CGPoint, onPage page: Int) -> Int? {
        guard pages.indices.contains(page) else { return nil }
        let range = pages[page].characterRange
        let lines = lines(onPage: page)
        guard !range.isEmpty, !lines.isEmpty else { return nil }

        let margins = pageSetup.margins
        let local = CGPoint(x: point.x - margins.left, y: point.y - margins.top)

        // The line whose fragment contains the point; otherwise the vertically nearest
        // one, and among equally near ones (cells of one table row) the horizontally
        // nearest.
        func distance(_ line: LaidOutLine) -> (CGFloat, CGFloat) {
            let rect = line.fragmentRect
            let vertical = max(rect.minY - local.y, local.y - rect.maxY, 0)
            let horizontal = max(rect.minX - local.x, local.x - rect.maxX, 0)
            return (vertical, horizontal)
        }
        guard let line = lines.min(by: { distance($0) < distance($1) }) else { return nil }

        let index = line.characterIndex(atX: local.x)
        return min(max(index, range.lowerBound), range.upperBound - 1)
    }
}

/// A CoreText run delegate that reserves the space of an attachment and draws nothing.
enum AttachmentRunDelegate {
    private final class Metrics {
        let width: CGFloat
        let height: CGFloat
        init(width: CGFloat, height: CGFloat) {
            self.width = width
            self.height = height
        }
    }

    static func make(width: CGFloat, height: CGFloat) -> CTRunDelegate {
        var callbacks = CTRunDelegateCallbacks(
            version: kCTRunDelegateVersion1,
            dealloc: { pointer in
                Unmanaged<Metrics>.fromOpaque(pointer).release()
            },
            getAscent: { pointer in
                Unmanaged<Metrics>.fromOpaque(pointer).takeUnretainedValue().height
            },
            getDescent: { _ in 0 },
            getWidth: { pointer in
                Unmanaged<Metrics>.fromOpaque(pointer).takeUnretainedValue().width
            }
        )
        let metrics = Unmanaged.passRetained(Metrics(width: width, height: height))
        // CTRunDelegateCreate only fails when the callbacks are malformed.
        return CTRunDelegateCreate(&callbacks, metrics.toOpaque())!
    }
}
