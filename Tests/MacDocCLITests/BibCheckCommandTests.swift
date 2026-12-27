import Foundation
import XCTest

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
                     "volume = {1}, % a note", "note = {a},\n  note = {b}"] {
            let text = old.replacingOccurrences(of: "  title = {T},", with: "  title = {T},\n  \(line),")
            let path = try file(text)
            let result = try bib("fix", path, "--apply")
            XCTAssertEqual(result.exitCode, 0, result.stderr)
            XCTAssertTrue(result.stdout.contains("1 筆需要手動修改"), line)
            XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), text, line)
        }
    }

    /// The parser takes the entries after a single quote mark for a part of the entry before them.
    func testEntriesThatCannotBeReadAreNotLost() throws {
        for title in ["A 5\" disk", "An { open brace"] {
            let text = old.replacingOccurrences(of: "{T}", with: "{\(title)}") + "\n\n" + good + "\n"
            let path = try file(text)
            for arguments in [["validate", path], ["fix", path, "--apply"], ["fix", path, "--apply", "--key", "old"]] {
                let result = try CLITestHelper.run(["bib"] + arguments)
                XCTAssertNotEqual(result.exitCode, 0, result.stdout)
                XCTAssertTrue(result.stderr.contains("第 8 行"), result.stderr)
            }
            XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), text)
        }
    }

    func testFixChangesOnlyTheEntryItself() throws {
        let line = "@article{old, author = {Jane Doe}, title = {T}, journal = {J}, year = {2020}}"
        let path = try file("% \(line)\n\(line)\n")
        XCTAssertEqual(try bib("fix", path, "--apply").exitCode, 0)
        let written = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(written.hasPrefix("% \(line)\n@ARTICLE{old,\n"), written)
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
            currentDirectory: folder, timeout: 30, environment: nil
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
