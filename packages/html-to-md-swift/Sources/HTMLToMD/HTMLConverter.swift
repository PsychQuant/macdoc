import Foundation
import CommonConverterSwift
import MarkdownSwift
import SwiftSoup

public struct HTMLConverter: DocumentConverter {
    public static let sourceFormat = "html"

    /// 只在 `convertArticle` 裡有值；nil 時所有輸出與沒有公式功能時相同（macdoc#346）。
    private let math: ArticleMath?

    public init() {
        self.math = nil
    }

    private init(math: ArticleMath) {
        self.math = math
    }

    /// 只轉文章正文，並把公式轉成 `$…$`／`$$…$$`（macdoc#346）。
    ///
    /// 找不到正文時丟出 `HTMLArticleError.articleNotFound`，不會退回輸出整頁。
    /// 轉不了的公式在 Markdown 裡保留原始內容，並列在 `unconvertedMath`。
    public func convertArticle(
        input: URL,
        options: ConversionOptions = .default
    ) throws -> ArticleConversion {
        let document = try Self.parse(input)
        let article = try ArticleExtractor.extract(from: document)
        let math = ArticleMath(article: article)
        let converter = HTMLConverter(math: math)

        var output = CommonConverterSwift.StringOutput()
        if options.includeFrontmatter {
            try converter.emitFrontmatter(document: document, source: input, output: &output)
        }
        // 找到的元素本身可能是 `<div role="main">` 這類容器，只輸出它的內容。
        try converter.emitContainer(article, options: options, output: &output)
        return ArticleConversion(markdown: output.content, unconvertedMath: math.unconverted)
    }

    public func convert<W: CommonConverterSwift.StreamingOutput>(
        input: URL,
        output: inout W,
        options: ConversionOptions
    ) throws {
        let document = try Self.parse(input)

        if options.includeFrontmatter {
            try emitFrontmatter(document: document, source: input, output: &output)
        }

        if let body = document.body() {
            try emitBlockNodes(body.getChildNodes(), options: options, output: &output)
        } else {
            try emitBlockNodes(document.getChildNodes(), options: options, output: &output)
        }
    }

    private static func parse(_ input: URL) throws -> Document {
        let html: String
        if let utf8 = try? String(contentsOf: input, encoding: .utf8) {
            html = utf8
        } else if let latin1 = try? String(contentsOf: input, encoding: .isoLatin1) {
            html = latin1
        } else {
            html = try String(contentsOf: input, encoding: .utf8)
        }
        return try SwiftSoup.parse(html, "")
    }

    private func emitFrontmatter<W: CommonConverterSwift.StreamingOutput>(
        document: Document,
        source: URL,
        output: inout W
    ) throws {
        try output.writeLine("---")
        let title = try document.title().trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty {
            try output.writeLine("title: \"\(escapeYAML(title))\"")
        }
        try output.writeLine("source: \"\(escapeYAML(source.lastPathComponent))\"")
        try output.writeLine("format: \"html\"")
        try output.writeLine("---")
        try output.writeBlankLine()
    }

    private func emitBlockNodes<W: CommonConverterSwift.StreamingOutput>(
        _ nodes: [Node],
        options: ConversionOptions,
        output: inout W
    ) throws {
        guard math != nil else {
            for node in nodes { try emitBlock(node, options: options, output: &output) }
            return
        }
        // 正文模式：兩個區塊之間連續的行內節點是同一段，照 HTML 的規則排在一起。
        var inline: [Node] = []
        func flush() throws {
            let text = trimParagraphs(try renderInlineNodes(inline, options: options))
            inline = []
            guard !text.isEmpty else { return }
            try output.writeLine(text)
            try output.writeBlankLine()
        }
        for node in nodes {
            if let element = node as? Element, isArticleBlock(element) {
                try flush()
                try emitBlock(element, options: options, output: &output)
            } else {
                inline.append(node)
            }
        }
        try flush()
    }

