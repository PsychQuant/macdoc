import CoreGraphics

/// Margins of a page, in points.
public struct PageMargins: Equatable, Sendable {
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat

    public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }

    /// The same margin on all four sides.
    public init(all value: CGFloat) {
        self.init(top: value, left: value, bottom: value, right: value)
    }
}

/// Paper size and margins of every page of a layout, in points.
///
/// Named `PageSetup`, not `PageGeometry`: the PDF visual-diff package macdoc already
/// imports has a `PageGeometry`.
public struct PageSetup: Equatable, Sendable {
    public var paperSize: CGSize
    public var margins: PageMargins

    public init(paperSize: CGSize, margins: PageMargins) {
        self.paperSize = paperSize
        self.margins = margins
    }

    /// The paper size minus the margins, never below 0.
    public var contentSize: CGSize {
        CGSize(
            width: max(0, paperSize.width - margins.left - margins.right),
            height: max(0, paperSize.height - margins.top - margins.bottom)
        )
    }

    /// A4 paper with 2.54 cm margins.
    ///
    /// The paper is exactly 210 × 297 mm (595.2756 × 841.8898 pt), not the rounded
    /// 595 × 842 pt.
    public static let a4 = PageSetup(
        paperSize: CGSize(width: 210 * pointsPerMillimetre, height: 297 * pointsPerMillimetre),
        margins: PageMargins(all: 72)
    )

    private static let pointsPerMillimetre: CGFloat = 72 / 25.4
}
