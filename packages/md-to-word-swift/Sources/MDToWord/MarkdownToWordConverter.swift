import Foundation
import Markdown
import CommonConverterSwift
import LaTeXMathSwift
import OOXMLSwift

private typealias WordParagraph = OOXMLSwift.Paragraph

struct RenderedMarkdownMathToken {
    let placeholder: String
    let omml: String
    let kind: MarkdownMathScanner.TokenKind
    let line: Int
    let column: Int
}

enum MarkdownInlineMathMatcher {
    static func nextMatch(
        in text: String,
        from cursor: String.Index,
        tokensByPlaceholder: [String: RenderedMarkdownMathToken],
        searchPrefix: String?,
        maximumPlaceholderLength: Int
    ) -> (range: Range<String.Index>, token: RenderedMarkdownMathToken)? {
        guard !tokensByPlaceholder.isEmpty,
              let searchPrefix,
              maximumPlaceholderLength > 0 else {
            return nil
        }

        var searchStart = cursor
        while searchStart < text.endIndex,
              let prefixRange = text.range(
                  of: searchPrefix,
                  range: searchStart..<text.endIndex
              ) {
            let boundedEnd = text.index(
                prefixRange.lowerBound,
                offsetBy: maximumPlaceholderLength,
                limitedBy: text.endIndex
            ) ?? text.endIndex
            if let closingSentinel = text.range(
                of: "\u{E000}",
                range: prefixRange.upperBound..<boundedEnd
            ) {
                let range = prefixRange.lowerBound..<closingSentinel.upperBound
                let candidate = String(text[range])
                if let token = tokensByPlaceholder[candidate], token.kind == .inline {
                    return (range, token)
                }
            }
            searchStart = prefixRange.upperBound
        }
        return nil
    }
}

enum MarkdownMathConsumptionValidator {
    static func validate(
        tokens: [RenderedMarkdownMathToken],
        consumedPlaceholders: [String: Int]
    ) throws {
        for token in tokens where consumedPlaceholders[token.placeholder, default: 0] != 1 {
            throw MarkdownMathConversionError.formulaPlacementMismatch(
                line: token.line,
                column: token.column
            )
        }
    }
}

/// Controls whether dollar-delimited Markdown is preserved as text or converted
/// to native Word math.
public enum MarkdownMathMode: String, Sendable {
    case literal
    case omath
}

/// Direct Markdown → Word (.docx) converter.
///
/// The streaming `DocumentConverter` surface writes `word/document.xml` so callers can
/// inspect the generated OOXML without materializing an archive. Use `convertToFile`
/// for full `.docx` output.
public struct MarkdownToWordConverter: DocumentConverter {
    public static let sourceFormat = "md"
    private let mathMode: MarkdownMathMode

    public init(mathMode: MarkdownMathMode = .literal) {
        self.mathMode = mathMode
    }

    public func convert<W: CommonConverterSwift.StreamingOutput>(
        input: URL,
        output: inout W,
        options: ConversionOptions
    ) throws {
        let document = try convertToDocument(input: input, options: options)
        try output.write(renderDocumentXML(document))
    }

    public func convertToFile(
        input: URL,
        output: URL,
        options: ConversionOptions = .default
    ) throws {
        let document = try convertToDocument(input: input, options: options)
        try DocxWriter.write(document, to: output)
    }

    public func convertToDocument(
        input: URL,
        options: ConversionOptions = .default
    ) throws -> WordDocument {
        let source = try loadSource(from: input)
        return try convertMarkdown(
            source,
            baseURL: input.deletingLastPathComponent(),
            sourceName: input.lastPathComponent,
            options: options
        )
    }

    public func convertMarkdown(
        _ source: String,
        baseURL: URL? = nil,
        sourceName: String? = nil,
        options: ConversionOptions = .default
    ) throws -> WordDocument {
        let extracted = FrontmatterExtractor.extract(from: source)
        let markdown: String
        let mathTokens: [RenderedMarkdownMathToken]
        let mathPlaceholderSearchPrefix: String?
        if mathMode == .omath {
            let scanned: MarkdownMathScanner.Result
            do {
                scanned = try MarkdownMathScanner().scan(extracted.body)
            } catch let error as MarkdownMathScanner.ScanError {
                switch error {
                case .misplacedDisplayFormula(let line, let column):
                    throw MarkdownMathConversionError.misplacedDisplayFormula(
                        line: line + extracted.bodyStartLine - 1,
                        column: column
                    )
                }
            }
            markdown = scanned.markdown
            mathPlaceholderSearchPrefix = scanned.placeholderSearchPrefix
            mathTokens = try scanned.tokens.map { token in
                do {
                    let components = try LaTeXMathParser.parse(token.latex)
                    return RenderedMarkdownMathToken(
                        placeholder: token.placeholder,
                        omml: components.map { $0.toOMML() }.joined(),
                        kind: token.kind,
                        line: token.line + extracted.bodyStartLine - 1,
                        column: token.column
                    )
                } catch let error as LaTeXParseError {
                    switch error {
                    case .unrecognizedToken(let unsupportedToken):
                        throw MarkdownMathConversionError.unsupportedFormula(
                            token: unsupportedToken,
                            line: token.line + extracted.bodyStartLine - 1,
                            column: token.column
                        )
                    case .empty, .malformed:
                        throw MarkdownMathConversionError.malformedFormula(
                            line: token.line + extracted.bodyStartLine - 1,
                            column: token.column
                        )
                    }
                }
            }
        } else {
            markdown = extracted.body
            mathTokens = []
            mathPlaceholderSearchPrefix = nil
        }
        var builder = MarkdownWordBuilder(
            options: options,
            baseURL: baseURL,
            sourceName: sourceName,
            frontmatter: extracted.metadata,
            mathTokens: mathTokens,
            mathPlaceholderSearchPrefix: mathPlaceholderSearchPrefix
        )
        var document = try builder.build(markdown: markdown)
        if !mathTokens.isEmpty {
            document.documentRootAttributes["xmlns:m"] =
                "http://schemas.openxmlformats.org/officeDocument/2006/math"
        }
        return document
    }

