import AppKit
import CoreText
import Testing
import MDToPDF
import PagedLayout

@MainActor
struct MarkdownStylerTests {
    let styler = MarkdownStyler()

    // MARK: Theme

    @Test("the default theme uses PingFang TC 11 pt, and an unknown font falls back to the system font")
    func themeFonts() {
        let body = Theme.default.bodyFont()
        #expect(body.familyName == "PingFang TC")
        #expect(body.pointSize == 11)

        var theme = Theme.default
        theme.bodyFontName = "NoSuchFont-Regular"
        let fallback = theme.bodyFont()
        #expect(fallback.pointSize == 11)
        #expect(fallback.familyName == NSFont.systemFont(ofSize: 11).familyName)
    }

    /// spec-example: md-to-pdf-conversion / family name and PostScript name
    ///
    /// A family name must not reach `NSFont(name:size:)` or a descriptor's name attribute:
    /// both can return the system's private interface font file in place of the installed
    /// family (see `Theme`). The first of the two only does so on the first font lookup of
    /// a process, so this test catches that mistake only when it happens to run first; the
    /// second mistake it catches every time.
    @Test("a family name and the PostScript name of its regular face give the same font file")
    func familyNameResolvesToTheInstalledFamily() throws {
        var byPostScriptName = Theme.default
        byPostScriptName.bodyFontName = "PingFangTC-Regular"
        let expected = try #require(fontFile(of: byPostScriptName.bodyFont()))

        #expect(fontFile(of: Theme.default.bodyFont()) == expected)
        // Derived faces stay in the same file.
        let text = styler.style("# 標題\n\n甲**粗**乙\n\n| 欄 |\n|---|\n| 值 |\n").text
        for substring in ["標題", "甲", "粗", "欄", "值"] {
            let font = try #require(text.font(of: substring))
            #expect(fontFile(of: font) == expected, "\(substring) uses \(font.fontName)")
        }
    }

    // MARK: Block layout of GFM elements

    /// spec-example: md-to-pdf-conversion / heading and paragraph
    @Test("a heading carries keep-with-next, a body paragraph does not")
    func headingAndParagraph() throws {
        let text = styler.style("# 標題\n\n內文\n").text
        let heading = try #require(text.firstIndex(of: "標題"))
        let body = try #require(text.firstIndex(of: "內文"))

        for index in [heading, heading + 1] {
            #expect(text.attribute(PagedLayoutAttribute.keepWithNext, at: index, effectiveRange: nil) as? Bool == true)
        }
        for index in [body, body + 1] {
            #expect(text.attribute(PagedLayoutAttribute.keepWithNext, at: index, effectiveRange: nil) == nil)
        }
    }

    /// spec-example: md-to-pdf-conversion / soft and hard break
    @Test("a soft break is one space, a hard break a line separator")
    func softAndHardBreak() {
        #expect(styler.style("甲\n乙\n").text.string.contains("甲 乙"))
        #expect(styler.style("甲  \n乙\n").text.string.contains("甲\u{2028}乙"))
    }

    /// spec-example: md-to-pdf-conversion / plain punctuation
    @Test("hyphens, dots and straight quotation marks stay as written")
    func plainPunctuation() throws {
        let source = "執行 macdoc --help... \"x\" it's 'y' ---"
        let styled = styler.style(source + "\n")
        #expect(styled.text.string == source + "\n")
        let last = styled.text.length - 2
        #expect(styled.sourceMap.position(ofCharacterAt: last) == SourcePosition(line: 1, column: source.utf8.count))
    }

