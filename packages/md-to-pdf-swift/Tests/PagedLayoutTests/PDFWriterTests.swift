import AppKit
import PDFKit
import Testing
import PagedLayout

@MainActor
struct PDFWriterTests {

    /// spec-example: paged-layout / twenty-three ideographs in PingFang TC
    @Test("common ideographs keep their code points in the PDF text layer")
    func ideographsKeepTheirCodePoints() throws {
        let font = try #require(NSFont(name: "PingFangTC-Regular", size: 14))
        let source = "一文用生力二人入八十大小山工心手日月木水火土金"
        let text = NSAttributedString(string: source, attributes: [.font: font])
        let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)

        let document = try #require(PDFDocument(data: try PDFWriter.data(for: layout)))
        #expect(document.pageCount == 1)
        let page = try #require(document.page(at: 0))

        let extracted = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(extracted == source)
        #expect(!extracted.unicodeScalars.contains { (0x2E80...0x2FDF).contains($0.value) })

        let mediaBox = page.bounds(for: .mediaBox)
        #expect(isNear(mediaBox.width, 595.2756, tolerance: 0.01))
        #expect(isNear(mediaBox.height, 841.8898, tolerance: 0.01))
    }

    /// spec-example: paged-layout / image of 400 by 300 pixels at 40 by 30 points
    @Test("an attachment image reaches the PDF with its own pixels, not resampled for a display")
    func imageKeepsItsPixels() throws {
        let context = try #require(CGContext(
            data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        let pixels = try #require(context.makeImage())

        // A bitmap representation, not `NSImage(cgImage:size:)`: the latter keeps a
        // snapshot that is resampled for the display once the original image is released.
        let representation = NSBitmapImageRep(cgImage: pixels)
        representation.size = NSSize(width: 40, height: 30)
        let image = NSImage(size: representation.size)
        image.addRepresentation(representation)
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: 0, width: 40, height: 30)
        let layout = TextKit1PagedLayout(text: NSAttributedString(attachment: attachment), pageSetup: Sample.smallPage)

        let sizes = imageSizes(inFirstPageOf: try PDFWriter.data(for: layout))
        #expect(sizes.count == 1)
        #expect(sizes.first?.width == 400)
        #expect(sizes.first?.height == 300)
    }

    /// Pixel sizes of the image objects among the resources of the first page of a PDF.
    private func imageSizes(inFirstPageOf data: Data) -> [(width: Int, height: Int)] {
        guard let provider = CGDataProvider(data: data as CFData),
              let page = CGPDFDocument(provider)?.page(at: 1),
              let dictionary = page.dictionary else { return [] }
        var resources: CGPDFDictionaryRef?
        var objects: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources,
              CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects else { return [] }

        var sizes: [(width: Int, height: Int)] = []
        CGPDFDictionaryApplyBlock(objects, { _, object, _ in
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream,
                  let info = CGPDFStreamGetDictionary(stream) else { return true }
            var subtype: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(info, "Subtype", &subtype), let subtype,
                  String(cString: subtype) == "Image" else { return true }
            var width: CGPDFInteger = 0
            var height: CGPDFInteger = 0
            CGPDFDictionaryGetInteger(info, "Width", &width)
            CGPDFDictionaryGetInteger(info, "Height", &height)
            sizes.append((Int(width), Int(height)))
            return true
        }, nil)
        return sizes
    }

    /// spec-example: paged-layout / one linked word
    @Test("a linked range becomes a link annotation over its characters")
    func linkedWordBecomesAnnotation() throws {
        let font = try #require(NSFont(name: "PingFangTC-Regular", size: 14))
        let text = NSMutableAttributedString(string: "見 官方網站 說明", attributes: [.font: font])
        let url = try #require(URL(string: "https://example.com/doc"))
        let linked = text.range(of: "官方網站")
        text.addAttribute(.link, value: url, range: NSRange(location: linked.lowerBound, length: linked.count))
        let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)

        let document = try #require(PDFDocument(data: try PDFWriter.data(for: layout)))
        let page = try #require(document.page(at: 0))
        let links = page.annotations.filter { $0.type == "Link" }
        #expect(links.count == 1)
        let link = try #require(links.first)
        let target = link.url ?? (link.action as? PDFActionURL)?.url
        #expect(target?.absoluteString == "https://example.com/doc")

        // Page space has its origin at the top-left corner; PDF space at the bottom-left.
        let position = try #require(layout.position(ofCharacterAt: linked.lowerBound))
        let paperHeight = layout.pageSetup.paperSize.height
        let inPDFSpace = CGRect(
            x: position.rect.minX, y: paperHeight - position.rect.maxY,
            width: position.rect.width, height: position.rect.height
        )
        #expect(link.bounds.intersects(inPDFSpace))
    }
}
