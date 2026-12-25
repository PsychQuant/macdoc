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
            count += 1
            let isDisplay = try element.attr("display").lowercased() == "block" || isInsideDisplayWrapper(element)
            do {
                return wrap(try MathMLConverter.convert(element), display: isDisplay)
            } catch let error as MathConversionError {
                try report(error, at: element)
                return MarkdownInline.rawHTML(collapse(try element.outerHtml()))
            }
        }

        let type = try element.attr("type").lowercased()
        if element.tagName().lowercased() == "script", type.hasPrefix("math/tex") {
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

    /// 把文字裡的 `\(…\)` 與 `\[…\]` 轉成公式，其餘交給 `plain`。
    func renderText(_ text: String, plain: (String) -> String) -> String {
        var result = ""
        var rest = Substring(text)
        while let match = nextDelimitedFormula(in: rest) {
            guard let tex = try? TeXSource.normalize(String(rest[match.content])) else {
                // 不是能用的 TeX，就當一般文字，內容不會遺失。
                result += plain(String(rest[..<match.whole.upperBound]))
                rest = rest[match.whole.upperBound...]
                continue
            }
            count += 1
            result += plain(String(rest[..<match.whole.lowerBound])) + wrap(tex, display: match.isDisplay)
            rest = rest[match.whole.upperBound...]
        }
        return result + plain(String(rest))
    }

    private func nextDelimitedFormula(
        in text: Substring
    ) -> (whole: Range<String.Index>, content: Range<String.Index>, isDisplay: Bool)? {
        let candidates = [("\\(", "\\)", false), ("\\[", "\\]", true)].compactMap { open, close, isDisplay in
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

    private func report(_ error: MathConversionError, at element: Element) throws {
        unconverted.append(UnconvertedMath(
            index: count,
            heading: try nearestHeading(before: element),
            reason: error.description
        ))
    }

    /// `getAllElements` 依文件順序傳回，所以公式之前最後一個標題就是最近的。
    private func nearestHeading(before element: Element) throws -> String? {
        var heading: Element?
        for candidate in try article.getAllElements().array() {
            if candidate === element { break }
            if ["h1", "h2", "h3", "h4", "h5", "h6"].contains(candidate.tagName().lowercased()) {
                heading = candidate
            }
        }
        return try heading?.text()
    }

    private func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