    /// spec-example: md-to-pdf-conversion / list markers
    @Test("ordered numbers, task boxes and nested indentation follow the source")
    func listMarkers() throws {
        let ordered = styler.style("3. 甲\n3. 乙\n").text
        let three = try #require(ordered.firstIndex(of: "3."))
        let first = try #require(ordered.firstIndex(of: "甲"))
        let four = try #require(ordered.firstIndex(of: "4."))
        let second = try #require(ordered.firstIndex(of: "乙"))
        #expect(three < first)
        #expect(first < four)
        #expect(four < second)

        let tasks = styler.style("- [x] 完成\n- [ ] 未完成\n").text
        let checked = try #require(tasks.firstIndex(of: "☑"))
        let done = try #require(tasks.firstIndex(of: "完成"))
        let unchecked = try #require(tasks.firstIndex(of: "☐"))
        let pending = try #require(tasks.firstIndex(of: "未完成"))
        #expect(checked < done)
        #expect(done < unchecked)
        #expect(unchecked < pending)
        #expect(!tasks.string.contains("["))
        #expect(!tasks.string.contains("]"))

        // A task item of an ordered list keeps its number, and the items after it theirs.
        let numbered = styler.style("3. [x] 完成\n4. [ ] 未完成\n5. 甲\n").text
        #expect(numbered.string == "3. ☑ 完成\n4. ☐ 未完成\n5. 甲\n")

        let nested = styler.style("- 外\n  - 內\n").text
        let layout = TextKit1PagedLayout(text: nested, pageSetup: .a4)
        let outerIndex = try #require(nested.firstIndex(of: "外"))
        let innerIndex = try #require(nested.firstIndex(of: "內"))
        let outer = try #require(layout.position(ofCharacterAt: outerIndex))
        let inner = try #require(layout.position(ofCharacterAt: innerIndex))
        #expect(inner.rect.minX > outer.rect.minX)
    }

    /// spec-example: md-to-pdf-conversion / indented second line
    @Test("a code block keeps its lines and leading spaces")
    func codeBlockKeepsItsText() {
        let text = styler.style("```\nfunc f() {\n    return 1\n```\n").text
        #expect(text.string.contains("func f() {\n    return 1"))
    }

    /// spec-example: md-to-pdf-conversion / right-aligned second column
    @Test("table cells come header first in source order, and a right-aligned column sits further right")
    func tableOrderAndAlignment() throws {
        func minXOfOne(delimiter: String) throws -> CGFloat {
            let text = styler.style("| 項目 | 數值 |\n|:---|\(delimiter)|\n| 甲 | 1 |\n").text
            let order = try ["項目", "數值", "甲", "1"].map { try #require(text.firstIndex(of: $0)) }
            #expect(order == order.sorted())
            let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)
            return try #require(layout.position(ofCharacterAt: order[3])).rect.minX
        }
        let rightAligned = try minXOfOne(delimiter: "---:")
        let leftAligned = try minXOfOne(delimiter: ":---")
        #expect(rightAligned > leftAligned)
    }

    // Beyond the spec examples: the decorations of the three constructs that are more than
    // text. Nothing fails when one of them is not painted (a text block without a stated
    // width is ignored by TextKit, a decoration attribute can be dropped on the way), the
    // document just loses its quote bar, code background or rule.

    @Test("a block quote is indented behind its bar")
    func blockQuoteIsIndented() throws {
        let text = styler.style("段落\n\n> 引言\n").text
        let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)
        let paragraphIndex = try #require(text.firstIndex(of: "段落"))
        let quoteIndex = try #require(text.firstIndex(of: "引言"))
        let paragraph = try #require(layout.position(ofCharacterAt: paragraphIndex))
        let quote = try #require(layout.position(ofCharacterAt: quoteIndex))
        #expect(quote.rect.minX >= paragraph.rect.minX + 10)

