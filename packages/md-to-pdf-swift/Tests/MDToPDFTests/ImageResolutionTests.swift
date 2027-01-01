import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
import MDToPDF

@MainActor
struct ImageResolutionTests {
    /// The image objects of the first page after converting one image, and whether the
    /// PDF holds JPEG data.
    private func stored(
        _ name: String, in directory: TemporaryDirectory, ppi: Int?
    ) throws -> (sizes: [[Int]], hasJPEG: Bool, output: MarkdownPDFConverter.Output) {
        var converter = MarkdownPDFConverter()
        converter.maximumImagePPI = ppi
        let output = try converter.convert(markdown: "![圖](\(name))\n", baseDirectory: directory.url)
        #expect(output.warnings.isEmpty, "\(output.warnings)")
        return (
            imageSizes(inFirstPageOf: output.data).map { [$0.width, $0.height] },
            output.data.range(of: Data("/DCTDecode".utf8)) != nil,
            output
        )
    }

    /// spec-example: md-to-pdf-conversion / limit of the pixels per inch
    @Test("a limit scales larger images down, stores opaque ones as JPEG and leaves the rest alone")
    func limit() throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "opaque.png", width: 2000, height: 1000)
        try directory.writePNG(
            named: "clear.png", width: 2000, height: 1000, color: CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5)
        )
        try directory.writePNG(named: "small.png", width: 100, height: 50)

        // Shown 451.28 pt wide: 940 pixels at 150 per inch.
        let opaque = try stored("opaque.png", in: directory, ppi: 150)
        #expect(opaque.sizes == [[940, 470]])
        #expect(opaque.hasJPEG)

        let clear = try stored("clear.png", in: directory, ppi: 150)
        #expect(clear.sizes.contains([940, 470]), "\(clear.sizes)")
        #expect(!clear.sizes.contains([2000, 1000]))
        #expect(!clear.hasJPEG)

        // 72 pixels per inch are fewer than the limit.
        let small = try stored("small.png", in: directory, ppi: 150)
        #expect(small.sizes.contains([100, 50]), "\(small.sizes)")
        #expect(!small.hasJPEG)

        // Without a limit nothing changes, nor with one whose number of pixels no Int holds.
        for ppi in [nil, Int.max] {
            let whole = try stored("opaque.png", in: directory, ppi: ppi)
            #expect(whole.sizes.contains([2000, 1000]), "\(whole.sizes)")
            #expect(!whole.hasJPEG)
        }
    }

    /// In Display P3 the color has the values (72, 126, 198), which are another color in
    /// sRGB, so that file shows that a scaled image still states its color space.
    @Test("the picture stays the same picture: its size on the page and its color", arguments: [false, true])
    func appearance(displayP3: Bool) throws {
        let directory = try TemporaryDirectory()
        let expected = [51, 128, 204]
        try directory.writePNG(
            named: "blue.png", width: 2000, height: 1000,
            color: CGColor(srgbRed: 51.0 / 255, green: 128.0 / 255, blue: 204.0 / 255, alpha: 1),
            space: displayP3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB
        )
        // Rounding to 8 bits in two color spaces and in the JPEG: a few values.
        func isExpected(_ color: [Int]) -> Bool {
            zip(color, expected).allSatisfy { abs($0 - $1) <= 6 }
        }

        var limited = MarkdownStyler()
        limited.maximumImagePPI = 150
        let plain = try #require(MarkdownStyler().style("![圖](blue.png)\n", baseDirectory: directory.url).text.firstAttachment)
        let attachment = try #require(limited.style("![圖](blue.png)\n", baseDirectory: directory.url).text.firstAttachment)
        #expect(attachment.bounds == plain.bounds)
        let image = try #require((attachment.image?.representations.first as? NSBitmapImageRep)?.cgImage)
        #expect(image.width == 940 && image.height == 470)
        let scaled = sRGBPixel(x: 470, y: 235, ofBitmap: image.width, by: image.height) {
            $0.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        #expect(isExpected(scaled), "the scaled image: \(scaled)")

        // What a reader of the PDF sees, with the limit and without it. The image covers the
        // page from 72 pt to 523 pt across and from 72 pt to 297 pt down.
        for ppi in [nil, 150] {
            let output = try stored("blue.png", in: directory, ppi: ppi)
            #expect(output.hasJPEG == (ppi != nil))
            let provider = try #require(CGDataProvider(data: output.output.data as CFData))
            let page = try #require(CGPDFDocument(provider)?.page(at: 1))
            let color = sRGBPixel(x: 297, y: 185, ofBitmap: 596, by: 842) { $0.drawPDFPage(page) }
            #expect(isExpected(color), "ppi \(ppi.map(String.init) ?? "none"): \(color)")
        }
    }

    @Test("a JPEG below the limit is stored with its own data, one above it is scaled as it is turned")
    func jpegSources() throws {
        let directory = try TemporaryDirectory()
        /// A JPEG of one color that states an orientation.
        func writeJPEG(named name: String, width: Int, height: Int, orientation: Int) throws -> Data {
            let png = try directory.writePNG(named: "source.png", width: width, height: height)
            let source = try #require(CGImageSourceCreateWithURL(png as CFURL, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let data = NSMutableData()
            let destination = try #require(
                CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
            )
            CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
            #expect(CGImageDestinationFinalize(destination))
            try (data as Data).write(to: directory.url.appendingPathComponent(name))
            return data as Data
        }

        let original = try writeJPEG(named: "small.jpg", width: 200, height: 100, orientation: 1)
        let small = try stored("small.jpg", in: directory, ppi: 150)
        #expect(small.sizes == [[200, 100]])
        // The last bytes of the file: compressed pixels and the end marker.
        #expect(small.output.data.range(of: original.suffix(64)) != nil)

        // Turned by 90 degrees: 1000 pixels wide upright, shown 348.9 pt by 697.9 pt.
        _ = try writeJPEG(named: "turned.jpg", width: 2000, height: 1000, orientation: 6)
        let turned = try stored("turned.jpg", in: directory, ppi: 72)
        #expect(turned.sizes == [[698, 349]])
    }
}