    private func emitBlock<W: CommonConverterSwift.StreamingOutput>(
        _ node: Node,
        options: ConversionOptions,
        output: inout W
    ) throws {
        if let textNode = node as? TextNode {
            let text = normalizeInlineWhitespace(textNode.getWholeText())
            guard !text.isEmpty else { return }
            try output.writeLine(MarkdownEscaping.escape(text, context: .paragraph))
            try output.writeBlankLine()
            return
        }

        guard let element = node as? Element else { return }
        let tag = element.tagName().lowercased()

        if let formula = try math?.render(element).map(ArticleMath.tidyParagraphs) {
            guard !formula.isEmpty else { return }
            try output.writeLine(formula)
            try output.writeBlankLine()
            return
        }

        if ignoredTags.contains(tag) {
            return
        }

        switch tag {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = Int(String(tag.dropFirst())) ?? 1
            let text = trimMarkdownText(try inlineOnly { try renderInlineNodes(element.getChildNodes(), options: options) })
            guard !text.isEmpty else { return }
            try output.writeLine("\(String(repeating: "#", count: max(1, min(level, 6)))) \(text)")
            try output.writeBlankLine()

        case "p":
            let text = trimParagraphs(try renderInlineNodes(element.getChildNodes(), options: options))
            guard !text.isEmpty else { return }
            try output.writeLine(text)
            try output.writeBlankLine()

        case "ul":
            try emitList(element, ordered: false, depth: 0, options: options, output: &output)
            try output.writeBlankLine()

        case "ol":
            let startAttr = try? element.attr("start")
            let startIndex = startAttr.flatMap(Int.init) ?? 1
            try emitList(element, ordered: true, depth: 0, startIndex: startIndex, options: options, output: &output)
            try output.writeBlankLine()

        case "blockquote":
            try emitBlockquote(element, options: options, output: &output)

        case "pre":
            try emitCodeBlock(element, output: &output)

        case "hr":
            try output.writeLine("* * *")
            try output.writeBlankLine()

        case "table":
            try emitTable(element, options: options, output: &output)

        case "br":
            if options.hardLineBreaks {
                try output.writeLine("  ")
            } else {
                try output.writeLine("")
            }

        default:
            // 正文模式裡走到這裡的都是區塊，例如放表格的 figure。
            if math != nil || containerTags.contains(tag) {
                try emitContainer(element, options: options, output: &output)
            } else {
                let text = trimParagraphs(try renderInlineNode(element, options: options, preserveWhitespace: false))
                guard !text.isEmpty else { return }
                try output.writeLine(text)
                try output.writeBlankLine()
            }
        }
    }

    private func emitContainer<W: CommonConverterSwift.StreamingOutput>(
        _ element: Element,
        options: ConversionOptions,
        output: inout W
    ) throws {
        let childElements = element.children().array()
        if math != nil || childElements.contains(where: { blockTags.contains($0.tagName().lowercased()) }) {
            try emitBlockNodes(element.getChildNodes(), options: options, output: &output)
        } else {
            let text = trimParagraphs(try renderInlineNodes(element.getChildNodes(), options: options))
            guard !text.isEmpty else { return }
            try output.writeLine(text)
            try output.writeBlankLine()
        }
    }

    private func emitList<W: CommonConverterSwift.StreamingOutput>(
        _ list: Element,
        ordered: Bool,
        depth: Int,
        startIndex: Int = 1,
        options: ConversionOptions,
        output: inout W
    ) throws {
        let items = list.children().array().filter { $0.tagName().lowercased() == "li" }
        for (index, item) in items.enumerated() {
            let prefix = ordered ? "\(startIndex + index). " : "- "
            let indent = String(repeating: "  ", count: depth)
            let text = trimMarkdownText(try inlineOnly { try renderListItemInline(item, options: options) })
            if !text.isEmpty {
                try output.writeLine("\(indent)\(prefix)\(text)")
            }

            for child in item.children().array() {
                let childTag = child.tagName().lowercased()
                if childTag == "ul" {
                    try emitList(child, ordered: false, depth: depth + 1, options: options, output: &output)
                } else if childTag == "ol" {
                    let nestedStart = (try? child.attr("start")).flatMap(Int.init) ?? 1
                    try emitList(child, ordered: true, depth: depth + 1, startIndex: nestedStart, options: options, output: &output)
                }
            }
        }
    }

    private func renderListItemInline(_ item: Element, options: ConversionOptions) throws -> String {
        var chunks: [String] = []
        for child in item.getChildNodes() {
            if let element = child as? Element {
                let tag = element.tagName().lowercased()
                if tag == "ul" || tag == "ol" {
                    continue
                }
                if blockTags.contains(tag) && tag != "p" {
                    let rendered = trimMarkdownText(try renderInlineNodes(element.getChildNodes(), options: options))
                    if !rendered.isEmpty {
                        chunks.append(math?.setApart(rendered) ?? rendered)
                    }
                    continue
                }
            }

            let rendered = try renderInlineNode(child, options: options, preserveWhitespace: false)
            if !rendered.isEmpty {
                chunks.append(rendered)
            }
        }
        return trimMarkdownText(joinInline(chunks))
    }

    private func emitBlockquote<W: CommonConverterSwift.StreamingOutput>(
        _ element: Element,
        options: ConversionOptions,
        output: inout W
    ) throws {
        var nested = CommonConverterSwift.StringOutput()
        try emitBlockNodes(element.getChildNodes(), options: options, output: &nested)
        let content = nested.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }

        for line in content.components(separatedBy: .newlines) {
            if line.isEmpty {
                try output.writeLine(">")
            } else {
                try output.writeLine("> \(line)")
            }
        }
        try output.writeBlankLine()
    }

