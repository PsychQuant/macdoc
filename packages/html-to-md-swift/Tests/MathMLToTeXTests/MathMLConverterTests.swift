import SwiftSoup
import XCTest
@testable import MathMLToTeX

final class MathMLConverterTests: XCTestCase {
    private func tex(_ inner: String) throws -> String {
        let document = try SwiftSoup.parse("<body><math>\(inner)</math></body>")
        return try MathMLConverter.convert(try XCTUnwrap(document.select("math").first()))
    }

    private func assertFails(
        _ inner: String, with expected: MathConversionError, line: UInt = #line
    ) {
        XCTAssertThrowsError(try tex(inner), line: line) {
            XCTAssertEqual($0 as? MathConversionError, expected, line: line)
        }
    }

    func testFractionsAndRoots() throws {
        XCTAssertEqual(try tex("<mfrac><mi>a</mi><mi>b</mi></mfrac>"), "\\frac{a}{b}")
        XCTAssertEqual(try tex("<msqrt><mi>x</mi><mo>+</mo><mn>1</mn></msqrt>"), "\\sqrt{x+1}")
        XCTAssertEqual(try tex("<mroot><mi>x</mi><mn>3</mn></mroot>"), "\\sqrt[{3}]{x}")
        XCTAssertEqual(
            try tex("<mfrac linethickness=\"0\"><mi>n</mi><mi>k</mi></mfrac>"), "\\genfrac{}{}{0pt}{}{n}{k}"
        )
    }

    func testScriptsKeepTheirBaseGrouped() throws {
        XCTAssertEqual(try tex("<msup><mi>x</mi><mn>2</mn></msup>"), "x^{2}")
        XCTAssertEqual(try tex("<msub><mi>β</mi><mn>0</mn></msub>"), "\\beta_{0}")
        XCTAssertEqual(try tex("<msubsup><mi>s</mi><mi>i</mi><mn>2</mn></msubsup>"), "s_{i}^{2}")
        // 沒有大括號時會是 double superscript。
        XCTAssertEqual(
            try tex("<msup><msup><mi>x</mi><mn>2</mn></msup><mn>3</mn></msup>"), "{x^{2}}^{3}"
        )
        XCTAssertEqual(try tex("<msup><mrow><mi>x</mi></mrow><mn>2</mn></msup>"), "x^{2}")
        XCTAssertEqual(try tex("<msup><mi>f</mi><mo>′</mo></msup>"), "f^{\\prime}")
        XCTAssertEqual(try tex("<msup><mrow/><mn>2</mn></msup>"), "{}^{2}")
    }

    func testPrimedBaseIsGrouped() throws {
        XCTAssertEqual(try tex("<msup><mi>x′</mi><mn>2</mn></msup>"), "{x'}^{2}")
    }

    func testPrimeAfterASuperscript() throws {
        XCTAssertEqual(try tex("<msup><mi>x</mi><mn>2</mn></msup><mo>′</mo>"), "x^{2}{}'")
        XCTAssertEqual(try tex("<mi>f</mi><mo>′</mo>"), "f'")
    }

    func testAttributesThatCarryMeaningAreRefused() throws {
        assertFails("<mtable columnlines=\"none solid\"><mtr><mtd><mi>a</mi></mtd></mtr></mtable>",
                    with: .unsupportedAttribute(element: "mtable", attribute: "columnlines"))
        assertFails("<mrow mathvariant=\"bold\"><mi>x</mi></mrow>",
                    with: .unsupportedAttribute(element: "mrow", attribute: "mathvariant"))
        assertFails("<mspace linebreak=\"newline\"/>", with: .unsupportedAttribute(element: "mspace", attribute: "linebreak"))
        XCTAssertEqual(
            try tex("<mtable columnlines=\"none\" columnalign=\"left\"><mtr class=\"r\"><mtd data-x=\"1\"><mo stretchy=\"false\">+</mo></mtd></mtr></mtable>"),
            "\\begin{matrix}+\\end{matrix}"
        )
    }

