import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers

/// End-to-end tests of the Markdown → PDF convert route, run against the built binary
/// (Spectra change `idd-305-md-to-pdf-paged-layout`, capability `md-to-pdf-conversion`;
/// PsychQuant/macdoc#305).
struct MarkdownPDFRouteTests {

    /// A temporary directory holding one Markdown file.
    private struct Workspace {
        let directory: URL
        let input: URL

        init(markdown: String, fileName: String = "note.md") throws {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("macdoc-md-pdf-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            input = directory.appendingPathComponent(fileName)
            try markdown.write(to: input, atomically: true, encoding: .utf8)
        }

        func file(_ name: String) -> URL {
            directory.appendingPathComponent(name)
        }

        func exists(_ name: String) -> Bool {
            FileManager.default.fileExists(atPath: file(name).path)
        }

        func beginsWithPDFHeader(_ name: String) -> Bool {
            FileManager.default.contents(atPath: file(name).path)?.prefix(4) == Data("%PDF".utf8)
        }

        /// Writes an opaque PNG of one color.
        func writePNG(_ name: String, width: Int, height: Int) throws {
            let context = try #require(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ))
            context.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.8, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let destination = try #require(
                CGImageDestinationCreateWithURL(file(name) as CFURL, UTType.png.identifier as CFString, 1, nil)
            )
            CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
            #expect(CGImageDestinationFinalize(destination))
        }

        /// The widths, in pixels, of the image objects of the first page of a PDF.
        func imageWidths(inFirstPageOf name: String) -> [Int] {
            var resources: CGPDFDictionaryRef?
            var objects: CGPDFDictionaryRef?
            guard let document = CGPDFDocument(file(name) as CFURL), let page = document.page(at: 1)?.dictionary,
                  CGPDFDictionaryGetDictionary(page, "Resources", &resources), let resources,
                  CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects else { return [] }
            var widths: [Int] = []
            CGPDFDictionaryApplyBlock(objects, { _, object, _ in
                var stream: CGPDFStreamRef?
                var width: CGPDFInteger = 0
                if CGPDFObjectGetValue(object, .stream, &stream), let stream,
                   let info = CGPDFStreamGetDictionary(stream), CGPDFDictionaryGetInteger(info, "Width", &width) {
                    widths.append(Int(width))
                }
                return true
            }, nil)
            return widths
        }

