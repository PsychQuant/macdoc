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

        try Data("not an image".utf8).write(to: directory.url.appendingPathComponent("broken.png"))
        let broken = styler.style("![甲](broken.png) ![乙](broken.png)\n", baseDirectory: directory.url)
        #expect(broken.warnings.count == 2)
        #expect(broken.text.string.contains("甲") && broken.text.string.contains("乙"))
    }
}
