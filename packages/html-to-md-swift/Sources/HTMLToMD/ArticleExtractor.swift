import Foundation
import MathMLToTeX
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
            let isNavigation = try element.tagName().lowercased() == "nav"
                || element.attr("role").lowercased() == "navigation"
            let notes = isNavigation ? [] : try outermostNotes(in: element)
            if notes.isEmpty {
                try element.remove()
            } else {
                // 註腳、致謝放在一般的 footer 或 aside 裡：只留這些。逐一移出，不用 empty()：
                // SwiftSoup 2.13 的 empty() 不清子元素的 parent，之後再移除那些子元素（例如輪到
                // 裡面的 nav）會刪錯東西，或越界當機。
                for note in notes { try note.remove() }
                for child in element.getChildNodes() { try child.remove() }
                for note in notes { try element.appendChild(note) }
            }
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

    /// `doc-*` 角色裡不是內容的：指向別處的連結、目錄索引與分頁資訊。
    private static let nonContentRoles: Set<String> = [
        "doc-noteref", "doc-backlink", "doc-biblioref", "doc-glossref",
        "doc-toc", "doc-index", "doc-pagelist", "doc-pagebreak", "doc-pageheader", "doc-pagefooter",
    ]

    private static func outermostNotes(in element: Element) throws -> [Element] {
        try element.children().array().flatMap { child in
            if child.tagName().lowercased() == "nav" { return [Element]() }
            let role = try child.attr("role").lowercased()
            if nonContentRoles.contains(role) { return [Element]() }
            return role.hasPrefix("doc-") ? [child] : try outermostNotes(in: child)
        }
    }

    /// KaTeX 與 MathJax 2 在公式原始碼旁邊另放一份畫面用的 HTML，兩份都輸出會重複。
    /// 只在原始碼（`math` 或 `script`）確實在場時才移除畫面。
    private static func removeRenderedFormulas(in document: Document) throws {
        for rendered in try document.select(".katex-html").array() {
            if let formula = rendered.parent(), try !formula.select("math").isEmpty() {
                try rendered.remove()
            }
        }
        // 先收好全部的外框：移除元素之後再逐一用 id 找，每次都要重走整份文件。
        let frames = Dictionary(
            try document.select("[id$=-Frame]").array().map { ($0.id(), $0) }, uniquingKeysWith: { first, _ in first }
        )
        for script in try document.select("script[type^=math/]").array() {
            if !script.id().isEmpty, let frame = frames[script.id() + "-Frame"], frame.parent() != nil {
                try frame.remove()
            }
            // 順序是預覽、畫面、script，所以只往前拿到這個公式自己的預覽為止。
            while let previous = try script.previousElementSibling(), isMathJaxRendering(previous) {
                let isPreview = previous.hasClass("MathJax_Preview")
                try previous.remove()
                if isPreview { break }
            }
        }
        // 沒有 script 的畫面旁邊也可能有預覽，兩份都輸出會重複。
        for preview in try document.select(".MathJax_Preview").array() {
            if let next = try preview.nextElementSibling(), isMathJaxRendering(next), !next.hasClass("MathJax_Preview") {
                try preview.remove()
            }
        }
        try removeFallbackImages(in: document)
    }

    private static func isMathJaxRendering(_ element: Element) -> Bool {
        ((try? element.className()) ?? "").split(whereSeparator: \.isWhitespace)
            .contains { $0.hasPrefix("MathJax") || $0.hasPrefix("MJXc") }
    }

    /// 有些頁面在 `math` 旁邊放同一個公式的圖片，替代文字就是公式的 TeX。
    /// 只在外層除了這兩份以外沒有別的內容時才移除：圖片的替代文字也可能剛好是 `A`。
    private static func removeFallbackImages(in document: Document) throws {
        let images = try document.select("img[alt]").array()
        guard !images.isEmpty else { return }
        var formulas: [String: Set<ObjectIdentifier>] = [:]
        for math in try document.getAllElements().array() where MathMLConverter.isMath(math) {
            for text in try MathMLConverter.sourceTexts(of: math) {
                formulas[collapse(text), default: []].insert(ObjectIdentifier(math))
            }
        }
        for image in images {
            guard let parent = image.parent(),
                  let twins = formulas[collapse(try image.attr("alt"))] else { continue }
            if parent.tagName().lowercased() != "figure",
               holdsOnly(image, andOneOf: twins, in: parent) { try image.remove() }
        }
    }

    /// 遇到第一段別的文字或別的圖片就停，不必為每張圖片取出外層的全部文字。
    private static func holdsOnly(_ image: Element, andOneOf formulas: Set<ObjectIdentifier>, in parent: Element) -> Bool {
        var foundFormula = false
        var pending = parent.getChildNodes()
        while let node = pending.popLast() {
            if let text = node as? TextNode {
                guard text.getWholeText().allSatisfy(\.isWhitespace) else { return false }
            } else if let element = node as? Element, element !== image {
                if !foundFormula, formulas.contains(ObjectIdentifier(element)) {
                    foundFormula = true
                } else {
                    guard element.tagName().lowercased() != "img" else { return false }
                    pending += element.getChildNodes()
                }
            }
        }
        return foundFormula
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
