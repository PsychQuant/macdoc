import Foundation
import MarkdownSwift
import MathMLToTeX
import SwiftSoup

/// 正文模式的公式輸出，並記下轉不了的公式。一次轉換用一個，不共用。
final class ArticleMath {
    private(set) var unconverted: [UnconvertedMath] = []
    /// 表格儲存格裡的 `|` 會被當成欄界，要改用 `\vert`。
    var isInTableCell = false

    /// 連結標籤裡不成對的方括號會提早結束連結，要改用 `\lbrack`、`\rbrack`。
    private var isInLink = false
    private var isInCode = false

    private let article: Element
    private var count = 0
    private var inlineOnlyDepth = 0

    init(article: Element) {
        self.article = article
    }

    /// 標題、清單、表格、粗體這些地方放不下獨立成行的公式，裡面的展示公式寫成 `$…$`。
    func inlineOnly<T>(_ body: () throws -> T) rethrows -> T {
        inlineOnlyDepth += 1
        defer { inlineOnlyDepth -= 1 }
        return try body()
    }

    func inLink<T>(_ body: () throws -> T) rethrows -> T {
        let outer = isInLink
        isInLink = true
        defer { isInLink = outer }
        return try body()
    }

    /// 程式碼裡的公式：Markdown 的程式碼放不下公式，所以留下原始碼並回報。不是公式時傳回 nil。
    func renderInCode(_ element: Element) throws -> String? {
        isInCode = true
        defer { isInCode = false }
        return try render(element)
    }

    /// 攤進一行裡的區塊：放得下段落的地方自成一段，其他地方用空白隔開，前後的字才不會黏在一起。
    func setApart(_ block: String) -> String {
        let gap = inlineOnlyDepth == 0 ? "\n\n" : " "
        return gap + block + gap
    }

    /// `element` 不是公式時傳回 nil，由呼叫端照一般元素處理。
    func render(_ element: Element) throws -> String? {
        if MathMLConverter.isMath(element) {
            return try renderMathML(element, at: element)
        }

        let tag = element.tagName().lowercased()
        let isKaTeXCopyOnly = try element.hasClass("katex")
            && element.children().array().contains { $0.hasClass("katex-html") }
            && !element.getAllElements().array().contains(where: MathMLConverter.isMath)
        let isMathJax2Copy = try Self.isMathJax2Copy(element)
        if tag == "mjx-container" || isKaTeXCopyOnly || isMathJax2Copy || element.hasAttr("data-mathml") {
            return try renderDisplayedCopy(element)
        }
        guard tag == "script" else { return nil }
        let type = try element.attr("type").lowercased()
        // MathJax 2 把頁面原本的 MathML 移進 script。
        if type.hasPrefix("math/mml") {
            if let math = try Self.parseMath(element.data()) { return try renderMathML(math, at: element) }
            return try keepSource(element.data(), because: .unsupportedElement("script type=\"\(type)\""), at: element)
        }
        if type.hasPrefix("math/tex") {
            count += 1
            let source = element.data()
            do {
                let tex = try TeXSource.normalize(source)
                return try output(tex, source: source, display: type.contains("mode=display"), at: element)
            } catch let error as MathConversionError {
                try report(error, at: element)
                return code(source)
            }
        }
        if type.hasPrefix("math/") {
            return try keepSource(element.data(), because: .unsupportedElement("script type=\"\(type)\""), at: element)
        }
        return nil
    }

    /// MathJax 2 排好的公式。`script` 在場的畫面已經移除，剩下的沒有別的來源；class 可能被頁面
    /// 拿去標一般的段落，所以還要有 MathJax 自己產生的 id，或那種輸出格式自己的內容。
    private static func isMathJax2Copy(_ element: Element) throws -> Bool {
        let marks = [
            "MathJax": ["nobr"], "MathJax_SVG": ["svg"], "MathJax_CHTML": ["mjx-chtml", "mjx-math"],
            "MathJax_PHTML": [], "MathJax_MathML": [],
        ].filter { element.hasClass($0.key) }
        guard !marks.isEmpty else { return false }
        if element.id().hasSuffix("-Frame") { return true }
        // 只看外框與第一層：裡面更深處的 svg 可能是段落裡的圖。
        return ([element] + element.children().array()).contains { part in
            marks.values.joined().contains { part.tagName().lowercased() == $0 || part.hasClass($0) }
        }
    }

