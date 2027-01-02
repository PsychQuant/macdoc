import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import MDToPDF

/// Images written into their destination (`data:`): which ones are embedded, what stands
/// for the others, and that the limits of an image file count for them too (#369). Every
/// image is made in memory.
@MainActor
struct DataImageTests {
    private let styler = MarkdownStyler()

    /// An image of one color (grey when none is given), with an alpha channel that is full
    /// everywhere, like the files of `TemporaryDirectory.writePNG`.
    private func plain(width: Int, height: Int, color: CGColor = CGColor(gray: 0.5, alpha: 1)) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage())
    }

    /// The bytes of a PNG file of an image.
    private func pngData(of image: CGImage, _ properties: [CFString: Any] = [:]) throws -> Data {
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// Every byte as a percent sign and two hexadecimal digits.
    private func percentEncoded(_ data: Data) -> String {
        var result = ""
        for byte in data {
            result += byte < 16 ? "%0" : "%"
            result += String(byte, radix: 16, uppercase: true)
        }
        return result
    }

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

    // MARK: Embedded

    /// spec-example: md-to-pdf-conversion / bitmap written into the destination
    @Test("a bitmap written into the destination is embedded, as base64 and as percent-encoded bytes")
    func embedded() throws {
        let picture = try pngData(of: plain(width: 100, height: 50))
        let base64 = picture.base64EncodedString()
        // Every PNG file starts with the same eight bytes, so its base64 starts with an i.
        #expect(base64.hasPrefix("iVBORw0KGgo"))
        let sources = [
            "![圖](data:image/png;base64,\(base64))\n",
            "![圖](DATA:image/png;BASE64,\(base64))\n",
            "![圖](data:;base64,\(base64))\n",
            "![圖][p]\n\n[p]: <data:image/png;base64,\(base64)>\n",
            "![圖](data:image/png;base64,%69\(base64.dropFirst()))\n",
            "![圖](data:image/png,\(percentEncoded(picture)))\n",
        ]
        for (number, source) in sources.enumerated() {
            let styled = styler.style(source)
            #expect(styled.warnings.isEmpty, "source \(number): \(styled.warnings)")
            #expect(attachments(of: styled.text).count == 1, "source \(number)")
            #expect(styled.text.firstAttachment?.bounds.size == CGSize(width: 100, height: 50), "source \(number)")
            // Neither the alternative text nor any part of the destination is laid out.
            #expect(!styled.text.string.contains("圖") && !styled.text.string.contains("data"), "source \(number)")
        }

        let output = try MarkdownPDFConverter().convert(markdown: sources[0])
        #expect(output.warnings.isEmpty, "\(output.warnings)")
        #expect(imageSizes(inFirstPageOf: output.data).contains { $0.width == 100 && $0.height == 50 })
    }

    // MARK: Not embedded

    /// spec-example: md-to-pdf-conversion / data that is no bitmap
    @Test("data that is no bitmap is replaced by text, and the warning names its kind without the data")
    func notEmbedded() throws {
        let base64 = try pngData(of: plain(width: 100, height: 50)).base64EncodedString()
        let middle = base64.index(base64.startIndex, offsetBy: base64.count / 2)
        let drawing = Data(
            #"<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="10" height="10"/></svg>"#.utf8
        )
        let cases: [(destination: String, kind: String)] = [
            ("data:image/svg+xml,\(percentEncoded(drawing))", "data:image/svg+xml"),
            ("data:image/svg+xml;base64,\(drawing.base64EncodedString())", "data:image/svg+xml"),
            ("data:text/plain;base64,\(Data("not an image".utf8).base64EncodedString())", "data:text/plain"),
            // A character that base64 does not have, in the middle of an image.
            ("data:image/png;base64,\(base64[..<middle])!\(base64[middle...])", "data:image/png"),
            // An image cut off after the first character of a group of four.
            ("data:image/png;base64,\(base64.prefix(41))", "data:image/png"),
            // No comma: nothing says where the data starts.
            ("data:image/png;base64\(base64.prefix(40))", "data:image/png"),
            ("data:image/png;base64,", "data:image/png"),
        ]
        for (destination, kind) in cases {
            let label = "\(kind), \(destination.count) characters"
            let named = styler.style("![圖表](\(destination))\n")
            #expect(named.text.string == "圖表\n", "\(label)")
            #expect(named.text.firstAttachment == nil, "\(label)")
            #expect(named.warnings == [.imageUnreadable(path: kind)], "\(label): \(named.warnings)")

            let unnamed = styler.style("![](\(destination))\n")
            #expect(unnamed.text.string == kind + "\n", "\(label)")
            #expect(unnamed.text.firstAttachment == nil, "\(label)")
            #expect(unnamed.warnings == [.imageUnreadable(path: kind)], "\(label): \(unnamed.warnings)")
        }
    }

    // MARK: Limits of an image file

    /// spec-example: md-to-pdf-conversion / limits and orientation of a bitmap in the destination
    @Test("the limit of the pixels, the limit of the pixels per inch and the orientation count as for a file")
    func limitsAndOrientation() throws {
        let small = try pngData(of: plain(width: 100, height: 50))
        let source = "![圖](data:image/png;base64,\(small.base64EncodedString()))\n"
        var limited = styler
        limited.maximumImagePixels = 5000
        let within = limited.style(source)
        #expect(within.warnings.isEmpty && within.text.firstAttachment != nil)
        limited.maximumImagePixels = 4999
        let beyond = limited.style(source)
        #expect(beyond.warnings == [.imageUnreadable(path: "data:image/png")] && beyond.text.firstAttachment == nil)

        // The header of the PNG states 20000 x 20000 pixels.
        var huge = small
        huge.replaceSubrange(16..<24, with: [0, 0, 0x4E, 0x20, 0, 0, 0x4E, 0x20])
        huge.replaceSubrange(29..<33, with: pngChecksum(of: huge[12..<29]))
        let stated = styler.style("![大圖](data:image/png;base64,\(huge.base64EncodedString()))\n")
        #expect(stated.text.string == "大圖\n")
        #expect(stated.text.firstAttachment == nil)
        #expect(stated.warnings == [.imageUnreadable(path: "data:image/png")])

        // Shown 451.28 pt wide: 940 pixels at 150 per inch.
        let wide = try pngData(of: plain(width: 2000, height: 1000)).base64EncodedString()
        let rows: [(ppi: Int?, size: [Int], isJPEG: Bool)] = [(150, [940, 470], true), (nil, [2000, 1000], false)]
        for row in rows {
            var converter = MarkdownPDFConverter()
            converter.maximumImagePPI = row.ppi
            let output = try converter.convert(markdown: "![圖](data:image/png;base64,\(wide))\n")
            #expect(output.warnings.isEmpty, "\(output.warnings)")
            let sizes = imageSizes(inFirstPageOf: output.data).map { [$0.width, $0.height] }
            #expect(sizes.contains(row.size), "ppi \(row.ppi.map(String.init) ?? "none"): \(sizes)")
            #expect((output.data.range(of: Data("/DCTDecode".utf8)) != nil) == row.isJPEG)
        }

        // Turned by 90 degrees: the upright image is 40 pixels wide and 80 high.
        let turned = try pngData(of: plain(width: 80, height: 40), [kCGImagePropertyOrientation: 6])
        let upright = styler.style("![圖](data:image/png;base64,\(turned.base64EncodedString()))\n")
        #expect(upright.warnings.isEmpty, "\(upright.warnings)")
        #expect(upright.text.firstAttachment?.bounds.size == CGSize(width: 40, height: 80))
    }

    /// spec-example: md-to-pdf-conversion / one destination repeated
    @Test("a destination that is repeated is decoded once; two destinations stay two images")
    func decodedOnce() throws {
        let first = try pngData(of: plain(width: 2000, height: 1000)).base64EncodedString()
        let second = try pngData(
            of: plain(width: 2000, height: 1000, color: CGColor(gray: 0.25, alpha: 1))
        ).base64EncodedString()
        #expect(first != second)
        let repeated = "![甲][p]\n\n![乙][p]\n\n[p]: <data:image/png;base64,\(first)>\n"
        let source = repeated + "\n![丙](data:image/png;base64,\(second))\n"
        for ppi in [nil, 150] {
            var limited = styler
            limited.maximumImagePPI = ppi
            let styled = limited.style(source)
            #expect(styled.warnings.isEmpty, "\(styled.warnings)")
            let images = attachments(of: styled.text).compactMap(storedImage)
            try #require(images.count == 3)
            #expect(images[0] === images[1] && images[2] !== images[0])
        }
        let output = try MarkdownPDFConverter().convert(markdown: repeated)
        #expect(imageSizes(inFirstPageOf: output.data).count == 1)
    }

    // MARK: Scope of the source directory

    /// spec-example: md-to-pdf-conversion / bitmap in the destination with the scope of the source directory
    @Test("the scope of the source directory refuses files outside it, not a bitmap written into the destination")
    func scope() throws {
        let directory = try TemporaryDirectory()
        let base64 = try pngData(of: plain(width: 100, height: 50)).base64EncodedString()
        var limited = styler
        limited.imageScope = .sourceDirectory
        let styled = limited.style(
            "![甲](data:image/png;base64,\(base64))\n\n![乙](../none.png)\n", baseDirectory: directory.url
        )
        #expect(attachments(of: styled.text).count == 1)
        #expect(styled.text.firstAttachment?.bounds.size == CGSize(width: 100, height: 50))
        #expect(styled.text.string.contains("乙") && !styled.text.string.contains("甲"))
        #expect(styled.warnings.count == 1, "\(styled.warnings)")
        guard case .imageOutsideDirectory? = styled.warnings.first else {
            Issue.record("\(styled.warnings)")
            return
        }
    }
}
