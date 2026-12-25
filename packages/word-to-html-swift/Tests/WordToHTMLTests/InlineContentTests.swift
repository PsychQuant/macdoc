#if canImport(XCTest)
import XCTest
import CommonConverterSwift
import OOXMLSwift
@testable import WordToHTML

/// Inline content in the order of the Word file, with all revisions accepted
/// (macdoc#239, #367). Every fixture is synthetic.
final class InlineContentTests: XCTestCase {

    // MARK: - Helpers

    /// A paragraph for each `xml`, written to a Word file and read back.
    private func read(_ xml: String...) throws -> WordDocument {
        var document = WordDocument()
        for xml in xml {
            var run = Run(text: "")
            run.rawXML = xml
            document.appendParagraph(Paragraph(runs: [run]))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).docx")
        defer { try? FileManager.default.removeItem(at: url) }
        try DocxWriter.write(document, to: url)
        return try DocxReader.read(from: url)
    }

    /// The lines inside `<main>`.
    private func convert(_ document: WordDocument) throws -> [String] {
        let html = try WordHTMLConverter().convertToString(document: document)
        let lines = html.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let start = try XCTUnwrap(lines.firstIndex(of: "<main class=\"document\">"))
        let end = try XCTUnwrap(lines.firstIndex(of: "</main>"))
        return Array(lines[(start + 1)..<end])
    }

    private func convert(_ children: BodyChild...) throws -> [String] {
        var document = WordDocument()
        document.body.children = children
        return try convert(document)
    }

    private func withDeletedMark(_ paragraph: Paragraph) -> Paragraph {
        var paragraph = paragraph
        paragraph.revisions.append(Revision(id: 99, type: .deletion, author: "b"))
        paragraph.markRevisionId = 99
        return paragraph
    }

    private func r(_ text: String) -> String { "<m:r><m:t>\(text)</m:t></m:r>" }

    private func mathML(_ content: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        let formulas = OMMLToMathML.formulas(in: "<m:oMath>\(content)</m:oMath>")
        guard formulas.count == 1, case .mathML(let mathML) = formulas[0] else {
            XCTFail("Not converted: \(formulas)", file: file, line: line)
            return ""
        }
        return mathML
    }

    // MARK: - Tracked changes

