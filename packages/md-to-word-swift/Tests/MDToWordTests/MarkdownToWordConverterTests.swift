#if canImport(XCTest)
import XCTest
import CommonConverterSwift
@testable import MDToWord

final class MarkdownToWordConverterTests: XCTestCase {
    private let converter = MarkdownToWordConverter()

    func testFrontmatterHeadingAndInlineFormatting() throws {
        let markdown = """
        ---
        title: "Frontmatter Title"
        author: Jane Doe
        description: Converted from test
        ---

        # Visible Heading

        Hello **bold** _italic_ ~~gone~~ `code`.
        """

        let directory = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: directory) }

        let output = try convert(markdown: markdown, in: directory)
        let documentXML = try archiveEntry(named: "word/document.xml", in: output)
        let coreXML = try archiveEntry(named: "docProps/core.xml", in: output)

        XCTAssertTrue(documentXML.contains("Heading1"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("Visible Heading"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("<w:b/>"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("<w:i/>"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("<w:strike/>"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("Menlo"), "Got: \(documentXML)")
        XCTAssertTrue(coreXML.contains("Frontmatter Title"), "Got: \(coreXML)")
        XCTAssertTrue(coreXML.contains("Jane Doe"), "Got: \(coreXML)")
    }

    /// macdoc#339: `<sup>`/`<sub>` were stripped and the text stayed in a
    /// plain run, so the Word file had no superscript or subscript at all.
    func testSupAndSubBecomeVerticalAlignedRuns() throws {
        let markdown = """
        The estimate was 0.19.<sup>1,2</sup> Heterogeneity was low (I<sup>2</sup> = 0%). Water is H<sub>2</sub>O. *R<sup>2</sup> in italics*.
        """

        let directory = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: directory) }

        let output = try convert(markdown: markdown, in: directory)
        let documentXML = try archiveEntry(named: "word/document.xml", in: output)

        let superscripts = documentXML.components(separatedBy: #"<w:vertAlign w:val="superscript""#).count - 1
        let subscripts = documentXML.components(separatedBy: #"<w:vertAlign w:val="subscript""#).count - 1
        XCTAssertEqual(superscripts, 3, "Got: \(documentXML)")
        XCTAssertEqual(subscripts, 1, "Got: \(documentXML)")
        XCTAssertFalse(documentXML.contains("&lt;sup&gt;"), "tags must not leak as text. Got: \(documentXML)")
        XCTAssertFalse(documentXML.contains("2O"),
                       "text after </sub> is back on the baseline, not in the subscript run. Got: \(documentXML)")
    }

    /// Texts of the runs that carry each vertical alignment, in order.
    private func verticallyAligned(_ markdown: String) throws -> (superscript: [String], subscript: [String], plain: [String]) {
        let directory = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: directory) }
        let xml = try archiveEntry(named: "word/document.xml", in: try convert(markdown: markdown, in: directory))
        let runPattern = try NSRegularExpression(pattern: "<w:r>.*?</w:r>", options: [.dotMatchesLineSeparators])
        let textPattern = try NSRegularExpression(pattern: "<w:t[^>]*>([^<]*)</w:t>")
        var result: (superscript: [String], subscript: [String], plain: [String]) = ([], [], [])
        for match in runPattern.matches(in: xml, range: NSRange(xml.startIndex..., in: xml)) {
            let run = String(xml[Range(match.range, in: xml)!])
            guard let text = textPattern.firstMatch(in: run, range: NSRange(run.startIndex..., in: run)) else { continue }
            let value = String(run[Range(text.range(at: 1), in: run)!])
            if run.contains("w:val=\"superscript\"") {
                result.superscript.append(value)
            } else if run.contains("w:val=\"subscript\"") {
                result.subscript.append(value)
            } else {
                result.plain.append(value)
            }
        }
        return result
    }

    /// A citation number that is a link, and a link whose label has a
    /// superscript, both lost it: the link branch wrote fixed properties.
    func testSuperscriptSurvivesLinks() throws {
        XCTAssertEqual(try verticallyAligned("Text<sup>[1](#ref1)</sup>.").superscript, ["1"])
        XCTAssertEqual(try verticallyAligned("Text<sup>[2](https://example.com)</sup>.").superscript, ["2"])
        let label = try verticallyAligned("[R<sup>2</sup> value](#fit)")
        XCTAssertEqual(label.superscript, ["2"])
        XCTAssertEqual(label.plain, ["R", " value"])
        XCTAssertEqual(try verticallyAligned("[R<sup>2</sup>]()").superscript, ["2"], "a link without a destination")
        XCTAssertEqual(try verticallyAligned("[**H<sub>2</sub>O**](https://example.com)").subscript, ["2"])
    }

    func testNestedAndUnmatchedVerticalAlignTags() throws {
        let nested = try verticallyAligned("x<sup>a<sub>b</sub>c</sup>d")
        XCTAssertEqual(nested.superscript, ["a", "c"])
        XCTAssertEqual(nested.subscript, ["b"])
        XCTAssertEqual(try verticallyAligned("x<sup>a</sub>b</sup>c").superscript.joined(), "ab")
        XCTAssertEqual(try verticallyAligned("x<sup class=\"n\">1</sup>y").superscript, ["1"])
    }

    func testListsCreateNumberingDefinitions() throws {
        let markdown = """
        - One
        - Two

        1. First
        2. Second
        """

        let directory = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: directory) }

        let output = try convert(markdown: markdown, in: directory)
        let documentXML = try archiveEntry(named: "word/document.xml", in: output)
        let numberingXML = try archiveEntry(named: "word/numbering.xml", in: output)

        XCTAssertTrue(documentXML.contains("<w:numPr>"), "Got: \(documentXML)")
        XCTAssertTrue(numberingXML.contains("w:numFmt w:val=\"bullet\""), "Got: \(numberingXML)")
        XCTAssertTrue(numberingXML.contains("w:numFmt w:val=\"decimal\""), "Got: \(numberingXML)")
    }

    func testTablesRenderAsWordTables() throws {
        let markdown = """
        | Name | Value |
        |------|-------|
        | A    | 1     |
        | B    | 2     |
        """

        let directory = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: directory) }

        let output = try convert(markdown: markdown, in: directory)
        let documentXML = try archiveEntry(named: "word/document.xml", in: output)

        XCTAssertTrue(documentXML.contains("<w:tbl>"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("Name"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("Value"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("A"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("B"), "Got: \(documentXML)")
    }

    func testLinksCreateRelationships() throws {
        let markdown = "See [Docs](https://example.com/docs) for details."

        let directory = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: directory) }

        let output = try convert(markdown: markdown, in: directory)
        let documentXML = try archiveEntry(named: "word/document.xml", in: output)
        let relsXML = try archiveEntry(named: "word/_rels/document.xml.rels", in: output)

        XCTAssertTrue(documentXML.contains("<w:hyperlink r:id="), "Got: \(documentXML)")
        XCTAssertTrue(relsXML.contains("https://example.com/docs"), "Got: \(relsXML)")
        XCTAssertTrue(relsXML.contains("TargetMode=\"External\""), "Got: \(relsXML)")
    }

    private func documentXML(_ markdown: String) throws -> String {
        let directory = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: directory) }
        return try archiveEntry(named: "word/document.xml", in: try convert(markdown: markdown, in: directory))
    }

    /// Texts of the `<w:t>` elements under the nodes `xpath` selects, in document order.
    ///
    /// On macOS `XMLDocument` drops text that is only whitespace, whatever the
    /// options and whether or not the element says `xml:space="preserve"`. Such
    /// texts are marked in the raw XML before parsing and read back as spaces. A
    /// `<w:t>` without `xml:space="preserve"` is left alone: Word drops its
    /// spaces too, so they have to be missing from the result.
    private func texts(_ xml: String, xpath: String = "//w:p") throws -> [String] {
        let space = "\u{E000}"
        var marked = xml
        while let blank = marked.range(of: #"(?<=<w:t xml:space="preserve">) +(?=</w:t>)"#, options: .regularExpression) {
            let length = marked.distance(from: blank.lowerBound, to: blank.upperBound)
            marked.replaceSubrange(blank, with: String(repeating: space, count: length))
        }
        let document = try XMLDocument(data: Data(marked.utf8), options: [.nodePreserveAll])
        // Walked by hand: a relative `.//w:t` on a node of `XMLDocument`
        // also returns matches from the paragraphs of later table rows.
        func collect(_ node: XMLNode) -> String {
            node.name == "w:t" ? (node.stringValue ?? "") : (node.children ?? []).map(collect).joined()
        }
        return try document.nodes(forXPath: xpath).map { collect($0).replacingOccurrences(of: space, with: " ") }
    }

    /// macdoc#347: an external link was written once in place and once more at
    /// the end of its paragraph.
    func testExternalLinkIsWrittenOnceInPlace() throws {
        let xml = try documentXML("See [site](https://example.com) and [part](#x) end.")
        XCTAssertEqual(try texts(xml), ["See site and part end."])
        XCTAssertEqual(try texts(xml, xpath: "//w:hyperlink"), ["site", "part"])
        XCTAssertEqual(try texts(xml, xpath: "//w:hyperlink[@r:id]"), ["site"])
    }

    func testSeveralExternalLinksKeepTheirOrderAndTargets() throws {
        let directory = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = try convert(markdown: "[a](https://a.example)[b](https://b.example) x [c](https://c.example) y", in: directory)
        let xml = try archiveEntry(named: "word/document.xml", in: output)
        let rels = try XMLDocument(data: Data(try archiveEntry(named: "word/_rels/document.xml.rels", in: output).utf8))

        XCTAssertEqual(try texts(xml), ["ab x c y"])
        let document = try XMLDocument(data: Data(xml.utf8))
        let targets = try document.nodes(forXPath: "//w:hyperlink/@r:id").map { id in
            try rels.nodes(forXPath: "//*[local-name()='Relationship'][@Id='\(id.stringValue ?? "")']/@Target")
                .compactMap(\.stringValue).joined()
        }
        XCTAssertEqual(targets, ["https://a.example", "https://b.example", "https://c.example"])
    }

    func testExternalLinkIsWrittenOnceInEveryContainer() throws {
        let link = "[site](https://example.com)"
        for (markdown, expected) in [
            (link, ["site"]),
            ("# A \(link) b", ["A site b"]),
            ("- A \(link) b", ["A site b"]),
            ("> A \(link) b", ["A site b"]),
            ("A **b \(link) c** d", ["A b site c d"]),
            ("| A \(link) b |\n|---|\n| c \(link) d |", ["A site b", "c site d"]),
        ] {
            let xml = try documentXML(markdown)
            XCTAssertEqual(try texts(xml).filter { !$0.isEmpty }, expected, markdown)
            XCTAssertEqual(try texts(xml, xpath: "//w:hyperlink").count, expected.count, markdown)
        }
    }

    func testLineBreaksAroundAnExternalLinkStayInPlace() throws {
        let xml = try documentXML("one  \n[site](https://example.com)  \ntwo")
        let document = try XMLDocument(data: Data(xml.utf8))
        let children = try document.nodes(forXPath: "//w:p[1]/*[not(self::w:pPr)]").map { node in
            try node.nodes(forXPath: ".//w:br").isEmpty ? (node.stringValue ?? "") : "<br>"
        }
        XCTAssertEqual(children, ["one", "<br>", "site", "<br>", "two"])
    }

    /// The label keeps the link look and its superscript, in one link.
    func testExternalLinkLabelKeepsStyleAndSuperscript() throws {
        let xml = try documentXML("The [R<sup>2</sup> value](https://example.com) rose.")
        XCTAssertEqual(try texts(xml, xpath: "//w:hyperlink"), ["R2 value"])
        XCTAssertEqual(try texts(xml, xpath: "//w:r[w:rPr/w:vertAlign/@w:val='superscript']"), ["2"])
        XCTAssertEqual(
            try texts(xml, xpath: "//w:hyperlink/w:r[w:rPr/w:rStyle/@w:val='Hyperlink' and w:rPr/w:color/@w:val='0563C1' and w:rPr/w:u/@w:val='single']"),
            ["R", "2", " value"]
        )
    }

    /// macdoc#361: bold, italics and strikethrough of the label were lost, and
    /// so was the formatting around the link.
    func testLinkLabelKeepsItsFormatting() throws {
        for target in ["https://example.com", "#part"] {
            let xml = try documentXML("x **o [a **b** *c* ~~d~~ ***e***](\(target))** [p](\(target))")
            func label(_ formatting: String) throws -> [String] {
                try texts(xml, xpath: "//w:hyperlink/w:r[w:rPr/w:rStyle/@w:val='Hyperlink'][\(formatting)]")
            }
            XCTAssertEqual(try texts(xml, xpath: "//w:hyperlink"), ["a b c d e", "p"], target)
            XCTAssertEqual(try label("not(w:rPr/w:b)"), ["p"], target)
            XCTAssertEqual(try label("w:rPr/w:i"), ["c", "e"], target)
            XCTAssertEqual(try label("w:rPr/w:strike"), ["d"], target)
            // Single spaces that are runs of their own: two in the label, one
            // between the links. Word keeps them only with `xml:space="preserve"`.
            XCTAssertEqual(xml.components(separatedBy: #"<w:t xml:space="preserve"> </w:t>"#).count - 1, 3, target)
        }
        let xml = try documentXML("[a **b**](https://example.com)")
        XCTAssertEqual(try texts(xml, xpath: "//w:hyperlink/w:r[w:rPr/w:b]"), ["b"])
        XCTAssertEqual(try texts(xml, xpath: "//w:hyperlink/w:r[not(w:rPr/w:b)]"), ["a "])
    }

    /// The target of a link within the document is an attribute value, so the
    /// characters XML reserves have to be escaped in it.
    func testInternalLinkTargetIsEscaped() throws {
        let xml = try documentXML(#"See [part](<#a"b&c'd>) and [next](#x)."#)
        XCTAssertEqual(try texts(xml, xpath: "//w:hyperlink"), ["part", "next"])
        let anchors = try XMLDocument(data: Data(xml.utf8)).nodes(forXPath: "//w:hyperlink/@w:anchor")
        XCTAssertEqual(anchors.map { $0.stringValue ?? "" }, [#"a"b&c'd"#, "x"])
    }

    /// macdoc#361: a hard break in a label was a newline inside `<w:t>`, which
    /// Word shows as a space.
    func testHardBreakInALinkLabelIsABreak() throws {
        for target in ["https://example.com", "#part"] {
            let document = try XMLDocument(data: Data(try documentXML("[one  \n**two**](\(target))").utf8))
            let children = try document.nodes(forXPath: "//w:hyperlink/w:r").map { node in
                try node.nodes(forXPath: "./w:br").isEmpty ? (node.stringValue ?? "") : "<br>"
            }
            XCTAssertEqual(children, ["one", "<br>", "two"], target)
        }
    }

    /// macdoc#361: the title taken from the first heading left out its links.
    func testInferredTitleIncludesLinkText() throws {
        for (markdown, title) in [
            ("# About [Site](https://example.com) here", "About Site here"),
            ("# About [**the** part](#x) here", "About the part here"),
            ("# [Site](https://example.com)", "Site"),
            ("# No link", "No link"),
        ] {
            XCTAssertEqual(try converter.convertMarkdown(markdown).properties.title, title)
        }
    }

    // MARK: - `<br>`

    /// The `<w:p>` elements of `xml`, in document order. Read with patterns,
    /// not XPath, so that it also runs where `XMLDocument` has no working
    /// XPath.
    private func paragraphs(_ xml: String) throws -> [String] {
        let paragraph = try NSRegularExpression(pattern: "<w:p(?: [^>]*)?>.*?</w:p>", options: [.dotMatchesLineSeparators])
        return paragraph.matches(in: xml, range: NSRange(xml.startIndex..., in: xml)).map { String(xml[Range($0.range, in: xml)!]) }
    }

    /// The lines of every paragraph of `xml`: the text between its `<w:br/>`
    /// elements. A paragraph without a break has one line.
    private func lines(_ xml: String) throws -> [[String]] {
        let piece = try NSRegularExpression(pattern: "<w:br\\s*/>|<w:t(?: [^>]*)?>([^<]*)</w:t>")
        return try paragraphs(xml).map { body in
            var lines = [""]
            for found in piece.matches(in: body, range: NSRange(body.startIndex..., in: body)) {
                guard let text = Range(found.range(at: 1), in: body) else {
                    lines.append("")
                    continue
                }
                lines[lines.count - 1] += body[text]
                    .replacingOccurrences(of: "&lt;", with: "<")
                    .replacingOccurrences(of: "&gt;", with: ">")
                    .replacingOccurrences(of: "&amp;", with: "&")
            }
            return lines
        }
    }

    private func lines(ofMarkdown markdown: String, options: ConversionOptions = .default) throws -> [[String]] {
        let directory = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("fixture.md")
        let output = directory.appendingPathComponent("fixture.docx")
        try markdown.write(to: input, atomically: true, encoding: .utf8)
        try converter.convertToFile(input: input, output: output, options: options)
        return try lines(try archiveEntry(named: "word/document.xml", in: output))
    }

    private func cell(_ content: String) -> String {
        "| h |\n|---|\n| \(content) |"
    }

    /// A table cell cannot hold a newline, so `<br>` is the only way to break
    /// a line in it. The tag was stripped like any other and the words on
    /// both sides were written as one: `labellabel`.
    func testBrInATableCellIsALineBreak() throws {
        let xml = try documentXML(cell("label<br>label"))
        XCTAssertEqual(try lines(xml), [["h"], ["label", "label"]], "one paragraph with a break in it. Got: \(xml)")
        XCTAssertFalse(xml.contains("labellabel"), "Got: \(xml)")
        // The break is written the way a Markdown hard break is.
        let hardBreak = try documentXML("label  \nlabel")
        XCTAssertEqual(try lines(hardBreak), [["label", "label"]])
        XCTAssertTrue(hardBreak.contains("<w:r><w:br/></w:r>"), "Got: \(hardBreak)")
        XCTAssertTrue(xml.contains("<w:r><w:br/></w:r>"), "Got: \(xml)")
    }

    func testEverySpellingOfBrIsALineBreak() throws {
        for tag in ["<br>", "<br/>", "<br />", "<BR>", "<Br/>", "<bR />", #"<br class="x">"#, #"<br clear="all"/>"#] {
            XCTAssertEqual(try lines(ofMarkdown: cell("w\(tag)x")), [["h"], ["w", "x"]], tag)
            XCTAssertEqual(try lines(ofMarkdown: "w\(tag)x"), [["w", "x"]], tag)
        }
    }

    func testSeveralBrInOneCell() throws {
        XCTAssertEqual(try lines(ofMarkdown: cell("a<br>b<br>c")), [["h"], ["a", "b", "c"]])
        XCTAssertEqual(try lines(ofMarkdown: cell("a<br><br>b")), [["h"], ["a", "", "b"]], "two breaks leave an empty line")
        XCTAssertEqual(try lines(ofMarkdown: cell("<br>")), [["h"], ["", ""]], "a cell with nothing but a break")
        XCTAssertEqual(try lines(ofMarkdown: "| a<br>b | c<br>d |\n|---|---|\n| e<br>f | g |"),
                       [["a", "b"], ["c", "d"], ["e", "f"], ["g"]], "header cells too")
    }

    /// The break keeps its place between runs of other formatting and a link,
    /// and works inside them.
    func testBrNextToAndInsideBoldAndLinks() throws {
        let xml = try documentXML(cell("**w**<br>[x](https://example.com)<br>y"))
        XCTAssertEqual(try lines(xml), [["h"], ["w", "x", "y"]], "Got: \(xml)")
        let row = try XCTUnwrap(xml.components(separatedBy: "<w:tr>").last)
        let order = ["<w:b/>", ">w<", "<w:br/>", "<w:hyperlink", ">x<", "</w:hyperlink>", "<w:br/>", ">y<"]
        var cursor = row.startIndex
        for part in order {
            guard let found = row.range(of: part, range: cursor..<row.endIndex) else {
                XCTFail("\(part) is missing or out of place in: \(row)")
                return
            }
            cursor = found.upperBound
        }
        XCTAssertEqual(row.components(separatedBy: "<w:br/>").count - 1, 2, "Got: \(row)")
        XCTAssertEqual(row.components(separatedBy: "<w:hyperlink").count - 1, 1, "Got: \(row)")

        let bold = try documentXML(cell("**w<br>x** z"))
        XCTAssertEqual(try lines(bold), [["h"], ["w", "x z"]], "Got: \(bold)")
        XCTAssertEqual(bold.components(separatedBy: "<w:b/>").count - 1, 2, "both halves stay bold. Got: \(bold)")

        for target in ["https://example.com", "#part"] {
            let link = try documentXML(cell("[p<br>q](\(target))"))
            XCTAssertEqual(try lines(link), [["h"], ["p", "q"]], "Got: \(link)")
            let label = try XCTUnwrap(link.range(of: "<w:hyperlink.*?</w:hyperlink>", options: .regularExpression).map { String(link[$0]) })
            XCTAssertTrue(label.contains("<w:br/>"), "the break is part of the link. Got: \(link)")
            XCTAssertEqual(try lines("<w:p>\(label)</w:p>"), [["p", "q"]], target)
        }
    }

    /// `<br>` was dropped everywhere, not only in tables: the inline code
    /// that strips tags is the same for every block.
    func testBrInBodyTextIsALineBreak() throws {
        for (markdown, expected) in [
            ("one<br>two", [["one", "two"]]),
            ("# one<br>two", [["one", "two"]]),
            ("- one<br>two", [["one", "two"]]),
            ("1. one<br>two", [["one", "two"]]),
            ("> one<br>two", [["one", "two"]]),
            ("*one<br>two* ~~three<br>four~~", [["one", "two three", "four"]]),
            ("one<br>two\n\nthree", [["one", "two"], ["three"]]),
        ] {
            XCTAssertEqual(try lines(ofMarkdown: markdown), expected, markdown)
        }
    }

    /// The end of the source line after `<br>` is not a second break and not a
    /// space at the start of the next line, with either setting of
    /// `hardLineBreaks`. A Markdown hard break after `<br>` is a second break.
    func testBrAtTheEndOfASourceLineIsOneBreak() throws {
        var hard = ConversionOptions.default
        hard.hardLineBreaks = true
        for options in [ConversionOptions.default, hard] {
            let label = "hardLineBreaks: \(options.hardLineBreaks)"
            XCTAssertEqual(try lines(ofMarkdown: "one<br>\ntwo", options: options), [["one", "two"]], label)
            XCTAssertEqual(try lines(ofMarkdown: "**one<br>\ntwo**", options: options), [["one", "two"]], label)
            XCTAssertEqual(try lines(ofMarkdown: "[one<br>\ntwo](https://example.com)", options: options), [["one", "two"]], label)
            // The `<br>` can be the last thing in bold text or the last before a tag that shows nothing.
            XCTAssertEqual(try lines(ofMarkdown: "**one<br>**\ntwo", options: options), [["one", "two"]], label)
            XCTAssertEqual(try lines(ofMarkdown: "<span>one<br></span>\ntwo", options: options), [["one", "two"]], label)
            XCTAssertEqual(try lines(ofMarkdown: "one<br>  \ntwo", options: options), [["one", "", "two"]], label)
            // One space or a tab between the `<br>` and the line end: the parser
            // leaves an empty text there, and the line end is still part of the break.
            XCTAssertEqual(try lines(ofMarkdown: "one<br> \ntwo", options: options), [["one", "two"]], label)
            XCTAssertEqual(try lines(ofMarkdown: "one<br>\t\ntwo", options: options), [["one", "two"]], label)
            XCTAssertEqual(try lines(ofMarkdown: "**one<br>** \ntwo", options: options), [["one", "two"]], label)
        }
        XCTAssertEqual(try lines(ofMarkdown: "one\ntwo<br>three\nfour"), [["one two", "three four"]],
                       "other line ends are still a space")
        XCTAssertEqual(try lines(ofMarkdown: "one\ntwo<br>three\nfour", options: hard), [["one", "two", "three", "four"]])
    }

    /// Only the line-break element is read. Inline code shows its text, and
    /// every other tag is still removed with its text kept, as before.
    func testOnlyTheBrElementBecomesABreak() throws {
        XCTAssertEqual(try lines(ofMarkdown: "one `<br>` two"), [["one <br> two"]])
        XCTAssertEqual(try lines(ofMarkdown: cell("one `<br>` two")), [["h"], ["one <br> two"]])
        XCTAssertEqual(try lines(ofMarkdown: "```\none<br>two\n```").first, ["one<br>two"])
        XCTAssertEqual(try lines(ofMarkdown: #"one\<br>two"#), [["one<br>two"]], "an escaped tag is text")
        XCTAssertEqual(try lines(ofMarkdown: "one<span>x</span><u>y</u><kbd>z</kbd>two"), [["onexyztwo"]])
        XCTAssertEqual(try lines(ofMarkdown: "a</br>b<brx>c<break>d"), [["abcd"]],
                       "a closing tag and other elements are not breaks")
        XCTAssertEqual(try lines(ofMarkdown: "x<sup>2<br>3</sup>"), [["x2", "3"]])
        XCTAssertEqual(try verticallyAligned("x<sup>2<br>3</sup>y").superscript, ["2", "3"], "`<sup>` goes on after the break")
    }

    /// Formulas on both sides of a `<br>` are still found, as Word math with
    /// `.omath` and as text without it.
    func testBrBetweenFormulas() throws {
        for markdown in [cell("$x$<br>$y$ z"), "$x$<br>$y$ z", "$x$<br>\n$y$ z"] {
            let directory = try makeWorkspace()
            defer { try? FileManager.default.removeItem(at: directory) }
            let input = directory.appendingPathComponent("fixture.md")
            let output = directory.appendingPathComponent("fixture.docx")
            try markdown.write(to: input, atomically: true, encoding: .utf8)
            try MarkdownToWordConverter(mathMode: .omath).convertToFile(input: input, output: output)
            let xml = try archiveEntry(named: "word/document.xml", in: output)
            let paragraph = try XCTUnwrap(try paragraphs(xml).last, markdown)
            var cursor = paragraph.startIndex
            for part in ["<m:oMath>", "<w:br/>", "<m:oMath>", "> z<"] {
                guard let found = paragraph.range(of: part, range: cursor..<paragraph.endIndex) else {
                    XCTFail("\(part) is missing or out of place for \(markdown) in: \(paragraph)")
                    break
                }
                cursor = found.upperBound
            }
            XCTAssertEqual(paragraph.components(separatedBy: "<m:oMath>").count - 1, 2, markdown)
            XCTAssertEqual(paragraph.components(separatedBy: "<w:br/>").count - 1, 1, markdown)
            XCTAssertFalse(paragraph.contains("$"), markdown)

            XCTAssertEqual(try lines(ofMarkdown: markdown).last, ["$x$", "$y$ z"], "without math conversion: \(markdown)")
        }
    }

    /// The title taken from the first heading has a space where the heading
    /// has a break, whether it is written `<br>` or as a Markdown hard break.
    func testInferredTitleHasASpaceForABreak() throws {
        for markdown in ["# one<br>two", "# one<br/>two", "one  \ntwo\n==="] {
            XCTAssertEqual(try converter.convertMarkdown(markdown).properties.title, "one two", markdown)
        }
        XCTAssertEqual(try converter.convertMarkdown("# one [site<br>name](https://example.com)<br>two").properties.title,
                       "one site name two")
    }

    func testFencedCodeBlocksUseMonospaceAndShading() throws {
        let markdown = """
        ```swift
        let x = 1
        print(x)
        ```
        """

        let directory = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: directory) }

        let output = try convert(markdown: markdown, in: directory)
        let documentXML = try archiveEntry(named: "word/document.xml", in: output)

        XCTAssertTrue(documentXML.contains("Menlo"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("let x = 1"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("print(x)"), "Got: \(documentXML)")
        XCTAssertTrue(documentXML.contains("F7F7F7"), "Got: \(documentXML)")
    }

    private func makeWorkspace() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("md-to-word-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func convert(markdown: String, in directory: URL) throws -> URL {
        let input = directory.appendingPathComponent("fixture.md")
        let output = directory.appendingPathComponent("fixture.docx")
        try markdown.write(to: input, atomically: true, encoding: .utf8)
        try converter.convertToFile(input: input, output: output)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        return output
    }

    private func archiveEntry(named path: String, in archiveURL: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", archiveURL.path, path]

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()

        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        let errorData = stderr.fileHandleForReading.readDataToEndOfFile()

        guard process.terminationStatus == 0 else {
            let errorText = String(decoding: errorData, as: UTF8.self)
            XCTFail("Failed to read archive entry \(path): \(errorText)")
            return ""
        }

        return String(decoding: data, as: UTF8.self)
    }
}
#endif
