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
// - background color, text-block backgrounds and borders: the layout manager;
// - paragraph decorations, strikethrough and attachment images: this file.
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
            context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            context.textPosition = line.origin
            CTLineDraw(line.ctLine, context)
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
        let string = storage.string as NSString
        for line in lines(onPage: page) {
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
            for bar in decoration.bars {
                add(bar.color, x: bar.x, width: bar.width,
                    top: top, bottom: bottom - min(decoration.barsGapBelow, spacing), to: &bars)
            }
        }

        context.saveGState()
        for piece in fills + bars {
            context.setFillColor(piece.color.cgColor)
            context.fill(piece.rect)
        }
        context.restoreGState()
    }

    /// Whether a UTF-16 unit ends a paragraph (a line separator, U+2028, does not).
    private static func isParagraphEnding(_ unit: unichar) -> Bool {
        unit == 0x0A || unit == 0x0D || unit == 0x2029
    }

    /// Offset of a character of the text from the origin of its line.
    private func offset(ofCharacter index: Int, in line: Line) -> CGFloat {
        let local = min(max(index - line.characterRange.location, 0), line.drawnLength)
        return CTLineGetOffsetForStringIndex(line.ctLine, local, nil)
    }

    /// CoreText has no strikethrough attribute: one line across each struck run, at half
    /// the x-height of the run's font, in the run's foreground color.
    private func drawStrikethroughs(of line: Line, in context: CGContext) {
        let drawn = NSRange(location: line.characterRange.location, length: line.drawnLength)
        guard drawn.length > 0 else { return }
        storage.enumerateAttribute(.strikethroughStyle, in: drawn) { value, range, _ in
            guard let style = (value as? NSNumber)?.intValue, style != 0 else { return }
            self.storage.enumerateAttributes(in: range) { attributes, run, _ in
                let font = (attributes[.font] as? NSFont) ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
                let color = (attributes[.foregroundColor] as? NSColor) ?? .black
                let start = self.offset(ofCharacter: run.location, in: line)
                let end = self.offset(ofCharacter: NSMaxRange(run), in: line)
                let y = line.origin.y - font.xHeight / 2
                context.saveGState()
                context.setStrokeColor(color.cgColor)
                context.setLineWidth(max(font.underlineThickness, 0.5))
                context.move(to: CGPoint(x: line.origin.x + min(start, end), y: y))
                context.addLine(to: CGPoint(x: line.origin.x + max(start, end), y: y))
                context.strokePath()
                context.restoreGState()
            }
        }
    }

    /// Draws the image of each attachment of a line in the rectangle TextKit reserved.
    private func drawAttachments(of line: Line, in context: CGContext) {
        let drawn = NSRange(location: line.characterRange.location, length: line.drawnLength)
        guard drawn.length > 0 else { return }
        storage.enumerateAttribute(.attachment, in: drawn) { value, range, _ in
            guard let attachment = value as? NSTextAttachment,
                  let image = Self.image(of: attachment) else { return }
            for index in range.location..<NSMaxRange(range) {
                let size = self.attachmentSize(atCharacter: index)
                guard size.width > 0, size.height > 0 else { continue }
                let x = line.origin.x + self.offset(ofCharacter: index, in: line)
                // The attachment sits on the baseline, shifted by the y of its bounds
                // (positive is upward in text coordinates).
                let bottom = line.origin.y - attachment.bounds.origin.y
                context.saveGState()
                context.translateBy(x: x, y: bottom)
                context.scaleBy(x: 1, y: -1)
                context.draw(image, in: CGRect(origin: .zero, size: size))
                context.restoreGState()
            }
        }
    }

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
