import Foundation
import PagedLayout

public enum MarkdownPDFError: Error, Equatable, LocalizedError {
    /// The input file is not valid UTF-8.
    case notUTF8(path: String)
    /// The elements are nested deeper than `limit` levels (`MarkdownNesting.limit`).
    case nestingTooDeep(limit: Int)

    public var errorDescription: String? {
        switch self {
        case .notUTF8(let path):
            return "無法以 UTF-8 讀取檔案: \(path)"
        case .nestingTooDeep(let limit):
            return "Markdown 的巢狀超過 \(limit) 層（清單每一層算兩層），無法轉換"
        }
    }
}

/// Markdown → PDF: the one adapter between a caller and the layout engine.
///
/// It chains `MarkdownStyler`, `TextKit1PagedLayout` and `PDFWriter`, and prints
/// nothing: what could not be shown comes back as warnings for the caller to report.
public struct MarkdownPDFConverter {
    public struct Output {
        public let data: Data
        public let warnings: [ConversionWarning]
    }

    public var theme: Theme
    public var pageSetup: PageSetup
    /// Which local images are embedded (see `MarkdownStyler.imageScope`).
    public var imageScope = ImageScope.anywhere
    /// The most pixels per inch an image keeps (see `MarkdownStyler.maximumImagePPI`).
    public var maximumImagePPI: Int?

    public init(theme: Theme = .default, pageSetup: PageSetup = .a4) {
        self.theme = theme
        self.pageSetup = pageSetup
    }

    /// Converts a Markdown file. Relative image paths are resolved against the
    /// directory of the file.
    public func convert(input: URL) throws -> Output {
        let bytes = try Data(contentsOf: input)
        guard var markdown = String(data: bytes, encoding: .utf8) else {
            throw MarkdownPDFError.notUTF8(path: input.path)
        }
        if markdown.hasPrefix("\u{FEFF}") {
            markdown.removeFirst()
        }
        return try convert(markdown: markdown, baseDirectory: input.deletingLastPathComponent())
    }

    /// Converts Markdown text. Relative image paths are resolved against
    /// `baseDirectory`, or against the current directory when it is nil.
    public func convert(markdown: String, baseDirectory: URL? = nil) throws -> Output {
        guard !MarkdownNesting.exceedsLimit(markdown) else {
            throw MarkdownPDFError.nestingTooDeep(limit: MarkdownNesting.limit)
        }
        var styler = MarkdownStyler(theme: theme, pageSetup: pageSetup)
        styler.imageScope = imageScope
        styler.maximumImagePPI = maximumImagePPI
        let styled = styler.style(markdown, baseDirectory: baseDirectory)
        let layout = TextKit1PagedLayout(text: styled.text, pageSetup: pageSetup)
        let data = try PDFWriter.data(for: layout)
        let overflows = layout.overflowPages.map { ConversionWarning.pageOverflow(page: $0) }
        return Output(data: data, warnings: styled.warnings + overflows)
    }
}