        func remove() {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    // MARK: Conversion to a file

    /// spec-example: md-to-pdf-conversion / default and explicit output paths
    @Test("the PDF is written beside the input, or at the output path")
    func defaultAndExplicitOutputPaths() throws {
        let beside = try Workspace(markdown: "# 標題\n\n內文\n")
        defer { beside.remove() }
        let first = try CLITestHelper.convert(to: "pdf", input: beside.input.path)
        #expect(first.exitCode == 0, "stderr: \(first.stderr)")
        #expect(beside.beginsWithPDFHeader("note.pdf"))
        #expect(first.stderr.contains("已寫入:"))

        let explicit = try Workspace(markdown: "# 標題\n\n內文\n", fileName: "note.markdown")
        defer { explicit.remove() }
        let second = try CLITestHelper.convert(
            to: "pdf", input: explicit.input.path, flags: ["--output", explicit.file("out.pdf").path]
        )
        #expect(second.exitCode == 0, "stderr: \(second.stderr)")
        #expect(explicit.beginsWithPDFHeader("out.pdf"))
    }

    // MARK: Refused options

    /// spec-example: md-to-pdf-conversion / css and full together
    @Test("options that have no meaning for the route are refused by name before anything is written")
    func cssAndFullTogether() throws {
        let workspace = try Workspace(markdown: "內文\n")
        defer { workspace.remove() }
        let result = try CLITestHelper.convert(to: "pdf", input: workspace.input.path, flags: ["--css", "dark", "--full"])

        #expect(result.exitCode != 0)
        #expect(result.stderr.contains("Markdown → PDF 不支援這些選項：--css, --full"), "stderr: \(result.stderr)")
        #expect(!workspace.exists("note.pdf"))
    }

    /// spec-example: md-to-pdf-conversion / stdout flag
    @Test("the stdout flag is refused with the message of the binary routes")
    func stdoutFlag() throws {
        let workspace = try Workspace(markdown: "內文\n")
        defer { workspace.remove() }
        let result = try CLITestHelper.convert(to: "pdf", input: workspace.input.path, flags: ["--stdout"])

        #expect(result.exitCode != 0)
        #expect(result.stderr.contains("pdf 是二進位格式，不支援 stdout 輸出"), "stderr: \(result.stderr)")
        #expect(!workspace.exists("note.pdf"))
    }

    /// Beyond the spec examples. The requirement names eleven options in a fixed order, and
    /// six of them are also refused by older, more general checks of the convert
    /// command; the route's own message has to come first so that every option is named.
    @Test("all refused options are named in the order of the requirement")
    func allRefusedOptions() throws {
        let workspace = try Workspace(markdown: "內文\n")
        defer { workspace.remove() }
        let result = try CLITestHelper.convert(to: "pdf", input: workspace.input.path, flags: [
            "--allow-network", "--model", "gpt-4o", "--document-config", workspace.file("config.json").path,
            "--profile", "official", "--math", "omath", "--article", "--html-extensions", "--hard-breaks",
            "--frontmatter", "--full", "--css", "dark",
        ])

        #expect(result.exitCode != 0)
        let expected = "Markdown → PDF 不支援這些選項：--css, --full, --frontmatter, --hard-breaks, "
            + "--html-extensions, --article, --math, --profile, --document-config, --model, --allow-network"
        #expect(result.stderr.contains(expected), "stderr: \(result.stderr)")
        #expect(!workspace.exists("note.pdf"))
    }

    /// spec-example: md-to-pdf-conversion / numbers that are no limit
    @Test("image-ppi takes a positive whole number, and only on this route")
    func imagePPI() throws {
        let workspace = try Workspace(markdown: "內文\n")
        defer { workspace.remove() }
        for value in ["0", "-3"] {
            let result = try CLITestHelper.convert(
                to: "pdf", input: workspace.input.path, flags: ["--image-ppi=\(value)"]
            )
            #expect(result.exitCode != 0)
            #expect(result.stderr.contains("--image-ppi 必須是正整數：\(value)"), "stderr: \(result.stderr)")
        }
        #expect(!workspace.exists("note.pdf"))

        let other = try CLITestHelper.convert(to: "docx", input: workspace.input.path, flags: ["--image-ppi", "150"])
        #expect(other.exitCode != 0)
        #expect(other.stderr.contains("--image-ppi 只支援 Markdown 轉 PDF"), "stderr: \(other.stderr)")
        #expect(!workspace.exists("note.docx"))

        let accepted = try CLITestHelper.convert(to: "pdf", input: workspace.input.path, flags: ["--image-ppi", "150"])
        #expect(accepted.exitCode == 0, "stderr: \(accepted.stderr)")
        #expect(workspace.beginsWithPDFHeader("note.pdf"))
    }

    /// Beyond the spec examples. The number has to reach the converter: 2000 pixels shown
    /// 451.28 pt wide are 940 at 150 per inch. The package tests cover the rest.
    @Test("image-ppi scales the image in the PDF down; without it the pixels stay")
    func imagePPIReachesTheConverter() throws {
        let workspace = try Workspace(markdown: "![圖](wide.png)\n")
        defer { workspace.remove() }
        try workspace.writePNG("wide.png", width: 2000, height: 1000)
        for (flags, width, other) in [(["--image-ppi", "150"], 940, 2000), ([], 2000, 940)] {
            let result = try CLITestHelper.convert(to: "pdf", input: workspace.input.path, flags: flags)
            #expect(result.exitCode == 0, "stderr: \(result.stderr)")
            let widths = workspace.imageWidths(inFirstPageOf: "note.pdf")
            #expect(widths.contains(width) && !widths.contains(other), "\(flags): \(widths)")
        }
    }

    // MARK: Nesting limit

    /// spec-example: md-to-pdf-conversion / ten thousand nested quotes
    @Test("a file nested too deep ends with a message and writes nothing")
    func nestingTooDeep() throws {
        let workspace = try Workspace(markdown: String(repeating: ">", count: 10_000) + " x\n")
        defer { workspace.remove() }
        let result = try CLITestHelper.convert(to: "pdf", input: workspace.input.path)

        // A stack overflow would end the process with a signal and no message.
        #expect(result.exitCode == 1, "stderr: \(result.stderr)")
        #expect(result.stderr.contains("Markdown 的巢狀超過 256 層（清單每一層算兩層），無法轉換"), "stderr: \(result.stderr)")
        #expect(!workspace.exists("note.pdf"))
    }

    // MARK: Warning on stderr

    /// spec-example: md-to-pdf-conversion / network image
    @Test("a network image is not fetched; the route says so and still succeeds")
    func networkImage() throws {
        let workspace = try Workspace(markdown: "![圖](https://example.com/a.png)\n")
        defer { workspace.remove() }
        let result = try CLITestHelper.convert(to: "pdf", input: workspace.input.path)

        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        #expect(workspace.exists("note.pdf"))
        #expect(
            result.stderr.contains("警告：不下載網路圖片，改顯示替代文字：https://example.com/a.png"),
            "stderr: \(result.stderr)"
        )
    }