    private func emitCodeBlock<W: CommonConverterSwift.StreamingOutput>(
        _ pre: Element,
        output: inout W
    ) throws {
        let codeElement = pre.children().array().first { $0.tagName().lowercased() == "code" }
        let sourceElement = codeElement ?? pre
        let code = trimTrailingNewlines(try rawText(sourceElement, preserveWhitespace: true))
        guard !code.isEmpty else { return }
        let language = codeElement.flatMap { detectCodeLanguage(from: $0) } ?? detectCodeLanguage(from: pre)
        if let language, !language.isEmpty {
            try output.writeLine("```\(language)")
        } else {
            try output.writeLine("```")
        }
        try output.writeLine(code)
        try output.writeLine("```")
        try output.writeBlankLine()
    }

    private func emitTable<W: CommonConverterSwift.StreamingOutput>(
        _ table: Element,
        options: ConversionOptions,
        output: inout W
    ) throws {
        if math != nil, let caption = table.children().array().first(where: { $0.tagName().lowercased() == "caption" }) {
            try emitContainer(caption, options: options, output: &output)
        }
        let rows = try table.select("tr").array()
        guard !rows.isEmpty else { return }

        let matrix: [[String]] = try rows.map { row in
            let cells = row.children().array().filter {
                let tag = $0.tagName().lowercased()
                return tag == "th" || tag == "td"
            }
            return try cells.map { cell in
                math?.isInTableCell = true
                defer { math?.isInTableCell = false }
                let rendered = try inlineOnly { try renderInlineNodes(cell.getChildNodes(), options: options) }
                return sanitizeTableCell(trimMarkdownText(rendered))
            }
        }.filter { !$0.isEmpty }

        guard let header = matrix.first, !header.isEmpty else { return }
        let columnCount = matrix.map(\.count).max() ?? header.count
        let normalized = matrix.map { row in
            row + Array(repeating: "", count: max(0, columnCount - row.count))
        }

        try output.writeLine("| \(normalized[0].joined(separator: " | ")) |")
        try output.writeLine("|\(Array(repeating: "---", count: columnCount).joined(separator: "|"))|")
        for row in normalized.dropFirst() {
            try output.writeLine("| \(row.joined(separator: " | ")) |")
        }
        try output.writeBlankLine()
    }

    private func renderInline(_ element: Element, options: ConversionOptions) throws -> String {
        try renderInlineNodes(element.getChildNodes(), options: options)
    }

    private func renderInlineNodes(
        _ nodes: [Node],
        options: ConversionOptions,
        preserveWhitespace: Bool = false
    ) throws -> String {
        joinInline(try nodes.map { try renderInlineNode($0, options: options, preserveWhitespace: preserveWhitespace) })
    }

    /// 粗體、連結這類包在記號裡的內容。
    private func renderWrapped(_ element: Element, options: ConversionOptions, preserveWhitespace: Bool) throws -> String {
        trimMarkdownText(try inlineOnly {
            try renderInlineNodes(element.getChildNodes(), options: options, preserveWhitespace: preserveWhitespace)
        })
    }

    private func inlineOnly<T>(_ body: () throws -> T) rethrows -> T {
        guard let math else { return try body() }
        return try math.inlineOnly(body)
    }

