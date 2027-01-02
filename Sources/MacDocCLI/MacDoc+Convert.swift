import ArgumentParser
import Foundation
import CommonConverterSwift
import WordToMD
import WordToHTML
import HTMLToMD
import HTMLToWord
import MDToHTML
import MDToPDF
import MDToWord
import SRTToHTML
import PDFToMD
import PDFToDOCX
import TeXToDOCX
import BibAPAToHTML
import BibAPAToJSON
import BibAPAToMD
import MarkerWordConverter
import NoteToHTML
import NoteToPDF
import NotabilityContainerDetection
import TokenCounter
import OOXMLSwift

// MARK: - Convert 子命令（textutil-compatible 統一入口）
extension MacDoc {
    struct Convert: AsyncParsableCommand {
        private enum MathOption: String, CaseIterable, ExpressibleByArgument {
            case literal
            case omath

            var converterMode: MarkdownMathMode {
                switch self {
                case .literal: .literal
                case .omath: .omath
                }
            }
        }

        static let configuration = CommandConfiguration(
            commandName: "convert",
            abstract: "Convert documents between formats (textutil-compatible)"
        )

        @Option(name: .long, help: "Target format (md, html, docx, pdf, json, marker, tokens)")
        var to: String

        @Option(help: "DOCX 文件格式：inherit 或 official；優先於新文件預設設定")
        var profile: DocumentProfileOption?

        @Option(name: .customLong("document-config"), help: "文件設定檔路徑")
        var documentConfig: String?

        @Option(name: .long, help: "Token model: gpt-4o or claude-sonnet-4-6")
        var model: String?

        @Flag(name: .long, help: "Allow sending the complete input text to a network provider")
        var allowNetwork: Bool = false

        @Option(name: .long, help: "Output file path (or directory for marker)")
        var output: String?

        @Flag(name: .long, help: "Force output to stdout")
        var stdout: Bool = false

        // 沒有全域預設值（#216）：bib／srt／note 三條路由接受的樣式互斥
        // （bib 是 minimal/web，srt 與 note 是 dark/light），任何單一預設值
        // 都會讓另一邊在沒帶 --css 時失敗。留 nil，各路由自己決定沒帶
        // --css 時要用什麼樣式。
        @Option(name: .long, help: "CSS style: minimal|web (bib), dark|light (srt)")
        var css: CSSStyle?

        @Flag(name: .long, help: "Treat soft breaks as hard line breaks")
        var hardBreaks: Bool = false

        @Flag(name: .long, help: "Output full HTML document instead of fragment")
        var full: Bool = false

        @Flag(name: .long, help: "Include YAML frontmatter metadata")
        var frontmatter: Bool = false

        @Flag(name: .long, help: "Preserve <u>/<sup>/<sub>/<mark> as raw HTML in Markdown (HTML to Markdown only; Markdown to DOCX turns <sup>/<sub> into superscript/subscript without it)")
        var htmlExtensions: Bool = false

        @Flag(name: .long, help: "Embed only images inside the folder of the Markdown file, with symbolic links followed (Markdown to PDF only)")
        var imagesWithinFolder: Bool = false

        @Flag(name: .long, help: "Convert only the article of a web page, with its formulas as TeX (HTML to Markdown only)")
        var article: Bool = false

        @Option(name: .long, help: "Markdown math mode: literal|omath (Markdown to DOCX only; default: literal)")
        private var math: MathOption?

        @Option(name: .customLong("image-ppi"), help: "Scale images with more pixels per inch than this down to it, and store those without transparency as JPEG (Markdown to PDF only; default: keep all pixels)")
        var imagePPI: Int?

        @Argument(help: "Input file")
        var input: String

