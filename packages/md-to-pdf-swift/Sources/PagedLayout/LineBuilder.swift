import AppKit
import CoreGraphics
import CoreText

/// A typesetter for one paragraph, or for the part of one between two line separators.
struct ParagraphTypesetter {
    let range: NSRange
    let typesetter: CTTypesetter
}

// Building the CoreText lines of the line fragments. TextKit decides where lines break,
// the rectangle and the baseline of a fragment, and where the first glyph of a line goes;
// alignment, indents, tab stops and justification are all in that one position and the
// position of the last glyph, so none of them is computed again here.
extension TextKit1PagedLayout {

    /// The line of a line fragment, or nil for a fragment without characters.
    func makeLine(fragment: CGRect, used: CGRect, glyphs: NSRange) -> LaidOutLine? {
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        guard characters.length > 0 else { return nil }
        let string = storage.string as NSString
        var drawn = characters
        while drawn.length > 0, Self.isLineEnding(string.character(at: NSMaxRange(drawn) - 1)) {
            drawn.length -= 1
        }
        let first = layoutManager.location(forGlyphAt: glyphs.location)
        // An empty line has no used width of its own; a query puts the caret at its glyph.
        let used = drawn.length > 0 ? used : CGRect(x: fragment.minX + first.x, y: used.minY, width: 0, height: used.height)
        return LaidOutLine(
            characterRange: characters, drawnRange: drawn, fragmentRect: fragment, usedRect: used,
            baseline: fragment.minY + first.y,
            segments: drawn.length > 0 ? segments(of: drawn, fragment: fragment) : [],
            string: string
        )
    }

    static func isLineEnding(_ unit: unichar) -> Bool {
        unit == 0x0A || unit == 0x0D || unit == 0x2028 || unit == 0x2029
    }

    // MARK: - Typesetter

    /// The typesetter for the paragraph around a character. A line separator ends the
    /// stretch as a paragraph separator does: TextKit determines the direction of the
    /// text after it anew. The most recent typesetter is kept, because the lines of one
    /// paragraph are asked for one after the other.
    private func paragraphTypesetter(at index: Int) -> ParagraphTypesetter {
        if let last = lastTypesetter, NSLocationInRange(index, last.range) { return last }
        let string = storage.string as NSString
        var range = string.paragraphRange(for: NSRange(location: index, length: 0))
        let separatorBefore = string.range(
            of: "\u{2028}", options: [.backwards, .literal],
            range: NSRange(location: range.location, length: index - range.location)
        )
        if separatorBefore.location != NSNotFound {
            range = NSRange(location: NSMaxRange(separatorBefore), length: NSMaxRange(range) - NSMaxRange(separatorBefore))
        }
        let separatorAfter = string.range(
            of: "\u{2028}", options: .literal, range: NSRange(location: index, length: NSMaxRange(range) - index)
        )
        if separatorAfter.location != NSNotFound {
            range.length = separatorAfter.location - range.location
        }
        let text = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
        reserveAttachmentWidths(in: text, start: range.location)
        let result = ParagraphTypesetter(range: range, typesetter: CTTypesetterCreateWithAttributedString(text))
        lastTypesetter = result
        return result
    }

