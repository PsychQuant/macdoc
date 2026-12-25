import ArgumentParser
import DocxSchema
import Foundation

extension MacDoc.Docx {
    struct Validate: ParsableCommand {
        static var configuration = CommandConfiguration(
            commandName: "validate",
            abstract: "依 WordprocessingML 的 schema 檢查 .docx",
            discussion: """
                檢查元素順序、必要屬性與屬性值。給 --original 時只檢查和原檔不同的 part，原檔本來就有的問題不報。
                符合 schema 不代表 Word 一定打得開。

                schema 檔不隨 macdoc 提供：從 https://ecma-international.org/publications-and-standards/standards/ecma-376/ \
                下載第 5 版的 Part 4，解開裡面的 OfficeOpenXML-XMLSchema-Transitional.zip，再用 --schemas 指定那個目錄。
                """
        )

        @Argument(help: "要檢查的 .docx")
        var input: String

        @Option(name: .long, help: "放 ECMA-376 第 5 版 Part 4（Transitional）.xsd 檔的目錄（預設：~/.config/macdoc/schemas/docx）")
        var schemas: String?

        @Option(name: .long, help: "改動前的 .docx；只報它沒有的問題")
        var original: String?

        func run() throws {
            let inputURL = try validatedInputURL(input), originalURL = try original.map(validatedInputURL)
            let directory = schemas.map { URL(fileURLWithPath: $0) }
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/macdoc/schemas/docx")
            let report: SchemaCheck.Report
            do {
                report = try SchemaCheck(schemas: SchemaSet(directory: directory)).check(inputURL, original: originalURL)
            } catch let error as DocxSchemaError {
                throw ValidationError(Self.text(error))
            }
            for violation in report.violations { print(Self.text(violation)) }
            print(Self.summary(report, hasOriginal: original != nil))
            guard report.violations.isEmpty, report.incompleteParts.isEmpty, report.missedParts.isEmpty, original != nil || !report.checkedParts.isEmpty else {
                throw ExitCode.failure
            }
        }

        static func text(_ violation: SchemaViolation) -> String {
            let reason: String
            switch violation.kind {
            case .malformedXML: reason = "XML 格式不正確"
            case .unexpectedElement: reason = "這裡不能有這個元素，或順序不對"
            case .missingElement: reason = "缺少必要的子元素"
            case .unexpectedAttribute: reason = "不能有這個屬性"
            case .missingAttribute: reason = "缺少必要的屬性"
            case .invalidValue: reason = "屬性或內容的值不允許"
            case .other: reason = "不符合 schema"
            }
            return "\(violation.part)：\(violation.path)\n  \(reason)（\(violation.message)）"
        }

        static func summary(_ report: SchemaCheck.Report, hasOriginal: Bool) -> String {
            var lines: [String] = []
            let new = hasOriginal ? "新增的問題" : "問題"
            if !report.violations.isEmpty {
                lines.append("不符合 schema：\(report.violations.count) 個\(new)。")
            } else if !report.incompleteParts.isEmpty || !report.missedParts.isEmpty {
                lines.append("沒有檢查完，不能說符合 schema。")
            } else if !report.checkedParts.isEmpty {
                lines.append(hasOriginal ? "沒有新增不符合 schema 的地方。" : "檢查過的 part 都符合 schema。這不代表 Word 一定打得開。")
            } else if hasOriginal, report.uncheckedParts.isEmpty {
                lines.append("和原檔比，沒有改動的 XML part。")
            } else {
                lines.append("沒有可以檢查的 part。")
            }
            if report.knownViolations > 0 { lines.append("原檔本來就有的問題：\(report.knownViolations) 個。") }
            if !report.checkedParts.isEmpty { lines.append("已檢查：\(report.checkedParts.joined(separator: "、"))") }
            if !report.incompleteParts.isEmpty {
                lines.append("沒有檢查完：\(report.incompleteParts.joined(separator: "、"))。放錯位置的元素裡面無法檢查，或放錯位置的元素太多。")
            }
            if !report.missedParts.isEmpty {
                lines.append("應該檢查但無法檢查：\(report.missedParts.joined(separator: "、"))。主文件或原檔中可以檢查的 part 必須是 Transitional WordprocessingML。")
            }
            if !report.partsWithSkippedChoices.isEmpty {
                lines.append("只檢查了給舊版 Word 的替代內容（新版的文字方塊等不在 schema 裡）：\(report.partsWithSkippedChoices.joined(separator: "、"))")
            }
            if !report.uncheckedParts.isEmpty {
                lines.append("沒有檢查（不是 Transitional WordprocessingML）：\(report.uncheckedParts.joined(separator: "、"))")
            }
            return lines.joined(separator: "\n")
        }

        static func text(_ error: DocxSchemaError) -> String {
            switch error {
            case .schemasNotFound(let path):
                return "目錄裡沒有 Transitional WordprocessingML 的 wml.xsd: \(path)。請下載 ECMA-376 第 5 版的 Part 4，做法見 macdoc docx validate --help"
            case .wrongEdition(let namespace):
                return "目錄裡有兩個以上的 .xsd 定義 \(namespace)；這是 ECMA-376 第 1 版的樣子，請改用第 5 版的 Part 4"
            case .unusableSchemas(let message): return "schema 檔無法使用: \(message)"
            case .unreadablePackage(let path): return "無法讀取這個 .docx: \(path)"
            }
        }
    }
}