    /// spec-example: md-to-pdf-conversion / image outside the folder
    @Test("images-within-folder leaves out an image outside the folder, and is refused on other routes")
    func imagesWithinFolder() throws {
        let workspace = try Workspace(markdown: "![圖](../none.png)\n")
        defer { workspace.remove() }
        let result = try CLITestHelper.convert(
            to: "pdf", input: workspace.input.path, flags: ["--images-within-folder"]
        )
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        let warnings = result.stderr.components(separatedBy: "\n").filter { $0.hasPrefix("警告：") }
        #expect(warnings.count == 1, "stderr: \(result.stderr)")
        #expect(warnings.first?.hasPrefix("警告：圖片在 Markdown 檔的資料夾之外，改顯示替代文字：") == true, "stderr: \(result.stderr)")

        let refused = try CLITestHelper.convert(
            to: "docx", input: workspace.input.path, flags: ["--images-within-folder"]
        )
        #expect(refused.exitCode != 0)
        #expect(refused.stderr.contains("--images-within-folder 只支援 Markdown 轉 PDF"), "stderr: \(refused.stderr)")
        #expect(!workspace.exists("note.docx"))
    }

    /// spec-example: md-to-pdf-conversion / image written into the Markdown file, with the flag
    @Test("images-within-folder still embeds a bitmap that is written into its destination")
    func imagesWithinFolderKeepsDataImages() throws {
        let workspace = try Workspace(markdown: "內文\n")
        defer { workspace.remove() }
        // The bitmap goes into the Markdown file; no image file is left beside it.
        try workspace.writePNG("p.png", width: 120, height: 60)
        let base64 = try Data(contentsOf: workspace.file("p.png")).base64EncodedString()
        try FileManager.default.removeItem(at: workspace.file("p.png"))
        try "![圖](data:image/png;base64,\(base64))\n".write(to: workspace.input, atomically: true, encoding: .utf8)

        let flagSets: [[String]] = [["--images-within-folder"], []]
        for flags in flagSets {
            let result = try CLITestHelper.convert(to: "pdf", input: workspace.input.path, flags: flags)
            #expect(result.exitCode == 0, "\(flags), stderr: \(result.stderr)")
            #expect(!result.stderr.contains("警告："), "\(flags), stderr: \(result.stderr)")
            #expect(workspace.imageWidths(inFirstPageOf: "note.pdf").contains(120), "\(flags)")
        }
    }

    /// spec-example: md-to-pdf-conversion / link to a local file
    @Test("a link with a scheme that is not allowed is reported, and the PDF has no link")
    func refusedLink() throws {
        let workspace = try Workspace(markdown: "[甲](file:///etc/hosts)\n")
        defer { workspace.remove() }
        let result = try CLITestHelper.convert(to: "pdf", input: workspace.input.path)

        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        let warnings = result.stderr.components(separatedBy: "\n").filter { $0.hasPrefix("警告：") }
        #expect(warnings == ["警告：不寫入這種連結，只保留文字：file:///etc/hosts"], "stderr: \(result.stderr)")
        let page = try #require(PDFDocument(url: workspace.file("note.pdf"))?.page(at: 0))
        #expect(page.annotations.isEmpty)
        #expect(page.string?.contains("甲") == true)
    }

    /// Beyond the spec examples: three more warning lines of the requirement. The
    /// header row holds the long cell, so the row that cannot fit starts at the top of
    /// the first page and the page named in the warning is known: the engine counts
    /// pages from 0, the message from 1.
    @Test("a missing image, an unreadable image and an oversized table row each print their line")
    func otherWarnings() throws {
        let long = String(repeating: "這一格的文字非常長。", count: 400)
        let workspace = try Workspace(
            markdown: "| \(long) | 二 |\n|---|---|\n\n![甲](missing.png)\n\n![乙](broken.png)\n"
        )
        defer { workspace.remove() }
        try Data("not an image".utf8).write(to: workspace.file("broken.png"))
        let result = try CLITestHelper.convert(to: "pdf", input: workspace.input.path)

        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        #expect(workspace.beginsWithPDFHeader("note.pdf"))
        let lines = result.stderr.components(separatedBy: "\n")
        #expect(lines.contains("警告：第 1 頁有表格列超過一頁的高度，內容可能沒有完整顯示"), "stderr: \(result.stderr)")
        #expect(lines.contains { $0.hasPrefix("警告：找不到圖片：") && $0.hasSuffix("/missing.png") }, "stderr: \(result.stderr)")
        #expect(lines.contains { $0.hasPrefix("警告：無法讀取圖片：") && $0.hasSuffix("/broken.png") }, "stderr: \(result.stderr)")
    }

