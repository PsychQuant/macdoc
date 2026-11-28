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

    /// Registers the URL of every linked range of a page, one rectangle per line.
    ///
    /// Annotations exist only in PDF contexts, which is why they are written here and
    /// not by `draw(page:in:)`.
    private static func addLinkAnnotations(forPage page: Int, of layout: any PagedLayout, to context: CGContext) {
        guard let range = layout.characterRange(onPage: page), !range.isEmpty else { return }
        let paperHeight = layout.pageSetup.paperSize.height
        let pageRange = NSRange(location: range.lowerBound, length: range.count)
        layout.text.enumerateAttribute(.link, in: pageRange) { value, linked, _ in
            guard let url = (value as? URL) ?? (value as? String).flatMap({ URL(string: $0) }) else { return }

            var lineRects: [CGRect] = []
            for index in linked.location..<NSMaxRange(linked) {
                guard let position = layout.position(ofCharacterAt: index),
                      position.page == page, position.rect.width > 0 else { continue }
                if let last = lineRects.last, abs(last.minY - position.rect.minY) < 0.01 {
                    lineRects[lineRects.count - 1] = last.union(position.rect)
                } else {
                    lineRects.append(position.rect)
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