        mutating func run() async throws {
            let inputURL = try validatedInputURL(input)

            let ext = inputURL.pathExtension.lowercased()
            let target = to.lowercased()

            // Markdown → PDF 自己列出不適用的選項，而且要排在下面幾個通用檢查之前：
            // 那些檢查各自只報一個選項，會讓使用者改一個、再被擋一個。
            let isMarkdownToPDF = ["md", "markdown"].contains(ext) && target == "pdf"
            if isMarkdownToPDF {
                try validateMarkdownPDFOptions()
                if let imagePPI, imagePPI < 1 {
                    throw ValidationError("--image-ppi 必須是正整數：\(imagePPI)")
                }
            } else if imagePPI != nil {
                throw ValidationError("--image-ppi 只支援 Markdown 轉 PDF")
            } else if imagesWithinFolder {
                throw ValidationError("--images-within-folder 只支援 Markdown 轉 PDF")
            }

            if (profile != nil || documentConfig != nil) && target != "docx" {
                throw ValidationError("--profile 與 --document-config 只支援轉換為 DOCX")
            }

            if math != nil && !(["md", "markdown"].contains(ext) && target == "docx") {
                throw ValidationError("--math 只支援 Markdown 轉 DOCX")
            }

            // --to tokens 由 validateTokenRouteOptions 一次列出全部不適用的選項。
            if article && target != "tokens" && !(["html", "htm"].contains(ext) && target == "md") {
                throw ValidationError("--article 只支援 HTML 轉 Markdown")
            }

            if target == "tokens" {
                try validateTokenRouteOptions()
                let outputURL = resolveOutputPath().map(URL.init(fileURLWithPath:))
                try await TokenCountCommandRunner.live.execute(
                    inputURL: inputURL,
                    modelName: model,
                    allowNetwork: allowNetwork,
                    outputURL: outputURL,
                    stdout: { FileHandle.standardOutput.write($0) },
                    stderr: { FileHandle.standardError.write($0) }
                )
                return
            }

            if model != nil || allowNetwork {
                throw ValidationError("--model 與 --allow-network 只適用於 --to tokens")
            }

            switch (ext, target) {
            case ("docx", "md"):
                try convertWordToMD(inputURL: inputURL)

            case ("docx", "html"):
                try convertWordToHTML(inputURL: inputURL)

            case ("docx", "marker"):
                try await convertWordToMarker(inputURL: inputURL)

            case ("html", "md"), ("htm", "md"):
                try convertHTMLToMD(inputURL: inputURL)

            case ("html", "pdf"), ("htm", "pdf"):
                try convertHTMLToPDF(inputURL: inputURL)

            case ("html", "docx"), ("htm", "docx"):
                try convertHTMLToWord(inputURL: inputURL)

            case ("md", "html"), ("markdown", "html"):
                try convertMDToHTML(inputURL: inputURL)

            case ("md", "docx"), ("markdown", "docx"):
                try convertMDToWord(inputURL: inputURL)

            case ("md", "pdf"), ("markdown", "pdf"):
                // 排版用的是 AppKit 的文字類別，在主執行緒上跑；async 的 run() 本身不保證在主執行緒。
                try await convertMDToPDF(inputURL: inputURL)

            case ("srt", "html"):
                try convertSRTToHTML(inputURL: inputURL)

            case ("bib", "html"):
                try convertBibToHTML(inputURL: inputURL)

            case ("bib", "md"):
                try convertBibToMD(inputURL: inputURL)

            case ("bib", "json"):
                try convertBibToJSON(inputURL: inputURL)

            case ("pdf", "md"):
                try convertPDFToMD(inputURL: inputURL)

            case ("pdf", "docx"):
                try convertPDFToWord(inputURL: inputURL)

            case ("tex", "docx"):
                try convertTeXToWord(inputURL: inputURL)

            case ("note", "html"), ("ntb", "html"):
                try rejectUnsupportedNotabilityGeneration(inputURL: inputURL)
                try convertNoteToHTML(inputURL: inputURL)

            case ("note", "pdf"), ("ntb", "pdf"):
                try rejectUnsupportedNotabilityGeneration(inputURL: inputURL)
                try convertNoteToPDF(inputURL: inputURL)

            default:
                throw ValidationError(
                    "不支援從 .\(ext) 轉換到 \(target)"
                )
            }
        }

        // MARK: - Word → Markdown

        private func convertWordToMD(inputURL: URL) throws {
            let options = ConversionOptions(
                includeFrontmatter: frontmatter,
                hardLineBreaks: hardBreaks,
                tableStyle: .pipe,
                headingStyle: .atx
            )

            let converter = WordConverter()
            if let outputPath = resolveOutputPath() {
                try converter.convertToFile(input: inputURL, output: URL(fileURLWithPath: outputPath), options: options)
            } else {
                try converter.convertToStdout(input: inputURL, options: options)
            }
        }

        // MARK: - Word → HTML