    /// 頁面只剩畫面用的公式：MathJax 3、4 的 `mjx-container`、KaTeX 的 `.katex`、
    /// MathJax 2 帶 `data-mathml` 的外框。原始碼在屬性裡就用；找不到就回報，不輸出打散的字元。
    private func renderDisplayedCopy(_ element: Element) throws -> String {
        if element.hasAttr("data-mathml"), let math = try Self.parseMath(element.attr("data-mathml")) {
            return try renderMathML(math, at: element)
        }
        let descendants = try element.getAllElements().array()
        // 只轉 `math`；旁邊的畫面可能也帶文字，走進去會重複。
        if let math = descendants.first(where: MathMLConverter.isMath) { return try renderMathML(math, at: element) }
        // 子式也帶 data-latex，只有整個公式那一個能用。
        let root = try descendants.first {
            try $0 === element || $0.tagName().lowercased() == "mjx-math" || $0.attr("data-mml-node") == "math"
                ? $0.hasAttr("data-latex") : false
        }
        if let holder = root,
           let tex = try? TeXSource.normalize(holder.attr("data-latex")) {
            count += 1
            let isDisplay = try isMarkedDisplay(element)
            do {
                return try output(tex, source: tex, display: isDisplay, at: element)
            } catch let error as MathConversionError {
                try report(error, at: element)
                return code(tex)
            }
        }
        let text = collapse(try element.text())
        return try keepSource(text.isEmpty ? "[math]" : text, because: .missingSource, at: element)
    }

    private func keepSource(_ source: String, because error: MathConversionError, at node: Node) throws -> String {
        count += 1
        try report(error, at: node)
        return code(source)
    }

    private static func parseMath(_ source: String) throws -> Element? {
        var source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if source.hasPrefix("<![CDATA["), source.hasSuffix("]]>") {
            source = String(source.dropFirst("<![CDATA[".count).dropLast("]]>".count))
        }
        return try SwiftSoup.parseBodyFragment(source).getAllElements().array().first(where: MathMLConverter.isMath)
    }

    private func renderMathML(_ math: Element, at position: Element) throws -> String {
        count += 1
        let isDisplay = try isMarkedDisplay(math) || isMarkedDisplay(position)
        do {
            let tex = try MathMLConverter.convert(math)
            return try output(tex, source: source(of: math), display: isDisplay, at: position)
        } catch let error as MathConversionError {
            try report(error, at: position)
            return code(try source(of: math))
        }
    }

    private func source(of math: Element) throws -> String {
        // 預設會替輸出排版，`<mi>x</mi>` 裡會多出空白。
        math.ownerDocument()?.outputSettings().prettyPrint(pretty: false)
        return try math.outerHtml()
    }

    /// 轉好的公式；在程式碼裡時改留原始碼並回報。
    private func output(
        _ tex: String, source: @autoclosure () throws -> String, display: Bool, at position: Element
    ) throws -> String {
        guard isInCode, !tex.isEmpty else { return try wrap(tex, display: display) }
        try report(.insideCode, at: position)
        return code(try source())
    }

    /// 把文字裡的 `\(…\)`、`\[…\]`、`$$…$$` 與 `\begin{equation}` 這類環境轉成公式，其餘交給 `plain`。
    func renderText(_ node: TextNode, plain: (String) -> String) throws -> String {
        let text = node.getWholeText()
        var pieces: [String] = []
        var rest = Substring(text)
        while let match = nextDelimitedFormula(in: rest) {
            count += 1
            pieces.append(plain(String(rest[..<match.whole.lowerBound])))
            do {
                pieces.append(try wrap(try TeXSource.normalize(String(rest[match.content])), display: match.isDisplay))
            } catch let error as MathConversionError {
                try report(error, at: node)
                pieces.append(MarkdownInline.code(collapse(String(rest[match.whole]))))
            }
            rest = rest[match.whole.upperBound...]
        }
        return Self.join(pieces + [plain(String(rest))])
    }

    /// 兩個 `$` 緊鄰會被讀成 `$$`；結尾的 `$` 後面接數字時 Pandoc 不當成公式。中間補一個空白。
    /// 相鄰兩段的空白照 HTML 的規則併成一個；開頭兩個空白的是強制換行，不動。
    static func join(_ pieces: [String]) -> String {
        pieces.reduce(into: "") { result, piece in
            if result.last?.isWhitespace == true, piece.hasPrefix(" "), !piece.hasPrefix("  ") {
                result += piece.dropFirst()
                return
            }
            if result.hasSuffix("$"), piece.hasPrefix("$")
                || (!result.hasSuffix("\\$") && piece.first.map { ("0"..."9").contains($0) } == true) {
                result += " "
            }
            result += piece
        }
    }

