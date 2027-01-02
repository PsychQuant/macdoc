import AppKit
import CoreText
import Markdown
import PagedLayout

/// The result of styling a Markdown document.
public struct StyledMarkdown {
    /// Styled text that uses only the attributes the paged layout engine supports.
    public let text: NSAttributedString
    public let sourceMap: SourceMap
    public let warnings: [ConversionWarning]
}

/// Which image files a document may show. An image written into its destination (`data:`)
/// is no file: it is shown in either scope.
public enum ImageScope: Sendable {
    /// Any file the destination names.
    case anywhere
    /// Only files in the base directory or below it, with symbolic links followed.
    case sourceDirectory
}

/// Turns GitHub Flavored Markdown into styled text for the paged layout engine.
///
/// The page setup is needed for one thing: an image is scaled down to its content size.
public struct MarkdownStyler {
    public var theme: Theme
    public var pageSetup: PageSetup
    /// The most pixels an image may have, in a file or written into its destination; one
    /// with more is unreadable. The default is 2 to the power of 27, which take 512 MB at
    /// four bytes per pixel. A file of a few kilobytes can state many more.
    public var maximumImagePixels = 134_217_728
    /// Which image files the document may show. A file outside the scope is not opened.
    public var imageScope = ImageScope.anywhere
    /// The most pixels per inch an image keeps at the size it is shown; one with more is
    /// scaled down to it, and stored as a JPEG when it has no transparency. Nil keeps the
    /// pixels of every file. A number below 1 counts as 1.
    public var maximumImagePPI: Int?

    public init(theme: Theme = .default, pageSetup: PageSetup = .a4) {
        self.theme = theme
        self.pageSetup = pageSetup
    }

    /// Styles a Markdown document. Relative image paths are resolved against
    /// `baseDirectory`, or against the current directory when it is nil.
    public func style(_ markdown: String, baseDirectory: URL? = nil) -> StyledMarkdown {
        // The smart punctuation of cmark would turn `--help` into `–help` and straight quotes
        // into curly ones, and GitHub does not do it.
        let document = Document(parsing: markdown, options: [.disableSmartOpts])
        var builder = StyledTextBuilder(
            theme: theme,
            contentSize: pageSetup.contentSize,
            baseDirectory: baseDirectory,
            maximumImagePixels: maximumImagePixels,
            imageScope: imageScope,
            maximumImagePPI: maximumImagePPI,
            source: SourceLines(markdown)
        )
        builder.visit(document)
        return StyledMarkdown(
            text: builder.output,
            sourceMap: SourceMap(segments: builder.segments),
            warnings: builder.warnings
        )
    }
}

/// The Markdown source as lines of UTF-8 bytes, addressed the way swift-markdown
/// addresses it: lines and columns counted from 1, columns in bytes. A line ends where
/// cmark ends it: at a line feed, at a carriage return, or at the two together.
struct SourceLines {
    private let lines: [[UInt8]]

    init(_ source: String) {
        var lines: [[UInt8]] = []
        var line: [UInt8] = []
        var followsCarriageReturn = false
        for byte in source.utf8 {
            switch byte {
            case UInt8(ascii: "\n") where followsCarriageReturn:
                // The second half of a line end that is counted already.
                followsCarriageReturn = false
            case UInt8(ascii: "\n"), UInt8(ascii: "\r"):
                lines.append(line)
                line = []
                followsCarriageReturn = byte == UInt8(ascii: "\r")
            default:
                line.append(byte)
                followsCarriageReturn = false
            }
        }
        lines.append(line)
        self.lines = lines
    }

    /// Bytes of one line from `column` up to, not including, `endColumn`; all of the
    /// rest of the line when `endColumn` is nil.
    private func bytes(line: Int, from column: Int, to endColumn: Int? = nil) -> ArraySlice<UInt8>? {
        guard lines.indices.contains(line - 1) else { return nil }
        let bytes = lines[line - 1]
        let lower = column - 1
        let upper = (endColumn ?? bytes.count + 1) - 1
        guard lower >= 0, lower <= upper, upper <= bytes.count else { return nil }
        return bytes[lower..<upper]
    }

    /// Where the characters of a text node come from: each from its own column when the
    /// source bytes of the node equal its text, all from the start of the node otherwise
    /// (escapes and entities make the two differ).
    func origin(ofText text: String, range: SourceRange?) -> SourceMap.Origin? {
        guard let range else { return nil }
        let start = range.lowerBound
        let end = range.upperBound
        if start.line == end.line,
           let source = bytes(line: start.line, from: start.column, to: end.column),
           source.elementsEqual(text.utf8) {
            return .exact(line: start.line, column: start.column, utf8Offsets: SourceMap.utf8Offsets(of: text))
        }
        return .fixed(SourcePosition(line: start.line, column: start.column))
    }

