import AppKit
import CoreGraphics
import CoreText

/// Paginates with TextKit 1: one text container per page.
///
/// TextKit decides three things only: where lines break, the rectangle of each line
/// fragment, and which page a line is on. Positions inside a line, and the drawing of
/// the line, come from one `CTLine` per line fragment (see `Line`), so a query and the
/// drawing cannot disagree.
///
/// The whole text is laid out when the initializer returns. An instance is not safe to
/// use from several threads at once.
public final class TextKit1PagedLayout: PagedLayout {
    public let pageSetup: PageSetup
    public let text: NSAttributedString
    public private(set) var overflowPages: [Int] = []

    let storage: NSTextStorage
    let layoutManager: NSLayoutManager
    private(set) var pages: [Page] = []
    private var lineCache: [Int: [Line]] = [:]

    /// One laid-out page.
    struct Page {
        let container: NSTextContainer
        let glyphRange: NSRange
        let characterRange: Range<Int>
    }

    /// One line fragment and the CoreText line that measures and draws it.
    struct Line {
        /// Characters of the line fragment, as a range of the whole text.
        let characterRange: NSRange
        /// The line fragment rectangle, in container coordinates (origin top-left, y down).
        let fragmentRect: CGRect
        /// Baseline origin of `ctLine`, in container coordinates.
        let origin: CGPoint
        let ctLine: CTLine
        /// Number of characters handed to `ctLine`: the line without the paragraph or
        /// line separator that ends it.
        let drawnLength: Int
    }

    /// A page tall enough for any content; used only when TextKit places nothing on a
    /// page of the requested height.
    private static let unboundedHeight: CGFloat = 10_000_000

    public init(text: NSAttributedString, pageSetup: PageSetup) {
        // An immutable copy: the caller may hand in a mutable string and change it later,
        // and queries, drawing and the PDF writer must all see the text that was laid out.
        self.text = NSAttributedString(attributedString: text)
        self.pageSetup = pageSetup
        storage = NSTextStorage(attributedString: Self.keepingSupportedAttributes(of: self.text))
        layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        layOut()
    }

    /// The attributes the engine honors. Every other attribute is dropped before layout,
    /// so it can affect neither TextKit's line breaking nor CoreText's drawing.
    static let supportedAttributes: Set<NSAttributedString.Key> = [
        .font, .foregroundColor, .backgroundColor, .underlineStyle, .strikethroughStyle,
        .link, .paragraphStyle, .attachment,
        PagedLayoutAttribute.keepWithNext, PagedLayoutAttribute.paragraphDecoration,
    ]

    private static func keepingSupportedAttributes(of text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text.string)
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            result.setAttributes(attributes.filter { supportedAttributes.contains($0.key) }, range: range)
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
                // Nothing fits a page of this height. Give the rest one unbounded page so
                // that layout ends and every character has a page; it is reported below.
                container.size = CGSize(width: containerSize.width, height: Self.unboundedHeight)
                glyphs = layoutManager.glyphRange(for: container)
                if glyphs.length == 0 {
                    glyphs = NSRange(location: placed, length: glyphCount - placed)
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

        overflowPages = pages.indices.filter { firstOverflowingLine(in: pages[$0].glyphRange) != nil }
    }

    // MARK: - Page ends

