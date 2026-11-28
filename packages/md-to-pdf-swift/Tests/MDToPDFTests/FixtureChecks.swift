import AppKit
import PDFKit
import Testing
import MDToPDF
import PagedLayout

/// Checks on the ten-page fixture that are not timings. They live outside
/// `BenchmarkTests` so that running the timing by itself loads nothing first.
@MainActor
struct FixtureChecks {
    private func fixture() throws -> String {
        let url = try #require(
            Bundle.module.url(forResource: "ten-pages", withExtension: "md", subdirectory: "Fixtures"),
            "the fixture ten-pages.md is missing from the test resources"
        )
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// spec-example: md-to-pdf-conversion / ten-page fixture without warnings
    @Test("the ten-page fixture records no warning")
    func noWarnings() throws {
        let output = try MarkdownPDFConverter().convert(markdown: try fixture())
        #expect(output.warnings.isEmpty, "\(output.warnings)")
        #expect(PDFDocument(data: output.data)?.pageCount == 10)
    }

    /// The design decision "Screen consistency is measured again with the real engine":
    /// the first page drawn straight into a bitmap, against the same page rasterized
    /// from the written PDF. Only the size of the two bitmaps is asserted.
    @Test("page 1 drawn directly is compared with page 1 of the written PDF; the counts are printed", arguments: [1, 2])
    func screenAgainstPDF(scale: Int) throws {
        let styled = MarkdownStyler().style(try fixture())
        let layout = TextKit1PagedLayout(text: styled.text, pageSetup: .a4)
        let paper = layout.pageSetup.paperSize
        let width = Int((paper.width * CGFloat(scale)).rounded())
        let height = Int((paper.height * CGFloat(scale)).rounded())

        func bitmap(_ draw: (CGContext) -> Void) -> [UInt8] {
            var bytes = [UInt8](repeating: 255, count: width * height * 4)
            bytes.withUnsafeMutableBytes { buffer in
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )!
                context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                draw(context)
            }
            return bytes
        }

        let direct = bitmap { layout.draw(page: 0, in: $0) }

        let data = try PDFWriter.data(for: layout)
        let provider = try #require(CGDataProvider(data: data as CFData))
        let page = try #require(CGPDFDocument(provider)?.page(at: 1))
        let fromPDF = bitmap { $0.drawPDFPage(page) }

        #expect(direct.count == fromPDF.count)
        var differing = 0
        var greatest = 0
        for index in 0..<min(direct.count, fromPDF.count) where direct[index] != fromPDF[index] {
            differing += 1
            greatest = max(greatest, abs(Int(direct[index]) - Int(fromPDF[index])))
        }
        print("md-to-pdf screen against PDF at \(72 * scale) dpi: \(differing) of \(direct.count) bytes differ, "
            + "greatest difference \(greatest)")
    }
}
