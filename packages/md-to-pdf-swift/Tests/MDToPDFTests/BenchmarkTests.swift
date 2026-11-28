import AppKit
import PDFKit
import Testing
import MDToPDF
import PagedLayout

/// Measurements on the fixed ten-page document. The numbers are printed and recorded in
/// docs/md-to-pdf-benchmark.md of the repository; none of them is asserted, because a
/// time or a rasterizer detail is not stable enough on a shared machine to fail a test on.
@MainActor
struct BenchmarkTests {
    private func fixture() throws -> String {
        let url = try #require(
            Bundle.module.url(forResource: "ten-pages", withExtension: "md", subdirectory: "Fixtures"),
            "the fixture ten-pages.md is missing from the test resources"
        )
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// spec-example: md-to-pdf-conversion / ten pages
    @Test("the ten-page fixture converts to exactly 10 pages without a warning; times are printed")
    func tenPages() throws {
        let markdown = try fixture()
        let converter = MarkdownPDFConverter()
        let clock = ContinuousClock()

        // Markdown string in memory to PDF data in memory, eleven times in this process.
        var milliseconds: [Double] = []
        for _ in 0..<11 {
            let start = clock.now
            let output = try converter.convert(markdown: markdown)
            let elapsed = clock.now - start
            milliseconds.append(Double(elapsed.components.seconds) * 1000
                + Double(elapsed.components.attoseconds) / 1e15)

            #expect(PDFDocument(data: output.data)?.pageCount == 10)
            #expect(output.warnings.isEmpty, "\(output.warnings)")
        }

        let later = milliseconds.dropFirst().sorted()
        let median = (later[4] + later[5]) / 2
        print(String(format: "md-to-pdf benchmark: first run %.1f ms, median of the next ten %.1f ms",
                     milliseconds[0], median))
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
