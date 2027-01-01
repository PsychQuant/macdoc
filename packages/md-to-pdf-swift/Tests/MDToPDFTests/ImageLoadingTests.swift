import AppKit
import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers
import MDToPDF
import PagedLayout

/// Which images are decoded, how often, which way up they are, and what the PDF stores.
@MainActor
struct ImageLoadingTests {
    private let styler = MarkdownStyler()

    private func attachments(of text: NSAttributedString) -> [NSTextAttachment] {
        var result: [NSTextAttachment] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let attachment = value as? NSTextAttachment { result.append(attachment) }
        }
        return result
    }

    private func storedImage(of attachment: NSTextAttachment) -> CGImage? {
        attachment.image?.representations.lazy.compactMap { $0 as? NSBitmapImageRep }.first?.cgImage
    }

    // MARK: Number of pixels

    /// spec-example: md-to-pdf-conversion / limit of the number of pixels
    @Test("an image of more pixels than the limit is not decoded")
    func pixelLimit() throws {
        let directory = try TemporaryDirectory()
        let picture = try directory.writePNG(named: "p.png", width: 100, height: 50)
        #expect(styler.maximumImagePixels == 134_217_728)
        var limited = styler
        limited.maximumImagePixels = 5000
        let within = limited.style("![圖](p.png)\n", baseDirectory: directory.url)
        #expect(within.warnings.isEmpty && within.text.firstAttachment != nil)
        limited.maximumImagePixels = 4999
        let beyond = limited.style("![圖](p.png)\n", baseDirectory: directory.url)
        #expect(beyond.warnings == [.imageUnreadable(path: picture.standardizedFileURL.path)] && beyond.text.firstAttachment == nil)

        // The header of a PNG states 20000 x 20000 pixels.
        var data = try Data(contentsOf: picture)
        data.replaceSubrange(16..<24, with: [0, 0, 0x4E, 0x20, 0, 0, 0x4E, 0x20])
        data.replaceSubrange(29..<33, with: Self.checksum(of: data[12..<29]))
        let huge = directory.url.appendingPathComponent("huge.png")
        try data.write(to: huge)
        let styled = styler.style("![大圖](huge.png)\n", baseDirectory: directory.url)
        #expect(styled.text.string.contains("大圖"))
        #expect(styled.text.firstAttachment == nil)
        #expect(styled.warnings == [.imageUnreadable(path: huge.standardizedFileURL.path)])
    }

    /// The CRC-32 of a PNG chunk, big-endian.
    private static func checksum(of bytes: Data) -> [UInt8] {
        var crc: UInt32 = .max
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        crc = ~crc
        return [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: crc >> UInt32($0)) }
    }

    /// spec-example: md-to-pdf-conversion / one file referred to three times
    @Test("a file is decoded once per document; a failed one is still reported every time")
    func decodedOnce() throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "wide.png", width: 2000, height: 1000)
        let source = "![甲](wide.png)\n\n> ![乙](./wide.png)\n\n- 項目\n\n  ![丙](wide.png)\n"
        let found = attachments(of: styler.style(source, baseDirectory: directory.url).text)
        #expect(found.count == 3)
        let images = found.compactMap(storedImage)
        #expect(images.count == 3 && images.allSatisfy { $0 === images[0] })
        #expect(Set(found.map(\.bounds.width)).count == 3, "\(found.map(\.bounds))")
        let output = try MarkdownPDFConverter().convert(markdown: source, baseDirectory: directory.url)
        #expect(imageSizes(inFirstPageOf: output.data).count == 1)

        // Other names of the same file: a symbolic link and a hard link.
        let file = directory.url.appendingPathComponent("wide.png")
        try FileManager.default.createSymbolicLink(
            atPath: directory.url.appendingPathComponent("link.png").path, withDestinationPath: "wide.png"
        )
        try FileManager.default.linkItem(at: file, to: directory.url.appendingPathComponent("second.png"))
        try directory.writePNG(named: "other.png", width: 2000, height: 1000)
        for ppi in [nil, 150] {
            var named = styler
            named.maximumImagePPI = ppi
            let source = "![甲](wide.png)\n\n![乙](link.png)\n\n![丙](second.png)\n\n![丁](other.png)\n"
            let images = attachments(of: named.style(source, baseDirectory: directory.url).text).compactMap(storedImage)
            #expect(images.count == 4)
            #expect(images.prefix(3).allSatisfy { $0 === images[0] } && images.last !== images.first)
        }

        try Data("not an image".utf8).write(to: directory.url.appendingPathComponent("broken.png"))
        let broken = styler.style("![甲](broken.png) ![乙](broken.png)\n", baseDirectory: directory.url)
        #expect(broken.warnings.count == 2)
        #expect(broken.text.string.contains("甲") && broken.text.string.contains("乙"))
    }

    // MARK: Orientation

    /// An 80 x 40 pixel image whose quarters are, from the bottom left counterclockwise,
    /// red, green, yellow and blue.
    private func quarters() -> CGImage {
        let context = CGContext(
            data: nil, width: 80, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        for (x, y, color) in [(0, 0, [1, 0, 0]), (40, 0, [0, 1, 0]), (40, 20, [1, 1, 0]), (0, 20, [0, 0, 1])] {
            context.setFillColor(CGColor(srgbRed: CGFloat(color[0]), green: CGFloat(color[1]), blue: CGFloat(color[2]), alpha: 1))
            context.fill(CGRect(x: x, y: y, width: 40, height: 20))
        }
        return context.makeImage()!
    }

    private func write(_ image: CGImage, to url: URL, type: UTType, _ properties: [CFString: Any]) throws {
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
    }

    /// The color, rounded to full or no intensity, at the middle of each quarter of an
    /// area of a bitmap: top left, top right, bottom left, bottom right.
    private func corners(_ map: (bytes: [UInt8], width: Int, height: Int), in area: CGRect) -> [[Bool]] {
        [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)].map { x, y in
            let column = Int(area.minX + area.width * x), row = Int(area.minY + area.height * y)
            return (0..<3).map { map.bytes[(row * map.width + column) * 4 + $0] > 127 }
        }
    }

    /// spec-example: md-to-pdf-conversion / eight orientations
    @Test("an image is upright, whatever orientation its file states", arguments: 1...8)
    func orientation(value: Int) throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appendingPathComponent("o.png")
        try write(quarters(), to: url, type: .png, [kCGImagePropertyOrientation: value])

        // What the system itself makes of the file.
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let expected = try #require(CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary))
        var bytes = [UInt8](repeating: 0, count: expected.width * expected.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress, width: expected.width, height: expected.height, bitsPerComponent: 8,
                bytesPerRow: expected.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )!.draw(expected, in: CGRect(x: 0, y: 0, width: expected.width, height: expected.height))
        }
        #expect(expected.width == (value < 5 ? 80 : 40))

        let text = styler.style("![圖](o.png)\n", baseDirectory: directory.url).text
        let size = try #require(text.firstAttachment).bounds.size
        #expect(size == (value < 5 ? CGSize(width: 80, height: 40) : CGSize(width: 40, height: 80)))
        let layout = TextKit1PagedLayout(text: text, pageSetup: .a4)
        let place = try #require(extent(ofPage: 0, of: layout) { $0 != 255 || $1 != 255 || $2 != 255 })
        #expect(isNear(place.width, size.width, tolerance: 1) && isNear(place.height, size.height, tolerance: 1))
        let area = place.applying(CGAffineTransform(scaleX: 2, y: 2))
        #expect(
            corners(bitmap(ofPage: 0, of: layout), in: area) == corners(
                (bytes, expected.width, expected.height), in: CGRect(x: 0, y: 0, width: expected.width, height: expected.height)
            )
        )
    }

    /// spec-example: md-to-pdf-conversion / turned images
    @Test("the size of a turned image is that of the upright one, and its file is stored as it is")
    func turnedImages() throws {
        let directory = try TemporaryDirectory()
        let context = try #require(CGContext(
            data: nil, width: 2000, height: 1000, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let wide = try #require(context.makeImage())
        try write(wide, to: directory.url.appendingPathComponent("wide.png"), type: .png, [kCGImagePropertyOrientation: 6])
        let scaled = try #require(styler.style("![圖](wide.png)\n", baseDirectory: directory.url).text.firstAttachment).bounds
        #expect(isNear(scaled.width, 348.9449) && isNear(scaled.height, 697.8898), "\(scaled)")

        try write(quarters(), to: directory.url.appendingPathComponent("dpi.jpg"), type: .jpeg, [
            kCGImagePropertyOrientation: 6, kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 72,
        ])
        let square = try #require(styler.style("![圖](dpi.jpg)\n", baseDirectory: directory.url).text.firstAttachment).bounds
        #expect(isNear(square.width, 40) && isNear(square.height, 40), "\(square)")

        let output = try MarkdownPDFConverter().convert(markdown: "![圖](dpi.jpg)\n", baseDirectory: directory.url)
        let sizes = imageSizes(inFirstPageOf: output.data)
        #expect(sizes.count == 1 && sizes.first?.width == 80 && sizes.first?.height == 40)
        #expect(output.data.range(of: Data("/DCTDecode".utf8)) != nil)
    }
}
