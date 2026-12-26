import AppKit
import CoreGraphics
import CoreText

// Drawing. Text is drawn line by line with CoreText at the positions TextKit computed:
// drawing glyphs through the layout manager stores CJK ideographs as Kangxi-radical
// compatibility characters in a PDF text layer, because CoreGraphics then has to look
// the character up from the glyph. A `CTLine` carries the string.
//
// Who draws what:
// - glyphs, foreground color and underline: the `CTLine`;
// - text-block backgrounds and borders: the layout manager;
// - paragraph decorations, background color, strikethrough and attachment images: this
//   file.
extension TextKit1PagedLayout {

    public func draw(page: Int, in context: CGContext) {
        guard pages.indices.contains(page) else { return }
        let glyphs = pages[page].glyphRange
        guard glyphs.length > 0 else { return }

        context.saveGState()
        defer { context.restoreGState() }

        // From the caller's space (origin bottom-left of the paper, y up) to container
        // space (origin top-left of the content area, y down).
        context.translateBy(x: 0, y: pageSetup.paperSize.height)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: pageSetup.margins.left, y: pageSetup.margins.top)

        drawDecorations(onPage: page, in: context)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        layoutManager.drawBackground(forGlyphRange: glyphs, at: .zero)
        NSGraphicsContext.restoreGraphicsState()

