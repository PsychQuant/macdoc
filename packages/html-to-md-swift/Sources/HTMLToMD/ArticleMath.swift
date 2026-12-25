import Foundation
import MarkdownSwift
import MathMLToTeX
import SwiftSoup

/// 正文模式的公式輸出，並記下轉不了的公式。一次轉換用一個，不共用。
final class ArticleMath {
    private(set) var unconverted: [UnconvertedMath] = []
    /// 表格儲存格裡的 `|` 會被當成欄界，要改用 `\vert`。
    var isInTableCell = false

    private let article: Element
    private var count = 0

    init(article: Element) {
        self.article = article
    }

    /// `element` 不是公式時傳回 nil，由呼叫端照一般元素處理。
    func render(_ element: Element) throws -> String? {
        if MathMLConverter.isMath(element) {
            return try renderMathML(element, at: element)
        }

        guard element.tagName().lowercased() == "script" else { return nil }
        let type = try element.attr("type").lowercased()
        // MathJax 2 把頁面原本的 MathML 移進 script。
        if type.hasPrefix("math/mml") {
            let math = try SwiftSoup.parseBodyFragment(element.data())
                .getAllElements().array().first(where: MathMLConverter.isMath)
            return try math.map { try renderMathML($0, at: element) }
        }
        if type.hasPrefix("math/tex") {
            count += 1
            let source = element.data()
            do {
                return wrap(try TeXSource.normalize(source), display: type.contains("mode=display"))
            } catch let error as MathConversionError {
                try report(error, at: element)
                return MarkdownInline.code(collapse(source))
            }
        }
        return nil
    }

    private func renderMathML(_ math: Element, at position: Element) throws -> String {
        count += 1
        let isDisplay = try math.attr("display").lowercased() == "block" || isInsideDisplayWrapper(position)
        do {
            return wrap(try MathMLConverter.convert(math), display: isDisplay)
        } catch let error as MathConversionError {
            try report(error, at: position)
            return MarkdownInline.rawHTML(collapse(try math.outerHtml()))
        }
    }

    /// 把文字裡的 `\(…\)`、`\[…\]` 與 `$$…$$` 轉成公式，其餘交給 `plain`。
    func renderText(_ node: TextNode, plain: (String) -> String) throws -> String {
        let text = node.getWholeText()
        var pieces: [String] = []
        var rest = Substring(text)
        while let match = nextDelimitedFormula(in: rest) {
            count += 1
            pieces.append(plain(String(rest[..<match.whole.lowerBound])))
            do {
                pieces.append(wrap(try TeXSource.normalize(String(rest[match.content])), display: match.isDisplay))
            } catch let error as MathConversionError {
                try report(error, at: node)
                pieces.append(MarkdownInline.code(collapse(String(rest[match.whole]))))
            }
            rest = rest[match.whole.upperBound...]
        }
        return Self.join(pieces + [plain(String(rest))])
    }

    /// 兩個 `$` 緊鄰會被讀成 `$$`，中間補一個空白。
    static func join(_ pieces: [String]) -> String {
        pieces.reduce(into: "") { result, piece in
            if result.hasSuffix("$"), piece.hasPrefix("$") { result += " " }
            result += piece
        }
    }

    private func nextDelimitedFormula(
        in text: Substring
    ) -> (whole: Range<String.Index>, content: Range<String.Index>, isDisplay: Bool)? {
        let candidates = [("\\(", "\\)", false), ("\\[", "\\]", true), ("$$", "$$", true)].compactMap { open, close, isDisplay in
            text.range(of: open).flatMap { start in
                text.range(of: close, range: start.upperBound..<text.endIndex).map { end in
                    (whole: start.lowerBound..<end.upperBound,
                     content: start.upperBound..<end.lowerBound,
                     isDisplay: isDisplay)
                }
            }
        }
        return candidates.min { $0.whole.lowerBound < $1.whole.lowerBound }
    }

    private func wrap(_ tex: String, display: Bool) -> String {
        guard !tex.isEmpty else { return "" }
        let content = isInTableCell ? TeXSource.replacingVerticalBars(in: tex) : tex
        return display ? "$$\(content)$$" : "$\(content)$"
    }

    private func isInsideDisplayWrapper(_ element: Element) -> Bool {
        element.parents().array().contains { $0.hasClass("katex-display") }
    }

    private func report(_ error: MathConversionError, at node: Node) throws {
        unconverted.append(UnconvertedMath(
            index: count,
            heading: try nearestHeading(before: node),
            reason: error.description
        ))
    }

    /// `getAllElements` 依文件順序傳回，所以公式之前最後一個標題就是最近的。
    private func nearestHeading(before node: Node) throws -> String? {
        var heading: Element?
        for candidate in try article.getAllElements().array() {
            if candidate === node { break }
            // 文字節點不在清單裡；走到它的父元素就到了。
            if node is TextNode, candidate === node.parent() {
                return try (Self.isHeading(candidate) ? candidate : heading)?.text()
            }
            if Self.isHeading(candidate) { heading = candidate }
        }
        return try heading?.text()
    }

    private static func isHeading(_ element: Element) -> Bool {
        ["h1", "h2", "h3", "h4", "h5", "h6"].contains(element.tagName().lowercased())
    }

    private func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