        private func convertWordToHTML(inputURL: URL) throws {
            var options = ConversionOptions.default
            options.includeFrontmatter = frontmatter

            let converter = WordHTMLConverter()
            if let outputPath = resolveOutputPath() {
                try converter.convertToFile(input: inputURL, output: URL(fileURLWithPath: outputPath), options: options)
            } else {
                try converter.convertToStdout(input: inputURL, options: options)
            }
        }

        // MARK: - Word → Marker

        private func convertWordToMarker(inputURL: URL) async throws {
            guard !stdout else {
                throw ValidationError("marker 是目錄結構，不支援 stdout 輸出")
            }

            let options = ConversionOptions(
                includeFrontmatter: frontmatter,
                hardLineBreaks: hardBreaks,
                tableStyle: .pipe,
                headingStyle: .atx
            )

            let outputDir: URL
            if let outputPath = output {
                outputDir = URL(fileURLWithPath: outputPath)
            } else {
                let inputDir = inputURL.deletingLastPathComponent()
                let baseName = inputURL.deletingPathExtension().lastPathComponent
                outputDir = inputDir.appendingPathComponent("\(baseName)_output")
            }

            let converter = MarkerWordConverter()
            let result = try await converter.convert(
                input: inputURL,
                outputDirectory: outputDir,
                options: options
            )

            FileHandle.standardError.write(Data("已寫入: \(outputDir.path)\n".utf8))
            FileHandle.standardError.write(Data("  Markdown: \(result.markdownURL.path)\n".utf8))
            FileHandle.standardError.write(Data("  Metadata: \(result.metadataURL.path)\n".utf8))
            FileHandle.standardError.write(Data("  Images:   \(result.imagesDirectory.path)\n".utf8))
        }

        // MARK: - HTML → Markdown

        private func convertHTMLToMD(inputURL: URL) throws {
            let options = ConversionOptions(
                includeFrontmatter: frontmatter,
                hardLineBreaks: hardBreaks,
                tableStyle: .pipe,
                headingStyle: .atx,
                useHTMLExtensions: htmlExtensions
            )

            let converter = HTMLConverter()
            if article {
                let converted = try converter.convertArticle(input: inputURL, options: options)
                try writeStringOutput(converted.markdown, to: resolveOutputPath())
                for formula in converted.unconvertedMath {
                    FileHandle.standardError.write(Data("警告：\(Self.message(for: formula))\n".utf8))
                }
                return
            }
            if let outputPath = resolveOutputPath() {
                try converter.convertToFile(input: inputURL, output: URL(fileURLWithPath: outputPath), options: options)
            } else {
                try converter.convertToStdout(input: inputURL, options: options)
            }
        }

        /// 標題與原因裡有網頁上的文字，所以跟檔名一樣要先換掉控制字元。
        private static func message(for formula: UnconvertedMath) -> String {
            let place = formula.heading.map { "（標題「\($0)」下）" } ?? ""
            return printable("第 \(formula.index) 個公式\(place)沒有轉成 TeX，保留原始內容：\(formula.reason)")
        }

        // MARK: - HTML → Word

        private func convertHTMLToWord(inputURL: URL) throws {
            let outputURL = try resolveDocxOutputURL(inputURL: inputURL)
            try writeProfiledDocument(HTMLToWordConverter().convertToDocument(input: inputURL), to: outputURL)
            FileHandle.standardError.write(Data("已寫入: \(outputURL.path)\n".utf8))
        }

        // MARK: - HTML → PDF

        private func convertHTMLToPDF(inputURL: URL) throws {
            let outputURL = try resolveBinaryOutputURL(inputURL: inputURL, ext: "pdf")

            // 檢查 playwright 是否可用
            guard isCommandAvailable("playwright") else {
                throw ValidationError(
                    "需要 playwright CLI：pip install playwright && playwright install chromium"
                )
            }

            // absoluteString 自動處理 percent-encoding（空格、中文等）
            let fileURL = inputURL.absoluteString

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [
                "playwright", "pdf",
                fileURL,
                outputURL.path,
                "--paper-format", "A4",
            ]

            let stderrPipe = Pipe()
            process.standardOutput = FileHandle.nullDevice
            process.standardError = stderrPipe

            try process.run()

            // 先讀 pipe 再 wait，避免 pipe buffer 滿造成 deadlock
            let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            let stderrOutput = String(data: stderrData, encoding: .utf8) ?? ""

            guard process.terminationStatus == 0 else {
                throw ValidationError(
                    "playwright pdf 失敗（exit \(process.terminationStatus)）：\(stderrOutput)"
                )
            }

            FileHandle.standardError.write(Data("已寫入: \(outputURL.path)\n".utf8))
        }

