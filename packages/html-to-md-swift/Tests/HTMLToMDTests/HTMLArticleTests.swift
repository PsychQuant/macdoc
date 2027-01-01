import CommonConverterSwift
import XCTest
@testable import HTMLToMD

final class HTMLArticleTests: XCTestCase {
    private func withFile<T>(_ html: String, _ body: (URL) throws -> T) throws -> T {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("article-\(UUID().uuidString).html")
        try html.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        return try body(url)
    }

    private func article(_ html: String, options: ConversionOptions = .default) throws -> ArticleConversion {
        try withFile(html) { try HTMLConverter().convertArticle(input: $0, options: options) }
    }

    private func markdown(_ body: String) throws -> String {
        try article("<article>\(body)</article>").markdown.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private let page = """
    <html><head><title>T</title></head><body>
      <header>Site name</header><nav><a href="/">Menu</a></nav>
      <article>
        <header><h1>Title</h1><nav>In-article menu</nav></header>
        <p>Body text.</p>
        <aside>Related links</aside>
        <blockquote><p>Quote</p><footer>Source of quote</footer></blockquote>
        <aside role="doc-footnote"><p>A footnote.</p></aside>
        <footer>Share this</footer>
      </article>
      <footer>Copyright</footer>
    </body></html>
    """

    // MARK: - 正文

    func testOutputsOnlyTheArticle() throws {
        XCTAssertEqual(try article(page).markdown, """
        # Title

        Body text.

        > Quote
        >
        > Source of quote

        A footnote.


        """)
    }

    func testPlainConvertStillOutputsTheWholePage() throws {
        let md = try withFile(page) { try HTMLConverter().convertToString(input: $0, options: .default) }
        for text in ["Site name", "Menu", "Related links", "Share this", "Copyright"] {
            XCTAssertTrue(md.contains(text), "missing \(text): \(md)")
        }
    }

    func testPlainConvertLeavesMathUntouched() throws {
        let html = "<p>x<sup>2</sup> \\(y\\) <math><mfrac><mi>a</mi><mi>b</mi></mfrac></math></p>"
        let md = try withFile(html) { try HTMLConverter().convertToString(input: $0, options: .default) }
        XCTAssertFalse(md.contains("$"), md)
        XCTAssertTrue(md.contains("x2"), md)
        XCTAssertTrue(md.contains("ab"), md)
    }

    func testCandidateOrder() throws {
        XCTAssertEqual(
            try article("<main><p>Outside</p><article><p>Inside</p></article></main>").markdown, "Inside\n\n"
        )
        XCTAssertEqual(try article("<article></article><main><p>Main</p></main>").markdown, "Main\n\n")
        XCTAssertEqual(try article("<div role=\"main\"><p>Role</p></div><p>Other</p>").markdown, "Role\n\n")
        XCTAssertEqual(
            try article("<article><p>Card</p></article><article><p>The long one</p></article>").markdown,
            "The long one\n\n"
        )
    }

    func testNoArticleIsAnError() throws {
        for html in ["<p>Text</p>", "<main> </main><p>Text</p>", "<main><nav>Menu</nav></main>", ""] {
            XCTAssertThrowsError(try article(html), html) {
                XCTAssertEqual($0 as? HTMLArticleError, .articleNotFound)
            }
        }
    }

    // MARK: - 公式

    func testInlineAndDisplayMath() throws {
        XCTAssertEqual(
            try markdown("<p>Let <math><mfrac><mi>a</mi><mi>b</mi></mfrac></math> be.</p>"),
            "Let $\\frac{a}{b}$ be."
        )
        XCTAssertEqual(
            try markdown("<p>A</p><math display=\"block\"><mi>x</mi></math><p>B</p>"), "A\n\n$$x$$\n\nB"
        )
        XCTAssertEqual(
            try markdown("<p>A <script type=\"math/tex\">x_1</script></p><script type=\"math/tex; mode=display\">y</script><p>B</p>"),
            "A $x_1$\n\n$$y$$\n\nB"
        )
    }

    func testDelimitedTeXInText() throws {
        XCTAssertEqual(try markdown("<p>If \\(a_1 &lt; b\\) then \\[c_2\\] done_ok</p>"),
                       "If $a_1 < b$ then\n\n$$c_2$$\n\ndone\\_ok")
        XCTAssertFalse(try markdown("<p>Use <code>\\(x\\)</code></p>").contains("$"))
        XCTAssertFalse(try markdown("<p>open \\( only</p>").contains("$"))
    }

    func testRenderedCopiesAreNotDuplicated() throws {
        XCTAssertEqual(try markdown("""
        <p>K <span class="katex"><span class="katex-mathml"><math><semantics><mi>x</mi>\
        <annotation encoding="application/x-tex">x</annotation></semantics></math></span>\
        <span class="katex-html" aria-hidden="true">x</span></span>.</p>
        """), "K $x$.")
        XCTAssertEqual(try markdown("""
        <p>M <span class="MathJax_Preview">x</span><span class="MathJax" id="MathJax-Element-1-Frame">x</span>\
        <script type="math/tex" id="MathJax-Element-1">x</script>.</p>
        """), "M $x$.")
    }

    func testMathJaxMathMLScripts() throws {
        XCTAssertEqual(try markdown("""
        <p>M <span class="MathJax" id="MathJax-Element-1-Frame"><nobr>ab</nobr><math><mi>a</mi></math></span>\
        <script type="math/mml" id="MathJax-Element-1"><math><mfrac><mi>a</mi><mi>b</mi></mfrac></math></script>.</p>
        """), "M $\\frac{a}{b}$.")
    }

    func testDollarSignsInText() throws {
        XCTAssertEqual(try markdown("<p>Pay US$<math><mi>x</mi></math> or $5</p>"), "Pay US\\$ $x$ or \\$5")
        XCTAssertEqual(try markdown("<p>Then $$x_1 + \\alpha$$ ok</p>"), "Then\n\n$$x_1 + \\alpha$$\n\nok")
    }

    func testAdjacentFormulasStayApart() throws {
        XCTAssertEqual(try markdown("<p><math><mi>a</mi></math><math><mi>b</mi></math></p>"), "$a$ $b$")
        XCTAssertEqual(try markdown("<p>\\(a\\)\\(b\\)</p>"), "$a$ $b$")
    }

    func testLinkLabelsAreNotEscapedTwice() throws {
        XCTAssertEqual(try markdown("<p><a href=\"#r1\"><sup>1</sup></a></p>"), "[<sup>1</sup>](#r1)")
        XCTAssertEqual(
            try markdown("<p><a href=\"#e\"><math><msub><mi>β</mi><mn>1</mn></msub></math></a></p>"), "[$\\beta_{1}$](#e)"
        )
    }

    func testDisplayMathInsideMarkupStaysInline() throws {
        XCTAssertEqual(try markdown("<ul><li>a \\[x\\] b</li></ul>"), "- a $x$ b")
        XCTAssertEqual(try markdown("<h2>On \\[x\\]</h2><p><b>a \\[y\\]</b></p>"), "## On $x$\n\n**a $y$**")
    }

    func testFormulaBeforeADigit() throws {
        XCTAssertEqual(try markdown("<p>3<math><mo>×</mo></math>10<sup>5</sup></p>"), "3$\\times$ 10<sup>5</sup>")
    }

    func testBareEnvironmentsInText() throws {
        XCTAssertEqual(try markdown("<p>\\begin{equation}x_1=2\\end{equation}</p>"), "$$x_1=2$$")
        XCTAssertEqual(
            try markdown("<p>So \\begin{align}a&amp;=b\\\\[2pt] c&amp;=d]\\end{align}</p>"),
            "So\n\n$$\\begin{aligned}a&=b\\\\[2pt] c&=d]\\end{aligned}$$"
        )
    }

    func testFallbackImageOfAFormulaIsNotOutput() throws {
        let formula = "<math><semantics><mi>x</mi><annotation encoding=\"application/x-tex\">{\\displaystyle x}</annotation></semantics></math>"
        XCTAssertEqual(
            try markdown("<p>A <span><span>\(formula)</span><img src=\"m.svg\" alt=\"{\\displaystyle x}\"></span> <img src=\"f.png\" alt=\"Figure\"></p>"),
            "A ${\\displaystyle x}$ ![Figure](f.png)"
        )
        // 替代文字剛好和公式一樣的圖片不是備用圖。
        let a = "<math alttext=\"A\"><mi>A</mi></math>"
        // 公式出現兩次時，圖片不是其中一個的備份。
        XCTAssertTrue(try markdown("<p>\(a) \(a)<img src=\"f.png\" alt=\"A\"></p>").contains("![A](f.png)"))
        XCTAssertTrue(try markdown("<p>\(a)<img src=\"f.png\" alt=\"A\"><img src=\"g.png\" alt=\"B\"></p>").contains("![A](f.png)"))
        XCTAssertTrue(try markdown("<div><p>Panel \(a) shows</p><img src=\"f.png\" alt=\"A\"></div>").contains("![A](f.png)"))
        XCTAssertTrue(try markdown("<figure><img src=\"f.png\" alt=\"A\"><figcaption>\(a)</figcaption></figure>").contains("![A](f.png)"))
    }

    func testUnknownMathScriptsKeepTheirSourceAndAreReported() throws {
        let result = try article("""
        <article><p>x <span class="MathJax_Preview">[image]</span><script type="math/asciimath">x^2</script> \
        <span class="MathJax_Preview">y</span><script type="math/tex">y</script> \
        <script type="math/mml"><![CDATA[<math><mi>z</mi></math>]]></script></p></article>
        """)
        XCTAssertEqual(result.markdown, "x `x^2` $y$ $z$\n\n")
        XCTAssertEqual(result.unconvertedMath.map(\.index), [1])
    }

    func testFormulasWithOnlyARenderedCopy() throws {
        XCTAssertEqual(
            try markdown("<p>Let <mjx-container display=\"true\" data-latex=\"x^2\"><mjx-math></mjx-math></mjx-container></p>"),
            "Let\n\n$$x^2$$"
        )
        XCTAssertEqual(
            try markdown("<p><span class=\"MathJax\" data-mathml=\"&lt;math&gt;&lt;mi&gt;x&lt;/mi&gt;&lt;/math&gt;\"><nobr>x</nobr></span></p>"),
            "$x$"
        )
        let result = try article("""
        <article><p>A <mjx-container><mjx-math></mjx-math></mjx-container> \
        <span class="katex"><span class="katex-html">ba</span></span></p></article>
        """)
        XCTAssertEqual(result.markdown, "A `[math]` `ba`\n\n")
        XCTAssertEqual(result.unconvertedMath.map(\.reason), Array(repeating: "頁面只有公式的畫面，沒有原始碼", count: 2))
    }

    func testMathJax2RenderingWithoutSourceIsReported() throws {
        let frame = "<span class=\"MathJax\" id=\"MathJax-Element-1-Frame\"><nobr><span class=\"math\">x<span>2</span></span></nobr></span>"
        for rendering in [
            frame,
            "<span class=\"MathJax_Preview\">x2</span>\(frame)",
            "<div class=\"MathJax_Display\">\(frame)</div>",
            "<span class=\"MathJax_CHTML\"><span class=\"mjx-chtml\">x2</span></span>",
            "<span class=\"MathJax_SVG\"><svg><text>x2</text></svg></span>",
        ] {
            let result = try article("<article><p>A \(rendering) b</p></article>")
            XCTAssertEqual(result.markdown.split(whereSeparator: \.isWhitespace), ["A", "`x2`", "b"], rendering)
            XCTAssertEqual(result.unconvertedMath.map(\.reason), ["頁面只有公式的畫面，沒有原始碼"], rendering)
        }
        XCTAssertEqual(try markdown("<div class=\"MathJax\"><p>Let \\(a\\) be.</p></div>"), "Let $a$ be.")
        // 一般段落裡有 svg 圖時也不是一個公式。
        XCTAssertEqual(try markdown("<div class=\"MathJax\"><svg></svg><p>Let \\(a\\) be.</p></div>"), "Let $a$ be.")
    }

    func testFormulasInsideCodeAreKeptAndReported() throws {
        let result = try article("""
        <article><h2>Code</h2><p>Use <code>f(<script type="math/tex">x^2</script>)</code> and \
        <code><math><mfrac><mi>a</mi><mi>b</mi></mfrac></math></code></p>\
        <pre><code>y = <math><menclose><mi>z</mi></menclose></math></code></pre></article>
        """)
        // 程式碼裡放不了公式，所以留下原始碼，和 stderr 說的一樣。
        XCTAssertTrue(result.markdown.contains(
            "`f(x^2)` and `<math><mfrac><mi>a</mi><mi>b</mi></mfrac></math>`"
        ), result.markdown)
        XCTAssertTrue(result.markdown.contains("```\ny = <math>"), result.markdown)
        XCTAssertEqual(result.unconvertedMath.map(\.index), [1, 2, 3])
        XCTAssertEqual(result.unconvertedMath.map(\.heading), ["Code", "Code", "Code"])
        XCTAssertEqual(result.unconvertedMath[0].reason, "公式在程式碼裡，Markdown 的程式碼不能放公式")
        XCTAssertEqual(result.unconvertedMath[2].reason, "不支援 MathML 元素 <menclose>")
    }

    func testUnmatchedBracketsInLinkLabels() throws {
        XCTAssertEqual(
            try markdown("<p><a href=\"#e\">on \\([0,1)\\) and \\(\\sqrt[3]{x}\\)</a> \\([0,1)\\)</p>"),
            "[on $\\lbrack 0,1)$ and $\\sqrt[3]{x}$](#e) $[0,1)$"
        )
    }

    func testRenderedCopyBesideItsMathIsNotOutput() throws {
        XCTAssertEqual(try markdown("""
        <p><mjx-container display="true"><mjx-math><mjx-utext>速度</mjx-utext></mjx-math>\
        <mjx-assistive-mml><math><mtext>速度</mtext></math></mjx-assistive-mml></mjx-container></p>
        """), "$$\\text{速度}$$")
        XCTAssertEqual(
            try markdown("<p class=\"katex\">Let <math><mi>a</mi></math> and <math><mi>b</mi></math> be.</p>"),
            "Let $a$ and $b$ be."
        )
        // 子式的 data-latex 不是整個公式。
        let result = try article("""
        <article><p>A <mjx-container><mjx-math><mjx-mi data-latex="x"></mjx-mi><mjx-mi data-latex="y"></mjx-mi>\
        </mjx-math></mjx-container></p></article>
        """)
        XCTAssertEqual(result.markdown, "A `[math]`\n\n")
        XCTAssertEqual(result.unconvertedMath.count, 1)
    }

    func testOldDisplayAttribute() throws {
        XCTAssertEqual(try markdown("<p>So <math mode=\"display\"><mi>x</mi></math> ok</p>"), "So\n\n$$x$$\n\nok")
    }

    func testHeadingOfAFormulaInLooseText() throws {
        XCTAssertEqual(
            try article("<article><h2>A</h2><section><h2>B</h2>\\[\\text{$n$}\\]<h2>C</h2></section></article>")
                .unconvertedMath.first?.heading, "B"
        )
    }

    func testNotesInsidePlainFooterAreKept() throws {
        XCTAssertEqual(
            try markdown("<p>Text</p><footer><p>Share</p><section role=\"doc-endnotes\"><p>Note 1</p></section></footer>"),
            "Text\n\nNote 1"
        )
        XCTAssertEqual(try markdown("<p>Text</p><footer><div role=\"doc-acknowledgments\"><p>Thanks</p></div></footer>"), "Text\n\nThanks")
        XCTAssertEqual(try markdown("<nav><ol role=\"doc-toc\"><li>Intro</li></ol></nav><p>Text</p>"), "Text")
        XCTAssertEqual(try markdown("<p>Text</p><aside>See <a role=\"doc-noteref\" href=\"#1\">1</a></aside>"), "Text")
    }

    /// SwiftSoup 2.13（CLI 鎖定的版本）曾在這裡少掉註腳或當機；新版看不出來，所以 CLI 測試也有一份。
    func testNotesBesideAMenuInAPlainFooterAreKept() throws {
        let notes = "<p role=\"doc-footnote\">NOTE</p><p role=\"doc-footnote\">NOTE2</p>"
        for footer in ["<nav>menu</nav>\(notes)", "<p>x</p>\(notes)<nav>menu</nav>", "\(notes)<div><aside>menu</aside></div>"] {
            XCTAssertEqual(try markdown("<p>A</p><footer>\(footer)</footer>"), "A\n\nNOTE\n\nNOTE2", footer)
        }
    }

    func testUnusableDelimitedTeXIsReported() throws {
        let result = try article("<article><h2>Model</h2><p>\\(a\\) \\[\\text{if $n$}\\]</p></article>")
        XCTAssertTrue(result.markdown.contains("`\\[\\text{if $n$}\\]`"), result.markdown)
        XCTAssertEqual(result.unconvertedMath.map(\.index), [2])
        XCTAssertEqual(result.unconvertedMath.first?.heading, "Model")
    }

    func testVerticalBarsInTableCells() throws {
        let md = try markdown("<table><tr><th>A</th></tr><tr><td><math><mo>|</mo><mi>x</mi><mo>|</mo></math></td></tr></table>")
        XCTAssertTrue(md.contains("| $\\vert x\\vert$ |"), md)
    }

    func testUnsupportedMathKeepsSourceAndIsReported() throws {
        let result = try article("""
        <article><h2>Methods</h2><p><math><mi>a</mi></math> and
        <math><menclose><mi>x</mi></menclose></math></p></article>
        """)
        XCTAssertTrue(result.markdown.contains("$a$"), result.markdown)
        let compact = result.markdown.replacingOccurrences(of: " ", with: "")
        XCTAssertTrue(compact.contains("<math><menclose><mi>x</mi></menclose></math>"), result.markdown)
        XCTAssertEqual(result.unconvertedMath, [
            UnconvertedMath(index: 2, heading: "Methods", reason: "不支援 MathML 元素 <menclose>"),
        ])
    }

    func testSuperscriptsSurviveWithoutHTMLExtensions() throws {
        XCTAssertEqual(try markdown("<p>10<sup>-3</sup> H<sub>2</sub>O</p>"), "10<sup>-3</sup> H<sub>2</sub>O")
    }

    // MARK: - 區塊之間的行內內容

    /// 展示公式是 `div` 時，HTML 解析器會提早關掉 `p`，公式後面的文字變成散落的行內節點。
    func testInlineNodesBetweenBlocksAreOneParagraph() throws {
        let rest = "where <math><mi>a</mi></math> is the <i>intercept</i>, and \\(b\\) is the <a href=\"#s\">slope</a>."
        let expected = "The model is\n\n$$y$$\n\nwhere $a$ is the _intercept_, and $b$ is the [slope](#s)."
        let formula = "<div><math display=\"block\"><mi>y</mi></math></div>"
        for html in [
            "<div>The model is \(formula) \(rest)</div>",
            "<p>The model is \(formula) \(rest)</p>",
            "The model is \(formula) \(rest)",
            "<section>\n  The model is\n  \(formula)\n  \(rest)\n</section>",
        ] {
            XCTAssertEqual(try markdown(html), expected, html)
        }
        XCTAssertEqual(
            try markdown("<blockquote>A <i>b</i> c<p>D</p>e <b>f</b></blockquote>"), "> A _b_ c\n>\n> D\n>\n> e **f**"
        )
        XCTAssertEqual(try markdown("<div>A<br>B<!-- note --> <span>C</span><p>D</p></div>"), "A\nB C\n\nD")
    }

    /// 空白照 HTML 的規則：連續的併成一個，標記裡頭尾的空白仍然隔開前後的字。
    func testWhitespaceBetweenInlineNodes() throws {
        XCTAssertEqual(try markdown("<div>A <span> b</span> <b> c </b>d<p>E</p> \n </div>"), "A b **c** d\n\nE")
        XCTAssertEqual(try markdown("<p>x<i> y</i>.</p>"), "x _y_.")
        XCTAssertEqual(try markdown("<p>x<i>y</i>.</p>"), "x_y_.")
        XCTAssertEqual(try markdown("<p>x<code>\n y\n\n&lt;b&gt; </code>z</p>"), "x `y <b>` z")
        XCTAssertEqual(
            try article("<article><p>A<br> B</p></article>", options: ConversionOptions(hardLineBreaks: true)).markdown,
            "A  \nB\n\n"
        )
    }

    /// 放不下區塊的地方把區塊攤成一行，前後的字不能黏在一起。
    func testBlocksFlattenedIntoOneLineStayApart() throws {
        XCTAssertEqual(try markdown("<ul><li><p>One.</p><p>Two.</p></li></ul>"), "- One. Two.")
        XCTAssertEqual(
            try markdown("<table><tr><th>M</th></tr><tr><td><p>0.05</p><p>0.06</p></td></tr></table>"),
            "| M |\n|---|\n| 0.05 0.06 |"
        )
    }

    func testTableInAFigure() throws {
        let table = """
        <table><caption>Scores <math><mi>x</mi></math></caption><tr><th>M</th><th>SD</th></tr>\
        <tr><td>0.05</td><td>0.06</td></tr></table>
        """
        let rows = "| M | SD |\n|---|---|\n| 0.05 | 0.06 |"
        XCTAssertEqual(
            try markdown("<figure>\(table)<figcaption><b>Note.</b> N = 9</figcaption></figure>"),
            "Scores $x$\n\n\(rows)\n\n**Note.** N = 9"
        )
        XCTAssertEqual(try markdown("<figure><div>\(table)</div></figure>"), "Scores $x$\n\n\(rows)")
        XCTAssertEqual(
            try markdown("<figure><img src=\"f.png\" alt=\"F\"><figcaption>Figure 1</figcaption></figure>"),
            "![F](f.png)\n\nFigure 1"
        )
        XCTAssertEqual(try markdown("<dl><dt>Term</dt><dd>Meaning</dd></dl>"), "Term\n\nMeaning")
    }

    func testFormulasThatLoseALabelOrAnEnvironment() throws {
        XCTAssertEqual(try markdown("<p>\\[x=1.\\ \\label{a}\\] where \\(a\\)</p>"), "$$x=1.$$\n\nwhere $a$")
        XCTAssertEqual(
            try markdown("<p>\\begin{align}a&amp;=b\\ \\end{align}</p>"), "$$\\begin{aligned}a&=b\\end{aligned}$$"
        )
    }

    // MARK: - 轉不了的公式的原始碼

    /// 原始碼放在程式碼裡，頁面上的標籤與屬性不會在 Markdown 裡生效。
    func testUnconvertedMathIsACodeSpan() throws {
        let math = "<math onclick=\"f()\"><mi>x</mi></math>"
        let escaped = math.replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: "\"", with: "&quot;")
        for html in [
            math,
            "<math><menclose><mi>`x`</mi></menclose></math>",
            "<math><menclose><mi>x</mi></menclose><annotation-xml encoding=\"text/html\"><script>f()</script></annotation-xml></math>",
            "<span class=\"MathJax\" data-mathml=\"\(escaped)\"><nobr>x</nobr></span>",
        ] {
            let result = try article("<article><p>A \(html) b</p></article>")
            let line = result.markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertTrue(line.hasPrefix("A `") && line.hasSuffix("` b"), line)
            XCTAssertTrue(line.contains("<math"), line)
            XCTAssertEqual(result.unconvertedMath.count, 1, line)
        }
        XCTAssertTrue(try markdown("<p>A <math><menclose><mi>`</mi></menclose></math></p>").hasPrefix("A ``<math"))
    }

    /// `<` 後面直接接字母時會被讀成 HTML 標籤。
    func testLessThanBeforeALetter() throws {
        XCTAssertEqual(try markdown("<p>\\(&lt;b title=x&gt;\\) \\(a&lt;1\\)</p>"), "$< b title=x>$ $a<1$")
        XCTAssertEqual(try markdown("<p><math><mi>a</mi><mo>&lt;</mo><mi>b</mi></math></p>"), "$a< b$")
        XCTAssertEqual(try markdown("<p>\\[\\text{&lt;/b&gt; &lt;!-- &lt;?}\\]</p>"), "$$\\text{< /b> < !-- < ?}$$")
    }

    func testFormulaEndingWithABracketInALink() throws {
        XCTAssertEqual(try markdown("<p><a href=\"#e\">on \\((0,1]\\)</a></p>"), "[on $(0,1\\rbrack$](#e)")
    }
}