    /// Whether a code block that starts at `location` opens with a fence, in which case
    /// its first line of code is on the next source line.
    ///
    /// An indented block can start with the characters of a fence too, but then they are
    /// its first line of code. A fenced block can only repeat its opening line as its
    /// first line of code when that line names a language: a line of nothing but the fence
    /// would close the block. An indented block has no language.
    func isFenced(_ block: CodeBlock, at location: SourceLocation) -> Bool {
        guard let rest = bytes(line: location.line, from: location.column),
              rest.starts(with: Array("```".utf8)) || rest.starts(with: Array("~~~".utf8)) else { return false }
        if block.language != nil { return true }
        return !block.code.utf8.prefix { $0 != UInt8(ascii: "\n") }.elementsEqual(rest)
    }
}

private extension Markup {
    /// Whether nothing else is in the paragraph this element is in, not counting the link
    /// or the emphasis around it. The marker of a list item is not part of the paragraph.
    var isAloneInItsBlock: Bool {
        guard let parent, parent.childCount == 1 else { return false }
        return parent is Paragraph || (parent is InlineMarkup && parent.isAloneInItsBlock)
    }
}

/// Walks the swift-markdown tree and appends styled text.
private struct StyledTextBuilder: MarkupWalker {
    typealias Attributes = [NSAttributedString.Key: Any]

    let theme: Theme
    let contentSize: CGSize
    let baseDirectory: URL?
    let maximumImagePixels: Int
    let imageScope: ImageScope
    let maximumImagePPI: Int?
    let source: SourceLines

    private(set) var output = NSMutableAttributedString()
    private(set) var segments: [SourceMap.Segment] = []
    private(set) var warnings: [ConversionWarning] = []
    /// The images of this document by the name of the file, and the decoded ones by the file
    /// itself, so that a file is read and decoded once however often, and under however many
    /// names, it is referred to.
    private var loadedImages: [URL: Result<ImageLoader.LoadedImage, ImageLoader.LoadFailure>] = [:]
    private var decodedImages: [ImageLoader.FileIdentity: ImageLoader.LoadedImage] = [:]
    /// The images that data destinations hold, by the whole destination, so that one that
    /// is repeated is decoded once.
    private var dataImages: [String: Swift.Result<ImageLoader.LoadedImage, ImageLoader.LoadFailure>] = [:]

    /// The images scaled down for `maximumImagePPI`, by image and number of pixels.
    private var scaledImages: [ScaledImageKey: CGImage] = [:]

    private struct ScaledImageKey: Hashable {
        /// One of `loadedImages` or `dataImages`, which hold on to it: no other image gets
        /// its identifier.
        let image: ObjectIdentifier
        let width: Int
        let height: Int
    }

    /// Attributes of the text being emitted.
    private var attributes: Attributes
    /// The font of the current block before strong and emphasis are applied.
    private var blockFont: NSFont
    private var strongDepth = 0
    private var emphasisDepth = 0
    /// The room a line has inside the table cell being emitted, when the cell is at the
    /// top of a page; nil outside a table.
    private var cellSize: CGSize?
    /// The bars of the block quotes around the current paragraph, outermost first.
    private var bars: [ParagraphDecoration.Bar] = []
    /// Left edge of the text of the current list level.
    private var indent: CGFloat = 0
    /// The marker of a list item whose first paragraph has not been emitted yet.
    private var pendingMarker: (text: String, indent: CGFloat)?
    /// Whether the paragraph being emitted starts with the marker of its list item.
    private var startsWithMarker = false
    /// One entry per open list: the next number of an ordered list, nil for an unordered one.
    private var listCounters: [Int?] = []

    // Fixed sRGB colors, not system colors: a system color changes with the appearance
    // of the machine that runs the conversion, and the output is paper.
    private static let textColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    private static let quoteColor = NSColor(srgbRed: 0.35, green: 0.35, blue: 0.35, alpha: 1)
    private static let ruleColor = NSColor(srgbRed: 0.6, green: 0.6, blue: 0.6, alpha: 1)
    private static let codeBackground = NSColor(srgbRed: 0.94, green: 0.94, blue: 0.94, alpha: 1)
    private static let headerBackground = NSColor(srgbRed: 0.9, green: 0.9, blue: 0.9, alpha: 1)

