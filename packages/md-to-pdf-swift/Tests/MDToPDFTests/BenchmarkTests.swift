import AppKit
import PDFKit
import Testing
import MDToPDF
import PagedLayout

/// The timing measurement on the fixed ten-page document. This suite holds one test and
/// is run by itself (`swift test -c release --filter BenchmarkTests`), so that its first
/// conversion is the first use of fonts and layout in the process.
///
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
    @Test("the ten-page fixture converts to exactly 10 pages; times are printed")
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
        }

        let later = milliseconds.dropFirst().sorted()
        let median = (later[4] + later[5]) / 2
        print(String(format: "md-to-pdf benchmark: first run %.1f ms, median of the next ten %.1f ms",
                     milliseconds[0], median))
    }
}