        // The bar: a vertical run of the rule color (153, 153, 153) left of the text.
        let page = bitmap(ofPage: 0, of: layout)
        var barPixels = 0
        for offset in stride(from: 0, to: page.bytes.count, by: 4)
        where page.bytes[offset] == 153 && page.bytes[offset + 1] == 153 && page.bytes[offset + 2] == 153 {
            barPixels += 1
        }
        #expect(barPixels >= 60)
    }

    @Test("a code block has a background across the content width")
    func codeBlockHasBackground() {
        let text = styler.style("```\nlet x = 1\n```\n").text
        let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)
        // Content width 451 pt is 902 pixels at scale 2; the background is (240, 240, 240).
        let widest = widestRun(red: 240, green: 240, blue: 240, in: bitmap(ofPage: 0, of: layout))
        #expect(widest >= 850)
    }

    @Test("a thematic break draws a rule across the content width")
    func thematicBreakDrawsARule() {
        let text = styler.style("甲\n\n---\n\n乙\n").text
        let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)
        // The rule color is (153, 153, 153).
        let widest = widestRun(red: 153, green: 153, blue: 153, in: bitmap(ofPage: 0, of: layout))
        #expect(widest >= 850)
    }

    @Test("a list is followed by the normal paragraph spacing, wider than between its items")
    func listIsFollowedByParagraphSpacing() throws {
        let text = styler.style("- 甲\n- 乙\n\n後面\n").text
        let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)
        func top(of substring: String) throws -> CGFloat {
            let index = try #require(text.firstIndex(of: substring))
            return try #require(layout.position(ofCharacterAt: index)).rect.minY
        }
        let first = try top(of: "甲")
        let second = try top(of: "乙")
        let after = try top(of: "後面")
        #expect(after - second > second - first)
    }

    // The requirement "Raw HTML is shown literally" names the font; its example reads
    // the text layer, where a font cannot be seen.
    @Test("raw HTML is set in the monospaced font")
    func rawHTMLIsMonospaced() throws {
        let text = styler.style("文字 <br> 後面\n\n<div>區塊</div>\n").text
        for tag in ["<br>", "<div>"] {
            let font = try #require(text.font(of: tag))
            #expect(font.fontDescriptor.symbolicTraits.contains(.monoSpace), "\(tag) uses \(font.fontName)")
        }
        let body = try #require(text.font(of: "文字"))
        #expect(!body.fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    // MARK: Inline styles

    /// spec-example: md-to-pdf-conversion / one inline element at a time
    @Test("each inline element is expressed with an attribute the engine supports")
    func inlineStyles() throws {
        let strong = styler.style("甲**粗**乙\n").text
        let heavy = try #require(strong.font(of: "粗"))
        let regular = try #require(strong.font(of: "甲"))
        #expect(weightTrait(of: heavy) > weightTrait(of: regular))

        let emphasis = styler.style("*斜*\n").text
        let slanted = try #require(emphasis.font(of: "斜"))
        let isItalic = slanted.fontDescriptor.symbolicTraits.contains(.italic)
        let isSheared = CTFontGetMatrix(slanted as CTFont).c != 0
        #expect(isItalic || isSheared)

        let struck = styler.style("~~刪~~\n").text
        #expect((struck.attribute(.strikethroughStyle, of: "刪") as? NSNumber)?.intValue == NSUnderlineStyle.single.rawValue)

        let code = styler.style("`code`\n").text
        let mono = try #require(code.font(of: "code"))
        #expect(mono.fontDescriptor.symbolicTraits.contains(.monoSpace))
        #expect(code.attribute(.backgroundColor, of: "code") is NSColor)

        let link = styler.style("[連](https://example.com)\n").text
        #expect((link.attribute(.link, of: "連") as? URL)?.absoluteString == "https://example.com")
    }

    /// spec-example: md-to-pdf-conversion / schemes of links
    @Test("only http, https, mailto and destinations without a scheme become links")
    func linkSchemes() throws {
        for source in [
            "[甲](https://example.com)", "[甲](HTTPS://EXAMPLE.COM)", "[甲](http://example.com)",
            "[甲](mailto:a@example.com)", "[甲](other.md)", "[甲](#section)", "[甲](//example.com/x)",
        ] {
            let styled = styler.style(source + "\n")
            #expect(styled.text.attribute(.link, of: "甲") is URL, "\(source)")
            #expect(styled.warnings.isEmpty, "\(source)")
        }
        #expect(styler.style("<https://example.com>\n").text.attribute(.link, of: "https") is URL)

        let plain = styler.style("甲\n").text.attribute(.foregroundColor, of: "甲") as? NSColor
        for destination in ["javascript:alert(1)", "JavaScript:x", "file:///etc/hosts", "smb://h/s"] {
            let styled = styler.style("[甲**粗**](\(destination))\n")
            #expect(styled.text.string == "甲粗\n")
            #expect(styled.text.attribute(.link, of: "甲") == nil, "\(destination)")
            #expect(styled.text.attribute(.foregroundColor, of: "甲") as? NSColor == plain, "\(destination)")
            #expect(styled.warnings == [.linkNotWritten(url: destination)])
            let regular = try #require(styled.text.font(of: "甲"))
            let strong = try #require(styled.text.font(of: "粗"))
            #expect(weightTrait(of: strong) > weightTrait(of: regular))
        }

        // A long destination: 200 characters name it, the rest is left out of the warning.
        let start = "x:" + String(repeating: "a", count: 198)
        #expect(styler.style("[甲](\(start))\n").warnings == [.linkNotWritten(url: start)])
        #expect(styler.style("[甲](\(start)b)\n").warnings == [.linkNotWritten(url: start + "…")])

        // An empty destination leads nowhere: no link, and nothing to report.
        let empty = styler.style("[甲]()\n")
        #expect(empty.text.attribute(.link, of: "甲") == nil)
        #expect(empty.text.attribute(.foregroundColor, of: "甲") as? NSColor == plain)
        #expect(empty.warnings.isEmpty)
    }

    // MARK: Image handling

    /// spec-example: md-to-pdf-conversion / wide and small images
    @Test("a local image is embedded and only scaled down to the content area")
    func localImages() throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "wide.png", width: 2000, height: 1000)
        try directory.writePNG(named: "small.png", width: 100, height: 50)
        try directory.writePNG(named: "tall.png", width: 500, height: 2000)

        let expected: [(String, CGFloat, CGFloat)] = [
            ("wide.png", 451.2756, 225.6378),
            ("small.png", 100, 50),
            ("tall.png", 174.4725, 697.8898),
        ]
        for (name, width, height) in expected {
            let styled = styler.style("![圖](\(name))\n", baseDirectory: directory.url)
            let attachment = try #require(styled.text.firstAttachment, "\(name) is not embedded")
            #expect(isNear(attachment.bounds.width, width), "\(name) width \(attachment.bounds.width)")
            #expect(isNear(attachment.bounds.height, height), "\(name) height \(attachment.bounds.height)")
            #expect(styled.warnings.isEmpty)
        }
    }

    /// spec-example: md-to-pdf-conversion / three images that are replaced by text
    @Test("a network, missing or unreadable image is replaced by text and recorded")
    func imagesReplacedByText() throws {
        let directory = try TemporaryDirectory()
        let broken = directory.url.appendingPathComponent("broken.png")
        try Data("not an image".utf8).write(to: broken)
        let missing = directory.url.appendingPathComponent("missing.png")

        let network = styler.style("![示意圖](https://example.com/a.png)\n", baseDirectory: directory.url)
        #expect(network.text.string.contains("示意圖"))
        #expect(network.text.firstAttachment == nil)
        #expect(network.warnings == [.networkImageNotFetched(url: "https://example.com/a.png")])

        let notFound = styler.style("![](missing.png)\n", baseDirectory: directory.url)
        #expect(notFound.text.string.contains("missing.png"))
        #expect(notFound.text.firstAttachment == nil)
        #expect(notFound.warnings == [.imageNotFound(path: missing.standardizedFileURL.path)])

        let unreadable = styler.style("![壞圖](broken.png)\n", baseDirectory: directory.url)
        #expect(unreadable.text.string.contains("壞圖"))
        #expect(unreadable.text.firstAttachment == nil)
        #expect(unreadable.warnings == [.imageUnreadable(path: broken.standardizedFileURL.path)])
    }

    /// spec-example: md-to-pdf-conversion / image written into the destination
    @Test("the data of an image written into its destination reaches neither the text nor the warning")
    func dataDestination() {
        let data = String(repeating: "A", count: 100_000)
        let start = "data:" + String(repeating: "A", count: 59)
        for (markdown, text, kind) in [
            ("![](data:image/png;base64,\(data))\n", "data:image/png", "data:image/png"),
            ("![][p]\n\n[p]: <data:image/png;base64,\(data)>\n", "data:image/png", "data:image/png"),
            ("![圖表](DATA:image/png;base64,\(data))\n", "圖表", "DATA:image/png"),
            ("![](data:\(data))\n", start, start),
        ] {
            let styled = styler.style(markdown)
            #expect(styled.text.string == text + "\n")
            #expect(styled.warnings == [.imageUnreadable(path: kind)])
        }
    }

    /// spec-example: md-to-pdf-conversion / named pipe as an image
    ///
    /// Without the check for a regular file this test does not fail, it never ends:
    /// opening a pipe that has no writer blocks.
    @Test("a destination that is not a regular file is reported as unreadable without being opened")
    func namedPipeIsNotOpened() throws {
        let directory = try TemporaryDirectory()
        let pipe = directory.url.appendingPathComponent("pipe.png")
        #expect(mkfifo(pipe.path, 0o600) == 0)
        try FileManager.default.createDirectory(
            at: directory.url.appendingPathComponent("folder.png"), withIntermediateDirectories: false
        )

        let fromPipe = styler.style("![管線](pipe.png)\n", baseDirectory: directory.url)
        #expect(fromPipe.text.string.contains("管線"))
        #expect(fromPipe.text.firstAttachment == nil)
        #expect(fromPipe.warnings == [.imageUnreadable(path: pipe.standardizedFileURL.path)])

        let fromFolder = styler.style("![資料夾](folder.png)\n", baseDirectory: directory.url)
        #expect(fromFolder.text.string.contains("資料夾"))
        #expect(fromFolder.text.firstAttachment == nil)
        #expect(fromFolder.warnings == [
            .imageUnreadable(path: directory.url.appendingPathComponent("folder.png").standardizedFileURL.path),
        ])
    }

    /// spec-example: md-to-pdf-conversion / literal and percent-encoded file names
    @Test("a destination is tried as written first, and percent-decoded only when that file does not exist")
    func literalAndEncodedNames() throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "a%20b.png", width: 10, height: 10)
        try directory.writePNG(named: "c d.png", width: 20, height: 10)

        let literal = styler.style("![圖](a%20b.png)\n", baseDirectory: directory.url)
        #expect(literal.warnings.isEmpty)
        #expect(literal.text.firstAttachment?.bounds.width == 10)

        let decoded = styler.style("![圖](c%20d.png)\n", baseDirectory: directory.url)
        #expect(decoded.warnings.isEmpty)
        #expect(decoded.text.firstAttachment?.bounds.width == 20)

        let missing = styler.style("![圖](e%20f.png)\n", baseDirectory: directory.url)
        #expect(missing.warnings == [
            .imageNotFound(path: directory.url.appendingPathComponent("e f.png").standardizedFileURL.path),
        ])
    }

    /// spec-example: md-to-pdf-conversion / empty destination and file URL without slashes
    @Test("an empty destination names no file; a file URL is recognised by its scheme")
    func emptyDestinationAndFileScheme() throws {
        let directory = try TemporaryDirectory()
        let picture = try directory.writePNG(named: "p.png", width: 30, height: 10)

        let empty = styler.style("![圖]()\n", baseDirectory: directory.url)
        #expect(empty.text.string.contains("圖"))
        #expect(empty.text.firstAttachment == nil)
        #expect(empty.warnings == [.imageNotFound(path: "")])

        for destination in ["file:\(picture.path)", "FILE://\(picture.path)"] {
            let styled = styler.style("![圖](\(destination))\n", baseDirectory: nil)
            #expect(styled.warnings.isEmpty, "\(destination): \(styled.warnings)")
            #expect(styled.text.firstAttachment?.bounds.width == 30, "\(destination)")
        }
    }

    /// Beyond the spec examples: a quote that ends a list item ends its bar at the bottom
    /// of its text, like any other quote, although the list widens the spacing below it.
    @Test("the bar of a quote that ends a list stops at the paragraph spacing")
    func quoteBarAtTheEndOfAList() throws {
        let text = styler.style("- > 引言\n\n後面\n").text
        let index = try #require(text.firstIndex(of: "引言"))
        let decoration = try #require(
            text.attribute(PagedLayoutAttribute.paragraphDecoration, at: index, effectiveRange: nil) as? ParagraphDecoration
        )
        let style = try #require(text.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle)
        #expect(decoration.barsGapBelow == style.paragraphSpacing)
    }
}