    /// Tier 3 metadata-sidecar-aware overload of `convertMarkdown(_:baseURL:sourceName:options:)`
    /// (PsychQuant/macdoc#206). Converts `source` exactly as the base method
    /// does, then — when `metadata` is non-nil — restores the paragraph
    /// formatting fields captured in the sidecar (alignment, spacing,
    /// indentation, keepNext/keepLines/pageBreakBefore, border, shading)
    /// back onto the resulting paragraphs by `ParagraphMeta.index`.
    ///
    /// `metadata: nil` behaves identically to the base overload (no
    /// restoration pass runs). See `Tier3MetadataRestorer` for the full
    /// scope of what is/isn't restored and the index-mismatch policy.
    public func convertMarkdown(
        _ source: String,
        metadata: DocumentMetadata?,
        baseURL: URL? = nil,
        sourceName: String? = nil,
        options: ConversionOptions = .default
    ) throws -> WordDocument {
        var document = try convertMarkdown(
            source,
            baseURL: baseURL,
            sourceName: sourceName,
            options: options
        )
        if let metadata {
            Tier3MetadataRestorer.restore(metadata, onto: &document)
        }
        return document
    }

    /// Same as `convertMarkdown(_:metadata:baseURL:sourceName:options:)`
    /// but also returns the `Tier3RestorationReport` describing which
    /// sidecar paragraph entries were applied vs. skipped (and why)
    /// instead of discarding that information (PsychQuant/macdoc#220 item 5
    /// — "不再默默套錯"). Use this overload when the caller wants to know
    /// about mismatched/out-of-range Tier 3 entries; the base overload
    /// still applies (or skips) every entry identically, it just does not
    /// surface the report.
    ///
    /// `metadata: nil` returns an empty report (`appliedCount == 0`,
    /// `skipped == []`) and behaves identically to the base overload's
    /// `metadata: nil` case.
    public func convertMarkdownReportingTier3Restoration(
        _ source: String,
        metadata: DocumentMetadata?,
        baseURL: URL? = nil,
        sourceName: String? = nil,
        options: ConversionOptions = .default
    ) throws -> (document: WordDocument, report: Tier3RestorationReport) {
        var document = try convertMarkdown(
            source,
            baseURL: baseURL,
            sourceName: sourceName,
            options: options
        )
        var report = Tier3RestorationReport()
        if let metadata {
            report = Tier3MetadataRestorer.restore(metadata, onto: &document)
        }
        return (document, report)
    }