        /// 檢查外部命令是否可用
        private func isCommandAvailable(_ command: String) -> Bool {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["which", command]
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            do {
                try process.run()
                process.waitUntilExit()
                return process.terminationStatus == 0
            } catch {
                return false
            }
        }

        // MARK: - Markdown → HTML

        private func convertMDToHTML(inputURL: URL) throws {
            let htmlOptions = HTMLOptions(fullDocument: full)
            let converter = MarkdownConverter()
            let result = try converter.convert(input: inputURL, options: htmlOptions)
            try writeStringOutput(result, to: resolveOutputPath())
        }

        // MARK: - Markdown → Word

        private func convertMDToWord(inputURL: URL) throws {
            var options = ConversionOptions.default
            options.hardLineBreaks = hardBreaks

            let outputURL = try resolveDocxOutputURL(inputURL: inputURL)
            let converter = MarkdownToWordConverter(mathMode: (math ?? .literal).converterMode)
            try writeProfiledDocument(
                converter.convertToDocument(input: inputURL, options: options),
                to: outputURL,
                fittingMarkdownTables: true
            )
            FileHandle.standardError.write(Data("已寫入: \(outputURL.path)\n".utf8))
        }

        // MARK: - SRT → HTML

        private func convertSRTToHTML(inputURL: URL) throws {
            // 沒帶 --css 時用這條路由自己的預設值 dark（#216）。
            let effectiveCSS = css ?? .dark
            if effectiveCSS != .dark && effectiveCSS != .light {
                throw ValidationError("SRT → HTML 的 --css 只支援 dark 或 light")
            }

            let converter = SRTConverter()

            if full {
                let cssString = effectiveCSS == .light ? SRTCSS.light : SRTCSS.dark
                let html = try converter.convertFull(input: inputURL, css: cssString)
                try writeStringOutput(html, to: resolveOutputPath())
            } else {
                let options = ConversionOptions.default
                if let outputPath = resolveOutputPath() {
                    try converter.convertToFile(input: inputURL, output: URL(fileURLWithPath: outputPath), options: options)
                } else {
                    try converter.convertToStdout(input: inputURL, options: options)
                }
            }
        }

        // MARK: - Bib → HTML

        private func convertBibToHTML(inputURL: URL) throws {
            // 沒帶 --css 時用這條路由自己的預設值 web（#216；與改動前的全域預設值相同，行為不變）。
            let effectiveCSS = css ?? .web
            if effectiveCSS != .minimal && effectiveCSS != .web {
                throw ValidationError("Bib → HTML 的 --css 只支援 minimal 或 web")
            }

            let entries = try loadBibEntries(from: inputURL)
            let cssString = effectiveCSS == .minimal ? APACSS.minimal : APACSS.web

            let html: String
            if full {
                let body = BibToAPAHTMLFormatter.formatReferenceList(entries)
                html = """
                <!DOCTYPE html>
                <html lang="en">
                <head>
                <meta charset="UTF-8">
                <meta name="viewport" content="width=device-width, initial-scale=1.0">
                <title>APA 7 References</title>
                <style>
                \(cssString)
                </style>
                </head>
                <body>
                <div class="apa-reference-list">
                \(body)
                </div>
                </body>
                </html>
                """
            } else {
                html = BibToAPAHTMLFormatter.formatReferenceListWithCSS(entries, css: cssString)
            }

            try writeStringOutput(html, to: resolveOutputPath())
        }

        // MARK: - Bib → Markdown

        private func convertBibToMD(inputURL: URL) throws {
            let entries = try loadBibEntries(from: inputURL)
            let md = BibToAPAFormatter.formatReferenceList(entries)
            try writeStringOutput(md, to: resolveOutputPath())
        }

        // MARK: - Bib → JSON

        private func convertBibToJSON(inputURL: URL) throws {
            let entries = try loadBibEntries(from: inputURL)
            let json = try BibToAPAJSONFormatter.formatJSON(entries, prettyPrint: true)
            try writeStringOutput(json, to: resolveOutputPath())
        }

