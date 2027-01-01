import AppKit
import CoreGraphics
import Foundation

public enum PDFWriterError: Error, Equatable {
    /// CoreGraphics could not create a PDF context for the given paper size.
    case cannotCreateContext
}

/// Writes a layout as a PDF: one page per layout page, each drawn only through
/// `PagedLayout.draw(page:in:)`.
public enum PDFWriter {

    public static func data(for layout: any PagedLayout) throws -> Data {
        let output = NSMutableData()
        let paper = layout.pageSetup.paperSize
        var mediaBox = CGRect(origin: .zero, size: paper)
        guard paper.width > 0, paper.height > 0,
              let consumer = CGDataConsumer(data: output as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw PDFWriterError.cannotCreateContext
        }
        for page in 0..<layout.pageCount {
            context.beginPDFPage(nil)
            layout.draw(page: page, in: context)
            addLinkAnnotations(forPage: page, of: layout, to: context)
            context.endPDFPage()
        }
        context.closePDF()
        return output as Data
    }

    /// Registers the URL of every linked range of a page: on each line, one rectangle for
    /// each stretch of characters that touch.
    ///
    /// Annotations exist only in PDF contexts, which is why they are written here and
    /// not by `draw(page:in:)`.
    private static func addLinkAnnotations(forPage page: Int, of layout: any PagedLayout, to context: CGContext) {
        guard let range = layout.characterRange(onPage: page), !range.isEmpty else { return }
        let paperHeight = layout.pageSetup.paperSize.height
        let pageRange = NSRange(location: range.lowerBound, length: range.count)
        layout.text.enumerateAttribute(.link, in: pageRange) { value, linked, _ in
            guard let url = (value as? URL) ?? (value as? String).flatMap({ URL(string: $0) }) else { return }

            // The rectangles of the characters, by line. In a line of mixed direction the
            // characters of a range can lie in several places, and what is between them
            // is not part of the link.
            var lines: [(top: CGFloat, height: CGFloat, ranges: [ClosedRange<CGFloat>])] = []
            for index in linked.location..<NSMaxRange(linked) {
                guard let position = layout.position(ofCharacterAt: index),
                      position.page == page, position.rect.width > 0 else { continue }
                let rect = position.rect
                let range = rect.minX...rect.maxX
                if let last = lines.last, abs(last.top - rect.minY) < 0.01 {
                    lines[lines.count - 1].ranges.append(range)
                } else {
                    lines.append((rect.minY, rect.height, [range]))
                }
            }
            let lineRects = lines.flatMap { line in
                ClosedRange.joiningTouching(line.ranges).map { piece in
                    CGRect(x: piece.lowerBound, y: line.top, width: piece.upperBound - piece.lowerBound, height: line.height)
                }
            }
            for rect in lineRects {
                // Page space has its origin at the top-left corner, PDF space at the
                // bottom-left.
                let inPDFSpace = CGRect(x: rect.minX, y: paperHeight - rect.maxY, width: rect.width, height: rect.height)
                context.setURL(url as CFURL, for: inPDFSpace)
            }
        }
    }
}
