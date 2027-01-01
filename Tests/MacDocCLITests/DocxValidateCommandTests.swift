import Foundation
import XCTest
import ZIPFoundation

/// `macdoc docx validate` (#354). The checks themselves are tested in
/// `packages/docx-workflow-swift`; the schema here is a stand-in for the standard's.
final class DocxValidateCommandTests: XCTestCase {
    private static let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("docx-validate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try """
            <xsd:schema xmlns:xsd="http://www.w3.org/2001/XMLSchema" targetNamespace="\(Self.w)" elementFormDefault="qualified">
              <xsd:element name="document"><xsd:complexType><xsd:sequence>
                <xsd:element name="a" type="xsd:string" minOccurs="0"/><xsd:element name="b" type="xsd:string" minOccurs="0"/>
                <xsd:element name="c" minOccurs="0"><xsd:complexType><xsd:attribute name="n" type="xsd:int"/></xsd:complexType></xsd:element>
              </xsd:sequence></xsd:complexType></xsd:element>
            </xsd:schema>
            """.write(to: directory.appendingPathComponent("wml.xsd"), atomically: true, encoding: .utf8)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func docx(_ body: String, namespace: String = w) throws -> String {
        let url = directory.appendingPathComponent("\(UUID().uuidString).docx")
        let archive = try Archive(url: url, accessMode: .create)
        let data = Data("<w:document xmlns:w=\"\(namespace)\">\(body)</w:document>".utf8)
        try archive.addEntry(with: "word/document.xml", type: .file, uncompressedSize: Int64(data.count)) { position, size in
            data.subdata(in: Int(position)..<Int(position) + size)
        }
        return url.path
    }

    private func validate(_ arguments: String...) throws -> CLIResult {
        try CLITestHelper.run(["docx", "validate"] + arguments + ["--schemas", directory.path])
    }

    func testReportsTheElementAndFails() throws {
        let result = try validate(docx("<w:b/><w:a/>"))
        XCTAssertEqual(result.exitCode, 1, result.stderr)
        XCTAssertTrue(result.stdout.contains("word/document.xml：/w:document/w:a"), result.stdout)
        XCTAssertTrue(result.stdout.contains("不符合 schema：1 個問題。"), result.stdout)
    }

    func testPassesWithoutPromisingThatWordOpensIt() throws {
        let result = try validate(docx("<w:a/><w:b/>"))
        XCTAssertEqual(result.exitCode, 0, result.stderr)
        XCTAssertTrue(result.stdout.contains("這不代表 Word 一定打得開"), result.stdout)
    }

    func testAProblemOfTheOriginalPasses() throws {
        let result = try validate(docx("<w:b>x</w:b><w:a/>"), "--original", docx("<w:b/><w:a/>"))
        XCTAssertEqual(result.exitCode, 0, result.stdout + result.stderr)
        XCTAssertTrue(result.stdout.contains("原檔本來就有的問題：1 個。"), result.stdout)
        // What passing does not say.
        XCTAssertTrue(result.stdout.contains("沒有新增不符合 schema 的地方。這不代表 Word 一定打得開。"), result.stdout)
        XCTAssertTrue(result.stdout.contains("別處又出現同類的錯時，也算在這裡"), result.stdout)
    }

    func testNothingChangedPassesWithTheSameReservation() throws {
        let file = try docx("<w:a/>")
        let result = try validate(file, "--original", file)
        XCTAssertEqual(result.exitCode, 0, result.stdout + result.stderr)
        XCTAssertTrue(result.stdout.contains("沒有改動的 XML part。這不代表 Word 一定打得開。"), result.stdout)
    }

    func testAValueFromTheFileStaysOnItsLine() throws {
        let result = try validate(docx("<w:c n=\"1&#10;檢查過的 part 都符合 schema。&#x202E;\"/>"))
        XCTAssertEqual(result.exitCode, 1, result.stdout + result.stderr)
        XCTAssertTrue(result.stdout.contains("屬性或內容的值不允許（"), result.stdout)
        XCTAssertFalse(result.stdout.split(separator: "\n").contains { $0.hasPrefix("檢查過的") }, result.stdout)
        XCTAssertFalse(result.stdout.unicodeScalars.contains("\u{202E}"), result.stdout)
    }

    func testNamesAPartThatIsTooDeep() throws {
        let result = try validate(docx(String(repeating: "<w:a>", count: 300) + String(repeating: "</w:a>", count: 300)))
        XCTAssertEqual(result.exitCode, 1, result.stdout + result.stderr)
        XCTAssertTrue(result.stdout.contains("應該檢查但無法檢查：word/document.xml。") && result.stdout.contains("巢狀超過 256 層"), result.stdout)
        XCTAssertFalse(result.stdout.contains("XML 格式不正確"), result.stdout)
    }

    func testFailsWhenTheMainPartCannotBeChecked() throws {
        let result = try validate(docx("", namespace: "urn:other"), "--original", docx("<w:a/>"))
        XCTAssertEqual(result.exitCode, 1, result.stdout + result.stderr)
        XCTAssertTrue(result.stdout.contains("應該檢查但無法檢查：word/document.xml"), result.stdout)
    }

    func testExplainsMissingSchemas() throws {
        try FileManager.default.removeItem(at: directory.appendingPathComponent("wml.xsd"))
        let result = try validate(docx("<w:a/>"))
        XCTAssertNotEqual(result.exitCode, 0)
        XCTAssertTrue(result.stderr.contains("第 5 版的 Part 4"), result.stderr)
    }
}