    private static let quoteBarWidth: CGFloat = 3
    private static let quotePadding: CGFloat = 10
    private static let codePadding: CGFloat = 6
    private static let cellPadding: CGFloat = 4
    private static let cellBorder: CGFloat = 0.5

    init(
        theme: Theme, contentSize: CGSize, baseDirectory: URL?, maximumImagePixels: Int, imageScope: ImageScope,
        maximumImagePPI: Int?, source: SourceLines
    ) {
        self.theme = theme
        self.contentSize = contentSize
        self.baseDirectory = baseDirectory
        self.maximumImagePixels = maximumImagePixels
        self.imageScope = imageScope
        self.maximumImagePPI = maximumImagePPI
        self.source = source
        blockFont = theme.bodyFont()
        attributes = [.font: blockFont, .foregroundColor: Self.textColor]
    }

    // MARK: - Emitting

    private mutating func with(_ extra: Attributes, _ body: (inout StyledTextBuilder) -> Void) {
        let saved = attributes
        attributes.merge(extra) { _, new in new }
        body(&self)
        attributes = saved
    }

    /// Appends text with the current attributes. `origin` says where in the source the
    /// characters come from; nil marks them as generated.
    private mutating func emit(_ string: String, origin: SourceMap.Origin? = nil, extra: Attributes = [:]) {
        guard !string.isEmpty else { return }
        let start = output.length
        output.append(NSAttributedString(string: string, attributes: attributes.merging(extra) { _, new in new }))
        if let origin {
            segments.append(SourceMap.Segment(range: start..<output.length, origin: origin))
        }
    }

    private func fixedOrigin(_ range: SourceRange?) -> SourceMap.Origin? {
        range.map { .fixed(SourcePosition(line: $0.lowerBound.line, column: $0.lowerBound.column)) }
    }

    private var currentFont: NSFont {
        (attributes[.font] as? NSFont) ?? blockFont
    }