        // MARK: - PDF → Markdown

        private func convertPDFToMD(inputURL: URL) throws {
            let options = ConversionOptions(
                includeFrontmatter: frontmatter,
                hardLineBreaks: hardBreaks,
                tableStyle: .pipe,
                headingStyle: .atx
            )

            let converter = PDFToMD.PDFConverter()
            if let outputPath = resolveOutputPath() {
                try converter.convertToFile(input: inputURL, output: URL(fileURLWithPath: outputPath), options: options)
            } else {
                try converter.convertToStdout(input: inputURL, options: options)
            }
        }

        // MARK: - PDF → Word

        private func convertPDFToWord(inputURL: URL) throws {
            var options = ConversionOptions.default
            options.hardLineBreaks = hardBreaks

            let outputURL = try resolveDocxOutputURL(inputURL: inputURL)
            try writeProfiledDocument(PDFToDOCXConverter().convertToDocument(input: inputURL, options: options), to: outputURL)
            FileHandle.standardError.write(Data("已寫入: \(outputURL.path)\n".utf8))
        }

        // MARK: - TeX → Word

        private func convertTeXToWord(inputURL: URL) throws {
            let outputURL = try resolveDocxOutputURL(inputURL: inputURL)
            try writeProfiledDocument(TeXToDOCXConverter().convertToDocument(input: inputURL), to: outputURL)
            FileHandle.standardError.write(Data("已寫入: \(outputURL.path)\n".utf8))
        }

        // MARK: - Note → HTML

        private func rejectUnsupportedNotabilityGeneration(inputURL: URL) throws {
            switch NotabilityContainerDetector.classify(at: inputURL) {
            case .legacy:
                return
            case .modernFlatBuffers:
                throw ValidationError(NotabilityContainerDetector.modernContainerDiagnostic)
            case .unknown:
                guard inputURL.pathExtension.lowercased() == "ntb" else { return }
                throw ValidationError(NotabilityContainerDetector.unrecognizedNTBContainerDiagnostic)
            }
        }

        private func convertNoteToHTML(inputURL: URL) throws {
            // 沒帶 --css 時用這條路由自己的預設值 dark（#216）。
            let effectiveCSS = css ?? .dark
            if effectiveCSS != .dark && effectiveCSS != .light {
                throw ValidationError("Note → HTML 的 --css 只支援 dark 或 light")
            }

            let converter = NoteConverter()
            let theme: NoteConverter.Theme = effectiveCSS == .dark ? .dark : .light

            if stdout {
                // --stdout: 完全內嵌（base64），單一 HTML 輸出到 stdout
                if full {
                    let html = try converter.convertFull(input: inputURL, theme: theme)
                    print(html)
                } else {
                    let options = ConversionOptions.default
                    try converter.convertToStdout(input: inputURL, options: options)
                }
            } else {
                // 預設：資料夾輸出（index.html + media/）(#65)
                let outputDir: URL
                if let outputPath = output {
                    outputDir = URL(fileURLWithPath: outputPath)
                } else {
                    outputDir = inputURL.deletingPathExtension()
                }
                try converter.convertToDirectory(input: inputURL, outputDir: outputDir, theme: theme)
                FileHandle.standardError.write(Data("已寫入: \(outputDir.path)/\n".utf8))
            }
        }

        private func convertNoteToPDF(inputURL: URL) throws {
            let converter = NoteToPDFConverter()
            let pdfData = try converter.convert(input: inputURL)

            let outputURL: URL
            if let outputPath = output {
                outputURL = URL(fileURLWithPath: outputPath)
            } else {
                outputURL = inputURL.deletingPathExtension().appendingPathExtension("pdf")
            }

            try pdfData.write(to: outputURL)
            FileHandle.standardError.write(Data("已寫入: \(outputURL.path)\n".utf8))
        }

        // MARK: - Markdown → PDF