    /// The characters of the first line fragment of a page that does not fit the content
    /// height, or nil when every line fits.
    ///
    /// TextKit 1 lays lines of a text block (a table cell, a code block) out as long as
    /// the top of the line is inside the container, so the last one can hang over the
    /// bottom edge; and it squeezes what is left of a table row that is taller than a
    /// page into a line fragment of height zero. The used rectangle of the container
    /// does not show either case reliably, the line fragments do.
    private func firstOverflowingLine(in glyphs: NSRange) -> NSRange? {
        let limit = containerSize.height + 0.5
        var result: NSRange?
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, glyphRange, stop in
            guard rect.maxY > limit || rect.height <= 0 else { return }
            let characters = self.layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            guard characters.length > 0 else { return }
            result = characters
            stop.pointee = true
        }
        return result
    }

    /// Corrects where a page ends, then applies the keep-with-next rule.
    ///
    /// Three corrections, each of which ends the page earlier:
    /// - a table row that hangs over the bottom edge, or is cut by the page end, and does
    ///   not start at the top of the page, moves to the next page as a whole;
    /// - a row with a single cell that starts at the top of the page and is taller than
    ///   the page continues on the next page from the first line that does not fit;
    /// - any other line that hangs over the bottom edge moves to the next page.
    /// A row with several cells that is taller than a page cannot be continued by
    /// TextKit; it is left as it is and reported in `overflowPages`.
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
        let string = storage.string as NSString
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
        let string = storage.string as NSString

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

    /// The line fragments of a page, each with its CoreText line. Built once per page.
    func lines(onPage page: Int) -> [Line] {
        if let cached = lineCache[page] { return cached }
        guard pages.indices.contains(page) else { return [] }
        var lines: [Line] = []
        let string = storage.string as NSString
        layoutManager.enumerateLineFragments(forGlyphRange: pages[page].glyphRange) { rect, _, _, glyphRange, _ in
            let characters = self.layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            guard characters.length > 0 else { return }

            var drawnLength = characters.length
            while drawnLength > 0, Self.isLineEnding(string.character(at: characters.location + drawnLength - 1)) {
                drawnLength -= 1
            }
            let drawn = NSRange(location: characters.location, length: drawnLength)
            let lineText = NSMutableAttributedString(attributedString: self.storage.attributedSubstring(from: drawn))
            self.reserveAttachmentWidths(in: lineText, lineStart: drawn.location)

            // A CoreText line is drawn from its visual left edge. That is the leftmost
            // glyph of the drawn characters, which in a right-to-left line is not the
            // first one. The baseline is the same for every glyph of the fragment.
            let first = self.layoutManager.location(forGlyphAt: glyphRange.location)
            var left = first.x
            // Asking for every glyph is slow, and only needed when the line holds
            // right-to-left characters; in any other line the first glyph is the leftmost.
            if drawnLength > 0, Self.holdsRightToLeftCharacters(string, in: drawn) {
                let drawnGlyphs = self.layoutManager.glyphRange(forCharacterRange: drawn, actualCharacterRange: nil)
                for glyph in drawnGlyphs.location..<NSMaxRange(drawnGlyphs) {
                    left = min(left, self.layoutManager.location(forGlyphAt: glyph).x)
                }
            }
            Self.alignTabStops(of: lineText, lineStart: left)
            lines.append(Line(
                characterRange: characters,
                fragmentRect: rect,
                origin: CGPoint(x: rect.minX + left, y: rect.minY + first.y),
                ctLine: CTLineCreateWithAttributedString(lineText),
                drawnLength: drawnLength
            ))
        }
        lineCache[page] = lines
        return lines
    }

    /// Makes CoreText put tabs where TextKit put them. TextKit measures tab stops from
    /// the left edge of the line fragment, CoreText from the start of the line it is
    /// given, which lies `lineStart` further right (the head indent). The stops are
    /// therefore handed to CoreText moved left by that distance.
    private static func alignTabStops(of lineText: NSMutableAttributedString, lineStart: CGFloat) {
        guard lineStart != 0, lineText.length > 0, lineText.string.contains("\t") else { return }
        let whole = NSRange(location: 0, length: lineText.length)
        let source = (lineText.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
            ?? NSParagraphStyle.default
        guard let style = source.mutableCopy() as? NSMutableParagraphStyle else { return }
        let interval = source.defaultTabInterval > 0 ? source.defaultTabInterval : 28
        // The paragraph's own stops, then the default ones, far enough to cover any line.
        var stops = source.tabStops.map(\.location)
        var next = ((stops.last ?? 0) / interval).rounded(.down) * interval + interval
        while next < lineStart + 4_000, stops.count < 1_024 {
            stops.append(next)
            next += interval
        }
        style.tabStops = stops.map { $0 - lineStart }.filter { $0 > 0 }.map {
            NSTextTab(textAlignment: .left, location: $0, options: [:])
        }
        lineText.addAttribute(.paragraphStyle, value: style, range: whole)
    }

    /// Whether a range holds a character of a right-to-left script or a directional
    /// control: Hebrew to Thaana and the following right-to-left blocks (U+0590–U+08FF),
    /// the embedding and isolate controls, the presentation forms, or a surrogate (the
    /// supplementary right-to-left scripts; a few false positives only cost time).
    private static func holdsRightToLeftCharacters(_ string: NSString, in range: NSRange) -> Bool {
        for index in range.location..<NSMaxRange(range) {
            let unit = string.character(at: index)
            if unit < 0x0590 { continue }
            if unit <= 0x08FF || (0x200F...0x202E).contains(unit) || (0x2066...0x2069).contains(unit)
                || (0xD800...0xDFFF).contains(unit) || (0xFB1D...0xFDFF).contains(unit)
                || (0xFE70...0xFEFF).contains(unit) {
                return true
            }
        }
        return false
    }

    private static func isLineEnding(_ unit: unichar) -> Bool {
        unit == 0x0A || unit == 0x0D || unit == 0x2028 || unit == 0x2029
    }

    /// Gives every attachment character of a line a CoreText run delegate with the width
    /// TextKit reserved, so that the CoreText line and TextKit agree on what follows it.
    private func reserveAttachmentWidths(in lineText: NSMutableAttributedString, lineStart: Int) {
        let whole = NSRange(location: 0, length: lineText.length)
        lineText.enumerateAttribute(.attachment, in: whole) { value, range, _ in
            guard value is NSTextAttachment else { return }
            for offset in range.location..<NSMaxRange(range) {
                let size = self.attachmentSize(atCharacter: lineStart + offset)
                lineText.addAttribute(
                    kCTRunDelegateAttributeName as NSAttributedString.Key,
                    value: AttachmentRunDelegate.make(width: size.width, height: size.height),
                    range: NSRange(location: offset, length: 1)
                )
            }
        }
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
        let composed = (storage.string as NSString).rangeOfComposedCharacterSequence(at: index)
        let start = min(composed.location - line.characterRange.location, line.drawnLength)
        let end = min(NSMaxRange(composed) - line.characterRange.location, line.drawnLength)
        let startOffset = CTLineGetOffsetForStringIndex(line.ctLine, max(start, 0), nil)
        let endOffset = CTLineGetOffsetForStringIndex(line.ctLine, max(end, 0), nil)
        return PagePosition(page: page, rect: CGRect(
            x: margins.left + line.origin.x + min(startOffset, endOffset),
            y: margins.top + line.fragmentRect.minY,
            width: abs(endOffset - startOffset),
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
        func distance(_ line: Line) -> (CGFloat, CGFloat) {
            let rect = line.fragmentRect
            let vertical = max(rect.minY - local.y, local.y - rect.maxY, 0)
            let horizontal = max(rect.minX - local.x, local.x - rect.maxX, 0)
            return (vertical, horizontal)
        }
        guard let line = lines.min(by: { distance($0) < distance($1) }) else { return nil }

        // The character whose rectangle contains the point, else the horizontally nearest
        // one. Rectangles come from the same CoreText line as `position(ofCharacterAt:)`,
        // so the answer holds for right-to-left runs as well, where the order of the
        // characters on the line is not the order of their indices.
        let x = local.x - line.origin.x
        let string = storage.string as NSString
        var index = line.characterRange.location
        var best = CGFloat.greatestFiniteMagnitude
        var cursor = 0
        while cursor < max(line.drawnLength, 1) {
            let composed = string.rangeOfComposedCharacterSequence(at: line.characterRange.location + cursor)
            let start = composed.location - line.characterRange.location
            let end = min(NSMaxRange(composed) - line.characterRange.location, line.drawnLength)
            let a = CTLineGetOffsetForStringIndex(line.ctLine, max(start, 0), nil)
            let b = CTLineGetOffsetForStringIndex(line.ctLine, max(end, 0), nil)
            let distance = max(min(a, b) - x, x - max(a, b), 0)
            if distance < best {
                best = distance
                index = composed.location
            }
            cursor = max(NSMaxRange(composed) - line.characterRange.location, cursor + 1)
        }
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
