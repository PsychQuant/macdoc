import AppKit
import CoreGraphics
import PagedLayout

/// Shared fixtures for the paged-layout examples.
enum Sample {
    /// Paper 200 × 205 pt with 20 pt margins: a content area of 160 × 165 pt, which holds
    /// exactly ten 16 pt lines.
    static let smallPage = PageSetup(
        paperSize: CGSize(width: 200, height: 205),
        margins: PageMargins(all: 20)
    )

    /// System font at 10 pt, minimum and maximum line height 16 pt, no paragraph spacing.
    static func fixedLineAttributes(blocks: [NSTextBlock] = []) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = 16
        style.maximumLineHeight = 16
        style.paragraphSpacing = 0
        style.paragraphSpacingBefore = 0
        style.textBlocks = blocks
        return [.font: NSFont.systemFont(ofSize: 10), .paragraphStyle: style]
    }

    /// One-line paragraphs joined by single newlines. Paragraphs whose index is in
    /// `marked` carry `PagedLayoutAttribute.keepWithNext` (the newline that ends them
    /// included).
    static func fixedLines(_ paragraphs: [String], marked: Set<Int> = []) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        for (index, paragraph) in paragraphs.enumerated() {
            let isLast = index == paragraphs.count - 1
            var attributes = fixedLineAttributes()
            if marked.contains(index) {
                attributes[PagedLayoutAttribute.keepWithNext] = true
            }
            result.append(NSAttributedString(string: paragraph + (isLast ? "" : "\n"), attributes: attributes))
        }
        return result
    }

    /// 行1 … 行12.
    static var twelveParagraphs: NSMutableAttributedString {
        fixedLines((1...12).map { "行\($0)" })
    }

    /// A text table with no padding and no border; every cell holds the given lines,
    /// separated by line separators, in the fixed-line style.
    static func table(rows: [[[String]]]) -> NSMutableAttributedString {
        let columns = rows.map(\.count).max() ?? 0
        let table = NSTextTable()
        table.numberOfColumns = columns
        let result = NSMutableAttributedString()
        for (rowIndex, row) in rows.enumerated() {
            for (columnIndex, lines) in row.enumerated() {
                let block = NSTextTableBlock(
                    table: table, startingRow: rowIndex, rowSpan: 1,
                    startingColumn: columnIndex, columnSpan: 1
                )
                for layer in [NSTextBlock.Layer.padding, .border, .margin] {
                    block.setWidth(0, type: .absoluteValueType, for: layer)
                }
                result.append(NSAttributedString(
                    string: lines.joined(separator: "\u{2028}") + "\n",
                    attributes: fixedLineAttributes(blocks: [block])
                ))
            }
        }
        return result
    }
}

extension NSAttributedString {
    /// UTF-16 index of the first occurrence of `substring`.
    func index(of substring: String) -> Int {
        let range = (string as NSString).range(of: substring)
        precondition(range.location != NSNotFound, "\(substring) is not in the text")
        return range.location
    }

    /// UTF-16 range of the first occurrence of `substring`.
    func range(of substring: String) -> Range<Int> {
        let range = (string as NSString).range(of: substring)
        precondition(range.location != NSNotFound, "\(substring) is not in the text")
        return range.location..<(range.location + range.length)
    }
}

func isNear(_ a: CGFloat, _ b: CGFloat, tolerance: CGFloat = 0.5) -> Bool {
    abs(a - b) <= tolerance
}

/// A white sRGB bitmap of a page, 8 bits per channel, RGBA, first row at the top.
struct PageBitmap: Equatable {
    let width: Int
    let height: Int
    var bytes: [UInt8]

