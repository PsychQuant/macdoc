import AppKit
import CoreText
import PDFKit
import Testing
import MDToPDF
import PagedLayout

@MainActor
struct CodeFontTests {
    /// The font CoreText draws a character with, as it does for a page: the attributed
    /// string as styled, with the font substitution of the line.
    private func drawnFont(of character: String, in markdown: String, theme: Theme = .default) throws -> NSFont {
        let text = MarkdownStyler(theme: theme).style(markdown).text
        let index = try #require(text.firstIndex(of: character))
        let runs = CTLineGetGlyphRuns(CTLineCreateWithAttributedString(text)) as! [CTRun]
        let run = try #require(runs.first {
            let range = CTRunGetStringRange($0)
            return range.location <= index && index < range.location + range.length
        })
        let attributes = CTRunGetAttributes(run) as NSDictionary
        return try #require(attributes[kCTFontAttributeName] as? NSFont)
    }

    private let block = "內文\n\n```\nlet x = 1 // 註解\n```\n"

    /// spec-example: md-to-pdf-conversion / ideographs in code
    @Test("ideographs in code are set in the body font, Latin letters in the monospaced one")
    func ideographsInCode() throws {
        let body = try drawnFont(of: "內", in: block)
        for (markdown, ideograph) in [(block, "註"), ("甲 `變數 a`\n", "變"), ("甲 <b 屬性>\n", "屬")] {
            let font = try drawnFont(of: ideograph, in: markdown)
            #expect(font.fontName == body.fontName, "\(ideograph): \(font.fontName)")
            #expect(fontFile(of: font) == fontFile(of: body))
        }
        #expect(try drawnFont(of: "let", in: block).fontDescriptor.symbolicTraits.contains(.monoSpace))

        let code = Theme.default.codeFont()
        #expect(code.isFixedPitch)
        func width(_ string: String) -> CGFloat {
            NSAttributedString(string: string, attributes: [.font: code]).size().width
        }
        #expect(isNear(width("iiii"), width("MMMM")))
    }

    @Test("the fallback is the body font of the theme; an unknown body font breaks nothing")
    func otherBodyFonts() throws {
        var theme = Theme.default
        theme.bodyFontName = "Songti TC"
        #expect(try drawnFont(of: "註", in: block, theme: theme).familyName == "Songti TC")

        theme.bodyFontName = "NoSuchFont-Regular"
        let output = try MarkdownPDFConverter(theme: theme).convert(markdown: block)
        #expect(extractedText(of: output.data)?.contains("註解") == true)
    }

    /// spec-example: md-to-pdf-conversion / strong and slanted code
    @Test("inline code in strong or emphasised text keeps the monospaced font with that weight and slant")
    func emphasisedCode() throws {
        func font(_ markdown: String) throws -> NSFont {
            let text = MarkdownStyler().style(markdown).text
            #expect(text.attribute(.backgroundColor, of: "code") is NSColor)
            return try #require(text.font(of: "code"))
        }
        func isSlanted(_ font: NSFont) -> Bool {
            font.fontDescriptor.symbolicTraits.contains(.italic) || CTFontGetMatrix(font as CTFont).c != 0
        }
        let plain = try font("甲 `code`\n")
        let strong = try font("**`code`**\n")
        let slanted = try font("*`code`*\n")
        let both = try font("***`code`***\n")
        #expect(weightTrait(of: strong) > weightTrait(of: plain))
        #expect(weightTrait(of: both) > weightTrait(of: plain))
        #expect(weightTrait(of: slanted) == weightTrait(of: plain))
        #expect(isSlanted(slanted) && isSlanted(both))
        #expect(!isSlanted(plain) && !isSlanted(strong))
        for font in [plain, strong, slanted, both] {
            #expect(font.fontDescriptor.symbolicTraits.contains(.monoSpace), "\(font.fontName)")
            #expect(font.pointSize == plain.pointSize)
        }
        // Ideographs follow: the heavier face of the body font.
        let ideograph = try drawnFont(of: "變", in: "**`變數`**\n")
        #expect(ideograph.familyName == Theme.default.bodyFont().familyName, "\(ideograph.fontName)")
        #expect(weightTrait(of: ideograph) > weightTrait(of: Theme.default.bodyFont()))

        // Only strong and emphasis count: a heading and raw HTML stay as they were.
        #expect(weightTrait(of: try font("# `code`\n")) == weightTrait(of: plain))
        let html = MarkdownStyler().style("**<b>**\n").text
        #expect(try #require(html.font(of: "<b>")).fontName == plain.fontName)
    }
}
