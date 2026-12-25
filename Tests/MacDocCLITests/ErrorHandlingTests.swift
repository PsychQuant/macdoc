import Testing
import Foundation

/// E2E 測試：錯誤處理
struct ErrorHandlingTests {

    @Test("Missing input file returns non-zero exit code")
    func missingInputFile() throws {
        let result = try CLITestHelper.convert(to: "md", input: "/nonexistent/path/file.docx")
        #expect(!result.succeeded, "should fail with non-zero exit code")
        let combined = result.stderr + result.stdout
        #expect(!combined.isEmpty, "should produce an error message")
    }

    /// spec-example: e2e-conversion-routes / subtitle fixture to Markdown
    @Test("Unsupported format pair returns non-zero exit code")
    func unsupportedFormatPair() throws {
        let input = FixtureManager.srtFile()
        // srt → md 不是支援的路由。這裡原本用 md → pdf 當例子，那條路由在 #305 之後存在了。
        let result = try CLITestHelper.convert(to: "md", input: input)
        #expect(!result.succeeded, "unsupported route should fail")
        #expect(result.stderr.contains("不支援從 .srt 轉換到 md"), "stderr: \(result.stderr)")
    }

    @Test("Missing --to flag returns argument parser error")
    func missingToFlag() throws {
        let input = FixtureManager.markdownFile()
        // 不帶 --to，直接 convert <file>
        let result = try CLITestHelper.run(["convert", input])
        #expect(!result.succeeded, "missing --to should fail")
    }

    @Test("Removed ocr command points to bestocr commands that exist (#345)")
    func removedOCRNamesExistingBestOCRCommands() throws {
        let result = try CLITestHelper.run(["ocr", "page.png"])
        #expect(result.exitCode == 2)
        #expect(result.stdout.isEmpty)

        let skill = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("plugins/macdoc/skills/macdoc/SKILL.md"), encoding: .utf8)
        for text in [result.stderr, skill] {
            #expect(text.contains("bestocr run <input>"))
            #expect(text.contains("bestocr recommend --doc-type"), "--doc-type is required by bestocr recommend")
            #expect(text.contains("bestocr consensus <input>"))
            #expect(!text.contains("bestocr ocr"), "bestocr has no ocr subcommand")
        }
    }
}