    private func renderDocumentXML(_ document: WordDocument) -> String {
        var bodyXML = ""

        for child in document.body.children {
            switch child {
            case .paragraph(let paragraph):
                bodyXML += paragraph.toXML()
            case .table(let table):
                bodyXML += table.toXML()
            default:
                // BodyChild added .contentControl / .bookmarkMarker /
                // .rawBlockElement in newer ooxml-swift. Skip silently —
                // follow-up Spectra handles each.
                continue
            }
        }

        bodyXML += renderSectionPropertiesXML(document.sectionProperties)
        let mathNamespace = bodyXML.contains("<m:")
            ? "\n            xmlns:m=\"http://schemas.openxmlformats.org/officeDocument/2006/math\""
            : ""
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
                    xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
                    xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml"\(mathNamespace)>
        <w:body>\(bodyXML)</w:body></w:document>
        """
    }

    private func renderSectionPropertiesXML(_ section: SectionProperties) -> String {
        var xml = "<w:sectPr>"

        if let headerReference = section.headerReference {
            xml += "<w:headerReference w:type=\"default\" r:id=\"\(headerReference)\"/>"
        }
        if let footerReference = section.footerReference {
            xml += "<w:footerReference w:type=\"default\" r:id=\"\(footerReference)\"/>"
        }

        var pageSizeAttributes = "w:w=\"\(section.pageSize.width)\" w:h=\"\(section.pageSize.height)\""
        if section.orientation == .landscape {
            pageSizeAttributes += " w:orient=\"landscape\""
        }
        xml += "<w:pgSz \(pageSizeAttributes)/>"
        xml += "<w:pgMar w:top=\"\(section.pageMargins.top)\" w:right=\"\(section.pageMargins.right)\" w:bottom=\"\(section.pageMargins.bottom)\" w:left=\"\(section.pageMargins.left)\" w:header=\"\(section.pageMargins.header)\" w:footer=\"\(section.pageMargins.footer)\" w:gutter=\"\(section.pageMargins.gutter)\"/>"
        xml += "<w:cols w:space=\"720\" w:num=\"\(section.columns)\"/>"

        if let grid = section.docGrid {
            var gridAttributes = "w:linePitch=\"\(grid.linePitch)\""
            if let charSpace = grid.charSpace {
                gridAttributes += " w:charSpace=\"\(charSpace)\""
            }
            xml += "<w:docGrid \(gridAttributes)/>"
        } else {
            xml += "<w:docGrid w:linePitch=\"360\"/>"
        }

        xml += "</w:sectPr>"
        return xml
    }

    private func loadSource(from input: URL) throws -> String {
        do {
            return try String(contentsOf: input, encoding: .utf8)
        } catch let error as CocoaError
            where error.code == .fileReadNoSuchFile
            || error.code == .fileReadNoPermission
            || error.code == .fileNoSuchFile {
            throw error
        } catch {
            if let latin1 = try? String(contentsOf: input, encoding: .isoLatin1) {
                return latin1
            }
            return try String(contentsOf: input, encoding: .utf8)
        }
    }
}

public typealias MarkdownDOCXConverter = MarkdownToWordConverter

extension MarkdownToWordConverter {
    /// Fits the tables of a converted document to another page.
    ///
    /// The converter gives every table its column widths for the page it
    /// writes itself (US Letter with one-inch margins). The layout is fixed,
    /// so a table keeps those widths when the page size or the margins are
    /// changed afterwards, and it can then end past the right margin
    /// (macdoc#402). This measures every table again, exactly as during the
    /// conversion, and shares its columns out over the width between the left
    /// and right margins of `section`. A document whose tables already fit
    /// that width in this way is not touched.
    ///
    /// When to call it:
    ///
    /// - After changing `document.sectionProperties` yourself: call it with
    ///   `document` alone, before the document is written.
    /// - With `WordDocument.applyFormattingProfile(_:context:)`, which
    ///   replaces page size and margins: call it *before* the profile is
    ///   applied to `document`, with the section the profile gives (for
    ///   example the `sectionProperties` of a copy the profile was applied
    ///   to). Calling it afterwards works as well, but the document part is
    ///   then written again from the typed model, which drops what that model
    ///   does not hold of the profile's section (`w:code` of `w:pgSz`).
    ///
    /// Only the tables this converter writes are fitted: tables directly in
    /// the body, with a fixed layout and without merged cells. A table inside
    /// a cell or a content control is left alone.
    ///
    /// The text is measured for the converter's own body font (11 pt).
    /// Styles that set another size afterwards, as a formatting profile can,
    /// are not taken into account: with a larger font the text is wider than
    /// the estimate and wraps earlier. The table is as wide as computed
    /// either way.
    ///
    /// - Parameters:
    ///   - document: A document this converter returned.
    ///   - section: The page to fit the tables to. `nil`, the default, is the
    ///     document's own `sectionProperties` as they are now.
    /// - Returns: `true` when a width was changed. `word/document.xml` is then
    ///   marked as modified, so that the writer does not use an older copy of
    ///   the part.
    @discardableResult
    public static func fitTableWidths(
        in document: inout WordDocument,
        toPageOf section: SectionProperties? = nil
    ) -> Bool {
        let available = MarkdownTableColumnWidths.textWidth(of: section ?? document.sectionProperties)
        var changed = false
        var tableIndex = -1
        for index in document.body.children.indices {
            guard case .table(let original) = document.body.children[index] else { continue }
            tableIndex += 1
            var table = original
            guard MarkdownTableColumnWidths.isWrittenByConverter(table),
                  MarkdownTableColumnWidths.assign(to: &table, within: available) else { continue }
            document.body.children[index] = .table(table)
            // `body.tables` repeats the tables of `body.children`.
            if tableIndex < document.body.tables.count, document.body.tables[tableIndex] == original {
                document.body.tables[tableIndex] = table
            }
            changed = true
        }
        if changed {
            document.markPartDirty("word/document.xml")
        }
        return changed
    }
}

/// `text` without its tags.
func stripHTML(from text: String) -> String {
    text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
}

/// The run a line break is written as, for a Markdown hard break and for
/// `<br>` alike.
let lineBreakRunXML = "<w:r><w:br/></w:r>"

/// Whether `rawHTML`, one tag as the Markdown parser hands it over, is the
/// HTML line-break element: `<br>`, `<br/>` or `<br />`, in any letter case,
/// with or without attributes. A closing `</br>` is not one.
func isHTMLLineBreak(_ rawHTML: String) -> Bool {
    let tag = rawHTML.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard tag.hasPrefix("<br"), tag.hasSuffix(">"), let next = tag.dropFirst(3).first else { return false }
    return next == ">" || next == "/" || next.isWhitespace
}

private struct MarkdownWordBuilder {
    private(set) var document = WordDocument()
    private let options: ConversionOptions
    private let baseURL: URL?
    private let sourceName: String?
    private let frontmatter: [String: String]
    private let mathTokens: [RenderedMarkdownMathToken]
    private let mathTokensByPlaceholder: [String: RenderedMarkdownMathToken]
    private let mathPlaceholderSearchPrefix: String?
    private let maximumMathPlaceholderLength: Int
    private var consumedMathPlaceholders: [String: Int] = [:]
    private var inferredTitle = false

    init(
        options: ConversionOptions,
        baseURL: URL?,
        sourceName: String?,
        frontmatter: [String: String],
        mathTokens: [RenderedMarkdownMathToken],
        mathPlaceholderSearchPrefix: String?
    ) {
        self.options = options
        self.baseURL = baseURL
        self.sourceName = sourceName
        self.frontmatter = frontmatter
        self.mathTokens = mathTokens
        self.mathTokensByPlaceholder = Dictionary(
            uniqueKeysWithValues: mathTokens.map { ($0.placeholder, $0) }
        )
        self.mathPlaceholderSearchPrefix = mathPlaceholderSearchPrefix
        maximumMathPlaceholderLength = mathTokens.map(\.placeholder.count).max() ?? 0
    }

    mutating func build(markdown: String) throws -> WordDocument {
        applyDocumentMetadata()

        let parsed = Document(parsing: markdown, options: .parseBlockDirectives)
        try validateDisplayMathPlacement(in: parsed)
        for child in parsed.children {
            try appendBlock(child, quoteDepth: 0)
        }
        try validateMathTokenConsumption()

        if document.body.children.isEmpty {
            document.appendParagraph(WordParagraph(text: ""))
        }

        return document
    }

    private func validateMathTokenConsumption() throws {
        try MarkdownMathConsumptionValidator.validate(
            tokens: mathTokens,
            consumedPlaceholders: consumedMathPlaceholders
        )
    }

    private mutating func markMathTokenConsumed(_ token: RenderedMarkdownMathToken) {
        consumedMathPlaceholders[token.placeholder, default: 0] += 1
    }

    private func validateDisplayMathPlacement(in parsed: Document) throws {
        var standaloneDisplayPlaceholders: Set<String> = []

        func collect(from markup: Markup) {
            if let paragraph = markup as? Markdown.Paragraph {
                let children = Array(paragraph.children)
                if children.count == 1,
                   let text = children[0] as? Text,
                   let token = mathTokensByPlaceholder[text.string],
                   token.kind == .display {
                    standaloneDisplayPlaceholders.insert(token.placeholder)
                }
            }
            for child in markup.children {
                collect(from: child)
            }
        }

        collect(from: parsed)
        for token in mathTokens where token.kind == .display {
            guard standaloneDisplayPlaceholders.contains(token.placeholder) else {
                throw MarkdownMathConversionError.misplacedDisplayFormula(
                    line: token.line,
                    column: token.column
                )
            }
        }
    }

    private mutating func applyDocumentMetadata() {
        document.properties.creator = frontmatter["author"] ?? frontmatter["creator"] ?? "macdoc"
        document.properties.subject = frontmatter["subject"]
        document.properties.keywords = frontmatter["keywords"]
        document.properties.description = frontmatter["description"]
            ?? sourceName.map { "Converted from Markdown file \($0)" }
        document.properties.title = frontmatter["title"]
        document.properties.created = Date()
        document.properties.modified = Date()
    }

    private mutating func appendBlock(_ markup: Markup, quoteDepth: Int) throws {
        switch markup {
        case let heading as Markdown.Heading:
            try appendHeading(heading, quoteDepth: quoteDepth)
        case let paragraph as Markdown.Paragraph:
            if let converted = try makeParagraph(from: paragraph, quoteDepth: quoteDepth) {
                document.appendParagraph(converted)
            }
        case let blockQuote as Markdown.BlockQuote:
            for child in blockQuote.children {
                try appendBlock(child, quoteDepth: quoteDepth + 1)
            }
        case let orderedList as Markdown.OrderedList:
            try appendOrderedList(orderedList, level: 0, quoteDepth: quoteDepth)
        case let unorderedList as Markdown.UnorderedList:
            try appendUnorderedList(unorderedList, level: 0, quoteDepth: quoteDepth)
        case let codeBlock as Markdown.CodeBlock:
            appendCodeBlock(codeBlock, quoteDepth: quoteDepth, extraIndentLevels: 0)
        case let table as Markdown.Table:
            if let converted = try makeTable(from: table) {
                document.appendTable(converted)
            }
        case _ as Markdown.ThematicBreak:
            appendHorizontalRule(quoteDepth: quoteDepth)
        default:
            for child in markup.children {
                try appendBlock(child, quoteDepth: quoteDepth)
            }
        }
    }

    private mutating func appendHeading(_ heading: Markdown.Heading, quoteDepth: Int) throws {
        guard let paragraph = try makeParagraph(
            fromInlineChildren: Array(heading.children),
            quoteDepth: quoteDepth,
            style: headingStyleID(for: heading.level)
        ) else {
            return
        }

        if !inferredTitle, document.properties.title == nil {
            let title = textInReadingOrder(paragraph).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
            if !title.isEmpty {
                document.properties.title = title
                inferredTitle = true
            }
        }

        document.appendParagraph(paragraph)
    }

    private mutating func appendOrderedList(
        _ list: Markdown.OrderedList,
        level: Int,
        quoteDepth: Int
    ) throws {
        let numId = document.numbering.createNumberedList()
        for child in list.children {
            guard let item = child as? Markdown.ListItem else { continue }
            try appendListItem(item, numId: numId, level: level, quoteDepth: quoteDepth)
        }
    }

    private mutating func appendUnorderedList(
        _ list: Markdown.UnorderedList,
        level: Int,
        quoteDepth: Int
    ) throws {
        let numId = document.numbering.createBulletList()
        for child in list.children {
            guard let item = child as? Markdown.ListItem else { continue }
            try appendListItem(item, numId: numId, level: level, quoteDepth: quoteDepth)
        }
    }

    private mutating func appendListItem(
        _ item: Markdown.ListItem,
        numId: Int,
        level: Int,
        quoteDepth: Int
    ) throws {
        var emittedPrimaryParagraph = false

        for child in item.children {
            switch child {
            case let paragraph as Markdown.Paragraph:
                let numbering = emittedPrimaryParagraph ? nil : NumberingInfo(numId: numId, level: min(level, 8))
                let extraIndentLevels = emittedPrimaryParagraph ? level + 1 : 0
                if let converted = try makeParagraph(
                    from: paragraph,
                    quoteDepth: quoteDepth,
                    numbering: numbering,
                    extraIndentLevels: extraIndentLevels
                ) {
                    document.appendParagraph(converted)
                    emittedPrimaryParagraph = true
                }
            case let nestedOrdered as Markdown.OrderedList:
                try appendOrderedList(nestedOrdered, level: level + 1, quoteDepth: quoteDepth)
            case let nestedUnordered as Markdown.UnorderedList:
                try appendUnorderedList(nestedUnordered, level: level + 1, quoteDepth: quoteDepth)
            case let codeBlock as Markdown.CodeBlock:
                appendCodeBlock(codeBlock, quoteDepth: quoteDepth, extraIndentLevels: level + 1)
            case let blockQuote as Markdown.BlockQuote:
                for grandchild in blockQuote.children {
                    try appendBlock(grandchild, quoteDepth: quoteDepth + 1)
                }
            case let table as Markdown.Table:
                if let converted = try makeTable(from: table) {
                    document.appendTable(converted)
                }
            case let heading as Markdown.Heading:
                guard let converted = try makeParagraph(
                    fromInlineChildren: Array(heading.children),
                    quoteDepth: quoteDepth,
                    numbering: emittedPrimaryParagraph ? nil : NumberingInfo(numId: numId, level: min(level, 8)),
                    extraIndentLevels: emittedPrimaryParagraph ? level + 1 : 0,
                    style: headingStyleID(for: heading.level)
                ) else {
                    continue
                }
                document.appendParagraph(converted)
                emittedPrimaryParagraph = true
            default:
                try appendBlock(child, quoteDepth: quoteDepth)
            }
        }
    }

    private mutating func appendCodeBlock(
        _ codeBlock: Markdown.CodeBlock,
        quoteDepth: Int,
        extraIndentLevels: Int
    ) {
        let code = codeBlock.code
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = code.components(separatedBy: .newlines)

        if lines.isEmpty {
            var paragraph = WordParagraph(text: "")
            applyCodeStyle(to: &paragraph, quoteDepth: quoteDepth, extraIndentLevels: extraIndentLevels)
            document.appendParagraph(paragraph)
            return
        }

        for line in lines {
            var runProps = RunProperties()
            runProps.fontName = "Menlo"
            runProps.fontSize = 20
            let paragraph = WordParagraph(runs: [Run(text: line, properties: runProps)])
            var styled = paragraph
            applyCodeStyle(to: &styled, quoteDepth: quoteDepth, extraIndentLevels: extraIndentLevels)
            document.appendParagraph(styled)
        }
    }

    private mutating func appendHorizontalRule(quoteDepth: Int) {
        var paragraph = WordParagraph(text: "")
        // WordConverter (forward, word-to-md-swift) detects a thematic break
        // via `paragraph.hasPageBreak || paragraph.properties.pageBreakBefore`
        // (WordConverter.swift), not via the border below (which is purely
        // cosmetic — a visual rule when the document is opened in Word).
        // Without this flag the forward converter emits an empty paragraph,
        // silently dropping the `---` round-trip. See PsychQuant/macdoc#155.
        paragraph.hasPageBreak = true
        paragraph.properties.spacing = Spacing(before: 120, after: 120)
        paragraph.properties.border = ParagraphBorder(
            bottom: ParagraphBorderStyle(type: .single, color: "C8C8C8", size: 8, space: 1)
        )
        applyQuoteStyle(to: &paragraph.properties, quoteDepth: quoteDepth, extraIndentLevels: 0)
        document.appendParagraph(paragraph)
    }

    private mutating func makeParagraph(
        from paragraph: Markdown.Paragraph,
        quoteDepth: Int,
        numbering: NumberingInfo? = nil,
        extraIndentLevels: Int = 0,
        style: String? = nil
    ) throws -> WordParagraph? {
        try makeParagraph(
            fromInlineChildren: Array(paragraph.children),
            quoteDepth: quoteDepth,
            numbering: numbering,
            extraIndentLevels: extraIndentLevels,
            style: style
        )
    }

    private mutating func makeParagraph(
        fromInlineChildren children: [Markup],
        quoteDepth: Int,
        numbering: NumberingInfo? = nil,
        extraIndentLevels: Int = 0,
        style: String? = nil
    ) throws -> WordParagraph? {
        if let token = displayToken(in: children) {
            markMathTokenConsumed(token)
            var paragraph = WordParagraph(runs: [])
            paragraph.unrecognizedChildren = [
                UnrecognizedChild(
                    name: "oMathPara",
                    rawXML: "<m:oMathPara><m:oMath>\(token.omml)</m:oMath></m:oMathPara>",
                    position: 0
                )
            ]
            paragraph.properties.style = style
            paragraph.properties.numbering = numbering
            paragraph.properties.spacing = Spacing(
                after: numbering == nil ? 200 : 80,
                line: 276,
                lineRule: .auto
            )
            applyQuoteStyle(
                to: &paragraph.properties,
                quoteDepth: quoteDepth,
                extraIndentLevels: extraIndentLevels
            )
            return paragraph
        }

        var runs: [Run] = []
        var hyperlinks: [Hyperlink] = []
        try appendInlineSequence(children, into: &runs, hyperlinks: &hyperlinks, properties: RunProperties())
        runs = coalesceRuns(runs)
        placeHyperlinks(&hyperlinks, among: &runs)

        let textualContent = runs
            .filter { $0.rawXML == nil && $0.drawing == nil }
            .map(\.text)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if textualContent.isEmpty && runs.isEmpty && hyperlinks.isEmpty {
            return nil
        }

        var paragraph = WordParagraph(runs: runs)
        paragraph.hyperlinks = hyperlinks
        paragraph.properties.style = style ?? (quoteDepth > 0 ? "Quote" : nil)
        paragraph.properties.numbering = numbering
        paragraph.properties.spacing = Spacing(after: numbering == nil ? 200 : 80, line: 276, lineRule: .auto)
        applyQuoteStyle(to: &paragraph.properties, quoteDepth: quoteDepth, extraIndentLevels: extraIndentLevels)
        return paragraph
    }

    private mutating func appendInline(
        from markup: Markup,
        into runs: inout [Run],
        hyperlinks: inout [Hyperlink],
        properties: RunProperties
    ) throws {
        switch markup {
        case let text as Text:
            guard !text.string.isEmpty else { return }
            appendText(text.string, into: &runs, properties: properties)

        case let emphasis as Emphasis:
            var next = properties
            next.italic = true
            try appendInlineSequence(Array(emphasis.children), into: &runs, hyperlinks: &hyperlinks, properties: next)

        case let strong as Strong:
            var next = properties
            next.bold = true
            try appendInlineSequence(Array(strong.children), into: &runs, hyperlinks: &hyperlinks, properties: next)

        case let strikethrough as Strikethrough:
            var next = properties
            next.strikethrough = true
            try appendInlineSequence(Array(strikethrough.children), into: &runs, hyperlinks: &hyperlinks, properties: next)

        case let inlineCode as InlineCode:
            var next = properties
            next.fontName = "Menlo"
            next.highlight = .lightGray
            runs.append(Run(text: inlineCode.code, properties: next))

        case _ as SoftBreak:
            if options.hardLineBreaks {
                runs.append(makeBreakRun())
            } else {
                runs.append(Run(text: " ", properties: properties))
            }

        case _ as LineBreak:
            runs.append(makeBreakRun())

        case let link as Link:
            let destination = link.destination ?? ""
            var active = properties
            if !destination.isEmpty {
                active.underline = .single
                active.color = "0563C1"
                active.rStyle = "Hyperlink"
            }
            var label = linkLabelRuns(Array(link.children), properties: active)
            if label.isEmpty {
                guard !destination.isEmpty else { return }
                label = [Run(text: destination, properties: active)]
            }
            guard !destination.isEmpty else {
                runs += label
                return
            }

            // One typed entry, and no raw copy of it. It has to be typed
            // because WordConverter (word-to-md-swift) reads
            // `Paragraph.hyperlinks`, not `Run.rawXML`, so a raw-only link is
            // lost when the document is read back in memory (macdoc#155). A raw
            // copy next to it is written as a second link (macdoc#347). The
            // marker run keeps its place until `placeHyperlinks` turns it into
            // a `position`.
            let hyperlink = makeHyperlink(label: label, destination: destination, index: hyperlinks.count)
            hyperlinks.append(hyperlink)
            runs.append(makeRawRun(hyperlink.id))

        case let image as Image:
            let fallback = image.plainText.isEmpty
                ? "[Image: \(image.source ?? "image")]"
                : "[Image: \(image.plainText)]"
            var next = properties
            next.italic = true
            appendText(fallback, into: &runs, properties: next)

        case let inlineHTML as InlineHTML:
            // `<br>` is the one element that is read: it is a line break,
            // written like a Markdown hard break. Stripped like the other
            // tags, it left the words on both sides joined as one, and a
            // table cell has no other way to break a line.
            if isHTMLLineBreak(inlineHTML.rawHTML) {
                runs.append(makeBreakRun())
                return
            }
            let stripped = stripHTML(from: inlineHTML.rawHTML)
            guard !stripped.isEmpty else { return }
            runs.append(Run(text: stripped, properties: properties))

        default:
            try appendInlineSequence(Array(markup.children), into: &runs, hyperlinks: &hyperlinks, properties: properties)
        }
    }

    /// Append a run of inline siblings, carrying `<sup>`/`<sub>` across them.
    ///
    /// swift-markdown parses `x<sup>2</sup>` as flat siblings: `Text("x")`,
    /// `InlineHTML("<sup>")`, `Text("2")`, `InlineHTML("</sup>")`. A single
    /// node never sees both tags, so `VerticalAlignTracker` follows them
    /// across the siblings. Before this, every inline HTML tag was stripped
    /// and the text landed in a plain run (macdoc#339). `<br>` is a line
    /// break. Other tags are still stripped.
    private mutating func appendInlineSequence(
        _ children: [Markup],
        into runs: inout [Run],
        hyperlinks: inout [Hyperlink],
        properties: RunProperties
    ) throws {
        var tracker = VerticalAlignTracker(base: properties.verticalAlign)
        var lineEnds = HTMLLineBreakTracker()
        for child in children {
            if lineEnds.skips(child) { continue }
            if let inlineHTML = child as? InlineHTML, tracker.consume(inlineHTML.rawHTML) { continue }
            var active = properties
            active.verticalAlign = tracker.current
            try appendInline(from: child, into: &runs, hyperlinks: &hyperlinks, properties: active)
        }
    }

    /// Tells the end of a source line that follows a `<br>` from the other
    /// line ends of a sibling sequence.
    ///
    /// `one<br>`, a newline and `two` are parsed as `InlineHTML`, `SoftBreak`
    /// and `Text`. That soft break is part of the `<br>`, as it is in HTML:
    /// written out it would be a space at the start of the next line or, with
    /// `hardLineBreaks`, a second break.
    private struct HTMLLineBreakTracker {
        private var followsBreak = false

        /// True when `child` is such a line end and has to be left out.
        mutating func skips(_ child: Markup) -> Bool {
            if child is SoftBreak, followsBreak {
                followsBreak = false
                return true
            }
            // Any other tag shows nothing, and neither does the empty text
            // the parser leaves for a space or a tab in front of the line end,
            // so they do not come between a `<br>` and the end of its line.
            if Self.showsNothing(child) { return false }
            followsBreak = Self.endsWithBreak(child)
            return false
        }

        /// A tag other than `<br>`, or text without a character.
        private static func showsNothing(_ markup: Markup) -> Bool {
            if let inlineHTML = markup as? InlineHTML { return !isHTMLLineBreak(inlineHTML.rawHTML) }
            return (markup as? Text)?.string.isEmpty ?? false
        }

        /// Whether the last thing `markup` shows is a `<br>`. An image is
        /// written as its description in brackets, so it never ends with one.
        private static func endsWithBreak(_ markup: Markup) -> Bool {
            if let inlineHTML = markup as? InlineHTML { return isHTMLLineBreak(inlineHTML.rawHTML) }
            if markup is Image { return false }
            let last = Array(markup.children).last { !showsNothing($0) }
            return last.map(endsWithBreak) ?? false
        }
    }

    /// The `<sup>`/`<sub>` tags open at one point of a sibling sequence.
    ///
    /// A closing tag closes the innermost open tag of its own kind, with
    /// whatever was opened inside it; one that matches nothing changes
    /// nothing. So the `c` of `<sup>a<sub>b</sub>c</sup>` is superscript.
    private struct VerticalAlignTracker {
        let base: VerticalAlign?
        private var open: [VerticalAlign] = []

        init(base: VerticalAlign?) { self.base = base }

        var current: VerticalAlign? { open.last ?? base }

        /// True when `rawHTML` is a `<sup>`/`<sub>` tag, with or without
        /// attributes and in any letter case.
        mutating func consume(_ rawHTML: String) -> Bool {
            let tag = rawHTML.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard tag.range(of: "^</?su[pb](\\s[^>]*)?>$", options: .regularExpression) != nil else { return false }
            let isClosing = tag.hasPrefix("</")
            let kind: VerticalAlign = tag.hasPrefix(isClosing ? "</sup" : "<sup") ? .superscript : .subscript
            if !isClosing {
                open.append(kind)
            } else if let index = open.lastIndex(of: kind) {
                open.removeSubrange(index...)
            }
            return true
        }
    }

    /// The runs of a link's label. `properties` is the formatting the link
    /// itself sits in, so both `**[a](url)**` and `[a **b**](url)` keep theirs
    /// (macdoc#361).
    private mutating func linkLabelRuns(_ children: [Markup], properties: RunProperties) -> [Run] {
        var tracker = VerticalAlignTracker(base: properties.verticalAlign)
        var lineEnds = HTMLLineBreakTracker()
        var runs: [Run] = []
        for child in children {
            if lineEnds.skips(child) { continue }
            if let inlineHTML = child as? InlineHTML, tracker.consume(inlineHTML.rawHTML) { continue }
            var active = properties
            active.verticalAlign = tracker.current
            switch child {
            case is Emphasis:
                active.italic = true
                runs += linkLabelRuns(Array(child.children), properties: active)
            case is Strong:
                active.bold = true
                runs += linkLabelRuns(Array(child.children), properties: active)
            case is Strikethrough:
                active.strikethrough = true
                runs += linkLabelRuns(Array(child.children), properties: active)
            case is LineBreak:
                runs.append(makeBreakRun())
            case is SoftBreak where options.hardLineBreaks:
                runs.append(makeBreakRun())
            case let inlineHTML as InlineHTML where isHTMLLineBreak(inlineHTML.rawHTML):
                runs.append(makeBreakRun())
            default:
                let text = plainText(from: child)
                if !text.isEmpty { appendText(text, into: &runs, properties: active) }
            }
        }
        return coalesceRuns(runs)
    }

    private mutating func makeTable(from table: Markdown.Table) throws -> OOXMLSwift.Table? {
        var rows: [TableRow] = []

        for child in table.children {
            if let head = child as? Markdown.Table.Head {
                rows.append(try makeTableHeaderRow(from: head))
            } else if let body = child as? Markdown.Table.Body {
                for row in body.children {
                    if let row = row as? Markdown.Table.Row {
                        rows.append(try makeTableRow(from: row, isHeader: false))
                    }
                }
            }
        }

        guard !rows.isEmpty else { return nil }

        var properties = TableProperties()
        properties.borders = TableBorders.all(Border(style: .single, size: 4, color: "BDBDBD"))
        properties.layout = .fixed
        var converted = OOXMLSwift.Table(rows: rows, properties: properties)

        // The layout is fixed, so the widths in the file are the ones Word
        // uses. They are shared out by content and never add up to more than
        // the text area of the page the document has now (macdoc#402). A table
        // in a quote or a list is written at the left margin like any other,
        // so it has the same room. A caller that changes the page afterwards
        // calls `MarkdownToWordConverter.fitTableWidths(in:)`.
        MarkdownTableColumnWidths.assign(
            to: &converted,
            within: MarkdownTableColumnWidths.textWidth(of: document.sectionProperties)
        )
        return converted
    }

    /// The paragraph of a cell. It has no space after it: the 200 twips that
    /// follow a paragraph of body text made every row that much taller than
    /// its text (macdoc#402). An empty cell would get them from the document
    /// defaults, so it is set there too.
    private mutating func makeTableCellParagraph(from cell: Markdown.Table.Cell) throws -> WordParagraph {
        var paragraph = try makeParagraph(
            fromInlineChildren: Array(cell.children),
            quoteDepth: 0
        ) ?? WordParagraph(text: "")
        paragraph.properties.spacing = Spacing(after: 0, line: 276, lineRule: .auto)
        return paragraph
    }

    private mutating func makeTableHeaderRow(
        from head: Markdown.Table.Head
    ) throws -> TableRow {
        var cells: [TableCell] = []
        for child in head.children {
            guard let cell = child as? Markdown.Table.Cell else { continue }
            let paragraph = try makeTableCellParagraph(from: cell)

            var properties = TableCellProperties()
            properties.shading = CellShading.solid("EFEFEF")
            cells.append(TableCell(paragraphs: [paragraph], properties: properties))
        }

        var props = TableRowProperties()
        props.isHeader = true
        return TableRow(cells: cells, properties: props)
    }

    private mutating func makeTableRow(
        from row: Markdown.Table.Row,
        isHeader: Bool
    ) throws -> TableRow {
        var cells: [TableCell] = []
        for child in row.children {
            guard let cell = child as? Markdown.Table.Cell else { continue }
            let paragraph = try makeTableCellParagraph(from: cell)

            var properties = TableCellProperties()
            if isHeader {
                properties.shading = CellShading.solid("EFEFEF")
            }

            cells.append(TableCell(paragraphs: [paragraph], properties: properties))
        }

        var props = TableRowProperties()
        props.isHeader = isHeader
        return TableRow(cells: cells, properties: props)
    }

    private func headingStyleID(for level: Int) -> String {
        switch level {
        case ...1: return "Heading1"
        case 2: return "Heading2"
        default: return "Heading3"
        }
    }

    private func nextHyperlinkRelationshipID() -> String {
        let baseID = document.numbering.abstractNums.isEmpty ? 4 : 5
        let usedCount = document.headers.count + document.footers.count + document.images.count + document.hyperlinkReferences.count
        return "rId\(baseID + usedCount)"
    }

    /// A link to a bookmark (`#anchor`) or to a URL, which also gets its
    /// relationship. `index` tells the bookmark links of a paragraph apart.
    private mutating func makeHyperlink(label: [Run], destination: String, index: Int) -> Hyperlink {
        // `children` repeats the runs because `getText()` reads only those.
        let children = label.map(HyperlinkChild.run)
        if destination.hasPrefix("#") {
            return Hyperlink(
                id: "link-\(index)-\(destination)",
                runs: label,
                anchor: String(destination.dropFirst()),
                children: children
            )
        }
        let relationshipId = nextHyperlinkRelationshipID()
        document.hyperlinkReferences.append(
            HyperlinkReference(relationshipId: relationshipId, url: destination)
        )
        return Hyperlink(
            id: "link-\(relationshipId)",
            runs: label,
            relationshipId: relationshipId,
            url: destination,
            children: children
        )
    }

    /// Replace the marker run of each typed hyperlink with a `position`.
    ///
    /// `Paragraph` writes all runs and then all hyperlinks unless they carry
    /// positions, and anything without one goes to the end, so every run gets
    /// one too. A paragraph without typed hyperlinks is left alone.
    private func placeHyperlinks(_ hyperlinks: inout [Hyperlink], among runs: inout [Run]) {
        guard !hyperlinks.isEmpty else { return }
        var placed: [Run] = []
        for (offset, run) in runs.enumerated() {
            if let marker = run.rawXML, let index = hyperlinks.firstIndex(where: { $0.id == marker }) {
                hyperlinks[index].position = offset + 1
            } else {
                var positioned = run
                positioned.position = offset + 1
                placed.append(positioned)
            }
        }
        runs = placed
    }

    /// The paragraph's text with its links in place; `getText()` puts the text
    /// of every link at the end.
    ///
    /// A line break reads as a space: `getText()` has nothing for it, which
    /// joined the words on both sides.
    private func textInReadingOrder(_ paragraph: WordParagraph) -> String {
        func isBreak(_ run: Run) -> Bool { run.rawXML == lineBreakRunXML }
        guard !paragraph.hyperlinks.isEmpty else {
            guard paragraph.runs.contains(where: isBreak) else { return paragraph.getText() }
            return paragraph.runs.split(omittingEmptySubsequences: false, whereSeparator: isBreak)
                .map { WordParagraph(runs: Array($0)).getText() }
                .joined(separator: " ")
        }
        let runs = paragraph.runs.map { run in
            (position: run.position ?? 0, text: isBreak(run) ? " " : WordParagraph(runs: [run]).getText())
        }
        let links = paragraph.hyperlinks.map { link in
            let lines = link.runs.split(omittingEmptySubsequences: false, whereSeparator: isBreak).map { line in
                var part = link
                part.runs = Array(line)
                part.children = line.map(HyperlinkChild.run)
                var only = WordParagraph(runs: [])
                only.hyperlinks = [part]
                return only.getText()
            }
            return (position: link.position ?? 0, text: lines.joined(separator: " "))
        }
        return (runs + links).sorted { $0.position < $1.position }.map(\.text).joined()
    }

    private func makeBreakRun() -> Run {
        makeRawRun(lineBreakRunXML)
    }

    private func makeRawRun(_ rawXML: String) -> Run {
        var run = Run(text: "")
        run.rawXML = rawXML
        return run
    }

    private mutating func appendText(
        _ text: String,
        into runs: inout [Run],
        properties: RunProperties
    ) {
        guard !mathTokensByPlaceholder.isEmpty else {
            runs.append(Run(text: text, properties: properties))
            return
        }
        var cursor = text.startIndex
        while cursor < text.endIndex {
            guard let match = nextInlineMathMatch(in: text, from: cursor) else {
                runs.append(Run(text: String(text[cursor...]), properties: properties))
                return
            }
            if cursor < match.range.lowerBound {
                runs.append(
                    Run(
                        text: String(text[cursor..<match.range.lowerBound]),
                        properties: properties
                    )
                )
            }
            runs.append(makeRawRun(inlineMathXML(match.token, verticalAlign: properties.verticalAlign)))
            markMathTokenConsumed(match.token)
            cursor = match.range.upperBound
        }
    }

    /// The base a raised or lowered formula hangs on; Word math has no
    /// superscript without one. A thin space (U+2009): a full space leaves a
    /// visible gap after the text before it, and LibreOffice draws an empty
    /// base as a box or, for zero-width text, does not raise the formula.
    private static let scriptBaseXML = "<m:e><m:r><m:t xml:space=\"preserve\">\u{2009}</m:t></m:r></m:e>"

    /// An inline formula, raised or lowered when it sits in `<sup>`/`<sub>`.
    /// Run formatting (`w:vertAlign`) does not move a formula, so it becomes
    /// the script of an otherwise blank base (macdoc#350).
    private func inlineMathXML(_ token: RenderedMarkdownMathToken, verticalAlign: VerticalAlign?) -> String {
        switch verticalAlign {
        case .superscript:
            return "<m:oMath><m:sSup>\(Self.scriptBaseXML)<m:sup>\(token.omml)</m:sup></m:sSup></m:oMath>"
        case .subscript:
            return "<m:oMath><m:sSub>\(Self.scriptBaseXML)<m:sub>\(token.omml)</m:sub></m:sSub></m:oMath>"
        default:
            return "<m:oMath>\(token.omml)</m:oMath>"
        }
    }

    private func nextInlineMathMatch(
        in text: String,
        from cursor: String.Index
    ) -> (range: Range<String.Index>, token: RenderedMarkdownMathToken)? {
        MarkdownInlineMathMatcher.nextMatch(
            in: text,
            from: cursor,
            tokensByPlaceholder: mathTokensByPlaceholder,
            searchPrefix: mathPlaceholderSearchPrefix,
            maximumPlaceholderLength: maximumMathPlaceholderLength
        )
    }

    private func displayToken(in children: [Markup]) -> RenderedMarkdownMathToken? {
        guard children.count == 1,
              let text = children[0] as? Text else {
            return nil
        }
        guard let token = mathTokensByPlaceholder[text.string], token.kind == .display else {
            return nil
        }
        return token
    }

    private func plainText(from markup: Markup) -> String {
        switch markup {
        case let text as Text:
            return text.string
        case let inlineCode as InlineCode:
            return inlineCode.code
        case let softBreak as SoftBreak:
            _ = softBreak
            return options.hardLineBreaks ? "\n" : " "
        case let lineBreak as LineBreak:
            _ = lineBreak
            return "\n"
        case let image as Image:
            return image.plainText
        case let inlineHTML as InlineHTML:
            return isHTMLLineBreak(inlineHTML.rawHTML) ? "\n" : stripHTML(from: inlineHTML.rawHTML)
        default:
            return markup.children.map(plainText).joined()
        }
    }

    private func applyCodeStyle(
        to paragraph: inout WordParagraph,
        quoteDepth: Int,
        extraIndentLevels: Int
    ) {
        // WordConverter (forward, word-to-md-swift) detects a code block by
        // `paragraph.properties.style` matching one of
        // ["code","source","listing","verbatim","preformatted"]
        // (`isCodeStyle`, WordConverter.swift). Without this the border/
        // shading below is purely cosmetic and the forward converter emits
        // a plain paragraph, silently dropping the fenced-code round-trip.
        // See PsychQuant/macdoc#155.
        paragraph.properties.style = "Code"
        paragraph.properties.spacing = Spacing(before: 0, after: 0)
        paragraph.properties.shading = CellShading.solid("F7F7F7")
        paragraph.properties.border = ParagraphBorder(
            left: ParagraphBorderStyle(type: .single, color: "D0D0D0", size: 6, space: 4)
        )
        applyQuoteStyle(to: &paragraph.properties, quoteDepth: quoteDepth, extraIndentLevels: extraIndentLevels)
    }

    private func applyQuoteStyle(
        to properties: inout ParagraphProperties,
        quoteDepth: Int,
        extraIndentLevels: Int
    ) {
        let totalIndent = max(0, quoteDepth * 720 + extraIndentLevels * 360)
        if totalIndent > 0 {
            properties.indentation = Indentation(left: totalIndent)
        }

        if quoteDepth > 0 {
            properties.border = ParagraphBorder(
                left: ParagraphBorderStyle(type: .single, color: "B0B0B0", size: 8, space: 4)
            )
            if properties.shading == nil {
                properties.shading = CellShading.solid("FAFAFA")
            }
        }
    }

    private func coalesceRuns(_ runs: [Run]) -> [Run] {
        var merged: [Run] = []
        for run in runs {
            guard let last = merged.last else {
                merged.append(run)
                continue
            }

            if canMerge(last, run) {
                var updated = merged.removeLast()
                updated.text += run.text
                merged.append(updated)
            } else {
                merged.append(run)
            }
        }
        return merged
    }

    private func canMerge(_ lhs: Run, _ rhs: Run) -> Bool {
        lhs.rawXML == nil
            && rhs.rawXML == nil
            && lhs.drawing == nil
            && rhs.drawing == nil
            && lhs.properties == rhs.properties
    }
}

private enum FrontmatterExtractor {
    struct Result {
        let metadata: [String: String]
        let body: String
        let bodyStartLine: Int
    }

    static func extract(from source: String) -> Result {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        guard normalized.hasPrefix("---\n") else {
            return Result(metadata: [:], body: normalized, bodyStartLine: 1)
        }

        let remainder = String(normalized.dropFirst(4))
        guard let closingRange = remainder.range(of: "\n---\n") else {
            return Result(metadata: [:], body: normalized, bodyStartLine: 1)
        }

        let rawMetadata = String(remainder[..<closingRange.lowerBound])
        let body = String(remainder[closingRange.upperBound...])

        var metadata: [String: String] = [:]
        for line in rawMetadata.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            guard let separator = trimmed.firstIndex(of: ":") else { continue }
            let key = String(trimmed[..<separator]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var value = String(trimmed[trimmed.index(after: separator)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
                value.removeFirst()
                value.removeLast()
            }
            if !key.isEmpty && !value.isEmpty {
                metadata[key] = value
            }
        }

        let consumedPrefix = "---\n" + remainder[..<closingRange.upperBound]
        let bodyStartLine = consumedPrefix.reduce(into: 1) { line, character in
            if character.isNewline {
                line += 1
            }
        }
        return Result(
            metadata: metadata,
            body: body,
            bodyStartLine: bodyStartLine
        )
    }
}