        @MainActor
        private func convertMDToPDF(inputURL: URL) throws {
            // 先決定輸出路徑：--stdout 在這裡被拒絕，轉換還沒開始。
            let outputURL = try resolveBinaryOutputURL(inputURL: inputURL, ext: "pdf")
            let converted: MarkdownPDFConverter.Output
            do {
                var converter = MarkdownPDFConverter()
                converter.imageScope = imagesWithinFolder ? .sourceDirectory : .anywhere
                converter.maximumImagePPI = imagePPI
                converted = try converter.convert(input: inputURL)
                try converted.data.write(to: outputURL)
            } catch {
                throw PrintableError(description: Self.printable(MacDoc.message(for: error)))
            }
            FileHandle.standardError.write(Data("已寫入: \(Self.printable(outputURL.path))\n".utf8))
            for warning in converted.warnings {
                FileHandle.standardError.write(Data("警告：\(Self.message(for: warning))\n".utf8))
            }
        }

        /// 轉換器只回報發生了什麼；怎麼對使用者說由這裡決定。
        private static func message(for warning: ConversionWarning) -> String {
            switch warning {
            case .networkImageNotFetched(let url):
                return "不下載網路圖片，改顯示替代文字：\(printable(url))"
            case .imageNotFound(let path):
                return "找不到圖片：\(printable(path))"
            case .imageUnreadable(let path):
                return "無法讀取圖片：\(printable(path))"
            case .imageOutsideDirectory(let path):
                return "圖片在 Markdown 檔的資料夾之外，改顯示替代文字：\(printable(path))"
            case .linkNotWritten(let url):
                return "不寫入這種連結，只保留文字：\(printable(url))"
            case .pageOverflow(let page):
                // 排版引擎的頁碼從 0 起算，給人看的從 1 起算。
                return "第 \(page + 1) 頁有表格列超過一頁的高度，內容可能沒有完整顯示"
            }
        }

        /// 錯誤訊息裡的檔名也可能含控制字元；換掉之後以原本的方式結束。
        private struct PrintableError: Error, CustomStringConvertible {
            let description: String
        }