    func testRowsThatStartWithABracket() throws {
        XCTAssertEqual(
            try tex("<mtable><mtr><mtd><mi>a</mi></mtd></mtr><mtr><mtd><mo>[</mo><mn>0</mn></mtd></mtr></mtable>"),
            "\\begin{matrix}a \\\\ {}[0\\end{matrix}"
        )
    }

    func testVariantsWithoutAGlyphAreRefused() throws {
        XCTAssertEqual(try tex("<mi mathvariant=\"script\">L</mi>"), "\\mathcal{L}")
        assertFails("<mi mathvariant=\"script\">l</mi>",
                    with: .unsupportedAttribute(element: "mi", attribute: "mathvariant=script"))
        assertFails("<mn mathvariant=\"double-struck\">1</mn>",
                    with: .unsupportedAttribute(element: "mn", attribute: "mathvariant=double-struck"))
    }

    func testBackslashInText() throws {
        XCTAssertEqual(try tex("<mtext>A\\B</mtext>"), "\\text{A\\textbackslash{}B}")
    }

    func testLimitsAndAccents() throws {
        XCTAssertEqual(try tex("<munder><mi>lim sup</mi><mi>n</mi></munder>"), "\\limsup_{n}")
        XCTAssertEqual(
            try tex("<munderover><mo>∑</mo><mrow><mi>i</mi><mo>=</mo><mn>1</mn></mrow><mi>n</mi></munderover>"),
            "\\sum_{i=1}^{n}"
        )
        XCTAssertEqual(try tex("<munder><mo>lim</mo><mi>n</mi></munder>"), "\\lim_{n}")
        // KaTeX 與 MathJax 會在函數名後面放一個看不見的運算子。
        XCTAssertEqual(
            try tex("<munder><mrow><mi>lim</mi><mo>\u{2061}</mo></mrow><mi>n</mi></munder>"), "\\lim_{n}"
        )
        XCTAssertEqual(try tex("<mover><mi>x</mi><mo>¯</mo></mover>"), "\\overline{x}")
        XCTAssertEqual(try tex("<mover><mi>θ</mi><mo>^</mo></mover>"), "\\widehat{\\theta}")
        XCTAssertEqual(try tex("<mover><mo>=</mo><mtext>def</mtext></mover>"), "\\overset{\\text{def}}{=}")
    }

    func testSpaceOnlyWhereCommandNameWouldRunIntoALetter() throws {
        XCTAssertEqual(try tex("<mi>α</mi><mi>x</mi>"), "\\alpha x")
        XCTAssertEqual(try tex("<mi>α</mi><mn>2</mn>"), "\\alpha2")
        XCTAssertEqual(try tex("<mi>sin</mi><mo>\u{2061}</mo><mi>x</mi>"), "\\sin x")
        XCTAssertEqual(try tex("<mi>a</mi><mo>≤</mo><mi>b</mi>"), "a\\leq b")
        XCTAssertEqual(try tex("<mfenced><mi>α</mi><mi>b</mi></mfenced>"), "\\left(\\alpha,b\\right)")
    }

    func testTablesAndFences() throws {
        XCTAssertEqual(
            try tex("""
            <mtable><mtr><mtd><mi>a</mi></mtd><mtd><mi>b</mi></mtd></mtr>
            <mtr><mtd><mi>c</mi></mtd><mtd><mi>d</mi></mtd></mtr></mtable>
            """),
            "\\begin{matrix}a & b \\\\ c & d\\end{matrix}"
        )
        XCTAssertEqual(
            try tex("<mfenced open=\"{\" close=\"\"><mi>x</mi></mfenced>"), "\\left\\{x\\right."
        )
    }

