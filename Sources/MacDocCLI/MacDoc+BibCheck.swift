import ArgumentParser
import BibAPAToHTML
import Foundation

// Checking and correcting a .bib file (#379). These replace the che-biblatex-mcp server, on the same library.
// To read, add, change or delete an entry there is no command: a .bib file is text, and `bib validate` checks the result.
// `bib_import` is not here either: its parser loses the journal after a title with a question mark, and joins authors wrongly.

/// The entries of a file, or those with the given keys. A key that is not there, or a file without entries, is an error:
/// otherwise "nothing found" would read as "nothing wrong".
private func entriesToCheck(_ path: String, keys: [String]) throws -> [BibEntry] {
    let entries = try BibParser.parse(filePath: validatedInputURL(path).path).entries
    guard !entries.isEmpty else { throw ValidationError("檔案裡沒有任何 entry: \(path)") }
    let missing = keys.filter { key in !entries.contains { $0.key == key } }
    guard missing.isEmpty else { throw ValidationError("找不到指定的 entry keys: \(missing.joined(separator: ", "))") }
    return keys.isEmpty ? entries : entries.filter { keys.contains($0.key) }
}

extension MacDoc.Bib {
    struct Validate: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "validate",
            abstract: "檢查 entry 是否符合 APA 7 的欄位要求；有錯誤時結束碼為 1，只有警告時為 0"
        )

        @Argument(help: "輸入 .bib 檔案路徑")
        var input: String

        @Option(name: .long, help: "只檢查指定 entry key（可多次使用）")
        var key: [String] = []

        mutating func run() throws {
            let entries = try entriesToCheck(input, keys: key)
            let issues = entries.flatMap { BibValidator.validate(entry: $0) }
            let errors = issues.filter { $0.severity == .error }.count
            issues.forEach { print($0.description) }
            print("\(entries.count) 筆 entries：\(errors) 個錯誤，\(issues.count - errors) 個警告")
            if errors > 0 { throw ExitCode.failure }
        }
    }

    struct Fix: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "fix",
            abstract: "依 APA 7 修正 entry 的類型、欄位名稱、作者與日期格式；預設只顯示，不寫入"
        )

        @Argument(help: "輸入 .bib 檔案路徑")
        var input: String

        @Option(name: .long, help: "只修正指定 entry key（可多次使用）")
        var key: [String] = []

        @Flag(name: .long, help: "把修正寫回檔案")
        var apply: Bool = false

        mutating func run() throws {
            let entries = try entriesToCheck(input, keys: key)
            let path = try validatedInputURL(input).path
            var content = try String(contentsOfFile: path, encoding: .utf8)
            var changed = 0, skipped = 0
            for entry in entries {
                let result = APARuleEngine.fix(entry: entry)
                guard result.hasChanges else { continue }
                print(result.summary)
                // Notes on what is missing are no reason to write the entry anew.
                guard result.actions.contains(where: { $0.kind != .warning }) else { continue }
                if Self.wouldLoseText(entry) {
                    skipped += 1
                    print("  未修正：這筆有註解、縮寫或以 # 相接的值，重寫會遺失，請手動修改")
                    continue
                }
                changed += 1
                let fixed = BibWriter.serialize(result.fixedEntry)
                print(fixed)
                content = content.replacingOccurrences(of: entry.rawText, with: fixed)
            }
            if apply && changed > 0 { try content.write(toFile: path, atomically: true, encoding: .utf8) }
            let left = skipped > 0 ? "，\(skipped) 筆需要手動修改" : ""
            print("\(entries.count) 筆 entries：\(changed) 筆\(apply ? "已修正" : "可以修正")\(left)" + (apply || changed == 0 ? "" : "（尚未寫入，加上 --apply 才會寫回）"))
        }

        /// The writer puts every value in braces and knows no comments. So `month = jan` would become the text "jan".
        static func wouldLoseText(_ entry: BibEntry) -> Bool {
            [#"(?m)^\s*%"#, #"(?m)(^|,)\s*[\w-]+\s*=\s*[A-Za-z]"#, #"["}\w]\s*#\s*["{\w]"#]
                .contains { entry.rawText.range(of: $0, options: .regularExpression) != nil }
        }
    }

    struct DiffZotero: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "diff-zotero",
            abstract: "比對 .bib 檔案與本機的 Zotero 資料庫（先比 DOI，再比標題；只讀取）"
        )

        @Argument(help: "輸入 .bib 檔案路徑")
        var input: String

        @Option(name: .long, help: "zotero.sqlite 的路徑（預設自動尋找）")
        var database: String?

        mutating func run() throws {
            let bibFile = try BibParser.parse(filePath: validatedInputURL(input).path)
            guard let path = try database.map({ try validatedInputURL($0).path }) ?? ZoteroLiteReader.findDatabase() else {
                throw ValidationError("找不到 Zotero 資料庫，請用 --database 指定 zotero.sqlite 的路徑")
            }
            print(BibZoteroDiff.diff(bibFile: bibFile, zoteroItems: try ZoteroLiteReader.readItems(dbPath: path)).summary)
        }
    }
}