        for line in lines(onPage: page) {
            drawBackgrounds(of: line, in: context)
            for segment in line.segments {
                context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
                context.textPosition = CGPoint(x: segment.x, y: line.baseline)
                CTLineDraw(segment.ctLine, context)
            }
            drawTabUnderlines(of: line, in: context)
            drawStrikethroughs(of: line, in: context)
            drawAttachments(of: line, in: context)
        }
    }

    /// Paints the paragraph decorations of a page, under everything else: fills first,
    /// then bars.
    ///
    /// A decoration covers the line fragments of its paragraph. Pieces that touch (the
    /// lines of one paragraph, or paragraphs with the same fill or the same bar that
    /// follow each other) are joined before painting; painted one by one, fragments whose
    /// edges fall between pixels would leave hairlines.
    ///
    /// Beside a table the bars cover the rows, with their padding, borders and margins, and
    /// not the lines in the cells, which sit side by side. They are the bars of the first
    /// cell on the page, and the gap below them is that of the last one.
    private func drawDecorations(onPage page: Int, in context: CGContext) {
        struct Piece {
            let color: NSColor
            var rect: CGRect
        }
        /// Adds a piece, or extends the last piece of the same color, position and width
        /// when the new one starts where that one ends.
        func add(_ color: NSColor, x: CGFloat, width: CGFloat, top: CGFloat, bottom: CGFloat, to pieces: inout [Piece]) {
            guard width > 0, bottom > top else { return }
            let same = pieces.lastIndex { $0.color == color && $0.rect.minX == x && $0.rect.width == width }
            if let same, abs(pieces[same].rect.maxY - top) < 0.01 {
                pieces[same].rect.size.height = bottom - pieces[same].rect.minY
            } else {
                pieces.append(Piece(color: color, rect: CGRect(x: x, y: top, width: width, height: bottom - top)))
            }
        }

        var fills: [Piece] = []
        var bars: [Piece] = []
        let right = containerSize.width
        let lines = lines(onPage: page)
        var paintedTables: Set<ObjectIdentifier> = []
        for (index, line) in lines.enumerated() {
            let value = storage.attribute(
                PagedLayoutAttribute.paragraphDecoration, at: line.characterRange.location, effectiveRange: nil
            )
            guard let decoration = value as? ParagraphDecoration, !decoration.isEmpty else { continue }

            let top = line.fragmentRect.minY
            let bottom = line.fragmentRect.maxY
            // A gap comes out of the paragraph spacing, which TextKit adds to the last
            // line fragment of a paragraph that ends with a paragraph separator. The last
            // paragraph of a text that does not end with one has no spacing to take from.
            var spacing: CGFloat = 0
            if decoration.fillGapBelow > 0 || decoration.barsGapBelow > 0,
               Self.isParagraphEnding(string.character(at: NSMaxRange(line.characterRange) - 1)) {
                let style = storage.attribute(
                    .paragraphStyle, at: line.characterRange.location, effectiveRange: nil
                ) as? NSParagraphStyle
                spacing = style?.paragraphSpacing ?? 0
            }
            if let fill = decoration.fill {
                add(fill, x: decoration.fillLeft, width: right - decoration.fillLeft,
                    top: top, bottom: bottom - min(decoration.fillGapBelow, spacing), to: &fills)
            }
            guard !decoration.bars.isEmpty else { continue }
            var extent = (top: top, bottom: bottom - min(decoration.barsGapBelow, spacing))
            if let table = tableBlock(at: line.characterRange.location)?.table {
                guard paintedTables.insert(ObjectIdentifier(table)).inserted else { continue }
                extent = barExtent(of: table, in: lines[index...])
            }
            for bar in decoration.bars {
                add(bar.color, x: bar.x, width: bar.width, top: extent.top, bottom: extent.bottom, to: &bars)
            }
        }

        context.saveGState()
        for piece in fills + bars {
            context.setFillColor(piece.color.cgColor)
            context.fill(piece.rect)
        }
        context.restoreGState()
    }

    /// The top and the bottom of the bars beside a table: those of its rows among the lines
    /// of a page, less the gap the last cell asks for, which comes out of the margin of its
    /// row only.
    private func barExtent(of table: NSTextTable, in lines: ArraySlice<LaidOutLine>) -> (top: CGFloat, bottom: CGFloat) {
        var top = containerSize.height
        var bottom: CGFloat = 0
        var gap: CGFloat = 0
        for line in lines {
            let start = line.characterRange.location
            guard let cell = tableBlock(at: start), cell.table === table else { continue }
            let glyphs = layoutManager.glyphRange(forCharacterRange: line.characterRange, actualCharacterRange: nil)
            let bounds = layoutManager.boundsRect(for: cell, glyphRange: glyphs)
            top = min(top, bounds.minY)
            bottom = max(bottom, bounds.maxY)
            let decoration = storage.attribute(
                PagedLayoutAttribute.paragraphDecoration, at: start, effectiveRange: nil
            ) as? ParagraphDecoration
            gap = min(decoration?.barsGapBelow ?? 0, cell.width(for: .margin, edge: .maxY))
        }
        return (max(top, 0), min(bottom - gap, containerSize.height))
    }

    /// Whether a UTF-16 unit ends a paragraph (a line separator, U+2028, does not).
    static func isParagraphEnding(_ unit: unichar) -> Bool {
        unit == 0x0A || unit == 0x0D || unit == 0x2029
    }

    /// The background color of a range, under the pieces of the line its characters take,
    /// over the height of the line without the space between paragraphs. The color is read
    /// from `text`: it is not in `storage`, where the layout manager would paint it from
    /// its own positions, and CoreText once more, upside down in the flipped context.
    private func drawBackgrounds(of line: LaidOutLine, in context: CGContext) {
        guard line.drawnRange.length > 0 else { return }
        text.enumerateAttribute(.backgroundColor, in: line.drawnRange) { value, range, _ in
            guard let color = value as? NSColor else { return }
            context.saveGState()
            context.setFillColor(color.cgColor)
            for piece in line.pieces(of: range) {
                context.fill(CGRect(
                    x: piece.lowerBound, y: line.usedRect.minY,
                    width: piece.upperBound - piece.lowerBound, height: line.usedRect.height
                ))
            }
            context.restoreGState()
        }
    }

    /// The underline of the tabs CoreText does not draw (`LaidOutLine.tabsOutsideSegments`),
    /// where the font puts it.
    private func drawTabUnderlines(of line: LaidOutLine, in context: CGContext) {
        for tabs in line.tabsOutsideSegments {
            storage.enumerateAttribute(.underlineStyle, in: tabs) { value, range, _ in
                guard let style = (value as? NSNumber)?.intValue, style != 0 else { return }
                self.drawRules(over: range, of: line, thickness: { $0.underlineThickness }, in: context) {
                    line.baseline - $0.underlinePosition
                }
            }
        }
    }

    /// CoreText has no strikethrough attribute: one line across each struck run, at half
    /// the x-height of the run's font, in the run's foreground color.
    private func drawStrikethroughs(of line: LaidOutLine, in context: CGContext) {
        guard line.drawnRange.length > 0 else { return }
        storage.enumerateAttribute(.strikethroughStyle, in: line.drawnRange) { value, range, _ in
            guard let style = (value as? NSNumber)?.intValue, style != 0 else { return }
            self.drawRules(over: range, of: line, thickness: { max($0.underlineThickness, 0.5) }, in: context) {
                line.baseline - $0.xHeight / 2
            }
        }
    }

    /// Strokes a horizontal line across every piece of a range of a line, for each run of
    /// equal attributes at the height and with the thickness its font gives, in its
    /// foreground color.
    private func drawRules(
        over range: NSRange, of line: LaidOutLine, thickness: (NSFont) -> CGFloat, in context: CGContext,
        y: (NSFont) -> CGFloat
    ) {
        storage.enumerateAttributes(in: range) { attributes, run, _ in
            let font = (attributes[.font] as? NSFont) ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
            let color = (attributes[.foregroundColor] as? NSColor) ?? .black
            context.saveGState()
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(thickness(font))
            for piece in line.pieces(of: run) {
                context.move(to: CGPoint(x: piece.lowerBound, y: y(font)))
                context.addLine(to: CGPoint(x: piece.upperBound, y: y(font)))
            }
            context.strokePath()
            context.restoreGState()
        }
    }

    /// Draws the image of each attachment of a line in the rectangle TextKit reserved.
    private func drawAttachments(of line: LaidOutLine, in context: CGContext) {
        guard line.drawnRange.length > 0 else { return }
        storage.enumerateAttribute(.attachment, in: line.drawnRange) { value, range, _ in
            guard let attachment = value as? NSTextAttachment,
                  let image = Self.image(of: attachment) else { return }
            for index in range.location..<NSMaxRange(range) {
                let size = self.attachmentSize(atCharacter: index)
                guard size.width > 0, size.height > 0 else { continue }
                let x = line.extent(of: NSRange(location: index, length: 1)).lowerBound
                // The attachment sits on the baseline, shifted by the y of its bounds
                // (positive is upward in text coordinates).
                let bottom = line.baseline - attachment.bounds.origin.y
                context.saveGState()
                context.translateBy(x: x, y: bottom)
                context.scaleBy(x: 1, y: -1)
                let orientation = (self.storage.attribute(
                    PagedLayoutAttribute.imageOrientation, at: index, effectiveRange: nil
                ) as? NSNumber)?.intValue ?? 1
                if let upright = Self.uprightTransforms[orientation] {
                    context.scaleBy(x: size.width, y: size.height)
                    context.concatenate(upright)
                    context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                } else {
                    context.draw(image, in: CGRect(origin: .zero, size: size))
                }
                context.restoreGState()
            }
        }
    }

    /// For each orientation but 1 (upright), the map of the unit square that puts a stored
    /// image the right way up, y upward.
    private static let uprightTransforms: [Int: CGAffineTransform] = [
        2: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 1, ty: 0),
        3: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1, ty: 1),
        4: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 1),
        5: CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: 1, ty: 1),
        6: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1),
        7: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0),
        8: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1, ty: 0),
    ]

    /// The pixels of an attachment's image.
    ///
    /// A bitmap representation is asked for its own image: that is the decoded picture,
    /// at its own resolution, and a JPEG drawn from it is stored in a PDF as it is.
    /// Asking the `NSImage` instead can return a copy resampled for the main display.
    /// An image without a bitmap representation is drawn through `NSImage`, at whatever
    /// resolution that gives.
    private static func image(of attachment: NSTextAttachment) -> CGImage? {
        let image = attachment.image
            ?? attachment.fileWrapper?.regularFileContents.flatMap { NSImage(data: $0) }
        guard let image else { return nil }
        let bitmaps = image.representations.compactMap { $0 as? NSBitmapImageRep }
        let largest = bitmaps.max { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh }
        return largest?.cgImage ?? image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}
