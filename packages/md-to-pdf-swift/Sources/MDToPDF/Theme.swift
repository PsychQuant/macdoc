import AppKit
import CoreText

/// Fonts, sizes and colors of a converted document.
public struct Theme {
    public var bodyFontName: String
    public var bodySize: CGFloat
    public var headingFontName: String
    /// Sizes of headings of levels 1 to 6.
    public var headingSizes: [CGFloat]
    /// Name of the code font; nil selects the system monospaced font.
    public var codeFontName: String?
    public var codeSize: CGFloat
    public var paragraphSpacing: CGFloat
    public var linkColor: NSColor

    public init(
        bodyFontName: String = "PingFang TC",
        bodySize: CGFloat = 11,
        headingFontName: String = "PingFangTC-Semibold",
        headingSizes: [CGFloat] = [22, 18, 15, 13, 12, 11],
        codeFontName: String? = nil,
        codeSize: CGFloat = 10,
        paragraphSpacing: CGFloat = 6,
        linkColor: NSColor = NSColor(srgbRed: 0, green: 0.478, blue: 1, alpha: 1)
    ) {
        self.bodyFontName = bodyFontName
        self.bodySize = bodySize
        self.headingFontName = headingFontName
        self.headingSizes = headingSizes
        self.codeFontName = codeFontName
        self.codeSize = codeSize
        self.paragraphSpacing = paragraphSpacing
        self.linkColor = linkColor
    }

    public static var `default`: Theme { Theme() }

    /// A font by family name ("PingFang TC") or PostScript name ("PingFangTC-Semibold"),
    /// or nil when it is not installed.
    ///
    /// The lookup goes through a font descriptor, and a family name goes into the family
    /// attribute. `NSFont(name:size:)` expects a PostScript name: given a family name it
    /// returns, on its first call in a process only, the face of the system's private
    /// interface font file instead of the installed family, so one document would mix two
    /// font files. A family name in the descriptor's name attribute gets the interface
    /// font every time. (Measured on macOS 27.3 with PingFang TC.)
    private static func font(named name: String, size: CGFloat) -> NSFont? {
        let isFamily = NSFontManager.shared.availableMembers(ofFontFamily: name) != nil
        let attribute: NSFontDescriptor.AttributeName = isFamily ? .family : .name
        return NSFont(descriptor: NSFontDescriptor(fontAttributes: [attribute: name]), size: size)
    }

    /// The body font; the system font of the same size when the named one is missing.
    public func bodyFont() -> NSFont {
        Self.font(named: bodyFontName, size: bodySize) ?? .systemFont(ofSize: bodySize)
    }

    /// The font of a heading of level 1 to 6; levels outside that range are clamped.
    public func headingFont(level: Int) -> NSFont {
        let size = headingSizes.isEmpty
            ? bodySize
            : headingSizes[min(max(level, 1), headingSizes.count) - 1]
        return Self.font(named: headingFontName, size: size) ?? .boldSystemFont(ofSize: size)
    }

    /// The code font at the theme's code size, or at another size. Characters it does not
    /// have, such as CJK ideographs, come from the body font.
    public func codeFont(size: CGFloat? = nil) -> NSFont {
        Self.font(plainCodeFont(size: size), fallingBackTo: bodyFont())
    }

    /// The code font without the body font to fall back to. A face of another weight or
    /// slant is derived from this one: the derived font would not keep the fallback.
    func plainCodeFont(size: CGFloat? = nil) -> NSFont {
        let size = size ?? codeSize
        if let name = codeFontName, let font = Self.font(named: name, size: size) {
            return font
        }
        return .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// The same font, taking the characters it does not have from `fallback`.
    ///
    /// Without one the system chooses the font for them, and for the system's monospaced
    /// font that is a private interface font, not the installed family the body text is
    /// set in. A font sheared by a matrix is returned as it is: a copy made from its
    /// descriptor could lose the slant.
    static func font(_ font: NSFont, fallingBackTo fallback: NSFont) -> NSFont {
        guard CTFontGetMatrix(font as CTFont) == .identity else { return font }
        let descriptor = font.fontDescriptor.addingAttributes([.cascadeList: [fallback.fontDescriptor]])
        return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
    }
}