    private func nextDelimitedFormula(
        in text: Substring
    ) -> (whole: Range<String.Index>, content: Range<String.Index>, isDisplay: Bool)? {
        var candidates = [("\\(", "\\)", false), ("\\[", "\\]", true), ("$$", "$$", true)].compactMap { open, close, isDisplay in
            Self.unescapedRange(of: open, in: text, from: text.startIndex).flatMap { start in
                Self.unescapedRange(of: close, in: text, from: start.upperBound).map { end in
                    (whole: start.lowerBound..<end.upperBound,
                     content: start.upperBound..<end.lowerBound,
                     isDisplay: isDisplay)
                }
            }
        }
        // MathJax 預設也處理沒有界線的環境；環境本身是公式的一部分。
        for name in TeXSource.displayEnvironments {
            if let start = Self.unescapedRange(of: "\\begin{\(name)}", in: text, from: text.startIndex),
               let end = text.range(of: "\\end{\(name)}", range: start.upperBound..<text.endIndex) {
                let whole = start.lowerBound..<end.upperBound
                candidates.append((whole: whole, content: whole, isDisplay: true))
            }
        }
        return candidates.min { $0.whole.lowerBound < $1.whole.lowerBound }
    }

    /// 前面有奇數個反斜線的不算：`\\[2pt]` 是換列，不是 `\[`。
    private static func unescapedRange(
        of delimiter: String, in text: Substring, from start: String.Index
    ) -> Range<String.Index>? {
        var from = start
        while let found = text.range(of: delimiter, range: from..<text.endIndex) {
            if text[start..<found.lowerBound].reversed().prefix(while: { $0 == "\\" }).count % 2 == 0 { return found }
            from = text.index(after: found.lowerBound)
        }
        return nil
    }

    /// 展示公式前後各空一行，自成一段：跟文字同一行的 `$$…$$`，很多工具不認（包括
    /// `convert --to docx --math omath`）。
    private func wrap(_ tex: String, display: Bool) throws -> String {
        guard !tex.isEmpty else { return "" }
        // 公式裡的 `<` 沒有跳脫，直接接字母時會被讀成 HTML 標籤；補的空白在數學模式裡沒有作用。
        var tex = tex.replacingOccurrences(of: "<(?=[A-Za-z/!?])", with: "< ", options: .regularExpression)
        if display, inlineOnlyDepth == 0 { return "\n\n$$\(tex)$$\n\n" }
        guard !TeXSource.hasTag(tex) else { throw MathConversionError.unusableTeX("\\tag 只能用在獨立成行的公式") }
        if isInLink { tex = TeXSource.replacingUnmatchedBrackets(in: tex) }
        if isInTableCell { tex = TeXSource.replacingVerticalBars(in: tex) }
        return "$\(tex)$"
    }

    /// 整理 `wrap` 留下的空行。
    static func tidyParagraphs(_ text: String) -> String {
        text.replacingOccurrences(of: #"[ \t]*\n[ \t]*\n\s*"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `math` 的 `display="block"` 與舊寫法 `mode="display"`、`mjx-container` 的 `display="true"`、KaTeX 的外框。
    private func isMarkedDisplay(_ element: Element) throws -> Bool {
        if try ["block", "true"].contains(element.attr("display").lowercased())
            || element.attr("mode").lowercased() == "display" { return true }
        return element.parents().array().contains { $0.hasClass("katex-display") }
    }

    private func report(_ error: MathConversionError, at node: Node) throws {
        unconverted.append(UnconvertedMath(
            index: count,
            heading: try nearestHeading(before: node),
            reason: error.description
        ))
    }

    /// 每個節點前面最近的標題，第一次回報時依文件順序走一遍記下來。
    private lazy var headings: [ObjectIdentifier: Element] = {
        var headings: [ObjectIdentifier: Element] = [:]
        var heading: Element?
        var pending: [Node] = [article]
        while let current = pending.popLast() {
            headings[ObjectIdentifier(current)] = heading
            guard let element = current as? Element else { continue }
            if Self.isHeading(element) { heading = element }
            pending += element.getChildNodes().reversed()
        }
        return headings
    }()

    private func nearestHeading(before node: Node) throws -> String? {
        try headings[ObjectIdentifier(node)]?.text()
    }

    private static func isHeading(_ element: Element) -> Bool {
        ["h1", "h2", "h3", "h4", "h5", "h6"].contains(element.tagName().lowercased())
    }

    /// 轉不了的公式留下的原始碼，寫成一行程式碼：頁面上的標籤與屬性在 Markdown 裡才不會生效。
    /// 已經在程式碼裡時不再加反引號。
    private func code(_ source: String) -> String {
        isInCode ? collapse(source) : MarkdownInline.code(collapse(source))
    }

    private func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