    func testTextNumbersAndVariants() throws {
        XCTAssertEqual(try tex("<mn>1,000</mn>"), "1{,}000")
        XCTAssertEqual(try tex("<mn>5</mn><mo>%</mo>"), "5\\%")
        XCTAssertEqual(try tex("<mtext>if x_1 </mtext>"), "\\text{if x\\_1 }")
        XCTAssertEqual(try tex("<mi mathvariant=\"double-struck\">E</mi>"), "\\mathbb{E}")
        XCTAssertEqual(try tex("<mi mathvariant=\"normal\">∞</mi>"), "\\infty")
        XCTAssertEqual(try tex("<mi mathvariant=\"bold\">β</mi>"), "\\boldsymbol{\\beta}")
        XCTAssertEqual(try tex("<mi mathvariant=\"bold\">x</mi>"), "\\mathbf{x}")
        XCTAssertEqual(try tex("<mn mathvariant=\"bold\">0</mn>"), "\\mathbf{0}")
        XCTAssertEqual(try tex("<mtext mathvariant=\"bold\">a</mtext>"), "\\textbf{a}")
        XCTAssertEqual(try tex("<mi>Var</mi>"), "\\mathrm{Var}")
    }

    func testTeXAnnotationWins() throws {
        let presentation = "<mrow><mi>x</mi></mrow>"
        XCTAssertEqual(
            try tex("<semantics>\(presentation)<annotation encoding=\"application/x-tex\">\\hat{x}</annotation></semantics>"),
            "\\hat{x}"
        )
        // 註記不能用時改從 MathML 轉。
        XCTAssertEqual(
            try tex("<semantics>\(presentation)<annotation encoding=\"application/x-tex\">\\frac{x</annotation></semantics>"),
            "x"
        )
        // 不是 TeX 的註記不算數。
        XCTAssertEqual(
            try tex("<semantics>\(presentation)<annotation encoding=\"StarMath 5.0\">y</annotation></semantics>"), "x"
        )
    }

    func testRefusesWhatItCannotRepresent() {
        assertFails("<menclose><mi>x</mi></menclose>", with: .unsupportedElement("menclose"))
        assertFails(
            "<mtable><mlabeledtr><mtd><mn>1</mn></mtd></mlabeledtr></mtable>", with: .unsupportedElement("mlabeledtr")
        )
        assertFails(
            "<mfrac><mi>a</mi></mfrac>", with: .wrongChildCount(element: "mfrac", expected: 2, actual: 1)
        )
        assertFails("x = 5", with: .strayText(element: "math"))
        assertFails("<mtable><mtr><mtd>1</mtd></mtr></mtable>", with: .strayText(element: "mtd"))
        assertFails(
            "<mo mathvariant=\"script\">+</mo>",
            with: .unsupportedAttribute(element: "mo", attribute: "mathvariant=script")
        )
        assertFails("<mi>\u{E000}</mi>", with: .unreadableCharacter(0xE000))
        assertFails("<mi>x</mi><mo>^</mo><mn>2</mn>", with: .unreadableCharacter(0x5E))
    }

    func testNamespacePrefix() throws {
        let document = try SwiftSoup.parse("<mml:math><mml:mfrac><mml:mi>a</mml:mi><mml:mi>b</mml:mi></mml:mfrac></mml:math>")
        let math = try XCTUnwrap(document.getAllElements().array().first(where: MathMLConverter.isMath))
        XCTAssertEqual(try MathMLConverter.convert(math), "\\frac{a}{b}")
    }

    func testWordsKeepTheirSpaces() throws {
        XCTAssertEqual(try tex("<mi>Reaction Time</mi>"), "\\mathrm{Reaction\\ Time}")
        XCTAssertEqual(try tex("<mo>such that</mo>"), "\\operatorname{such\\ that}")
        XCTAssertEqual(try tex("<mi mathvariant=\"bold\">A B</mi>"), "\\mathbf{A\\ B}")
        XCTAssertEqual(try tex("<mi>α β</mi>"), "\\mathrm{\\alpha\\ \\beta}")
        XCTAssertEqual(try tex("<mo> + </mo><mi> x </mi>"), "+x")
        XCTAssertEqual(try tex("<mn>1 000</mn>"), "1000")
    }
}

