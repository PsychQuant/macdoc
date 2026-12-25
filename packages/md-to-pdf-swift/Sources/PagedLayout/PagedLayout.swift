import AppKit
import CoreGraphics

/// Where a character sits: its page (counted from 0) and its rectangle in page space.
///
/// Page space has its origin at the top-left corner of the paper, y downward, in points.
public struct PagePosition: Equatable, Sendable {
    public var page: Int
    public var rect: CGRect

    public init(page: Int, rect: CGRect) {
        self.page = page
        self.rect = rect
    }
}

/// A layout of styled text on pages of one size.
///
/// Character indices are UTF-16 offsets into `text`. Every query returns nothing for an
/// argument outside the layout; nothing traps.
public protocol PagedLayout {
    var pageSetup: PageSetup { get }
    var text: NSAttributedString { get }
    var pageCount: Int { get }

    /// Pages whose laid-out content is taller than the content area, ascending.
    var overflowPages: [Int] { get }

    func characterRange(onPage page: Int) -> Range<Int>?
    func position(ofCharacterAt index: Int) -> PagePosition?
    func characterIndex(at point: CGPoint, onPage page: Int) -> Int?

    /// Draws one page into a context in CoreGraphics' default orientation: origin at the
    /// bottom-left corner of the paper, y upward, one unit per point.
    func draw(page: Int, in context: CGContext)
}

/// Attribute keys the layout engine defines.
public enum PagedLayoutAttribute {
    /// A Boolean on a paragraph: the paragraph is not left as the last one of a page when
    /// the paragraph after it starts on the next page.
    public static let keepWithNext = NSAttributedString.Key("PagedLayout.keepWithNext")

    /// A `ParagraphDecoration` on a paragraph: the fill and the bars the engine paints
    /// behind its lines.
    public static let paragraphDecoration = NSAttributedString.Key("PagedLayout.paragraphDecoration")

    /// A number from 1 to 8 on an attachment: how the pixels of its image are turned or
    /// mirrored, as the raw value of `CGImagePropertyOrientation`. The bounds of the
    /// attachment are those of the upright image. Turning at drawing time leaves the stored
    /// image alone, so a JPEG goes into a PDF as it is.
    public static let imageOrientation = NSAttributedString.Key("PagedLayout.imageOrientation")
}