    private func renderInlineNode(
        _ node: Node,
        options: ConversionOptions,
        preserveWhitespace: Bool
    ) throws -> String {
        if let textNode = node as? TextNode {
            if let math, !preserveWhitespace {
                return try math.renderText(textNode, plain: renderPlainText)
            }
            let text = preserveWhitespace ? textNode.getWholeText() : normalizeInlineWhitespace(textNode.getWholeText())
            return preserveWhitespace ? text : MarkdownEscaping.escape(text, context: .paragraph)
        }

        guard let element = node as? Element else { return "" }
        let tag = element.tagName().lowercased()

        if let formula = try math?.render(element) {
            return formula
        }

        let rendered = try renderInlineElement(element, tag: tag, options: options, preserveWhitespace: preserveWhitespace)
        guard let math, !rendered.isEmpty else { return rendered }
        if isArticleBlock(element) { return math.setApart(rendered) }
        // 標記裡頭尾的空白不能留在 `**` 裡面，要移到外面，不能拿掉。
        guard trimmedInlineTags.contains(tag) else { return rendered }
        return (beginsWithSpace(element) ? " " : "") + rendered + (endsWithSpace(element) ? " " : "")
    }

    private func beginsWithSpace(_ node: Node) -> Bool {
        if let textNode = node as? TextNode { return textNode.getWholeText().first?.isWhitespace == true }
        return node.getChildNodes().first.map(beginsWithSpace) ?? false
    }

    private func endsWithSpace(_ node: Node) -> Bool {
        if let textNode = node as? TextNode { return textNode.getWholeText().last?.isWhitespace == true }
        return node.getChildNodes().last.map(endsWithSpace) ?? false
    }

    private func renderInlineElement(
        _ element: Element,
        tag: String,
        options: ConversionOptions,
        preserveWhitespace: Bool
    ) throws -> String {
        switch tag {
        case "strong", "b":
            return MarkdownInline.bold(try renderWrapped(element, options: options, preserveWhitespace: preserveWhitespace))

        case "em", "i":
            return MarkdownInline.italic(try renderWrapped(element, options: options, preserveWhitespace: preserveWhitespace))

        case "del", "s", "strike":
            return MarkdownInline.strikethrough(try renderWrapped(element, options: options, preserveWhitespace: preserveWhitespace))

        case "code":
            if let parent = element.parent(), parent.tagName().lowercased() == "pre" {
                return try rawText(element, preserveWhitespace: true)
            }
            // 正文模式照 HTML 併掉空白：行內程式碼裡有空行時，空行後面的字就不在程式碼裡了。
            return MarkdownInline.code(trimMarkdownText(try rawText(element, preserveWhitespace: math == nil)))

        case "a":
            let label = { try renderWrapped(element, options: options, preserveWhitespace: preserveWhitespace) }
            let text = try math?.inLink(label) ?? label()
            let href = try element.attr("href")
            guard !href.isEmpty else { return text }
            if math != nil, !text.isEmpty {
                // `link` 會再跳脫一次標籤，公式與 <sup> 會壞掉；標籤已經是 Markdown，直接放進去。
                return "[\(text)]" + MarkdownInline.link("", url: href).dropFirst("[]".count)
            }
            return MarkdownInline.link(text.isEmpty ? href : text, url: href)

        case "img":
            let src = try element.attr("src")
            guard !src.isEmpty else { return "" }
            let alt = try element.attr("alt")
            let title = try element.attr("title")
            return title.isEmpty
                ? MarkdownInline.image(alt, url: src)
                : MarkdownInline.image(alt, url: src, title: title)

        case "br":
            return options.hardLineBreaks ? MarkdownInline.hardBreak() : "\n"

        case "u":
            let inner = try renderWrapped(element, options: options, preserveWhitespace: preserveWhitespace)
            guard options.useHTMLExtensions else { return inner }
            return MarkdownInline.rawHTML("<u>\(inner)</u>")

        case "sup":
            let inner = try renderWrapped(element, options: options, preserveWhitespace: preserveWhitespace)
            // 正文模式一律保留：10<sup>-3</sup> 只留文字會變成 10-3。
            guard options.useHTMLExtensions || (math != nil && !inner.isEmpty) else { return inner }
            return MarkdownInline.rawHTML("<sup>\(inner)</sup>")

        case "sub":
            let inner = try renderWrapped(element, options: options, preserveWhitespace: preserveWhitespace)
            // 正文模式一律保留：10<sup>-3</sup> 只留文字會變成 10-3。
            guard options.useHTMLExtensions || (math != nil && !inner.isEmpty) else { return inner }
            return MarkdownInline.rawHTML("<sub>\(inner)</sub>")

        case "mark":
            let inner = try renderWrapped(element, options: options, preserveWhitespace: preserveWhitespace)
            guard options.useHTMLExtensions else { return inner }
            return MarkdownInline.rawHTML("<mark>\(inner)</mark>")

        case "p", "span", "small", "big", "label", "div", "section", "article", "header", "footer", "main", "body":
            return try renderInlineNodes(element.getChildNodes(), options: options, preserveWhitespace: preserveWhitespace)

        case "script", "style", "noscript":
            return ""

        default:
            return try renderInlineNodes(element.getChildNodes(), options: options, preserveWhitespace: preserveWhitespace)
        }
    }