final class TeXSourceTests: XCTestCase {
    func testNormalize() throws {
        let cases: [(source: String, expected: String)] = [
            (" x^2\n + 1 ", "x^2 + 1"),
            ("$$x$$", "x"),
            ("\\[ x \\]", "x"),
            ("a % note\n+ b", "a + b"),
            ("50\\% x", "50\\% x"),
            ("x\\ ", "x"),
            ("a \\\\ b", "a \\\\ b"),
            ("\\begin{equation} x=1 \\label{a}\\end{equation}", "x=1"),
            ("\\begin{align*}a&=b\\end{align*}", "\\begin{aligned}a&=b\\end{aligned}"),
            ("\\documentclass{article}\\begin{document}$$\\alpha$$\\end{document}", "\\alpha"),
        ]
        for (source, expected) in cases {
            XCTAssertEqual(try TeXSource.normalize(source), expected, source)
        }
    }

    func testRefusesTeXThatWouldBreakTheDelimiters() {
        for source in ["", "  ", "\\frac{a", "a}b{", "\\text{$x$}", "$x$ and $y$", "\\begin{eqnarray}a\\end{eqnarray}"] {
            XCTAssertThrowsError(try TeXSource.normalize(source), source)
        }
    }

    func testTagsLabelsAndSecondFormulas() throws {
        XCTAssertEqual(try TeXSource.normalize("x=1 \\label{eq:1}"), "x=1")
        XCTAssertThrowsError(try TeXSource.normalize("\\begin{align}a&=b\\tag{1}\\end{align}"))
        XCTAssertThrowsError(try TeXSource.normalize("\\(a\\) + \\(b\\)"))
        XCTAssertEqual(try TeXSource.normalize("a\\\\[2pt] b"), "a\\\\[2pt] b")
    }

    func testVerticalBarsInTextGroups() {
        XCTAssertEqual(TeXSource.replacingVerticalBars(in: "\\text{a|b}|x"), "\\text{a\\textbar{}b}\\vert x")
    }

    func testVerticalBarsInTables() {
        XCTAssertEqual(TeXSource.replacingVerticalBars(in: "|x|"), "\\vert x\\vert")
        XCTAssertEqual(TeXSource.replacingVerticalBars(in: "\\|x\\|"), "\\Vert x\\Vert")
        XCTAssertEqual(
            TeXSource.replacingVerticalBars(in: "\\begin{array}{c|c}a\\end{array}"), "\\begin{array}{c|c}a\\end{array}"
        )
    }

    /// 結尾的「\ 」去掉空白後只剩反斜線，會跳脫後面的 $ 或 \end。
    func testNoBackslashIsLeftAtTheEnd() throws {
        let cases: [(source: String, expected: String)] = [
            ("x=1.\\ \\label{eq:1}", "x=1."),
            ("y=a+b,\\ \\ \\ \\label{e1}", "y=a+b,"),
            ("\\begin{equation} x=1\\ \\end{equation}", "x=1"),
            ("\\begin{equation}x=1\\ \\label{a}\\end{equation}\\ ", "x=1"),
            ("\\begin{align}a&=b\\ \\end{align}", "\\begin{aligned}a&=b\\end{aligned}"),
            ("\\begin{align}a&=b\\ \\label{a}\\\\ c&=d\\ \\label{b}\\end{align}", "\\begin{aligned}a&=b\\ \\\\ c&=d\\end{aligned}"),
            ("\\begin{gather*}a\\\\ b\\\\\\end{gather*}", "\\begin{gathered}a\\\\ b\\\\\\end{gathered}"),
            ("\\begin{cases}a\\ \\label{c}\\end{cases}", "\\begin{cases}a\\ \\end{cases}"),
            ("$$x\\ $$", "x"),
        ]
        for (source, expected) in cases {
            XCTAssertEqual(try TeXSource.normalize(source), expected, source)
        }
        XCTAssertThrowsError(try TeXSource.normalize("\\ \\label{a}"))
    }

    func testRemovingALabelKeepsCommandNamesApart() throws {
        XCTAssertEqual(try TeXSource.normalize("\\alpha\\label{a}x"), "\\alpha x")
    }

    func testUnmatchedBracketAtTheEnd() {
        XCTAssertEqual(TeXSource.replacingUnmatchedBrackets(in: "(0,1]"), "(0,1\\rbrack")
        XCTAssertEqual(TeXSource.replacingUnmatchedBrackets(in: "(0,1]x"), "(0,1\\rbrack x")
    }
}