    func testAcceptedTextOfNestedRevisions() throws {
        let document = try read(
            #"<w:r><w:t xml:space="preserve">Base text. </w:t></w:r><w:ins w:id="1" w:author="A" w:date="2026-01-01T00:00:00Z"><w:r><w:t xml:space="preserve">Inserted by A. </w:t></w:r></w:ins><w:del w:id="2" w:author="A" w:date="2026-01-01T00:00:00Z"><w:r><w:delText xml:space="preserve">Deleted by A. </w:delText></w:r></w:del><w:r><w:t>End.</w:t></w:r>"#,
            #"<w:ins w:id="3" w:author="A" w:date="2026-01-01T00:00:00Z"><w:r><w:t xml:space="preserve">Alpha </w:t></w:r><w:del w:id="4" w:author="B" w:date="2026-01-02T00:00:00Z"><w:r><w:delText xml:space="preserve">beta </w:delText></w:r></w:del><w:r><w:t>gamma.</w:t></w:r></w:ins>"#,
            #"<w:del w:id="6" w:author="B" w:date="2026-01-02T00:00:00Z"><w:r><w:delText>Whole paragraph deleted.</w:delText></w:r></w:del>"#,
            #"<w:moveFrom w:id="7" w:author="B" w:date="2026-01-02T00:00:00Z"><w:r><w:t>moved</w:t></w:r></w:moveFrom><w:r><w:t xml:space="preserve">kept </w:t></w:r><w:moveTo w:id="8" w:author="B" w:date="2026-01-02T00:00:00Z"><w:r><w:t>moved</w:t></w:r></w:moveTo>"#)
        XCTAssertEqual(try convert(document),
                       ["<p>Base text. Inserted by A. End.</p>", "<p>Alpha gamma.</p>", "<p>kept moved</p>"])
    }

    func testDeletedParagraphMarkJoinsTheNextParagraph() throws {
        var heading = Paragraph(text: "one ")
        heading.properties.style = "Heading1"
        XCTAssertEqual(
            try convert(.paragraph(withDeletedMark(heading)), .paragraph(Paragraph(text: "two")), .paragraph(Paragraph(text: "three"))),
            ["<p>one two</p>", "<p>three</p>"])
    }

    func testDeletedListItemLeavesNoBullet() throws {
        var gone = Run(text: "gone")
        gone.revisionId = 1
        var deleted = Paragraph(runs: [gone])
        deleted.revisions = [Revision(id: 1, type: .deletion, author: "a")]
        var kept = Paragraph(text: "kept")
        deleted.properties.numbering = NumberingInfo(numId: 1, level: 0)
        kept.properties.numbering = NumberingInfo(numId: 1, level: 0)
        XCTAssertEqual(try convert(.paragraph(withDeletedMark(deleted)), .paragraph(kept)).filter { $0.hasPrefix("<li>") },
                       ["<li>kept</li>"])
    }

    // MARK: - Breaks, fields and containers

    func testBreaksAndTabs() throws {
        XCTAssertEqual(
            try convert(read("<w:r><w:rPr><w:b/></w:rPr><w:t>one</w:t><w:br/><w:t>two</w:t><w:tab/><w:t>three</w:t></w:r>")),
            ["<p><strong>one</strong><br /><strong>two</strong> <strong>three</strong></p>"])
        XCTAssertEqual(
            try convert(read(#"<w:r><w:br w:type="page"/></w:r>"#, #"<w:r><w:t>a</w:t><w:br w:type="page"/><w:t>b</w:t><w:br w:type="page"/></w:r>"#)),
            ["<p>a<br />b</p>"])
    }

    func testCodeKeepsBreaksAndTabs() throws {
        var document = try read("<w:r><w:t>if a &lt; b</w:t><w:br/><w:tab/><w:t>c</w:t></w:r>")
        guard case .paragraph(var paragraph) = document.body.children[0] else { return XCTFail("Not a paragraph") }
        paragraph.properties.style = "Code"
        document.body.children = [.paragraph(paragraph)]
        XCTAssertEqual(try convert(document), ["<pre><code>if a &lt; b", "c</code></pre>"])
    }

    func testFieldsAndContentControls() throws {
        XCTAssertEqual(
            try convert(read(#"<w:r><w:t xml:space="preserve">Figure </w:t></w:r><w:fldSimple w:instr=" SEQ Figure "><w:r><w:t>1</w:t></w:r></w:fldSimple><w:r><w:t>:</w:t></w:r><w:sdt><w:sdtPr><w:tag w:val="t"/></w:sdtPr><w:sdtContent><w:r><w:rPr><w:i/></w:rPr><w:t>inside</w:t></w:r></w:sdtContent></w:sdt><w:r><w:t>.</w:t></w:r>"#)),
            ["<p>Figure 1:<em>inside</em>.</p>"])
        XCTAssertEqual(
            try convert(read(#"<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText> PAGE </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>7</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r>"#)),
            ["<p>7</p>"])
    }

    func testLinkWithMixedContent() throws {
        XCTAssertEqual(
            try convert(read(#"<w:hyperlink w:anchor="x"><w:r><w:t>a</w:t></w:r><w:ins w:id="1" w:author="A"><w:r><w:t>b</w:t></w:r></w:ins><w:r><w:br/><w:t>c</w:t></w:r></w:hyperlink><w:hyperlink w:anchor="x"><w:r><w:t>d</w:t></w:r></w:hyperlink>"#)),
            [##"<p><a href="#x">ab<br />c</a><a href="#x">d</a></p>"##])
    }

    func testRuby() throws {
        let ruby = "<w:r><w:ruby><w:rt><w:r><w:t>kanji</w:t></w:r></w:rt><w:rubyBase><w:r><w:t>漢字</w:t></w:r></w:rubyBase></w:ruby></w:r>"
        XCTAssertEqual(try convert(read(ruby + "<w:r><w:t>!</w:t></w:r>")), ["<p><ruby>漢字<rt>kanji</rt></ruby>!</p>"])
    }

    func testNoteReferenceStaysInPlace() throws {
        var document = try read(#"<w:r><w:t>one</w:t></w:r><w:r><w:footnoteReference w:id="1"/></w:r><w:r><w:t xml:space="preserve"> two</w:t></w:r>"#)
        var gone = Run(text: "old ")
        gone.revisionId = 1
        var body = Paragraph(runs: [gone, Run(text: "new")])
        body.revisions = [Revision(id: 1, type: .deletion, author: "a")]
        var footnote = Footnote(id: 1, text: "old new", paragraphIndex: 0)
        footnote.bodyChildren = [.paragraph(body)]
        document.footnotes.footnotes = [footnote]
        let lines = try convert(document)
        XCTAssertEqual(lines[0], ##"<p>one<sup class="footnote-ref"><a id="fnref-1" href="#fn-1">1</a></sup> two</p>"##)
        XCTAssertTrue(lines.contains { $0.contains("<p>new <a class=\"footnote-backref\"") }, "Got: \(lines)")
    }

    func testFieldCodeWithANestedFieldIsNotText() throws {
        func char(_ type: String) -> String { "<w:r><w:fldChar w:fldCharType=\"\(type)\"/></w:r>" }
        let nested = char("begin") + "<w:r><w:instrText>PAGE</w:instrText></w:r>" + char("separate") + "<w:r><w:t>7</w:t></w:r>" + char("end")
        let field = char("begin") + "<w:r><w:instrText>IF </w:instrText></w:r>" + nested + "<w:r><w:instrText> = 7 yes</w:instrText></w:r>"
            + char("separate") + "<w:r><w:t>yes</w:t></w:r>" + char("end")
        XCTAssertEqual(try convert(read(field)), ["<p>yes</p>"])
    }

    func testNoteReferenceInALink() throws {
        let lines = try convert(read(#"<w:hyperlink w:anchor="here"><w:r><w:t>one</w:t></w:r><w:r><w:footnoteReference w:id="1"/></w:r></w:hyperlink>"#))
        XCTAssertEqual(lines[0], ##"<p><a href="#here">one<sup class="footnote-ref" id="fnref-1">1</sup></a></p>"##)
    }

    // MARK: - Formulas

    func testFormulasInAParagraph() throws {
        XCTAssertEqual(
            try convert(read("<w:r><w:t xml:space=\"preserve\">Let </w:t></w:r><m:oMath>\(r("x"))</m:oMath><w:r><w:t>.</w:t></w:r>")),
            ["<p>Let <math><mi>x</mi></math>.</p>"])
        XCTAssertEqual(
            try convert(read("<m:oMathPara><m:oMath>\(r("x"))</m:oMath></m:oMathPara>")),
            ["<p><math display=\"block\"><mi>x</mi></math></p>"])
    }

    func testFormulaThatCannotBeConvertedLeavesAMarker() throws {
        XCTAssertEqual(
            try convert(read("<m:oMath>\(r("x"))<m:unknown>\(r("&lt;"))</m:unknown></m:oMath>")),
            ["<p><span class=\"formula\">【公式無法轉成 MathML：x&lt;】</span></p>"])
    }

    func testFormulaTokens() {
        XCTAssertEqual(mathML(r("2x-1.5&lt;y")), "<mn>2</mn><mi>x</mi><mo>−</mo><mn>1.5</mn><mo>&lt;</mo><mi>y</mi>")
        XCTAssertEqual(mathML(r("(a &amp; b)")),
                       "<mo stretchy=\"false\">(</mo><mi>a</mi><mtext>\u{00A0}</mtext><mo>&amp;</mo><mtext>\u{00A0}</mtext><mi>b</mi><mo stretchy=\"false\">)</mo>")
        func styled(_ property: String, _ text: String) -> String {
            mathML("<m:r><m:rPr>\(property)</m:rPr><m:t>\(text)</m:t></m:r>")
        }
        XCTAssertEqual(styled("<m:sty m:val=\"p\"/>", "sin"), "<mi>sin</mi>")
        XCTAssertEqual(styled("<m:sty m:val=\"p\"/>", "d"), "<mi mathvariant=\"normal\">d</mi>")
        XCTAssertEqual(styled("<m:sty m:val=\"b\"/>", "X1"), "<mi>𝐗</mi><mn>𝟏</mn>")
        XCTAssertEqual(styled("<m:scr m:val=\"double-struck\"/>", "RE"), "<mi>ℝ</mi><mi>𝔼</mi>")
        XCTAssertEqual(styled("<m:nor/>", "if x"), "<mtext>if\u{00A0}x</mtext>")
        XCTAssertEqual(mathML("<w:del>\(r("a"))</w:del><w:ins>\(r("b"))</w:ins>"), "<mi>b</mi>")
    }

    func testFormulaStructures() {
        let x = "<m:e>\(r("x"))</m:e>", i = "<m:sub>\(r("i"))</m:sub>", two = "<m:sup>\(r("2"))</m:sup>"
        let ab = "<m:num>\(r("a"))</m:num><m:den>\(r("b"))</m:den>"
        let (mx, mi, m2) = ("<mi>x</mi>", "<mi>i</mi>", "<mn>2</mn>")
        let open = "<mo fence=\"true\" stretchy=\"true\">(</mo>", close = "<mo fence=\"true\" stretchy=\"true\">)</mo>"
        let bar = "<mo fence=\"true\" stretchy=\"true\">|</mo>", brace = "<mo fence=\"true\" stretchy=\"true\">{</mo>"
        let cases: [(String, String)] = [
            ("<m:f>\(ab)</m:f>", "<mfrac><mi>a</mi><mi>b</mi></mfrac>"),
            ("<m:f><m:fPr><m:type m:val=\"lin\"/></m:fPr>\(ab)</m:f>", "<mrow><mi>a</mi><mo>/</mo><mi>b</mi></mrow>"),
            ("<m:f><m:fPr><m:type m:val=\"noBar\"/></m:fPr>\(ab)</m:f>", "<mfrac linethickness=\"0\"><mi>a</mi><mi>b</mi></mfrac>"),
            ("<m:sSub>\(x)\(i)</m:sSub>", "<msub>\(mx)\(mi)</msub>"),
            ("<m:sSup><m:e>\(r("xy"))</m:e>\(two)</m:sSup>", "<msup><mrow><mi>x</mi><mi>y</mi></mrow>\(m2)</msup>"),
            ("<m:sSubSup>\(x)\(i)\(two)</m:sSubSup>", "<msubsup>\(mx)\(mi)\(m2)</msubsup>"),
            ("<m:sPre>\(i)\(two)\(x)</m:sPre>", "<mmultiscripts>\(mx)<mprescripts/>\(mi)\(m2)</mmultiscripts>"),
            ("<m:rad><m:radPr><m:degHide m:val=\"1\"/></m:radPr><m:deg/>\(x)</m:rad>", "<msqrt>\(mx)</msqrt>"),
            ("<m:rad><m:deg>\(r("3"))</m:deg>\(x)</m:rad>", "<mroot>\(mx)<mn>3</mn></mroot>"),
            ("<m:nary><m:naryPr><m:chr m:val=\"∑\"/></m:naryPr>\(i)\(two)\(x)</m:nary>",
             "<mrow><munderover><mo>∑</mo>\(mi)\(m2)</munderover>\(mx)</mrow>"),
            ("<m:nary><m:naryPr><m:supHide m:val=\"1\"/></m:naryPr>\(i)<m:sup/>\(x)</m:nary>",
             "<mrow><msub><mo>∫</mo>\(mi)</msub>\(mx)</mrow>"),
            ("<m:d>\(x)</m:d>", "<mrow>\(open)\(mx)\(close)</mrow>"),
            ("<m:d>\(x)\(x)</m:d>", "<mrow>\(open)\(mx)\(bar)\(mx)\(close)</mrow>"),
            ("<m:d><m:dPr><m:begChr m:val=\"{\"/><m:endChr m:val=\"\"/></m:dPr>\(x)</m:d>", "<mrow>\(brace)\(mx)</mrow>"),
            ("<m:func><m:fName>\(r("f"))</m:fName>\(x)</m:func>", "<mrow><mi>f</mi><mo>&#x2061;</mo>\(mx)</mrow>"),
            ("<m:limLow>\(x)<m:lim>\(r("i"))</m:lim></m:limLow>", "<munder>\(mx)\(mi)</munder>"),
            ("<m:acc>\(x)</m:acc>", "<mover accent=\"true\">\(mx)<mo>^</mo></mover>"),
            ("<m:bar><m:barPr><m:pos m:val=\"top\"/></m:barPr>\(x)</m:bar>", "<mover>\(mx)<mo>¯</mo></mover>"),
            ("<m:groupChr>\(x)</m:groupChr>", "<munder>\(mx)<mo>⏟</mo></munder>"),
            ("<m:m><m:mr>\(x)\(x)</m:mr></m:m>", "<mtable><mtr><mtd>\(mx)</mtd><mtd>\(mx)</mtd></mtr></mtable>"),
            ("<m:eqArr><m:e>\(r("x&amp;=2"))</m:e></m:eqArr>",
             "<mtable><mtr><mtd style=\"text-align: right; padding-right: 0;\">\(mx)</mtd><mtd style=\"text-align: left; padding-left: 0;\"><mo>=</mo>\(m2)</mtd></mtr></mtable>"),
        ]
        for (xml, expected) in cases {
            XCTAssertEqual(mathML(xml), expected)
        }
    }
}
#endif
