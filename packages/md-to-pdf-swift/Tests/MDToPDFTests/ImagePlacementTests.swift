import AppKit
import CoreGraphics
import Foundation
import Testing
import MDToPDF
import PagedLayout

/// Where the pixels of an image land on the page, and how its file is found and opened.
@MainActor
struct ImagePlacementTests {
    private let styler = MarkdownStyler()
    private let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    /// The content area of the default page setup.
    private let content = CGRect(x: 72, y: 72, width: 451.2756, height: 697.8898)

    private func imageExtent(_ page: Int, _ layout: TextKit1PagedLayout) -> CGRect? {
        extent(ofPage: page, of: layout) { $0 > 250 && $1 < 5 && $2 < 5 }
    }

    /// spec-example: md-to-pdf-conversion / wide image inside a list item, a block quote and a table cell
    @Test("an image is scaled to the width left after the indent, so it never passes the right edge", arguments: [
        ("- 項目\n\n  ![圖](wide.png)\n", 523.28, 0.51),
        ("> ![圖](wide.png)\n", 523.28, 0.51),
        ("| ![圖](wide.png) | 乙 |\n|---|---|\n| 甲 | 丙 |\n", 72 + 225.64 - 4.5, 1.0),
    ])
    func imageInsideIndentedBlocks(source: String, rightEdge: CGFloat, tolerance: CGFloat) throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "wide.png", width: 2000, height: 1000, color: red)
        let styled = styler.style(source, baseDirectory: directory.url)
        let layout = TextKit1PagedLayout(text: styled.text, pageSetup: .a4)

        // The image itself is on the page, as large as its attachment, and ends where
        // the line it is in ends.
        let size = try #require(styled.text.firstAttachment).bounds.size
        let image = try #require(imageExtent(0, layout), "no pixel of the image for \(source)")
        #expect(isNear(image.width, size.width, tolerance: 1) && isNear(image.height, size.height, tolerance: 1))
        #expect(isNear(image.maxX, rightEdge, tolerance: tolerance), "the image ends at x = \(image.maxX)")
        #expect(rightmostInk(ofPage: 0, of: layout) <= 523.78)
        #expect(layout.overflowPages.isEmpty)
    }

    /// spec-example: md-to-pdf-conversion / tall image inside a table cell
    @Test("a tall image in a table cell stays inside the content area", arguments: [
        "| ![圖](tall.png) | 乙 |\n|---|---|\n| 甲 | 丙 |\n",
        "| ![圖](tall.png) |\n|---|\n| 甲 |\n",
        "| ![圖](tall.png) `gypq` |\n|---|\n| 甲 |\n",
        "| 甲 | 乙 |\n|---|---|\n| ![圖](tall.png) | 丙 |\n",
        "| 甲 |\n|---|\n| ![圖](tall.png) |\n",
        "前言\n\n| 甲 | 乙 |\n|---|---|\n| 前 ![圖](tall.png) 後 | 丙 |\n\n結尾\n",
    ])
    func tallImageInTableCell(source: String) throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "tall.png", width: 100, height: 2000, color: red)
        let styled = styler.style(source, baseDirectory: directory.url)
        let layout = TextKit1PagedLayout(text: styled.text, pageSetup: .a4)
        let size = try #require(styled.text.firstAttachment).bounds.size

        #expect(styled.warnings.isEmpty && layout.overflowPages.isEmpty)
        var images: [CGRect] = []
        for page in 0..<layout.pageCount {
            let ink = try #require(extent(ofPage: page, of: layout) { $0 != 255 || $1 != 255 || $2 != 255 })
            #expect(ink.minY >= content.minY - 0.5 && ink.maxY <= content.maxY + 0.5, "ink \(ink) on page \(page) of \(source)")
            if let image = imageExtent(page, layout) { images.append(image) }
        }
        #expect(images.count == 1, "\(images)")
        let image = try #require(images.first)
        #expect(isNear(image.height, size.height, tolerance: 1), "\(image) for an attachment of \(size)")
        #expect(image.height > 650, "\(image)")
    }

    /// spec-example: md-to-pdf-conversion / tall image with text on its line
    @Test("a tall image leaves room for what hangs below the text on its line", arguments: [
        "![圖](tall.png) gypq\n", "- 前 ![圖](tall.png)\n", "- ![圖](tall.png)\n", "3. [x] ![圖](tall.png)\n",
        "> ![圖](tall.png) `gypq`\n", "[![圖](tall.png) gypq](https://example.com)\n",
    ])
    func tallImageBesideText(source: String) throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "tall.png", width: 100, height: 2000, color: red)
        let styled = styler.style(source, baseDirectory: directory.url)
        let layout = TextKit1PagedLayout(text: styled.text, pageSetup: .a4)
        #expect(layout.pageCount == 1 && layout.overflowPages.isEmpty)
        let ink = try #require(extent(ofPage: 0, of: layout) { $0 != 255 || $1 != 255 || $2 != 255 })
        #expect(ink.minY >= content.minY - 0.5 && ink.maxY <= content.maxY + 0.5, "ink \(ink) of \(source)")
        let image = try #require(imageExtent(0, layout))
        #expect(image.height > 680, "\(image)")
    }

    private nonisolated static let text = String(repeating: "這一格先有文字。", count: 10)

    /// spec-example: md-to-pdf-conversion / tall image after text in one cell
    @Test("a row that text and a tall image together make taller than a page is reported", arguments: [
        "| 甲 | 乙 |\n|---|---|\n| \(text) ![圖](tall.png) | 丙 |\n",
        "| 甲 |\n|---|\n| \(text) ![圖](tall.png) |\n",
    ])
    func textAndTallImageInOneCell(source: String) throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "tall.png", width: 100, height: 2000, color: red)
        let output = try MarkdownPDFConverter().convert(markdown: source, baseDirectory: directory.url)
        #expect(output.warnings == [.pageOverflow(page: 1)])
    }

    // MARK: Files

    /// spec-example: md-to-pdf-conversion / relative file URLs
    @Test("a file URL without a leading slash is relative to the Markdown file, not to the process")
    func relativeFileURL() throws {
        let directory = try TemporaryDirectory()
        try directory.writePNG(named: "p q.png", width: 30, height: 20)
        for destination in ["file:p%20q.png", "FILE:p%20q.png", "file://p%20q.png", "file:./p%20q.png"] {
            let styled = styler.style("![圖](\(destination))\n", baseDirectory: directory.url)
            #expect(styled.warnings.isEmpty, "\(destination): \(styled.warnings)")
            #expect(styled.text.firstAttachment?.bounds.width == 30, "\(destination)")
        }
        let missing = styler.style("![圖](file:missing.png)\n", baseDirectory: directory.url)
        #expect(missing.warnings == [
            .imageNotFound(path: directory.url.appendingPathComponent("missing.png").standardizedFileURL.path),
        ])
        // Nothing after the scheme names no file, as an empty destination does.
        for destination in ["file:", "file://"] {
            let styled = styler.style("![圖](\(destination))\n", baseDirectory: directory.url)
            #expect(styled.warnings == [.imageNotFound(path: "")], "\(destination): \(styled.warnings)")
        }
    }

    /// Beyond the spec examples: the check and the read must be of the same file. A
    /// second thread keeps swapping the image with a named pipe; a loader that checks the
    /// path and then opens the path again sooner or later opens the pipe and never returns.
    @Test("a file replaced by a named pipe between the check and the read does not hang the conversion")
    func fileSwappedForPipe() throws {
        let directory = try TemporaryDirectory()
        let picture = try directory.writePNG(named: "p.png", width: 8, height: 8).path
        let pipe = directory.url.appendingPathComponent("pipe").path
        #expect(mkfifo(pipe, 0o600) == 0)

        let base = directory.url
        let converted = DispatchSemaphore(value: 0)
        let count = 400
        let stop = StopFlag()
        Thread.detachNewThread {
            while !stop.isSet { _ = renamex_np(picture, pipe, UInt32(RENAME_SWAP)) }
        }
        Thread.detachNewThread {
            for _ in 0..<count {
                _ = MarkdownStyler().style("![圖](p.png)\n", baseDirectory: base)
                converted.signal()
            }
        }
        // The limit is for one conversion of milliseconds, so a busy machine does not reach it.
        var result = DispatchTimeoutResult.success
        for _ in 0..<count where result == .success { result = converted.wait(timeout: .now() + 60) }
        stop.set()
        #expect(result == .success, "a conversion is still waiting for the pipe")
        if result != .success {
            // Lets the blocked read end, so that the test process can.
            for path in [picture, pipe] { close(open(path, O_WRONLY | O_NONBLOCK)) }
        }
    }

    private final class StopFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }
}