    /// Gives every attachment character a CoreText run delegate with the width TextKit
    /// reserved, so that CoreText and TextKit agree on what follows it.
    private func reserveAttachmentWidths(in text: NSMutableAttributedString, start: Int) {
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard value is NSTextAttachment else { return }
            for offset in range.location..<NSMaxRange(range) {
                let size = self.attachmentSize(atCharacter: start + offset)
                text.addAttribute(
                    kCTRunDelegateAttributeName as NSAttributedString.Key,
                    value: AttachmentRunDelegate.make(width: size.width, height: size.height),
                    range: NSRange(location: offset, length: 1)
                )
            }
        }
    }

    // MARK: - Segments

    private func segments(of drawn: NSRange, fragment: CGRect) -> [LaidOutLine.Segment] {
        let paragraph = paragraphTypesetter(at: drawn.location)
        let style = (storage.attribute(.paragraphStyle, at: drawn.location, effectiveRange: nil) as? NSParagraphStyle)
            ?? .default
        let string = storage.string as NSString
        // CoreText measures tab stops from the origin of the paragraph, `offset` left of
        // the line it is asked for.
        let isFirstLine = string.paragraphRange(for: NSRange(location: drawn.location, length: 0)).location == drawn.location
        let offset = isFirstLine ? style.firstLineHeadIndent : style.headIndent

        func line(_ range: NSRange, offset: CGFloat) -> CTLine {
            CTTypesetterCreateLineWithOffset(
                paragraph.typesetter,
                CFRange(location: range.location - paragraph.range.location, length: range.length),
                Double(offset)
            )
        }
        let hasTab = string.rangeOfCharacter(from: Self.tab, options: .literal, range: drawn).location != NSNotFound
        let whole = placed(
            line(drawn, offset: offset), characters: drawn, base: paragraph.range.location, fragmentX: fragment.minX,
            mayStretch: !hasTab || style.alignment == .justified
        )
        guard hasTab else { return [whole] }
        if agreesAfterTabs(whole, fragmentX: fragment.minX) {
            return [isInside(whole, fragment) ? whole : movedInside(whole, fragment)]
        }

        // CoreText and TextKit place text after right, center and decimal stops of an
        // indented line, and after any tab of a right-to-left line, differently. Each
        // stretch between tabs then goes where TextKit put it.
        var result: [LaidOutLine.Segment] = []
        var start = drawn.location
        for index in drawn.location...NSMaxRange(drawn)
        where index == NSMaxRange(drawn) || string.character(at: index) == 0x09 {
            if index > start {
                let stretch = NSRange(location: start, length: index - start)
                result.append(placed(
                    line(stretch, offset: 0), characters: stretch, base: paragraph.range.location,
                    fragmentX: fragment.minX, mayStretch: true
                ))
            }
            start = index + 1
        }
        // TextKit itself lets some of these lines run out of the fragment. CoreText's own
        // arrangement of the line then takes over.
        guard !result.isEmpty, result.allSatisfy({ isInside($0, fragment) }) else {
            return [movedInside(whole, fragment)]
        }
        return result
    }

    /// Where the visible characters of a segment are: without the spaces that end it.
    private func visibleExtent(of segment: LaidOutLine.Segment) -> ClosedRange<CGFloat> {
        let end = visibleEnd(of: segment.characters)
        let runs = CTLineGetGlyphRuns(segment.ctLine) as? [CTRun] ?? []
        let first = runs.lazy.flatMap { Self.glyphs(of: $0, base: segment.base) }.first { $0.character < end }
        let left = segment.x + (first?.x ?? 0)
        let width = CTLineGetTypographicBounds(segment.ctLine, nil, nil, nil)
            - CTLineGetTrailingWhitespaceWidth(segment.ctLine)
        return left...(left + max(width, 0))
    }

    private func isInside(_ segment: LaidOutLine.Segment, _ fragment: CGRect) -> Bool {
        let extent = visibleExtent(of: segment)
        return extent.lowerBound >= fragment.minX - 0.5 && extent.upperBound <= fragment.maxX + 0.5
    }

    /// The segment moved, and squeezed when it is wider than that, into the fragment.
    private func movedInside(_ segment: LaidOutLine.Segment, _ fragment: CGRect) -> LaidOutLine.Segment {
        func with(_ ctLine: CTLine, x: CGFloat) -> LaidOutLine.Segment {
            LaidOutLine.Segment(ctLine: ctLine, x: x, characters: segment.characters, base: segment.base)
        }
        var result = segment
        let extent = visibleExtent(of: segment)
        if extent.upperBound - extent.lowerBound > fragment.width,
           let squeezed = CTLineCreateJustifiedLine(segment.ctLine, 1, fragment.width) {
            result = with(squeezed, x: segment.x)
        }
        let actual = visibleExtent(of: result)
        let shift = max(fragment.minX - actual.lowerBound, 0) - max(actual.upperBound - fragment.maxX, 0)
        return with(result.ctLine, x: result.x + shift)
    }

    /// The index after the last character of a range that is not a space.
    private func visibleEnd(of characters: NSRange) -> Int {
        let string = storage.string as NSString
        var end = NSMaxRange(characters)
        while end > characters.location, LaidOutLine.isSpace(string.character(at: end - 1)) { end -= 1 }
        return end
    }

    private static let tab = CharacterSet(charactersIn: "\t")

    /// A glyph of a CoreText line: the character it belongs to and its x from the origin
    /// of the line.
    private struct PlacedGlyph {
        let character: Int
        let glyph: CGGlyph
        let x: CGFloat
    }

    private static func glyphs(of run: CTRun, base: Int) -> [PlacedGlyph] {
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var points = [CGPoint](repeating: .zero, count: count)
        var indices = [CFIndex](repeating: 0, count: count)
        CTRunGetGlyphs(run, CFRange(), &glyphs)
        CTRunGetPositions(run, CFRange(), &points)
        CTRunGetStringIndices(run, CFRange(), &indices)
        return (0..<count).map { PlacedGlyph(character: base + indices[$0], glyph: glyphs[$0], x: points[$0].x) }
    }

    /// The x TextKit gives the first glyph of a character, from the left of the fragment,
    /// when that is the glyph CoreText uses too.
    private func layoutX(of placed: PlacedGlyph) -> CGFloat? {
        let index = layoutManager.glyphIndexForCharacter(at: placed.character)
        guard layoutManager.cgGlyph(at: index) == placed.glyph
                || storage.attribute(.attachment, at: placed.character, effectiveRange: nil) != nil else { return nil }
        return layoutManager.location(forGlyphAt: index).x
    }

    /// Puts a CoreText line where TextKit laid its characters out.
    ///
    /// The leftmost glyph fixes the position. Spaces at the end of the line do not count:
    /// in a right-to-left line they are the leftmost characters, and TextKit and CoreText
    /// treat them differently. The distance to the rightmost glyph says whether TextKit
    /// stretched the line (justified text), and by how much.
    private func placed(
        _ ctLine: CTLine, characters: NSRange, base: Int, fragmentX: CGFloat, mayStretch: Bool
    ) -> LaidOutLine.Segment {
        let visibleEnd = visibleEnd(of: characters)
        /// The outermost glyph from one side that both layouts share, with TextKit's x.
        func outermost(_ runs: [CTRun], reversed: Bool) -> (glyph: PlacedGlyph, layoutX: CGFloat)? {
            for run in reversed ? runs.reversed() : runs {
                let glyphs = Self.glyphs(of: run, base: base)
                for glyph in reversed ? glyphs.reversed() : glyphs where glyph.character < visibleEnd {
                    if let x = layoutX(of: glyph) { return (glyph, x) }
                }
            }
            return nil
        }
        func segment(_ line: CTLine, x: CGFloat) -> LaidOutLine.Segment {
            LaidOutLine.Segment(ctLine: line, x: fragmentX + x, characters: characters, base: base)
        }

        let runs = CTLineGetGlyphRuns(ctLine) as? [CTRun] ?? []
        guard let left = outermost(runs, reversed: false) else {
            // Only spaces, or no glyph in common: start where TextKit starts.
            let start = layoutManager.location(forGlyphAt: layoutManager.glyphIndexForCharacter(at: characters.location)).x
            let glyph = runs.lazy.flatMap { Self.glyphs(of: $0, base: base) }.first { $0.character == characters.location }
            return segment(ctLine, x: start - (glyph?.x ?? 0))
        }
        if mayStretch, let right = outermost(runs, reversed: true) {
            let stretch = (right.layoutX - left.layoutX) - (right.glyph.x - left.glyph.x)
            let width = CTLineGetTypographicBounds(ctLine, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(ctLine)
            if abs(stretch) > 0.05, width + stretch > 0,
               let justified = CTLineCreateJustifiedLine(ctLine, 1, width + stretch),
               let first = outermost(CTLineGetGlyphRuns(justified) as? [CTRun] ?? [], reversed: false) {
                return segment(justified, x: first.layoutX - first.glyph.x)
            }
        }
        return segment(ctLine, x: left.layoutX - left.glyph.x)
    }

    /// Whether the text after every tab of a line is where TextKit put it.
    private func agreesAfterTabs(_ segment: LaidOutLine.Segment, fragmentX: CGFloat) -> Bool {
        let string = storage.string as NSString
        let runs = CTLineGetGlyphRuns(segment.ctLine) as? [CTRun] ?? []
        for glyph in runs.lazy.flatMap({ Self.glyphs(of: $0, base: segment.base) })
        where glyph.character > segment.characters.location && string.character(at: glyph.character - 1) == 0x09 {
            guard let x = layoutX(of: glyph) else { continue }
            if abs(fragmentX + x - (segment.x + glyph.x)) > 0.05 { return false }
        }
        return true
    }
}
