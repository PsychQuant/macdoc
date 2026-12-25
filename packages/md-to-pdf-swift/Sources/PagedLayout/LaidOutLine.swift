import AppKit
import CoreGraphics
import CoreText

/// One line fragment of a page: what is drawn for it, and where its characters are.
///
/// Both come from the same CoreText lines. A segment is a CoreText line cut out of a
/// typesetter made for the whole paragraph, so its characters keep the direction levels
/// they have in the paragraph; a line made from the characters of the fragment alone
/// would take its base direction from the first of them.
///
/// Every x is in container coordinates (origin top-left of the content area, y down).
final class LaidOutLine {
    struct Segment {
        let ctLine: CTLine
        /// Where the origin of `ctLine` goes.
        let x: CGFloat
        /// The characters of the segment, as a range of the whole text.
        let characters: NSRange
        /// The index in the whole text of string index 0 of `ctLine`.
        let base: Int
    }

    /// Characters of the line fragment, as a range of the whole text.
    let characterRange: NSRange
    /// The characters that are drawn: the line without the separators that end it.
    let drawnRange: NSRange
    let fragmentRect: CGRect
    let baseline: CGFloat
    /// In the order of the text. More than one only when CoreText puts the text after a
    /// tab elsewhere than TextKit; the tabs are then in no segment.
    let segments: [Segment]

    private let string: NSString
    /// The rectangle of the fragment TextKit uses, which says how far tabs at its ends reach.
    let usedRect: CGRect

    init(
        characterRange: NSRange, drawnRange: NSRange, fragmentRect: CGRect, usedRect: CGRect,
        baseline: CGFloat, segments: [Segment], string: NSString
    ) {
        self.characterRange = characterRange
        self.drawnRange = drawnRange
        self.fragmentRect = fragmentRect
        self.usedRect = usedRect
        self.baseline = baseline
        self.segments = segments
        self.string = string
    }

    // MARK: - Where characters are

    /// The extent of a character from its leading to its trailing edge; the leading edge
    /// is the right one in right-to-left text.
    private struct Edges {
        var leading: CGFloat
        var trailing: CGFloat
        var least: CGFloat { min(leading, trailing) }
        var greatest: CGFloat { max(leading, trailing) }
    }

    /// One entry per character of `drawnRange`. Computed on the first query: a page that
    /// is only drawn, and has no link, background, strikethrough or attachment, never needs it.
    private lazy var edges: [Edges] = computeEdges()

    /// The horizontal extent of a range of characters of the line, from the leftmost to
    /// the rightmost edge. Characters that are not drawn have no width and sit where the
    /// text of the line ends.
    func extent(of range: NSRange) -> ClosedRange<CGFloat> {
        let drawn = NSIntersectionRange(range, drawnRange)
        guard drawn.length > 0 else {
            let end = edges.last?.trailing ?? usedRect.minX
            return end...end
        }
        let part = edges[(drawn.location - drawnRange.location)..<(NSMaxRange(drawn) - drawnRange.location)]
        return part.map(\.least).min()!...part.map(\.greatest).max()!
    }

    /// The pieces a range of characters takes on the line, left to right. In a line of
    /// mixed direction, neighbors in the text need not be neighbors on the line.
    func pieces(of range: NSRange) -> [ClosedRange<CGFloat>] {
        let drawn = NSIntersectionRange(range, drawnRange)
        guard drawn.length > 0 else { return [] }
        let part = edges[(drawn.location - drawnRange.location)..<(NSMaxRange(drawn) - drawnRange.location)]
        return ClosedRange.joiningTouching(part.filter { $0.greatest > $0.least }.map { $0.least...$0.greatest })
    }

    /// The character whose extent contains `x`, else the horizontally nearest one.
    func characterIndex(atX x: CGFloat) -> Int {
        var best: (distance: CGFloat, offset: Int)?
        for (offset, edge) in edges.enumerated() where edge.greatest > edge.least {
            let distance = max(edge.least - x, x - edge.greatest, 0)
            if best == nil || distance < best!.distance { best = (distance, offset) }
        }
        guard let best else { return characterRange.location }
        return string.rangeOfComposedCharacterSequence(at: drawnRange.location + best.offset).location
    }

    /// The tabs that lie in no segment. CoreText does not draw their underline.
    var tabsOutsideSegments: [NSRange] {
        var result: [NSRange] = []
        var next = drawnRange.location
        for segment in segments {
            if segment.characters.location > next {
                result.append(NSRange(location: next, length: segment.characters.location - next))
            }
            next = NSMaxRange(segment.characters)
        }
        if next < NSMaxRange(drawnRange) {
            result.append(NSRange(location: next, length: NSMaxRange(drawnRange) - next))
        }
        return result
    }

    private func computeEdges() -> [Edges] {
        var result = [Edges](repeating: Edges(leading: usedRect.minX, trailing: usedRect.minX), count: drawnRange.length)
        for segment in segments {
            fillEdges(of: segment, in: &result)
        }
        for tabs in tabsOutsideSegments {
            fillEdges(ofTabs: tabs, in: &result)
        }
        // Spaces at the end of a line hang over the edge of the content area. Nothing is
        // drawn for them, and their rectangles end at the edge.
        let bounds = fragmentRect.minX...max(fragmentRect.minX, fragmentRect.maxX)
        for offset in result.indices where Self.isSpace(string.character(at: drawnRange.location + offset)) {
            result[offset].leading = min(max(result[offset].leading, bounds.lowerBound), bounds.upperBound)
            result[offset].trailing = min(max(result[offset].trailing, bounds.lowerBound), bounds.upperBound)
        }
        return result
    }

