import AppKit
import CoreText
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import MDToPDF
import PagedLayout

extension NSAttributedString {
    /// UTF-16 index of the first occurrence of `substring`, or nil.
    func firstIndex(of substring: String) -> Int? {
        let range = (string as NSString).range(of: substring)
        return range.location == NSNotFound ? nil : range.location
    }

    func attribute(_ key: NSAttributedString.Key, of substring: String) -> Any? {
        guard let index = firstIndex(of: substring) else { return nil }
        return attribute(key, at: index, effectiveRange: nil)
    }

    func font(of substring: String) -> NSFont? {
        attribute(.font, of: substring) as? NSFont
    }

    /// The first attachment of the text.
    var firstAttachment: NSTextAttachment? {
        var result: NSTextAttachment?
        enumerateAttribute(.attachment, in: NSRange(location: 0, length: length)) { value, _, stop in
            if let attachment = value as? NSTextAttachment {
                result = attachment
                stop.pointee = true
            }
        }
        return result
    }
}

func isNear(_ a: CGFloat, _ b: CGFloat, tolerance: CGFloat = 0.01) -> Bool {
    abs(a - b) <= tolerance
}

/// The weight trait CoreText reports for a font (−1 … 1, 0 is regular).
func weightTrait(of font: NSFont) -> CGFloat {
    let traits = CTFontCopyTraits(font as CTFont) as NSDictionary
    return (traits[kCTFontWeightTrait] as? NSNumber).map { CGFloat(truncating: $0) } ?? 0
}

/// The full path of the file a font was loaded from. The whole path, not the file name:
/// two fonts in different folders can share a name.
func fontFile(of font: NSFont) -> String? {
    (CTFontCopyAttribute(font as CTFont, kCTFontURLAttribute) as? URL)?.standardizedFileURL.path
}

/// The greatest x, in points, of a pixel of a page that is not white.
func rightmostInk(ofPage page: Int, of layout: any PagedLayout) -> CGFloat {
    let map = bitmap(ofPage: page, of: layout)
    var greatest = 0
    for y in 0..<map.height {
        for x in stride(from: map.width - 1, to: greatest, by: -1) {
            let offset = (y * map.width + x) * 4
            if map.bytes[offset] != 255 || map.bytes[offset + 1] != 255 || map.bytes[offset + 2] != 255 {
                greatest = x
                break
            }
        }
    }
    return CGFloat(greatest + 1) / 2
}

/// The text of a PDF page as PDFKit extracts it, with all whitespace removed.
func extractedText(of data: Data, page: Int = 0) -> String? {
    guard let document = PDFDocument(data: data), let pdfPage = document.page(at: page) else { return nil }
    return (pdfPage.string ?? "").components(separatedBy: .whitespacesAndNewlines).joined()
}

/// The text of every page of a PDF as PDFKit extracts it, whitespace removed, one
/// string per page.
func extractedPages(of data: Data) -> [String] {
    guard let document = PDFDocument(data: data) else { return [] }
    return (0..<document.pageCount).map { index in
        (document.page(at: index)?.string ?? "").components(separatedBy: .whitespacesAndNewlines).joined()
    }
}

/// Pixel sizes of the image objects among the resources of the first page of a PDF.
func imageSizes(inFirstPageOf data: Data) -> [(width: Int, height: Int)] {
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

/// A temporary directory that is removed when the value is released.
final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mdtopdf-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    /// Writes a PNG of one color (grey when none is given) and the given pixel size, with
    /// no stated resolution. The color is converted to the color space of the file, sRGB
    /// unless another one is named.
    @discardableResult
    func writePNG(
        named name: String, width: Int, height: Int, color: CGColor = CGColor(gray: 0.5, alpha: 1),
        space: CFString = CGColorSpace.sRGB
    ) throws -> URL {
        let fileURL = url.appendingPathComponent(name)
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: space)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = context.makeImage()!
        let destination = CGImageDestinationCreateWithURL(
            fileURL as CFURL, UTType.png.identifier as CFString, 1, nil
        )!
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return fileURL
    }
}

/// Draws a page of a layout into a white sRGB bitmap (RGBA, first row at the top) at
/// two device pixels per point, and returns its bytes with its pixel size.
func bitmap(ofPage page: Int, of layout: any PagedLayout) -> (bytes: [UInt8], width: Int, height: Int) {
    let scale: CGFloat = 2
    let paper = layout.pageSetup.paperSize
    let width = Int((paper.width * scale).rounded())
    let height = Int((paper.height * scale).rounded())
    var bytes = [UInt8](repeating: 255, count: width * height * 4)
    bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(
            data: buffer.baseAddress, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.scaleBy(x: scale, y: scale)
        layout.draw(page: page, in: context)
    }
    return (bytes, width, height)
}

/// The red, green and blue of one pixel (row 0 at the top) of a white sRGB bitmap after
/// drawing into it. The bitmap states its color space, so the bytes are sRGB values:
/// `NSBitmapImageRep.colorAt(x:y:)` can hand the components back as a color of the
/// calibrated RGB space instead, in which those of sRGB red mean (1, 0.149, 0).
func sRGBPixel(x: Int, y: Int, ofBitmap width: Int, by height: Int, _ draw: (CGContext) -> Void) -> [Int] {
    var bytes = [UInt8](repeating: 255, count: width * height * 4)
    bytes.withUnsafeMutableBytes { buffer in
        draw(CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!)
    }
    let start = (y * width + x) * 4
    return bytes[start..<(start + 3)].map(Int.init)
}

/// The greatest number of pixels of exactly one color found in a single row.
func widestRun(red: UInt8, green: UInt8, blue: UInt8, in bitmap: (bytes: [UInt8], width: Int, height: Int)) -> Int {
    var widest = 0
    for y in 0..<bitmap.height {
        var count = 0
        for x in 0..<bitmap.width {
            let offset = (y * bitmap.width + x) * 4
            if bitmap.bytes[offset] == red, bitmap.bytes[offset + 1] == green, bitmap.bytes[offset + 2] == blue {
                count += 1
            }
        }
        widest = max(widest, count)
    }
    return widest
}

/// The part of a page, in points from its top left corner, that the predicate's pixels
/// (red, green, blue) lie in; nil when there is none.
func extent(
    ofPage page: Int, of layout: any PagedLayout, where matches: (UInt8, UInt8, UInt8) -> Bool
) -> CGRect? {
    let map = bitmap(ofPage: page, of: layout)
    var (left, top, right, bottom) = (Int.max, Int.max, -1, -1)
    map.bytes.withUnsafeBufferPointer { bytes in
        for y in 0..<map.height {
            for x in 0..<map.width {
                let offset = (y * map.width + x) * 4
                guard matches(bytes[offset], bytes[offset + 1], bytes[offset + 2]) else { continue }
                (left, top, right, bottom) = (min(left, x), min(top, y), max(right, x), max(bottom, y))
            }
        }
    }
    guard right >= 0 else { return nil }
    return CGRect(x: CGFloat(left) / 2, y: CGFloat(top) / 2, width: CGFloat(right + 1 - left) / 2, height: CGFloat(bottom + 1 - top) / 2)
}

/// The CRC-32 of a PNG chunk (its type and its data), big-endian, for a test that
/// rewrites a chunk.
func pngChecksum(of bytes: Data) -> [UInt8] {
    var crc: UInt32 = .max
    for byte in bytes {
        crc ^= UInt32(byte)
        for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
    }
    crc = ~crc
    return [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: crc >> UInt32($0)) }
}
