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

    @Test("the picture stays the same picture: its size on the page and its color")
    func appearance() throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(
            named: "red.png", width: 2000, height: 1000, color: CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        )
        var limited = MarkdownStyler()
        limited.maximumImagePPI = 150
        let plain = try #require(MarkdownStyler().style("![圖](red.png)\n", baseDirectory: directory.url).text.firstAttachment)
        let attachment = try #require(limited.style("![圖](red.png)\n", baseDirectory: directory.url).text.firstAttachment)
        #expect(attachment.bounds == plain.bounds)
        let bitmap = try #require(attachment.image?.representations.first as? NSBitmapImageRep)
        #expect(bitmap.pixelsWide == 940)
        let color = try #require(bitmap.colorAt(x: 470, y: 235)?.usingColorSpace(.sRGB))
        #expect(color.redComponent > 0.97)
        #expect(color.greenComponent < 0.03)
        #expect(color.blueComponent < 0.03)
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