    /// 只給正文模式用：那裡的 `$` 是公式的界線，文字裡的要跳脫。
    private func renderPlainText(_ text: String) -> String {
        MarkdownEscaping.escape(normalizeInlineWhitespace(text), context: .paragraph)
            .replacingOccurrences(of: "$", with: "\\$")
    }

    private func joinInline(_ pieces: [String]) -> String {
        math == nil ? pieces.joined() : ArticleMath.join(pieces)
    }

    private func rawText(_ node: Node, preserveWhitespace: Bool) throws -> String {
        if let textNode = node as? TextNode {
            return preserveWhitespace ? textNode.getWholeText() : normalizeInlineWhitespace(textNode.getWholeText())
        }
        guard let element = node as? Element else { return "" }
        if let formula = try math?.renderInCode(element) { return formula }
        return try element.getChildNodes().map { try rawText($0, preserveWhitespace: preserveWhitespace) }.joined()
    }

    private func detectCodeLanguage(from element: Element) -> String? {
        guard let className = try? element.className(), !className.isEmpty else {
            return nil
        }

        for token in className.split(whereSeparator: \.isWhitespace) {
            let value = String(token)
            if value.hasPrefix("language-") {
                return String(value.dropFirst("language-".count))
            }
            if value.hasPrefix("lang-") {
                return String(value.dropFirst("lang-".count))
            }
        }
        return nil
    }

    private func normalizeInlineWhitespace(_ text: String) -> String {
        let collapsed = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return collapsed
    }

    private func trimMarkdownText(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 正文模式的段落裡可能有自成一段的展示公式。
    private func trimParagraphs(_ text: String) -> String {
        math == nil ? trimMarkdownText(text) : ArticleMath.tidyParagraphs(text)
    }

    private func sanitizeTableCell(_ text: String) -> String {
        text
            .replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private func trimTrailingNewlines(_ text: String) -> String {
        String(text.reversed().drop(while: { $0 == "\n" || $0 == "\r" }).reversed())
    }

    private func escapeYAML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private let ignoredTags: Set<String> = ["script", "style", "noscript", "head"]

    private let containerTags: Set<String> = [
        "body", "main", "article", "section", "div", "header", "footer", "aside", "nav"
    ]

    private let blockTags: Set<String> = [
        "address", "article", "aside", "blockquote", "details", "dialog", "div", "dl", "fieldset",
        "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "header",
        "hr", "li", "main", "nav", "ol", "p", "pre", "section", "table", "ul"
    ]

    /// 只有正文模式當成區塊的：不加 `--article` 的輸出不能改。
    private let articleOnlyBlockTags: Set<String> = ["caption", "dd", "dt", "hgroup", "summary", "td", "th", "tr"]

    /// 內容頭尾的空白會被拿掉的行內標記。
    private let trimmedInlineTags: Set<String> = [
        "a", "b", "code", "del", "em", "i", "mark", "s", "strike", "strong", "sub", "sup", "u"
    ]

    private func isArticleBlock(_ element: Element) -> Bool {
        let tag = element.tagName().lowercased()
        return blockTags.contains(tag) || articleOnlyBlockTags.contains(tag)
    }
}