    /// spec-example: md-to-pdf-conversion / destination with an escape sequence and a newline
    @Test("control characters of a destination are printed escaped, and the warning stays on one line")
    func controlCharactersInWarnings() throws {
        // %1B is ESC and %0A a newline once the destination is percent-decoded.
        let workspace = try Workspace(markdown: "![圖](a%1B[31mb%0Ac.png)\n")
        defer { workspace.remove() }
        let result = try CLITestHelper.convert(to: "pdf", input: workspace.input.path)

        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        let warnings = result.stderr.components(separatedBy: "\n").filter { $0.hasPrefix("警告：") }
        #expect(warnings.count == 1, "stderr: \(result.stderr)")
        #expect(warnings.first?.hasSuffix("/a\\u{1B}[31mb\\u{A}c.png") == true, "stderr: \(result.stderr)")
        #expect(!result.stderr.unicodeScalars.contains { $0.value == 0x1B })
    }

    /// spec-example: md-to-pdf-conversion / line separators and direction controls
    @Test("line and paragraph separators and direction controls of a destination are printed escaped")
    func directionControlsInWarnings() throws {
        // U+2028, U+2029, U+202E, U+2066, U+200F and U+061C, percent-encoded.
        let workspace = try Workspace(markdown: "![圖](a%E2%80%A8b%E2%80%A9c%E2%80%AEd%E2%81%A6e%E2%80%8Ff%D8%9Cg.png)\n")
        defer { workspace.remove() }
        let result = try CLITestHelper.convert(to: "pdf", input: workspace.input.path)

        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        let expected = "/a\\u{2028}b\\u{2029}c\\u{202E}d\\u{2066}e\\u{200F}f\\u{61C}g.png"
        #expect(result.stderr.contains(expected), "stderr: \(result.stderr)")
    }

    /// spec-example: md-to-pdf-conversion / control characters in the route's own paths
    @Test("the path written, the name of a file that is not UTF-8 and a write error are printed escaped")
    func controlCharactersInOwnPaths() throws {
        let workspace = try Workspace(markdown: "內文\n", fileName: "n\u{1B}[31m\u{202E}.md")
        defer { workspace.remove() }
        let escaped = "/n\\u{1B}[31m\\u{202E}"
        func hasNoControls(_ text: String) -> Bool {
            !text.unicodeScalars.contains { $0.value == 0x1B || $0.value == 0x202E }
        }

        let written = try CLITestHelper.convert(to: "pdf", input: workspace.input.path)
        #expect(written.exitCode == 0)
        #expect(written.stderr.contains("已寫入: ") && written.stderr.contains(escaped + ".pdf\n"), "stderr: \(written.stderr)")
        #expect(hasNoControls(written.stderr))

        let unwritable = try CLITestHelper.convert(
            to: "pdf", input: workspace.input.path, flags: ["--output", workspace.file("no\u{1B}/x\u{202E}.pdf").path]
        )
        #expect(unwritable.exitCode != 0)
        #expect(hasNoControls(unwritable.stderr), "stderr: \(unwritable.stderr)")

        try Data([0x63, 0x61, 0x66, 0xE9, 0x0A]).write(to: workspace.input)
        let latin = try CLITestHelper.convert(to: "pdf", input: workspace.input.path)
        #expect(latin.exitCode != 0)
        #expect(latin.stderr.contains("無法以 UTF-8 讀取檔案: ") && latin.stderr.contains(escaped + ".md"), "stderr: \(latin.stderr)")
        #expect(hasNoControls(latin.stderr))
    }

    // MARK: Route documentation

    /// spec-example: md-to-pdf-conversion / committed files
    @Test("the committed cli-spec.yaml and CONVERSIONS.md both list Markdown → PDF")
    func committedFiles() throws {
        let yaml = try String(contentsOf: CLISpecHarness.specURL, encoding: .utf8)
        // Every conversion starts with a label line; the lines of one conversion are the
        // indented lines that follow it.
        let entries = yaml.components(separatedBy: "\n  - label: ").dropFirst().compactMap { chunk -> [String]? in
            var lines = chunk.components(separatedBy: "\n")
            guard lines.removeFirst() == "\"Markdown → PDF\"" else { return nil }
            return Array(lines.prefix { $0.hasPrefix("    ") })
        }
        #expect(entries.count == 1, "cli-spec.yaml holds \(entries.count) conversions labelled Markdown → PDF")
        let entry = entries.first ?? []
        #expect(entry.contains("    from: [md, markdown]"), "\(entry)")
        #expect(entry.contains("    to: pdf"), "\(entry)")

        let document = try String(
            contentsOf: CLITestHelper.repoRoot.appendingPathComponent("CONVERSIONS.md"), encoding: .utf8
        )
        let rows = CLISpecConversionsDocTests.converterDetailLabels(in: document).filter { $0 == "Markdown → PDF" }
        #expect(rows.count == 1, "CONVERSIONS.md holds \(rows.count) rows labelled Markdown → PDF")
    }
}
