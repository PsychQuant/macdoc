import ArgumentParser
import BibAPAToHTML
import Foundation

// Checking and correcting a .bib file (#379). These replace the che-biblatex-mcp server, on the same library.
// To read, add, change or delete an entry there is no command: a .bib file is text, and `bib validate` checks the result.
// `bib_import` is not here either: its parser loses the journal after a title with a question mark, and joins authors wrongly.

/// The entries of a file, or those with the given keys. A key that is not there, or a file without entries, is an error:
/// otherwise "nothing found" would read as "nothing wrong".
private func entriesToCheck(_ path: String, keys: [String]) throws -> (BibParseResult, [Int]) {
    let parsed = try checkedBibInput(at: validatedInputURL(path).path)
    let entries = parsed.file.entries
    guard !entries.isEmpty else { throw ValidationError("檔案裡沒有任何 entry: \(path)") }
    let missing = keys.filter { key in !entries.contains { $0.key == key } }
    guard missing.isEmpty else { throw ValidationError("找不到指定的 entry keys: \(missing.joined(separator: ", "))") }
    return (parsed, entries.indices.filter { keys.isEmpty || keys.contains(entries[$0].key) })
}

/// Runs `body` while no other macdoc writes to the file, so that two runs do not take back each other's changes.
/// Programs that take no lock, such as editors, are not kept out. A volume without locks does not stop the work.
private func whileLocked(_ path: String, _ body: () throws -> Void) throws {
    let deadline = Date() + 10
    while Date() < deadline {
        let descriptor = open(path, O_RDONLY)
        guard descriptor >= 0 else { throw ValidationError("檔案打不開，沒有寫入: \(path)") }
        defer { close(descriptor) }
        if flock(descriptor, LOCK_EX | LOCK_NB) != 0, [EWOULDBLOCK, EINTR].contains(errno) {
            usleep(50_000)
            continue
        }
        // The run before this one has put a new file in this place: then this is the lock of the old one.
        var locked = stat(), current = stat()
        guard fstat(descriptor, &locked) == 0, stat(path, &current) == 0,
              locked.st_ino == current.st_ino, locked.st_dev == current.st_dev else { continue }
        return try body()
    }
    throw ValidationError("另一個程式一直鎖著這個檔案，沒有寫入: \(path)")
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
            let (parsed, indices) = try entriesToCheck(input, keys: key)
            let entries = indices.map { parsed.file.entries[$0] }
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
            // The file itself and not a link to it, because a write puts a new file in the place of the path.
            let path = try validatedInputURL(input).resolvingSymlinksInPath().path
            if apply { try whileLocked(path) { try fix(path) } } else { try fix(path) }
        }

        private func fix(_ path: String) throws {
            let (parsed, indices) = try entriesToCheck(path, keys: key)
            let text = parsed.file.rawContent
            let defaultNewline = text.first(where: Self.isLineBreak) ?? "\n"
            var cursor = text.startIndex
            var output = ""
            var changed = 0, skipped = 0
            for index in indices {
                let entry = parsed.file.entries[index]
                let result = APARuleEngine.fix(entry: entry)
                guard result.hasChanges else { continue }
                print(result.summary)
                // Notes on what is missing are no reason to write the entry anew.
                guard result.actions.contains(where: { $0.kind != .warning }) else { continue }
                if Self.wouldLoseText(entry) || Self.wouldLoseField(entry, fixed: result.fixedEntry) {
                    skipped += 1
                    print("  未修正：這筆有註解、縮寫、重複或意義相同的欄位，或以 # 相接的值，重寫會遺失，請手動修改")
                    continue
                }
                let fixed = BibWriter.serialize(result.fixedEntry)
                guard Self.readsBack(fixed, as: result.fixedEntry) else {
                    skipped += 1
                    print("  未修正：這筆重寫後讀不回相同的內容，請先檢查值裡的大括號是否成對，再手動修改")
                    continue
                }
                print(fixed)
                // Splice into the immutable parse snapshot. Never index a
                // second read that may already be shorter or have moved.
                let range = parsed.entryRanges[index]
                let following = text[range.upperBound...].first
                let newline = entry.rawText.first(where: Self.isLineBreak)
                    ?? following.flatMap { Self.isLineBreak($0) ? $0 : nil } ?? defaultNewline
                output += text[cursor..<range.lowerBound]
                for ch in fixed { output.append(ch == "\n" ? newline : ch) }
                cursor = range.upperBound
                changed += 1
            }
            if apply && changed > 0 {
                output += text[cursor...]
                // The whole file must still have the same entries, the unchanged ones included.
                let written = BibParser.parseWithRanges(content: output)
                guard written.unreadEntryLines.isEmpty, written.file.entries.map(\.key) == parsed.file.entries.map(\.key) else {
                    throw ValidationError("修正後的內容讀不回相同的 entry，沒有寫入")
                }
                try Self.writeIfUnchanged(output, replacing: text, at: path)
            }
            let left = skipped > 0 ? "，\(skipped) 筆需要手動修改" : ""
            print("\(indices.count) 筆 entries：\(changed) 筆\(apply ? "已修正" : "可以修正")\(left)" + (apply || changed == 0 ? "" : "（尚未寫入，加上 --apply 才會寫回）"))
        }

        static func writeIfUnchanged(_ output: String, replacing snapshot: String, at path: String) throws {
            // A hard link must keep the same inode or the names would diverge.
            let names = try FileManager.default.attributesOfItem(atPath: path)[.referenceCount] as? Int ?? 1
            let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
            // Reading a file as text can leave out its byte order mark. It is no change, and stays in the file.
            let mark = "\u{FEFF}"
            let left = bytes.starts(with: mark.utf8) && !snapshot.utf8.starts(with: mark.utf8) ? mark : ""
            guard bytes.dropFirst(left.utf8.count).elementsEqual(snapshot.utf8) else {
                throw ValidationError("檔案在執行期間改變了，沒有寫入")
            }
            try (left + output).write(toFile: path, atomically: names < 2, encoding: .utf8)
        }

        /// `Character.isNewline` also accepts U+2028, form feed and others, which are text inside a value.
        private static func isLineBreak(_ ch: Character) -> Bool { ch == "\n" || ch == "\r\n" || ch == "\r" }

        /// The writer puts every value in braces, so `month = jan` would become the text "jan". It knows no comments, joined
        /// values or repeated fields: written as it was read, the entry must still have all its characters.
        static func wouldLoseText(_ entry: BibEntry) -> Bool {
            func characters(_ text: String) -> String { text.lowercased().filter { !$0.isWhitespace && !"{}\",".contains($0) } }
            return characters(entry.rawText) != characters(BibWriter.serialize(entry))
                || entry.fields.keys.contains { $0.range(of: #"^[\w:+-]+$"#, options: .regularExpression) == nil }
                || entry.rawText.range(of: #"(?m)(^|,)\s*[\w-]+\s*=\s*[A-Za-z]"#, options: .regularExpression) != nil
                || entry.fields.pairs.contains { isJoined($0.value, in: entry.rawText) }
        }

        /// `title` and `Title`, or `journal` and `journaltitle`, become one field, and only one of two values can stay.
        /// A year that the full date has as well is no loss.
        static func wouldLoseField(_ entry: BibEntry, fixed: BibEntry) -> Bool {
            let groups = Dictionary(grouping: entry.fields.pairs) { pair -> String in
                let name = pair.key.uppercased()
                return APADataModel.fieldAliases[name] ?? name
            }
            return groups.contains { name, pairs in
                let kept = name == "DATE" ? fixed.date : nil
                return Set(pairs.map(\.value)).count > 1 && !pairs.allSatisfy { kept?.hasPrefix($0.value) == true }
            }
        }

        /// A value with an abbreviation is read as written: `"10~" # jan`. A `#` of a text is inside its delimiters.
        private static func isJoined(_ value: String, in rawText: String) -> Bool {
            value.contains("#") && !rawText.contains("{\(value)}") && !rawText.contains("\"\(value)\"")
        }

        /// A brace that has no partner is text in a quoted value, but would end the value between the braces of the writer.
        static func readsBack(_ text: String, as entry: BibEntry) -> Bool {
            let parsed = BibParser.parseWithRanges(content: text)
            guard parsed.unreadEntryLines.isEmpty, parsed.file.entries.count == 1, let read = parsed.file.entries.first else { return false }
            return read.key == entry.key && read.normalizedType == entry.normalizedType
                && read.fields.pairs.map { $0.key.uppercased() } == entry.fields.pairs.map { $0.key.uppercased() }
                && read.fields.pairs.map(\.value) == entry.fields.pairs.map(\.value)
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
            let bibFile = try checkedBibFile(at: validatedInputURL(input).path)
            guard let path = try database.map({ try validatedInputURL($0).path }) ?? ZoteroLiteReader.findDatabase() else {
                throw ValidationError("找不到 Zotero 資料庫，請用 --database 指定 zotero.sqlite 的路徑")
            }
            print(BibZoteroDiff.diff(bibFile: bibFile, zoteroItems: try ZoteroLiteReader.readItems(dbPath: path)).summary)
        }
    }
}