    private func paragraphStyle(
        spacing: CGFloat? = nil,
        alignment: NSTextAlignment = .natural,
        extraBlocks: [NSTextBlock] = [],
        usesIndent: Bool = true
    ) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = spacing ?? (listCounters.isEmpty ? theme.paragraphSpacing : 2)
        style.alignment = alignment
        if usesIndent {
            style.firstLineHeadIndent = pendingMarker?.indent ?? indent
            style.headIndent = indent
        }
        style.textBlocks = extraBlocks
        return style
    }

    /// Emits the marker of the current list item in front of its first paragraph.
    private mutating func emitPendingMarker() {
        guard let marker = pendingMarker else { return }
        pendingMarker = nil
        startsWithMarker = true
        emit(marker.text, extra: [.font: theme.bodyFont(), .foregroundColor: Self.textColor])
    }

    /// Emits a pending marker on a line of its own, for an item that does not start
    /// with a paragraph (an empty item, or one that starts with a code block or a list).
    private mutating func flushPendingMarker() {
        guard pendingMarker != nil else { return }
        let style = paragraphStyle()
        with([.paragraphStyle: style]) { builder in
            builder.emitPendingMarker()
            builder.emit("\n")
        }
        startsWithMarker = false
    }

    // MARK: - Blocks

    /// A text block as wide as the content area.
    ///
    /// TextKit lays a plain text block out, and draws its background and borders, only
    /// when the block states a width; without one the block is silently ignored (a
    /// table cell block gets its width from its table).
    private static func fullWidthBlock() -> NSTextBlock {
        let block = NSTextBlock()
        block.setValue(100, type: .percentageValueType, for: .width)
        return block
    }

    mutating func visitParagraph(_ paragraph: Paragraph) {
        let style = paragraphStyle()
        with([.paragraphStyle: style]) { builder in
            builder.emitPendingMarker()
            builder.descendInto(paragraph)
            builder.emit("\n")
        }
        startsWithMarker = false
    }

    mutating func visitHeading(_ heading: Heading) {
        let style = paragraphStyle(spacing: theme.paragraphSpacing)
        style.paragraphSpacingBefore = theme.paragraphSpacing
        let savedFont = blockFont
        blockFont = theme.headingFont(level: heading.level)
        // The engine keeps a marked paragraph on the same page as the start of what
        // follows it, so a heading never ends a page.
        with([.font: blockFont, .paragraphStyle: style, PagedLayoutAttribute.keepWithNext: true]) { builder in
            builder.emitPendingMarker()
            builder.descendInto(heading)
            builder.emit("\n")
        }
        startsWithMarker = false
        blockFont = savedFont
    }

    // A block quote and a code block are ordinary paragraphs, and the layout engine paints
    // the bar and the background behind their lines (`ParagraphDecoration`). They are not
    // text blocks: TextKit 1 does not break a text block of several paragraphs across
    // pages. It moves such a block to the next page as a whole, and when the block is
    // taller than a page its lines are lost.

    mutating func visitBlockQuote(_ blockQuote: BlockQuote) {
        flushPendingMarker()
        let savedIndent = indent
        let isOutermost = bars.isEmpty
        bars.append(ParagraphDecoration.Bar(x: indent, width: Self.quoteBarWidth, color: Self.ruleColor))
        indent += Self.quoteBarWidth + Self.quotePadding
        let decoration = ParagraphDecoration(bars: bars)
        with([.foregroundColor: Self.quoteColor, PagedLayoutAttribute.paragraphDecoration: decoration]) { builder in
            builder.descendInto(blockQuote)
        }
        bars.removeLast()
        indent = savedIndent
        if isOutermost { endBarsAtLastParagraph() }
    }

    /// Ends the bars of a quote at the bottom of its last paragraph, not below the
    /// paragraph spacing that follows it.
    private mutating func endBarsAtLastParagraph() {
        guard output.length > 0 else { return }
        let output = self.output
        let last = output.mutableString.paragraphRange(for: NSRange(location: output.length - 1, length: 0))
        let key = PagedLayoutAttribute.paragraphDecoration
        guard var decoration = output.attribute(key, at: last.location, effectiveRange: nil) as? ParagraphDecoration,
              !decoration.bars.isEmpty else { return }
        let style = output.attribute(.paragraphStyle, at: last.location, effectiveRange: nil) as? NSParagraphStyle
        if let cell = style?.textBlocks.lazy.compactMap({ $0 as? NSTextTableBlock }).first {
            // What follows a table is kept away by the margin of its last row.
            decoration.barsGapBelow = cell.width(for: .margin, edge: .maxY)
        } else {
            // Beside a filled paragraph (a code block) the bars end where the fill ends.
            decoration.barsGapBelow = decoration.fill == nil ? (style?.paragraphSpacing ?? 0) : decoration.fillGapBelow
        }
        output.addAttribute(key, value: decoration, range: last)
    }

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) {
        flushPendingMarker()
        var lines = codeBlock.code.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        if lines.isEmpty { lines = [""] }
        // A fenced block starts on the fence line; its code starts on the next line.
        let firstLine = codeBlock.range.map { range in
            range.lowerBound.line + (source.isFenced(codeBlock, at: range.lowerBound) ? 1 : 0)
        }

        // One paragraph per line of code. The padding above the first line and below the
        // last one is paragraph spacing, which the fill covers; the distance to what
        // follows the block is the part of the last line's spacing the fill leaves out.
        let padding = Self.codePadding
        let left = indent
        let gap = theme.paragraphSpacing
        func attributes(first: Bool, last: Bool) -> Attributes {
            let style = NSMutableParagraphStyle()
            style.firstLineHeadIndent = left + padding
            style.headIndent = left + padding
            style.tailIndent = -padding
            style.paragraphSpacingBefore = first ? padding : 0
            style.paragraphSpacing = last ? padding + gap : 0
            let decoration = ParagraphDecoration(
                fill: Self.codeBackground, fillLeft: left, fillGapBelow: last ? gap : 0, bars: bars
            )
            return [.font: theme.codeFont(), .paragraphStyle: style, PagedLayoutAttribute.paragraphDecoration: decoration]
        }
        let middle = attributes(first: false, last: false)
        for (offset, line) in lines.enumerated() {
            let first = offset == 0
            let last = offset == lines.count - 1
            with(first || last ? attributes(first: first, last: last) : middle) { builder in
                builder.emit(line, origin: firstLine.map { .fixed(SourcePosition(line: $0 + offset, column: 1)) })
                builder.emit("\n")
            }
        }
    }

    mutating func visitHTMLBlock(_ html: HTMLBlock) {
        flushPendingMarker()
        // Raw HTML is shown literally, not interpreted.
        var lines = html.rawHTML.components(separatedBy: "\n")
        while lines.last == "" { lines.removeLast() }
        let style = paragraphStyle()
        let origin = fixedOrigin(html.range)
        with([.font: theme.codeFont(), .paragraphStyle: style]) { builder in
            for line in lines {
                builder.emit(line, origin: origin)
                builder.emit("\n")
            }
        }
    }

    mutating func visitThematicBreak(_ thematicBreak: ThematicBreak) {
        flushPendingMarker()
        // A nearly empty paragraph in a block whose only border is at the bottom. The
        // block holds one paragraph, which TextKit places like a line.
        let block = Self.fullWidthBlock()
        block.setWidth(0.5, type: .absoluteValueType, for: .border, edge: .maxY)
        block.setBorderColor(Self.ruleColor, for: .maxY)
        block.setWidth(theme.paragraphSpacing, type: .absoluteValueType, for: .margin, edge: .maxY)
        let style = paragraphStyle(spacing: 0, extraBlocks: [block])
        emit("\n", extra: [.font: NSFont.systemFont(ofSize: 4), .paragraphStyle: style])
    }

    mutating func visitUnorderedList(_ list: UnorderedList) {
        flushPendingMarker()
        listCounters.append(nil)
        descendInto(list)
        endList()
    }

    mutating func visitOrderedList(_ list: OrderedList) {
        flushPendingMarker()
        listCounters.append(Int(list.startIndex))
        descendInto(list)
        endList()
    }

    /// Closes the innermost list. Items are set closer together than paragraphs, so the
    /// paragraph that ends an outermost list gets the normal paragraph spacing back;
    /// without it the list would touch whatever follows.
    private mutating func endList() {
        listCounters.removeLast()
        guard listCounters.isEmpty, output.length > 0 else { return }
        let output = self.output
        let spacing = theme.paragraphSpacing
        let lastParagraph = output.mutableString.paragraphRange(
            for: NSRange(location: output.length - 1, length: 0)
        )
        output.enumerateAttribute(.paragraphStyle, in: lastParagraph) { value, range, _ in
            guard let style = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle,
                  // The margin of a table or a rule is that spacing already.
                  style.textBlocks.isEmpty else { return }
            style.paragraphSpacing = max(style.paragraphSpacing, spacing)
            output.addAttribute(.paragraphStyle, value: style, range: range)
        }
        // A quote that ended inside the list measured its bars against the old spacing.
        if bars.isEmpty { endBarsAtLastParagraph() }
    }

    mutating func visitListItem(_ item: ListItem) {
        var marker = "•"
        var isOrdered = false
        if let counter = listCounters.last, let number = counter {
            isOrdered = true
            marker = "\(number)."
            listCounters[listCounters.count - 1] = number + 1
        }
        if let checkbox = item.checkbox {
            // The box takes the place of a bullet, but stands beside a number: an ordered
            // list is numbered so that its items can be referred to.
            let box = checkbox == .checked ? "☑" : "☐"
            marker = isOrdered ? "\(marker) \(box)" : box
        }
        let text = marker + " "
        let width = ceil(NSAttributedString(string: text, attributes: [.font: theme.bodyFont()]).size().width)

        // The marker hangs to the left of the item's text.
        let savedIndent = indent
        pendingMarker = (text, indent)
        indent += width
        descendInto(item)
        flushPendingMarker()
        indent = savedIndent
    }

    mutating func visitTable(_ table: Markdown.Table) {
        flushPendingMarker()
        let textTable = NSTextTable()
        let columns = max(table.maxColumnCount, 1)
        textTable.numberOfColumns = columns
        textTable.setContentWidth(100, type: .percentageValueType)
        // Many nested quotes can indent further than the page is wide; a table keeps half of
        // the width.
        let tableIndent = min(indent, contentSize.width / 2)
        if tableIndent > 0 {
            // The width stays that of the content area less this margin.
            textTable.setWidth(tableIndent, type: .absoluteValueType, for: .margin, edge: .minX)
        }

        let alignments = table.columnAlignments
        let bodyRows = Array(table.body.rows)
        var rows: [[Markdown.Table.Cell]] = [Array(table.head.cells)]
        rows.append(contentsOf: bodyRows.map { Array($0.cells) })

        for (rowIndex, cells) in rows.enumerated() {
            for column in 0..<columns {
                let block = NSTextTableBlock(
                    table: textTable, startingRow: rowIndex, rowSpan: 1,
                    startingColumn: column, columnSpan: 1
                )
                block.setWidth(Self.cellBorder, type: .absoluteValueType, for: .border)
                block.setBorderColor(Self.ruleColor)
                block.setWidth(Self.cellPadding, type: .absoluteValueType, for: .padding)
                let marginBelow = rowIndex == rows.count - 1 ? theme.paragraphSpacing : 0
                if marginBelow > 0 {
                    block.setWidth(marginBelow, type: .absoluteValueType, for: .margin, edge: .maxY)
                }
                if rowIndex == 0 {
                    block.backgroundColor = Self.headerBackground
                }

                let alignment: NSTextAlignment
                switch column < alignments.count ? alignments[column] : nil {
                case .center: alignment = .center
                case .right: alignment = .right
                default: alignment = .left
                }
                let style = paragraphStyle(spacing: 0, alignment: alignment, extraBlocks: [block], usesIndent: false)

                let savedFont = blockFont
                if rowIndex == 0 {
                    blockFont = Self.heavier(theme.bodyFont())
                }
                // Only the bars of the quotes around the table: the engine paints them over
                // the whole height of its rows.
                let decoration = ParagraphDecoration(bars: bars)
                // Columns share the width right of the indent equally; a cell loses its
                // padding and its borders on every side, the last row the margin below the
                // table too.
                // The layout moves a row that does not fit below the rows above it to the
                // next page, so the height is that of a page.
                // TextKit gives a border whole points.
                let frame = 2 * (Self.cellPadding + Self.cellBorder.rounded(.up))
                cellSize = CGSize(
                    width: (contentSize.width - tableIndent) / CGFloat(columns) - frame,
                    height: contentSize.height - frame - marginBelow
                )
                with([.font: blockFont, .paragraphStyle: style, PagedLayoutAttribute.paragraphDecoration: decoration]) { builder in
                    if column < cells.count {
                        builder.descendInto(cells[column])
                    }
                    builder.emit("\n")
                }
                cellSize = nil
                blockFont = savedFont
            }
        }
    }

    // MARK: - Inlines

    mutating func visitText(_ text: Markdown.Text) {
        emit(text.string, origin: source.origin(ofText: text.string, range: text.range))
    }

    mutating func visitSoftBreak(_ softBreak: SoftBreak) {
        emit(" ")
    }

    mutating func visitLineBreak(_ lineBreak: LineBreak) {
        emit("\u{2028}")
    }

    /// A font with the strong and the emphasis around the current text applied, in that
    /// order, so that nesting them either way gives the same font.
    private func emphasized(_ font: NSFont) -> NSFont {
        var font = font
        if strongDepth > 0 { font = Self.heavier(font) }
        if emphasisDepth > 0 { font = Self.slanted(font) }
        return font
    }

    mutating func visitStrong(_ strong: Strong) {
        strongDepth += 1
        with([.font: emphasized(blockFont)]) { builder in
            builder.descendInto(strong)
        }
        strongDepth -= 1
    }

    mutating func visitEmphasis(_ emphasis: Emphasis) {
        emphasisDepth += 1
        with([.font: emphasized(blockFont)]) { builder in
            builder.descendInto(emphasis)
        }
        emphasisDepth -= 1
    }

    mutating func visitStrikethrough(_ strikethrough: Strikethrough) {
        with([.strikethroughStyle: NSUnderlineStyle.single.rawValue]) { builder in
            builder.descendInto(strikethrough)
        }
    }

    /// The code font, scaled with the surrounding text (a heading has larger code).
    private var inlineCodeFont: NSFont {
        theme.codeFont(size: currentFont.pointSize * theme.codeSize / max(theme.bodySize, 1))
    }

    /// The inline code font with the strong and the emphasis around it applied, for the
    /// characters that come from the body font too.
    private var emphasizedCodeFont: NSFont {
        let plain = inlineCodeFont
        guard strongDepth > 0 || emphasisDepth > 0 else { return plain }
        return Theme.font(
            emphasized(theme.plainCodeFont(size: plain.pointSize)), fallingBackTo: emphasized(theme.bodyFont())
        )
    }

    mutating func visitInlineCode(_ inlineCode: InlineCode) {
        emit(
            inlineCode.code,
            origin: fixedOrigin(inlineCode.range),
            extra: [.font: emphasizedCodeFont, .backgroundColor: Self.codeBackground]
        )
    }

    mutating func visitInlineHTML(_ inlineHTML: InlineHTML) {
        // Raw HTML is shown literally, not interpreted.
        emit(inlineHTML.rawHTML, origin: fixedOrigin(inlineHTML.range), extra: [.font: inlineCodeFont])
    }

    /// The schemes a link of the PDF may have. Opening any other one, such as file or
    /// javascript, can start something on the reader's machine; a destination without a
    /// scheme is kept.
    private static let linkSchemes: Set<String> = ["http", "https", "mailto"]

    /// A destination as a warning names it: a whole document can stand in one.
    private static func excerpt(of destination: String) -> String {
        let scalars = destination.unicodeScalars
        guard let end = scalars.index(scalars.startIndex, offsetBy: 200, limitedBy: scalars.endIndex),
              end < scalars.endIndex else { return destination }
        return String(scalars[..<end]) + "…"
    }

    mutating func visitLink(_ link: Markdown.Link) {
        let destination = link.destination ?? ""
        guard let url = Self.url(from: destination),
              url.scheme.map({ Self.linkSchemes.contains($0.lowercased()) }) ?? true else {
            // Text that looks like a link but leads nowhere would mislead. An empty
            // destination loses nothing, so it is not reported.
            if !destination.isEmpty { warnings.append(.linkNotWritten(url: Self.excerpt(of: destination))) }
            descendInto(link)
            return
        }
        with([.foregroundColor: theme.linkColor, .link: url]) { builder in
            builder.descendInto(link)
        }
    }

    mutating func visitImage(_ image: Markdown.Image) {
        let destination = image.source ?? ""
        let alternative = image.plainText
        let replacement = alternative.isEmpty ? destination : alternative

        switch ImageLoader.resolve(destination, baseDirectory: baseDirectory) {
        case nil:
            // An empty destination names no file.
            warnings.append(.imageNotFound(path: ""))
            emit(replacement)
        case .network(let url):
            warnings.append(.networkImageNotFetched(url: url))
            emit(replacement)
        case .data(let kind):
            // The image is in the Markdown source itself: no file is opened for it, so the
            // scope of the files has nothing to refuse. Its data is named nowhere.
            switch load(dataDestination: destination) {
            case .success(let loaded):
                place(loaded, of: image)
            case .failure:
                warnings.append(.imageUnreadable(path: kind))
                emit(alternative.isEmpty ? kind : alternative)
            }
        case .file(let fileURL):
            // Before looking for the file: the warning does not say whether it exists.
            if imageScope == .sourceDirectory,
               !ImageLoader.isInside(fileURL, directory: baseDirectory ?? ImageLoader.currentDirectory) {
                warnings.append(.imageOutsideDirectory(path: fileURL.path))
                emit(replacement)
                return
            }
            let loaded: ImageLoader.LoadedImage
            switch load(fileURL) {
            case .success(let image):
                loaded = image
            case .failure(.notFound):
                warnings.append(.imageNotFound(path: fileURL.path))
                emit(replacement)
                return
            case .failure(.unreadable):
                warnings.append(.imageUnreadable(path: fileURL.path))
                emit(replacement)
                return
            }
            place(loaded, of: image)
        }
    }

    /// Appends a decoded image, from a file or from a data destination, as an attachment.
    private mutating func place(_ loaded: ImageLoader.LoadedImage, of image: Markdown.Image) {
        // Scaled down, never up, until it fits both ways into what is left for its
        // line: the content area less the indent of a list item or a block quote, or
        // the inside of a table cell.
        var room = cellSize ?? CGSize(width: contentSize.width - indent, height: contentSize.height)
        if startsWithMarker || cellSize != nil || !image.isAloneInItsBlock {
            // An image stands on the baseline: what hangs below it is part of the line.
            // Inline code on the line can hang lower than the text around it, and
            // TextKit counts whole points.
            room.height -= [currentFont, inlineCodeFont].map { $0.leading + max(-$0.descender, 0).rounded(.up) }.max()!
        }
        let scale = min(1, max(room.width, 1) / loaded.size.width, max(room.height, 1) / loaded.size.height)
        let size = CGSize(width: loaded.size.width * scale, height: loaded.size.height * scale)
        // The image goes in as a bitmap representation, which keeps the decoded image
        // itself. `NSImage(cgImage:size:)` keeps a snapshot instead: once the original
        // is released, what it hands back is a copy resampled for the main display of
        // the machine (twice the point size, 16 bits per channel, on the machine this
        // was measured on), and that copy would be what the PDF stores.
        let representation = NSBitmapImageRep(cgImage: pixels(of: loaded, shownAt: size))
        representation.size = size
        let picture = NSImage(size: size)
        picture.addRepresentation(representation)
        let attachment = NSTextAttachment()
        attachment.image = picture
        attachment.bounds = CGRect(origin: .zero, size: size)
        let piece = NSMutableAttributedString(attachment: attachment)
        piece.addAttributes(attributes, range: NSRange(location: 0, length: piece.length))
        if loaded.orientation != .up {
            piece.addAttribute(
                PagedLayoutAttribute.imageOrientation, value: NSNumber(value: loaded.orientation.rawValue),
                range: NSRange(location: 0, length: piece.length)
            )
        }
        output.append(piece)
    }

    /// The image of a data destination, decoded the first time the document has that
    /// destination. It is kept until the document is styled, like the image of a file.
    private mutating func load(
        dataDestination destination: String
    ) -> Swift.Result<ImageLoader.LoadedImage, ImageLoader.LoadFailure> {
        if let known = dataImages[destination] { return known }
        let result = ImageLoader.load(dataDestination: destination, maximumPixels: maximumImagePixels)
        dataImages[destination] = result
        return result
    }

    /// The image of a file, read and decoded the first time the document refers to the file.
    private mutating func load(_ file: URL) -> Swift.Result<ImageLoader.LoadedImage, ImageLoader.LoadFailure> {
        if let known = loadedImages[file] { return known }
        let identity = ImageLoader.FileIdentity(of: file)
        let result: Swift.Result<ImageLoader.LoadedImage, ImageLoader.LoadFailure>
        if let identity, let decoded = decodedImages[identity] {
            result = .success(decoded)
        } else {
            result = ImageLoader.load(file, maximumPixels: maximumImagePixels)
        }
        loadedImages[file] = result
        // A failure is known by name only: the extension is a hint for the decoder, and the
        // file may be decodable under another name.
        if let identity, case .success(let image) = result { decodedImages[identity] = image }
        return result
    }

    /// The pixels to store for an image shown at a size: those of the file, or fewer when
    /// there is a limit and the image has more per inch.
    private mutating func pixels(of loaded: ImageLoader.LoadedImage, shownAt size: CGSize) -> CGImage {
        guard let maximumImagePPI else { return loaded.image }
        // The file stores the image before it is turned.
        let stored = loaded.orientation.swapsSides ? CGSize(width: size.height, height: size.width) : size
        func limited(_ pixels: Int, _ points: CGFloat) -> Int {
            // The smaller one is taken first: a huge limit gives a number that no Int holds.
            max(1, Int(min(CGFloat(pixels), (points / 72 * CGFloat(max(maximumImagePPI, 1))).rounded())))
        }
        let key = ScaledImageKey(
            image: ObjectIdentifier(loaded.image),
            width: limited(loaded.image.width, stored.width), height: limited(loaded.image.height, stored.height)
        )
        guard key.width < loaded.image.width || key.height < loaded.image.height else { return loaded.image }
        if let known = scaledImages[key] { return known }
        let scaled = ImageLoader.scaled(loaded.image, width: key.width, height: key.height) ?? loaded.image
        scaledImages[key] = scaled
        return scaled
    }

    // MARK: - Fonts and links

    private static func weight(of font: NSFont) -> CGFloat {
        let traits = CTFontCopyTraits(font as CTFont) as NSDictionary
        return (traits[kCTFontWeightTrait] as? NSNumber).map { CGFloat(truncating: $0) } ?? 0
    }

    /// A heavier face of the same family, or the font itself when the family has none.
    static func heavier(_ font: NSFont) -> NSFont {
        let manager = NSFontManager.shared
        let base = weight(of: font)
        let bold = manager.convert(font, toHaveTrait: .boldFontMask)
        if weight(of: bold) > base { return bold }
        var candidate = font
        for _ in 0..<4 {
            candidate = manager.convertWeight(true, of: candidate)
            if weight(of: candidate) > base { return candidate }
        }
        return font
    }

    /// The italic face of the family; when the family has none (CJK fonts), the same
    /// font sheared by 12 degrees. CoreText ignores the obliqueness attribute, so the
    /// slant has to be part of the font.
    static func slanted(_ font: NSFont) -> NSFont {
        let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        if italic.fontDescriptor.symbolicTraits.contains(.italic) { return italic }
        var shear = CGAffineTransform(a: 1, b: 0, c: tan(12 * .pi / 180), d: 1, tx: 0, ty: 0)
        return CTFontCreateCopyWithAttributes(font as CTFont, font.pointSize, &shear, nil) as NSFont
    }

    private static func url(from destination: String) -> URL? {
        if let url = URL(string: destination) { return url }
        return destination
            .addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed)
            .flatMap { URL(string: $0) }
    }
}
