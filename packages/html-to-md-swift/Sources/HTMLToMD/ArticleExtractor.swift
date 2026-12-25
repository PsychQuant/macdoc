import Foundation
import SwiftSoup

/// `HTMLConverter.convertArticle` 的結果。
public struct ArticleConversion {
    public let markdown: String
    /// 沒有轉成 TeX、在 Markdown 裡保留原始內容的公式，依文件順序。
    public let unconvertedMath: [UnconvertedMath]
}

public struct UnconvertedMath: Equatable {
    /// 正文裡的第幾個公式，從 1 起算（轉成功的也算在內）。
    public let index: Int
    /// 公式前面最近的標題；前面沒有標題時是 nil。
    public let heading: String?
    /// 轉不了的原因。
    public let reason: String
}

public enum HTMLArticleError: Error, Equatable, LocalizedError {
    case articleNotFound

    public var errorDescription: String? {
        switch self {
        case .articleNotFound:
            return "找不到文章正文：頁面沒有含文字的 <article>、<main> 或 role=\"main\" 元素"
        }
    }
}

/// 用通用規則找正文，不含任何出版商的選擇器（macdoc#346）。
enum ArticleExtractor {
    /// 依序找；前一種有含文字的元素就不看後面的。
    private static let candidateSelectors = ["article", "main", "[role=main]"]

    private static let boilerplateSelector =
        "nav, footer, aside, [role=navigation], [role=contentinfo], [role=complementary]"

    /// 傳回的元素仍在 `document` 裡；導覽、頁尾、側欄與重複的公式畫面已從 `document` 移除。
    static func extract(from document: Document) throws -> Element {
        for element in try document.select(boilerplateSelector).array() where try !isContent(element) {
            try element.remove()
        }
        try removeRenderedFormulas(in: document)

        for selector in candidateSelectors {
            var best: (element: Element, length: Int)?
            for element in try document.select(selector).array() {
                let length = try element.text().trimmingCharacters(in: .whitespacesAndNewlines).count
                // 一樣長時留先出現的，所以巢狀時是外層。
                if length > (best?.length ?? 0) {
                    best = (element, length)
                }
            }
            if let best { return best.element }
        }
        throw HTMLArticleError.articleNotFound
    }

    /// 標籤像頁面框架、其實是正文的情況：DPUB-ARIA 的 `doc-*`（註腳、章末註）與引文的出處。
    private static func isContent(_ element: Element) throws -> Bool {
        let tag = element.tagName().lowercased()
        guard tag == "aside" || tag == "footer" else { return false }
        if try element.attr("role").lowercased().hasPrefix("doc-") { return true }
        return tag == "footer" && element.parents().array().contains { $0.tagName().lowercased() == "blockquote" }
    }

    /// KaTeX 與 MathJax 2 在公式原始碼旁邊另放一份畫面用的 HTML，兩份都輸出會重複。
    /// 只在原始碼（`math` 或 `script`）確實在場時才移除畫面。
    private static func removeRenderedFormulas(in document: Document) throws {
        for rendered in try document.select(".katex-html").array() {
            if let formula = rendered.parent(), try !formula.select("math").isEmpty() {
                try rendered.remove()
            }
        }
        for script in try document.select("script[type^=math/tex], script[type^=math/mml]").array() {
            if !script.id().isEmpty, let frame = try document.getElementById(script.id() + "-Frame") {
                try frame.remove()
            }
            for sibling in script.siblingElements().array() where sibling.hasClass("MathJax_Preview") {
                try sibling.remove()
            }
        }
    }
}