    /// Draws `page` of `layout` at `scale` device pixels per point.
    init(drawing page: Int, of layout: any PagedLayout, scale: CGFloat = 2) {
        let paper = layout.pageSetup.paperSize
        width = Int((paper.width * scale).rounded())
        height = Int((paper.height * scale).rounded())
        bytes = [UInt8](repeating: 255, count: width * height * 4)
        let (w, h) = (width, height)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            context.scaleBy(x: scale, y: scale)
            layout.draw(page: page, in: context)
        }
    }

    /// How two bitmaps of the same size differ, for a failure message.
    func difference(from other: PageBitmap) -> String {
        var count = 0
        var greatest = 0
        for index in 0..<min(bytes.count, other.bytes.count) where bytes[index] != other.bytes[index] {
            count += 1
            greatest = max(greatest, abs(Int(bytes[index]) - Int(other.bytes[index])))
        }
        return "\(count) bytes differ, greatest difference \(greatest)"
    }

    var hasInk: Bool {
        bytes.contains { $0 != 255 }
    }

    /// Number of pixels whose color is exactly (r, g, b).
    func pixelCount(red: UInt8, green: UInt8, blue: UInt8) -> Int {
        var count = 0
        for offset in stride(from: 0, to: bytes.count, by: 4)
        where bytes[offset] == red && bytes[offset + 1] == green && bytes[offset + 2] == blue {
            count += 1
        }
        return count
    }

    /// Number of pixels of one column whose color is exactly (r, g, b).
    func pixelCount(red: UInt8, green: UInt8, blue: UInt8, inColumn x: Int) -> Int {
        guard (0..<width).contains(x) else { return 0 }
        var count = 0
        for y in 0..<height {
            let offset = (y * width + x) * 4
            if bytes[offset] == red, bytes[offset + 1] == green, bytes[offset + 2] == blue {
                count += 1
            }
        }
        return count
    }

    /// The greatest x of a pixel that is not white, or nil when the bitmap is blank.
    var maxInkX: Int? {
        var result: Int?
        for y in 0..<height {
            for x in stride(from: width - 1, through: 0, by: -1) {
                let offset = (y * width + x) * 4
                if bytes[offset] != 255 || bytes[offset + 1] != 255 || bytes[offset + 2] != 255 {
                    result = max(result ?? x, x)
                    break
                }
            }
        }
        return result
    }

    /// The least and the greatest x, in points, of a pixel that is not white, in the
    /// given rows (points from the top), or in all of them.
    func inkRangeX(scale: CGFloat, rows: ClosedRange<CGFloat>? = nil) -> ClosedRange<CGFloat>? {
        let first = rows.map { max(0, Int(($0.lowerBound * scale).rounded(.down))) } ?? 0
        let last = rows.map { min(height, Int(($0.upperBound * scale).rounded(.up))) } ?? height
        var least = width
        var greatest = -1
        bytes.withUnsafeBytes { buffer in
            let pixels = buffer.bindMemory(to: UInt32.self)
            for y in first..<max(first, last) {
                let row = y * width
                var x = 0
                while x < least, pixels[row + x] == .max { x += 1 }
                least = min(least, x)
                x = width - 1
                while x > greatest, pixels[row + x] == .max { x -= 1 }
                greatest = max(greatest, x)
            }
        }
        return greatest < 0 ? nil : (CGFloat(least) / scale)...(CGFloat(greatest + 1) / scale)
    }

    /// The first and last row that is not all white, as points from the top of the page.
    func inkRangeY(scale: CGFloat) -> ClosedRange<CGFloat>? {
        bytes.withUnsafeBytes { buffer in
            let pixels = buffer.bindMemory(to: UInt32.self)
            let count = width * height
            guard let first = pixels[..<count].firstIndex(where: { $0 != .max }),
                  let last = pixels[..<count].lastIndex(where: { $0 != .max }) else { return nil }
            return (CGFloat(first / width) / scale)...(CGFloat(last / width + 1) / scale)
        }
    }

    /// The bytes of one column of pixels.
    func column(_ x: Int) -> [UInt8] {
        var column: [UInt8] = []
        for y in 0..<height {
            let start = (y * width + x) * 4
            column += bytes[start..<(start + 4)]
        }
        return column
    }

    func hasInk(inColumn x: Int) -> Bool {
        column(x).contains { $0 != 255 }
    }
}
