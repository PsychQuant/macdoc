import Foundation
import XCTest
@testable import MacDocCLI

/// `macdoc bib validate`, `fix` and `diff-zotero` (#379).
final class BibCheckCommandTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("bib-check-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func file(_ text: String) throws -> String {
        let url = folder.appendingPathComponent("refs.bib")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url.path
    }

    private func bib(_ arguments: String...) throws -> CLIResult { try CLITestHelper.run(["bib"] + arguments) }

    private let good = """
    @ARTICLE{good,
      AUTHOR = {Doe, Jane},
      TITLE = {A title},
      JOURNALTITLE = {A Journal},
      DATE = {2020},
      VOLUME = 1,
      DOI = {10.1/x},
      TYPE = {Journal Article},
    }
    """
    private let noDate = "@ARTICLE{bad,\n  AUTHOR = {Doe, Jane},\n  TITLE = {T},\n  JOURNALTITLE = {J},\n}"
    private let old = "@article{old,\n  author = {Jane Doe; John Roe},\n  title = {T},\n  journal = {J},\n  year = {2020},\n}"

    func testValidateFailsOnlyForErrors() throws {
        var result = try bib("validate", file(good))
        XCTAssertEqual(result.exitCode, 0, result.stderr)
        XCTAssertEqual(result.stdout, "1 筆 entries：0 個錯誤，0 個警告\n")

        // A warning alone.
        result = try bib("validate", file(good.replacingOccurrences(of: "  DOI = {10.1/x},\n", with: "")))
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertTrue(result.stdout.contains("[WARNING] [good] Missing recommended field: DOI"))

        let both = try file(good + "\n\n" + noDate)
        result = try bib("validate", both)
        XCTAssertEqual(result.exitCode, 1)
        XCTAssertTrue(result.stdout.contains("[ERROR] [bad] Missing required field: DATE"))
        XCTAssertEqual(try bib("validate", both, "--key", "good").exitCode, 0)
    }

    func testNothingToCheckIsNoSuccess() throws {
        XCTAssertNotEqual(try bib("validate", file("% nothing\n")).exitCode, 0)
        let result = try bib("validate", file(good), "--key", "good", "--key", "gone")
        XCTAssertNotEqual(result.exitCode, 0)
        XCTAssertTrue(result.stderr.contains("gone"))
        XCTAssertNotEqual(try bib("validate", folder.path + "/none.bib").exitCode, 0)
    }

    func testFixWritesOnlyWhenAsked() throws {
        let text = "% kept\n" + good + "\n\n" + old + "\n"
        let path = try file(text)
        let shown = try bib("fix", path)
        XCTAssertEqual(shown.exitCode, 0, shown.stderr)
        XCTAssertTrue(shown.stdout.contains("AUTHOR = {Doe, J. and Roe, J.}"), shown.stdout)
        XCTAssertTrue(shown.stdout.contains("--apply"))
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), text)

        XCTAssertEqual(try bib("fix", path, "--apply").exitCode, 0)
        let written = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(written.hasPrefix("% kept\n" + good + "\n\n@ARTICLE{old,"), written)
        XCTAssertTrue(written.contains("JOURNALTITLE = {J}") && written.contains("DATE = 2020"), written)
        XCTAssertTrue(try bib("fix", path, "--apply").stdout.contains("0 筆已修正"))
    }

    func testFixLeavesWhatItWouldDamage() throws {
        for line in ["month = jan", "% a note", "note = \"a\" # \"b\"", "publisher = acm # { Press}",
                     "volume = {1}, % a note", "note = {a},\n  note = {b}",
                     "month = \"10~\" # jan", "volume = 12 # \"a, b\"", "pages = 1 # \", \" # 9", "note = \"x } y\""] {
            let text = old.replacingOccurrences(of: "  title = {T},", with: "  title = {T},\n  \(line),")
            let path = try file(text)
            let result = try bib("fix", path, "--apply")
            XCTAssertEqual(result.exitCode, 0, result.stderr)
            XCTAssertTrue(result.stdout.contains("1 筆需要手動修改"), line)
            XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), text, line)
        }
    }

    /// The two become one field when the entry is written, and one value would be lost.
    func testFixLeavesAnEntryWithTwoFieldsOfTheSameMeaning() throws {
        for line in ["Title = {U}", "journaltitle = {K}", "date = {2021-05}"] {
            let text = old.replacingOccurrences(of: "  title = {T},", with: "  title = {T},\n  \(line),")
            let path = try file(text)
            let result = try bib("fix", path, "--apply")
            XCTAssertEqual(result.exitCode, 0, result.stderr)
            XCTAssertTrue(result.stdout.contains("1 筆需要手動修改"), line)
            XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), text, line)
        }
        // With the same value in both, or the year in the full date as well, there is nothing to lose.
        for line in ["journaltitle = {J}", "date = {2020-05}"] {
            let path = try file(old.replacingOccurrences(of: "  title = {T},", with: "  title = {T},\n  \(line),"))
            XCTAssertTrue(try bib("fix", path, "--apply").stdout.contains("1 筆已修正"), line)
        }
    }

    func testPercentSignsInAnUnbracedAddressAreKept() throws {
        let path = try file("@misc{web, url = http://x.org/a%20b, year = 2020}\n@misc{off, note = 50% off, year = 2020}\n")
        let result = try bib("list", path)
        XCTAssertNotEqual(result.exitCode, 0, result.stdout)
        XCTAssertTrue(result.stderr.contains("第 2 行") && result.stderr.contains("共 1 筆"), result.stderr)
        XCTAssertEqual(try bib("list", file("@misc{web, url = http://x.org/a%20b, year = 2020}\n")).stdout, "web\n")
    }

    func testTextOutsideEntriesThatLooksLikeAFieldIsExplained() throws {
        let result = try bib("list", file("Version = 3\n" + good))
        XCTAssertNotEqual(result.exitCode, 0, result.stdout)
        XCTAssertTrue(result.stderr.contains("第 1 行") && result.stderr.contains("條目外"), result.stderr)
        XCTAssertEqual(try bib("list", file("% Version = 3\n" + good)).stdout, "good\n")
    }

    func testLiteralInchMarkKeepsNextEntryDuringListingValidationAndFix() throws {
        let text = old.replacingOccurrences(of: "{T}", with: #"{A 5" disk}"#) + "\n\n" + good + "\n"
        let path = try file(text)
        let listed = try bib("list", path)
        XCTAssertEqual(listed.exitCode, 0, listed.stderr)
        XCTAssertEqual(listed.stdout, "old\ngood\n")
        XCTAssertEqual(try bib("validate", path, "--key", "good").exitCode, 0)
        let fixed = try bib("fix", path, "--apply", "--key", "old")
        XCTAssertEqual(fixed.exitCode, 0, fixed.stderr)
        let written = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(written.contains(#"TITLE = {A 5" disk}"#), written)
        XCTAssertTrue(written.hasSuffix("\n\n" + good + "\n"), written)
    }

    func testListingIgnoresExamplesInsideMultilineComments() throws {
        let text = "@comment{\n@article{example, title={T}}\n}\n" + good
        let result = try bib("list", file(text))
        XCTAssertEqual(result.exitCode, 0, result.stderr)
        XCTAssertEqual(result.stdout, "good\n")
    }

    func testTruncatedFinalRecordStopsAllReadersBeforeOutput() throws {
        let path = try file(good + "\n@article{bad, title = {No closing brace")
        let output = folder.appendingPathComponent("refs.md")
        try "untouched".write(to: output, atomically: true, encoding: .utf8)
        for arguments in [
            ["bib", "list", path], ["bib", "to-html", path], ["bib", "to-json", path, "--key", "good"],
            ["bib", "to-md", path, "--output", output.path], ["convert", "--to", "md", path, "--stdout"],
            ["bib", "validate", path], ["bib", "fix", path, "--apply"], ["bib", "diff-zotero", path]
        ] {
            let result = try CLITestHelper.run(arguments)
            XCTAssertNotEqual(result.exitCode, 0, result.stdout)
            XCTAssertTrue(result.stderr.contains("第 10 行"), result.stderr)
            XCTAssertTrue(result.stdout.isEmpty, result.stdout)
        }
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "untouched")
    }

    func testEntriesThatCannotBeReadAreNotLost() throws {
        for value in ["{An { open brace}", "\"An open quote"] {
            let text = old.replacingOccurrences(of: "{T}", with: value) + "\n\n" + good + "\n"
            let path = try file(text)
            for arguments in [["validate", path], ["fix", path, "--apply"], ["fix", path, "--apply", "--key", "old"]] {
                let result = try CLITestHelper.run(["bib"] + arguments)
                XCTAssertNotEqual(result.exitCode, 0, result.stdout)
                XCTAssertTrue(result.stderr.contains("第 8 行"), result.stderr)
            }
            XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), text)
        }
    }

    func testFixWritesNothingWhenFieldsFellOutOfTheirEntry() throws {
        let text = old.replacingOccurrences(of: "{T},", with: "{T}},") + "\n\n" + good + "\n"
        let path = try file(text)
        for arguments in [["list", path], ["validate", path], ["fix", path, "--apply"]] {
            let result = try CLITestHelper.run(["bib"] + arguments)
            XCTAssertNotEqual(result.exitCode, 0, result.stdout)
            XCTAssertTrue(result.stderr.contains("第 4 行"), result.stderr)
        }
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), text)
    }

    func testQuotedTitleWithAnInchMarkIsReportedByLine() throws {
        let text = good + "\n" + old.replacingOccurrences(of: "{T}", with: #""A 5" disk""#) + "\n"
        let result = try bib("list", file(text))
        XCTAssertNotEqual(result.exitCode, 0, result.stdout)
        XCTAssertTrue(result.stderr.contains("第 10 行"), result.stderr)
    }

    func testEntryBehindAnotherOneOnTheLineIsListedAndFixed() throws {
        let path = try file(good + "," + old + "\n@todo check\n")
        XCTAssertEqual(try bib("list", path).stdout, "good\nold\n")
        XCTAssertEqual(try bib("fix", path, "--apply", "--key", "old").exitCode, 0)
        let written = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(written.hasPrefix(good + ",@ARTICLE{old,\n"), written)
        XCTAssertTrue(written.hasSuffix("}\n@todo check\n"), written)
    }

    func testFixKeepsANumberSignInAText() throws {
        let path = try file(old.replacingOccurrences(of: "{T}", with: "{Issue #5 of C#}"))
        XCTAssertEqual(try bib("fix", path, "--apply").exitCode, 0)
        XCTAssertTrue(try String(contentsOfFile: path, encoding: .utf8).contains("TITLE = {Issue #5 of C#}"))
    }

    func testFixRetainsPhysicalNewlinesAndUnselectedBytes() throws {
        for newline in ["\r\n", "\r"] {
            let prefix = "% untouched\n" + good.replacingOccurrences(of: "\n", with: newline) + newline
            let selected = old.replacingOccurrences(of: "\n", with: newline)
            let suffix = newline + "% unchanged\r\n" + noDate + "\n"
            let path = try file(prefix + selected + suffix)
            let result = try bib("fix", path, "--apply", "--key", "old")
            XCTAssertEqual(result.exitCode, 0, result.stderr)
            let written = try String(contentsOfFile: path, encoding: .utf8)
            XCTAssertTrue(written.utf8.starts(with: prefix.utf8))
            XCTAssertTrue(written.utf8.reversed().starts(with: suffix.utf8.reversed()))
            let changed = written.dropFirst(prefix.count).dropLast(suffix.count)
            XCTAssertTrue(changed.hasPrefix("@ARTICLE{old,"))
            XCTAssertTrue(changed.filter(\.isNewline).allSatisfy { String($0) == newline })
        }
    }

    func testFixKeepsTheByteOrderMark() throws {
        let path = try file("\u{FEFF}" + old + "\n" + good + "\n")
        let result = try bib("fix", path, "--apply", "--key", "old")
        XCTAssertEqual(result.exitCode, 0, result.stderr)
        let written = try Data(contentsOf: URL(fileURLWithPath: path))
        XCTAssertTrue(written.starts(with: "\u{FEFF}@ARTICLE{old,".utf8), String(decoding: written, as: UTF8.self))
        XCTAssertTrue(written.reversed().starts(with: ("}\n" + good + "\n").utf8.reversed()))
        XCTAssertEqual(try bib("list", path).stdout, "old\ngood\n")
    }

    func testFixDoesNotTakeALineSeparatorInAValueForALineBreak() throws {
        let line = old.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "{T}", with: "{A\u{2028}B}")
        let path = try file(line)
        let result = try bib("fix", path, "--apply")
        XCTAssertEqual(result.exitCode, 0, result.stderr)
        let written = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(written.hasPrefix("@ARTICLE{old,\n"), written)
        XCTAssertEqual(written.filter { $0 == "\u{2028}" }.count, 1, written)
    }

    func testPercentSignInADirectiveDoesNotStopTheReaders() throws {
        let path = try file("@comment{50% done}\n@preamble{\"\\x{y} % note\"}\n" + good + "\n")
        XCTAssertEqual(try bib("list", path).stdout, "good\n")
        XCTAssertEqual(try bib("validate", path).exitCode, 0)
    }

    func testFixTargetsOneOfTwoRecordsOnTheSameLine() throws {
        let first = #"@article{first, title={A 5" disk}}"# + " \t"
        let selected = old.replacingOccurrences(of: "\n", with: " ")
        let path = try file(first + selected + "\r\n")
        XCTAssertEqual(try bib("list", path).stdout, "first\nold\n")
        let result = try bib("fix", path, "--apply", "--key", "old")
        XCTAssertEqual(result.exitCode, 0, result.stderr)
        let written = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(written.hasPrefix(first + "@ARTICLE{old,\r\n"), written)
        XCTAssertTrue(written.hasSuffix("}\r\n"), written)
        XCTAssertEqual(try bib("list", path).stdout, "first\nold\n")
    }

    func testShorterFileIsNotOverwrittenAfterParsing() throws {
        let snapshot = good + "\r\n" + old
        let path = try file("% shorter")
        XCTAssertThrowsError(try MacDoc.Bib.Fix.writeIfUnchanged("replacement", replacing: snapshot, at: path))
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "% shorter")
    }

    func testFixChangesOnlyTheEntryItself() throws {
        let line = "@article{old, author = {Jane Doe}, title = {T}, journal = {J}, year = {2020}}"
        let path = try file("% \(line)\n\(line)\n")
        XCTAssertEqual(try bib("fix", path, "--apply").exitCode, 0)
        let written = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(written.hasPrefix("% \(line)\n@ARTICLE{old,\n"), written)
    }

    /// A write that puts a new file in the place of the path would leave the real file as it was (#391).
    func testFixWritesToTheFileThatALinkPointsTo() throws {
        let files = FileManager.default, real = try file(old), link = folder.path + "/link.bib"
        try files.createSymbolicLink(atPath: folder.path + "/between.bib", withDestinationPath: "refs.bib")
        try files.createSymbolicLink(atPath: link, withDestinationPath: "between.bib")
        let result = try bib("fix", link, "--apply")
        XCTAssertEqual(result.exitCode, 0, result.stderr)
        XCTAssertTrue(try String(contentsOfFile: real, encoding: .utf8).hasPrefix("@ARTICLE{old,"))
        XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: link), "between.bib")
        XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: folder.path + "/between.bib"), "refs.bib")
    }

    func testFixKeepsBothNamesOfOneFile() throws {
        let path = try file(old), second = folder.path + "/second.bib"
        try FileManager.default.linkItem(atPath: path, toPath: second)
        XCTAssertEqual(try bib("fix", second, "--apply").exitCode, 0)
        let written = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(written.hasPrefix("@ARTICLE{old,"), written)
        XCTAssertEqual(try String(contentsOfFile: second, encoding: .utf8), written)
    }

    /// Each run corrects an entry of its own. Without the lock, the later write takes back the correction of the other.
    func testFixesAtTheSameTimeAreAllKept() throws {
        let keys = (0..<8).map { "old\($0)" }
        let path = try file(keys.map { old.replacingOccurrences(of: "{old,", with: "{\($0),") }.joined(separator: "\n\n") + "\n")
        let codes = LockedCodes()
        DispatchQueue.concurrentPerform(iterations: keys.count) { index in
            codes.add((try? CLITestHelper.run(["bib", "fix", path, "--apply", "--key", keys[index]]))?.exitCode ?? -1)
        }
        XCTAssertEqual(codes.all, Array(repeating: 0, count: keys.count))
        let written = try String(contentsOfFile: path, encoding: .utf8)
        for key in keys { XCTAssertTrue(written.contains("@ARTICLE{\(key),"), key) }
    }

    func testFixWritesNothingWhileAnotherProgramHasTheLock() throws {
        let path = try file(old), descriptor = open(path, O_RDONLY)
        defer { close(descriptor) }
        XCTAssertEqual(flock(descriptor, LOCK_EX), 0)
        XCTAssertEqual(try bib("fix", path).exitCode, 0) // Only shows, so it does not wait.
        let result = try bib("fix", path, "--apply")
        XCTAssertNotEqual(result.exitCode, 0)
        XCTAssertTrue(result.stderr.contains("沒有寫入"), result.stderr)
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), old)
    }

    func testDiffZotero() throws {
        let database = folder.appendingPathComponent("zotero.sqlite").path
        let sql = """
        CREATE TABLE items(itemID INTEGER, key TEXT, itemTypeID INTEGER, libraryID INTEGER, dateModified TEXT);
        CREATE TABLE itemTypes(itemTypeID INTEGER, typeName TEXT);
        CREATE TABLE fields(fieldID INTEGER, fieldName TEXT);
        CREATE TABLE itemData(itemID INTEGER, fieldID INTEGER, valueID INTEGER);
        CREATE TABLE itemDataValues(valueID INTEGER, value TEXT);
        CREATE TABLE creators(creatorID INTEGER, firstName TEXT, lastName TEXT);
        CREATE TABLE itemCreators(itemID INTEGER, creatorID INTEGER, orderIndex INTEGER);
        INSERT INTO itemTypes VALUES (1, 'journalArticle');
        INSERT INTO fields VALUES (1, 'title'), (2, 'DOI');
        INSERT INTO items VALUES (1, 'AAAA', 1, 1, '2020'), (2, 'BBBB', 1, 1, '2020');
        INSERT INTO itemDataValues VALUES (1, 'A title'), (2, '10.1/x'), (3, 'Another');
        INSERT INTO itemData VALUES (1, 1, 1), (1, 2, 2), (2, 1, 3);
        """
        let made = try CLITestHelper.runProcess(
            executableURL: URL(fileURLWithPath: "/usr/bin/sqlite3"), arguments: [database, sql],
            currentDirectory: folder, timeout: CLITestHelper.hangGuardTimeout, environment: nil
        )
        XCTAssertEqual(made.exitCode, 0, made.stderr)
        let result = try bib("diff-zotero", file(good + "\n\n" + noDate), "--database", database)
        XCTAssertEqual(result.exitCode, 0, result.stderr)
        for line in ["- Matched: 1", "- Only in .bib: 1", "- [bad] T", "- [BBBB] Another"] {
            XCTAssertTrue(result.stdout.contains(line), result.stdout)
        }
        XCTAssertNotEqual(try bib("diff-zotero", file(good), "--database", folder.path + "/none").exitCode, 0)
    }
}

private final class LockedCodes: @unchecked Sendable {
    private let lock = NSLock()
    private var codes: [Int32] = []
    var all: [Int32] { lock.withLock { codes } }
    func add(_ code: Int32) { lock.withLock { codes.append(code) } }
}
