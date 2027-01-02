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

    /// Beyond the spec examples: the measurement for the section on images and file size
    /// of docs/md-to-pdf-benchmark.md (#359). The sizes are printed, one line each that
    /// starts with IMAGE-PPI-SIZE, and only their order is a condition: a size depends on
    /// the encoders of the system. No clock is read, so any machine can measure them.
    ///
    /// The picture is the same on every machine: three gradients under noise of a fixed
    /// seed, three bits in each color, so that it is not stored in next to no bytes as a
    /// picture of one color is.
    @Test("a 4000 x 3000 pixel PNG gives a smaller PDF with a limit of 150 pixels per inch; both sizes are printed")
    func sizeWithLimit() throws {
        let directory = try TemporaryDirectory()
        let (width, height) = (4000, 3000)
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        var state: UInt32 = 0x2545_F491
        for y in 0..<height {
            let row = y * context.bytesPerRow
            for x in 0..<width {
                // Xorshift: the same numbers wherever the test runs.
                state ^= state << 13
                state ^= state >> 17
                state ^= state << 5
                let offset = row + x * 4
                pixels[offset] = UInt8(x * 248 / width) + UInt8(state & 7)
                pixels[offset + 1] = UInt8(y * 248 / height) + UInt8((state >> 8) & 7)
                pixels[offset + 2] = UInt8((x + y) * 248 / (width + height)) + UInt8((state >> 16) & 7)
                pixels[offset + 3] = 255
            }
        }
        let file = directory.url.appendingPathComponent("photo.png")
        let destination = try #require(
            CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        let source = try Data(contentsOf: file).count

        let whole = try stored("photo.png", in: directory, ppi: nil)
        #expect(whole.sizes.contains([width, height]), "\(whole.sizes)")
        // Shown 451.28 pt by 338.46 pt: 940 by 705 pixels at 150 per inch.
        let limited = try stored("photo.png", in: directory, ppi: 150)
        #expect(limited.sizes == [[940, 705]], "\(limited.sizes)")
        #expect(limited.hasJPEG)
        #expect(limited.output.data.count < whole.output.data.count)

        print("IMAGE-PPI-SIZE source PNG: \(width) x \(height) pixels, \(source) bytes")
        print("IMAGE-PPI-SIZE PDF without a limit: \(whole.output.data.count) bytes, image of \(width) x \(height) pixels")
        print("IMAGE-PPI-SIZE PDF with a limit of 150: \(limited.output.data.count) bytes, image of 940 x 705 pixels, JPEG")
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
