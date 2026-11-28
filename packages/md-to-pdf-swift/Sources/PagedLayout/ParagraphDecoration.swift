import AppKit

/// What the engine paints behind the lines of a paragraph: a fill and vertical bars.
/// Put it on every character of the paragraph with
/// `PagedLayoutAttribute.paragraphDecoration`.
///
/// It exists because TextKit 1 cannot break a text block that spans several paragraphs
/// across pages: such a block is moved to the next page as a whole, and when it is
/// taller than a page its lines are lost. A decorated paragraph is an ordinary
/// paragraph, so it breaks across pages line by line, and each page paints the lines it
/// holds.
///
/// Horizontal measures are in points from the left edge of the content area. Vertically
/// the fill and the bars cover the line fragments of the paragraph, which include its
/// paragraph spacing; paragraphs that follow each other with the same fill, or the same
/// bar, are painted as one piece.
public struct ParagraphDecoration: Hashable {
    /// A vertical bar beside the paragraph.
    public struct Bar: Hashable {
        public var x: CGFloat
        public var width: CGFloat
        public var color: NSColor

        public init(x: CGFloat, width: CGFloat, color: NSColor) {
            self.x = x
            self.width = width
            self.color = color
        }
    }

    /// Color of the fill, which reaches from `fillLeft` to the right edge of the content
    /// area; nil for no fill.
    public var fill: NSColor?
    public var fillLeft: CGFloat
    /// Height at the bottom of the paragraph's last line that the fill leaves out: the
    /// part of the paragraph spacing that separates the paragraph from what follows it.
    /// It is taken out of the paragraph spacing only, never out of the line itself.
    public var fillGapBelow: CGFloat
    public var bars: [Bar]
    /// The same for the bars: where a bar ends below the last line of the paragraph.
    public var barsGapBelow: CGFloat

    public init(
        fill: NSColor? = nil, fillLeft: CGFloat = 0, fillGapBelow: CGFloat = 0,
        bars: [Bar] = [], barsGapBelow: CGFloat = 0
    ) {
        self.fill = fill
        self.fillLeft = fillLeft
        self.fillGapBelow = fillGapBelow
        self.bars = bars
        self.barsGapBelow = barsGapBelow
    }

    /// Whether there is anything to paint.
    public var isEmpty: Bool {
        fill == nil && bars.isEmpty
    }
}