        /// 路徑、網址與檔名可能含換行、終端機的控制序列，或改變顯示方向的字元。印出前
        /// 換成 `\u{XX}` 的寫法，一則訊息就維持一行，看到的順序也是真正的順序。
        private static func printable(_ text: String) -> String {
            var result = ""
            for scalar in text.unicodeScalars {
                if changesDisplay(scalar) {
                    result += "\\u{" + String(scalar.value, radix: 16, uppercase: true) + "}"
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
            return result
        }

        /// 控制字元、行分隔與段落分隔字元（U+2028、U+2029），以及方向控制字元
        /// （Unicode 的 Bidi_Control 屬性）。
        private static func changesDisplay(_ scalar: Unicode.Scalar) -> Bool {
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator:
                return true
            default:
                return scalar.properties.isBidiControl
            }
        }

        /// Markdown → PDF 用不到的選項一律拒絕並點名，不默默忽略：被忽略的選項看起來
        /// 會像是輸出有 bug。
        private func validateMarkdownPDFOptions() throws {
            var unsupported: [String] = []
            if css != nil { unsupported.append("--css") }
            if full { unsupported.append("--full") }
            if frontmatter { unsupported.append("--frontmatter") }
            if hardBreaks { unsupported.append("--hard-breaks") }
            if htmlExtensions { unsupported.append("--html-extensions") }
            if article { unsupported.append("--article") }
            if math != nil { unsupported.append("--math") }
            if profile != nil { unsupported.append("--profile") }
            if documentConfig != nil { unsupported.append("--document-config") }
            if model != nil { unsupported.append("--model") }
            if allowNetwork { unsupported.append("--allow-network") }
            guard unsupported.isEmpty else {
                throw ValidationError(
                    "Markdown → PDF 不支援這些選項：\(unsupported.joined(separator: ", "))"
                )
            }
        }

        // MARK: - Helpers

        private func validateTokenRouteOptions() throws {
            var unsupported: [String] = []
            // css 已無全域預設值（#216），所以「有沒有給 --css」直接看是否為 nil，
            // 不再需要跟舊的全域預設值 .web 比較。
            if css != nil { unsupported.append("--css") }
            if hardBreaks { unsupported.append("--hard-breaks") }
            if full { unsupported.append("--full") }
            if frontmatter { unsupported.append("--frontmatter") }
            if htmlExtensions { unsupported.append("--html-extensions") }
            if article { unsupported.append("--article") }
            guard unsupported.isEmpty else {
                throw ValidationError(
                    "--to tokens 不支援格式轉換選項：\(unsupported.joined(separator: ", "))"
                )
            }
        }

        /// Resolve the output path: --stdout forces nil (stdout), overriding --output.
        /// If neither is specified, defaults to stdout.
        private func resolveOutputPath() -> String? {
            if stdout { return nil }
            return output
        }

        /// Resolve the output path with auto-generated fallback.
        /// --stdout forces stdout; --output uses specified path;
        /// otherwise auto-generates same name with target extension in same directory.
        private func resolveOutputPath(inputURL: URL, ext: String) -> String? {
            if stdout { return nil }
            if let outputPath = output { return outputPath }
            return inputURL.deletingPathExtension().appendingPathExtension(ext).path
        }

        /// Resolve the output URL for binary formats (docx, pdf).
        /// --stdout is not supported; without --output, auto-generates same name with target extension.
        private func resolveBinaryOutputURL(inputURL: URL, ext: String) throws -> URL {
            if stdout {
                throw ValidationError("\(ext) 是二進位格式，不支援 stdout 輸出")
            }
            if let outputPath = output {
                return URL(fileURLWithPath: outputPath)
            }
            return inputURL.deletingPathExtension().appendingPathExtension(ext)
        }

        /// Convenience for docx output (backward compat).
        private func resolveDocxOutputURL(inputURL: URL) throws -> URL {
            try resolveBinaryOutputURL(inputURL: inputURL, ext: "docx")
        }

        /// - Parameter fittingMarkdownTables: 只有 Markdown → Word 傳 `true`（#402）。Markdown 的表格是固定版面，
        ///   欄寬在轉換時依轉換器自己的紙張與邊界分配；文件設定換掉紙張大小與邊界之後，要依寫出的檔案實際的
        ///   版面重新分配，否則表格可能超出右邊界。其他三條路由的表格不是這樣產生的，維持原樣。
        private func writeProfiledDocument(
            _ converted: WordDocument,
            to outputURL: URL,
            fittingMarkdownTables: Bool = false
        ) throws {
            var document = converted
            defer { document.close() }
            let store = DocumentProfileStore(configURL: documentConfig.map { URL(fileURLWithPath: $0) } ?? DocumentProfileStore.defaultConfigURL)
            if let selected = try store.resolve(explicit: profile?.kind, context: .newDocument) {
                try document.applyFormattingProfile(selected, context: .newDocument)
                if fittingMarkdownTables {
                    // 套用之後才知道實際的版面。欄寬要在套用之前改：套用之後再改，document.xml 會改由
                    // 模型重新寫出，文件設定放進分節、模型不保存的內容（例如 w:pgSz 的 w:code）就不見了。
                    // 所以拿轉換出來的文件依套用後的版面重新分配欄寬，欄寬有變才再套用一次。
                    var refitted = converted
                    if MarkdownToWordConverter.fitTableWidths(in: &refitted, toPageOf: document.sectionProperties) {
                        try refitted.applyFormattingProfile(selected, context: .newDocument)
                        document = refitted
                    }
                }
            }
            let fm = FileManager.default
            func checkDestination() throws {
                var isDirectory: ObjCBool = false
                if fm.fileExists(atPath: outputURL.path, isDirectory: &isDirectory), isDirectory.boolValue {
                    throw ValidationError("輸出路徑是目錄：\(outputURL.path)")
                }
                if WordLock.isLockedByWord(outputURL) {
                    throw SyncError.fileLockedByWord(lockURL: WordLock.lockFileURL(for: outputURL))
                }
            }
            try checkDestination()
            let staging = outputURL.deletingLastPathComponent()
                .appendingPathComponent(".\(outputURL.lastPathComponent).profile-staging-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            defer { try? fm.removeItem(at: staging) }
            let stagedFile = staging.appendingPathComponent("document.docx")
            try DocxWriter.write(document, to: stagedFile)
            // Inspect the final profiled package before its first publication.
            var checked = try DocxReader.read(from: stagedFile)
            checked.close()
            try checkDestination()
            if fm.fileExists(atPath: outputURL.path) {
                _ = try fm.replaceItemAt(outputURL, withItemAt: stagedFile)
            } else {
                try fm.moveItem(at: stagedFile, to: outputURL)
            }
        }

        private func loadBibEntries(from inputURL: URL) throws -> [BibEntry] {
            let bibFile = try checkedBibFile(at: inputURL.path)
            return bibFile.entries
        }
    }
}