    private func fillEdges(of segment: Segment, in result: inout [Edges]) {
        let length = segment.characters.length
        guard length > 0 else { return }
        // CoreText reports the leading and the trailing edge of every character. Of a
        // group that forms one shape (an emoji sequence, a letter with its marks, a
        // conjunct) it reports the leading edge of the first and the trailing edge of the
        // last character only.
        var leading = [CGFloat?](repeating: nil, count: length)
        var trailing = [CGFloat?](repeating: nil, count: length)
        let first = segment.characters.location - segment.base
        CTLineEnumerateCaretOffsets(segment.ctLine) { offset, index, isLeading, _ in
            let local = index - first
            guard (0..<length).contains(local) else { return }
            if isLeading {
                leading[local] = segment.x + offset
            } else {
                trailing[local] = segment.x + offset
            }
        }
        let start = segment.characters.location - drawnRange.location
        var groupStart = 0
        var previousEnd = leading.lazy.compactMap { $0 }.first ?? segment.x
        while groupStart < length {
            var groupEnd = groupStart
            while groupEnd < length - 1, trailing[groupEnd] == nil { groupEnd += 1 }
            let from = leading[groupStart...groupEnd].lazy.compactMap { $0 }.first ?? trailing[groupEnd] ?? previousEnd
            let to = trailing[groupEnd] ?? from
            share(from, to, among: NSRange(location: start + groupStart, length: groupEnd - groupStart + 1), in: &result)
            previousEnd = to
            groupStart = groupEnd + 1
        }
    }

    /// The extent of tabs is the space between the text before and the text after them.
    private func fillEdges(ofTabs tabs: NSRange, in result: inout [Edges]) {
        func extent(_ segment: Segment?) -> ClosedRange<CGFloat>? {
            guard let segment else { return nil }
            let lower = segment.characters.location - drawnRange.location
            let part = result[lower..<(lower + segment.characters.length)]
            return part.map(\.least).min()!...part.map(\.greatest).max()!
        }
        let before = extent(segments.last { NSMaxRange($0.characters) <= tabs.location })
        let after = extent(segments.first { $0.characters.location >= NSMaxRange(tabs) })
        let (from, to): (CGFloat, CGFloat)
        switch (before, after) {
        case let (before?, after?):
            (from, to) = after.lowerBound >= before.lowerBound
                ? (before.upperBound, max(before.upperBound, after.lowerBound))
                : (before.lowerBound, min(before.lowerBound, after.upperBound))
        case let (nil, after?):
            let onTheLeft = after.lowerBound - usedRect.minX >= usedRect.maxX - after.upperBound
            (from, to) = onTheLeft
                ? (min(usedRect.minX, after.lowerBound), after.lowerBound)
                : (max(usedRect.maxX, after.upperBound), after.upperBound)
        case let (before?, nil):
            let onTheRight = usedRect.maxX - before.upperBound >= before.lowerBound - usedRect.minX
            (from, to) = onTheRight
                ? (before.upperBound, max(before.upperBound, usedRect.maxX))
                : (before.lowerBound, min(before.lowerBound, usedRect.minX))
        case (nil, nil):
            (from, to) = (usedRect.minX, usedRect.maxX)
        }
        share(from, to, among: NSRange(location: tabs.location - drawnRange.location, length: tabs.length), in: &result)
    }

    /// Divides an extent equally among the composed characters of a range of `result`.
    private func share(_ from: CGFloat, _ to: CGFloat, among range: NSRange, in result: inout [Edges]) {
        var parts: [Range<Int>] = []
        var next = range.location
        while next < NSMaxRange(range) {
            let composed = string.rangeOfComposedCharacterSequence(at: drawnRange.location + next)
            let end = min(max(NSMaxRange(composed) - drawnRange.location, next + 1), NSMaxRange(range))
            parts.append(next..<end)
            next = end
        }
        let step = (to - from) / CGFloat(max(parts.count, 1))
        for (index, part) in parts.enumerated() {
            let edge = Edges(leading: from + CGFloat(index) * step, trailing: from + CGFloat(index + 1) * step)
            for offset in part { result[offset] = edge }
        }
    }

    /// A space that hangs over the end of a line: the space and the ideographic space.
    static func isSpace(_ unit: unichar) -> Bool {
        unit == 0x20 || unit == 0x3000
    }
}

extension ClosedRange where Bound == CGFloat {
    /// The union of the ranges as ranges that do not touch, in ascending order. A gap of
    /// up to half a point counts as touching.
    static func joiningTouching(_ ranges: [ClosedRange<CGFloat>]) -> [ClosedRange<CGFloat>] {
        var result: [ClosedRange<CGFloat>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = result.last, range.lowerBound - last.upperBound <= 0.5 {
                result[result.count - 1] = last.lowerBound...Swift.max(last.upperBound, range.upperBound)
            } else {
                result.append(range)
            }
        }
        return result
    }
}
