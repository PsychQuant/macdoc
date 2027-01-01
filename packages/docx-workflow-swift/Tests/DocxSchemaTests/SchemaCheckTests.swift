import Foundation
import XCTest
import ZIPFoundation
@testable import DocxSchema

/// The schemas here are a small stand-in written for these tests. To run
/// `testStandardSchemas` as well, set `DOCX_SCHEMA_DIR` to a directory with the
/// Transitional schemas of ECMA-376 5th edition.
final class SchemaCheckTests: XCTestCase {
    private static let w = SchemaSet.wordprocessing
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("docx-schema-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.schema.write(to: directory.appendingPathComponent("wml.xsd"), atomically: true, encoding: .utf8)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private static let schema = """
        <xsd:schema xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns="\(w)" targetNamespace="\(w)" elementFormDefault="qualified" attributeFormDefault="qualified">
          <xsd:import namespace="http://www.w3.org/XML/1998/namespace"/>
          <xsd:complexType name="Value"><xsd:attribute name="val" type="xsd:string" use="required"/></xsd:complexType>
          <xsd:complexType name="Jc"><xsd:attribute name="val" use="required"><xsd:simpleType><xsd:restriction base="xsd:string">
            <xsd:enumeration value="left"/><xsd:enumeration value="center"/></xsd:restriction></xsd:simpleType></xsd:attribute></xsd:complexType>
          <xsd:complexType name="Properties"><xsd:sequence>
            <xsd:element name="pStyle" type="Value" minOccurs="0"/><xsd:element name="jc" type="Jc" minOccurs="0"/>
          </xsd:sequence></xsd:complexType>
          <xsd:complexType name="Text"><xsd:simpleContent><xsd:extension base="xsd:string"><xsd:attribute ref="xml:space"/></xsd:extension></xsd:simpleContent></xsd:complexType>
          <xsd:complexType name="Run"><xsd:choice maxOccurs="unbounded"><xsd:element name="t" type="Text"/><xsd:element name="pict" type="Value"/><xsd:element name="f" type="Fraction"/><xsd:element name="data" type="Data"/></xsd:choice></xsd:complexType>
          <xsd:complexType name="Data"><xsd:sequence><xsd:any minOccurs="0" maxOccurs="unbounded" processContents="strict"/></xsd:sequence></xsd:complexType>
          <xsd:complexType name="Fraction"><xsd:sequence>
            <xsd:element name="fPr" type="Text" minOccurs="0"/><xsd:element name="num" type="Text"/><xsd:element name="den" type="Text"/>
          </xsd:sequence></xsd:complexType>
          <xsd:complexType name="Paragraph"><xsd:sequence>
            <xsd:element name="pPr" type="Properties" minOccurs="0"/><xsd:element name="r" type="Run" minOccurs="0" maxOccurs="unbounded"/>
          </xsd:sequence></xsd:complexType>
          <xsd:group name="Marks"><xsd:choice><xsd:element name="mark" type="Value" minOccurs="0" maxOccurs="unbounded"/></xsd:choice></xsd:group>
          <xsd:complexType name="TableStart"><xsd:sequence>
            <xsd:group ref="Marks" minOccurs="0"/><xsd:element name="tblPr" type="Text"/><xsd:element name="tblGrid" type="Value"/>
          </xsd:sequence></xsd:complexType>
          <xsd:complexType name="Table"><xsd:complexContent><xsd:extension base="TableStart"><xsd:sequence>
            <xsd:element name="tr" minOccurs="0" maxOccurs="unbounded"><xsd:complexType><xsd:sequence>
              <xsd:element name="p" type="Paragraph" maxOccurs="unbounded"/></xsd:sequence></xsd:complexType></xsd:element>
            <xsd:element ref="end"/>
          </xsd:sequence></xsd:extension></xsd:complexContent></xsd:complexType>
          <xsd:element name="end" type="Text"/>
          <xsd:complexType name="Body"><xsd:choice maxOccurs="unbounded"><xsd:element name="p" type="Paragraph"/><xsd:element name="tbl" type="Table"/></xsd:choice></xsd:complexType>
          <xsd:element name="document"><xsd:complexType><xsd:sequence><xsd:element name="body" type="Body"/></xsd:sequence></xsd:complexType></xsd:element>
        </xsd:schema>
        """

    private static let inOrder = "<w:p><w:pPr><w:pStyle w:val=\"A\"/><w:jc w:val=\"center\"/></w:pPr><w:r><w:t xml:space=\"preserve\"> text</w:t></w:r></w:p>"
    private static let swapped = "<w:p><w:pPr><w:jc w:val=\"center\"/><w:pStyle w:val=\"A\"/></w:pPr></w:p>"

    private func docx(_ body: String, attributes: String = "", others: [String: String] = [:]) throws -> URL {
        let url = directory.appendingPathComponent("\(UUID().uuidString).docx")
        let archive = try Archive(url: url, accessMode: .create)
        let document = "<w:document xmlns:w=\"\(Self.w)\" \(attributes)><w:body>\(body)</w:body></w:document>"
        for (name, text) in others.merging(["word/document.xml": document, "[Content_Types].xml": "<Types/>"], uniquingKeysWith: { one, _ in one }) {
            let data = Data(text.utf8)
            try archive.addEntry(with: name, type: .file, uncompressedSize: Int64(data.count)) { position, size in
                data.subdata(in: Int(position)..<Int(position) + size)
            }
        }
        return url
    }

    private func report(_ url: URL, original: URL? = nil) throws -> SchemaCheck.Report {
        try SchemaCheck(schemas: SchemaSet(directory: directory)).check(url, original: original)
    }

    private func paths(_ report: SchemaCheck.Report) -> [String] { report.violations.map(\.path) }

    func testAcceptsAFileThatFollowsTheSchema() throws {
        let report = try report(docx(Self.inOrder, others: ["docProps/app.xml": "<Properties/>"]))
        XCTAssertEqual(report.violations, [])
        XCTAssertEqual(report.checkedParts, ["word/document.xml"])
        XCTAssertEqual(report.uncheckedParts, ["docProps/app.xml"])
    }

    func testReportsSwappedChildrenWithTheirPlace() throws {
        let violation = try XCTUnwrap(report(docx(Self.inOrder + Self.swapped)).violations.first)
        XCTAssertEqual(violation.part, "word/document.xml")
        XCTAssertEqual(violation.path, "/w:document/w:body/w:p[2]/w:pPr/w:pStyle")
        XCTAssertEqual(violation.kind, .unexpectedElement)
        XCTAssertTrue(violation.message.contains("Element 'w:pStyle'"), violation.message)
    }

    func testAMistakeTheOriginalHasIsNotReported() throws {
        let original = try docx(Self.swapped + Self.inOrder)
        let same = try report(docx(Self.inOrder + Self.swapped + Self.inOrder), original: original)
        XCTAssertEqual(same.violations, [])
        XCTAssertEqual(same.knownViolations, 1)
        // The new one is reported, not the old one that has moved.
        let more = try report(docx(Self.swapped.replacingOccurrences(of: "\"A\"", with: "\"B\"") + Self.inOrder + Self.swapped), original: original)
        XCTAssertEqual(paths(more), ["/w:document/w:body/w:p[1]/w:pPr/w:pStyle"])
        XCTAssertEqual(more.knownViolations, 1)
    }

    func testAnOldMistakeDoesNotHideANewOneAfterIt() throws {
        let original = try docx("<w:x/>" + Self.inOrder)
        let report = try report(docx("<w:x/>" + Self.inOrder + "<w:y/>" + Self.swapped), original: original)
        XCTAssertEqual(paths(report), ["/w:document/w:body/w:y", "/w:document/w:body/w:p[2]/w:pPr/w:pStyle"])
    }

    func testPositionsCountElementsAlreadyFoundWrong() throws {
        let body = Self.inOrder + "<w:pPr/>" + "<w:pPr/>" + Self.swapped
        XCTAssertEqual(try Set(paths(report(docx(body)))),
                       ["/w:document/w:body/w:pPr[1]", "/w:document/w:body/w:pPr[2]", "/w:document/w:body/w:p[2]/w:pPr/w:pStyle"])
    }

    func testValuesAndAttributes() throws {
        let body = "<w:p><w:pPr><w:pStyle/><w:jc w:val=\"middle\" w:x=\"1\"/></w:pPr><w:r/></w:p>"
        let report = try report(docx(body))
        XCTAssertEqual(Set(report.violations.map(\.kind)), [.missingAttribute, .invalidValue, .unexpectedAttribute, .missingElement])
        XCTAssertEqual(report.violations.count, 4)
    }

    func testIgnorableContentIsNotChecked() throws {
        let attributes = "xmlns:mc=\"\(PartDocument.compatibility)\" xmlns:n=\"urn:new\" mc:Ignorable=\"n\" mc:ProcessContent=\"n:keep\""
        let good = "<w:p n:id=\"1\"><n:drop><w:nonsense/></n:drop><n:keep><w:r><w:t>x</w:t></w:r></n:keep></w:p>"
        XCTAssertEqual(try report(docx(good, attributes: attributes)).violations, [])
        // The same without saying that it may be ignored.
        XCTAssertFalse(try report(docx(good, attributes: "xmlns:n=\"urn:new\"")).violations.isEmpty)
        let word = "xmlns:w14=\"http://schemas.microsoft.com/office/word/2010/wordml\""
        XCTAssertEqual(try report(docx("<w:p w14:paraId=\"00000001\"/>", attributes: word)).violations, [])
        // What is kept is checked.
        XCTAssertEqual(try paths(report(docx("<w:p><n:keep><w:x/></n:keep></w:p>", attributes: attributes))), ["/w:document/w:body/w:p/w:x"])
    }

    func testOneBranchOfAlternateContentIsChecked() throws {
        func run(_ choice: String, _ requires: String, _ fallback: String) -> String {
            "<w:p><w:r><mc:AlternateContent><mc:Choice Requires=\"\(requires)\" xmlns:n=\"urn:new\">\(choice)</mc:Choice>"
                + "<mc:Fallback>\(fallback)</mc:Fallback></mc:AlternateContent></w:r></w:p>"
        }
        let attributes = "xmlns:mc=\"\(PartDocument.compatibility)\""
        let picture = "<w:pict w:val=\"1\"/>"
        let old = try report(docx(run("<n:new/>", "n", picture), attributes: attributes))
        XCTAssertEqual(old.violations, [])
        XCTAssertEqual(old.partsWithSkippedChoices, ["word/document.xml"])
        let current = try report(docx(run(picture, "w", "<w:x/>"), attributes: attributes))
        XCTAssertEqual(current.violations, [])
        XCTAssertEqual(current.partsWithSkippedChoices, [])
        XCTAssertEqual(try paths(report(docx(run("<n:new/>", "n", "<w:x/>"), attributes: attributes))),
                       ["/w:document/w:body/w:p/w:r/w:x"])
    }

    func testOnlyChangedPartsAreChecked() throws {
        let header = "<w:hdr xmlns:w=\"\(Self.w)\"/>"
        let original = try docx(Self.inOrder, others: ["word/header1.xml": header])
        XCTAssertEqual(try report(docx(Self.inOrder, others: ["word/header1.xml": header]), original: original), .init())
        let report = try report(docx(Self.inOrder, others: ["word/header1.xml": header, "word/header2.xml": header]), original: original)
        XCTAssertEqual(report.checkedParts, ["word/header2.xml"])
        XCTAssertEqual(paths(report), ["/w:hdr"])
    }

    func testStrictDocumentsAreNotCalledValid() throws {
        let strict = "<w:document xmlns:w=\"http://purl.oclc.org/ooxml/wordprocessingml/main\"/>"
        let report = try report(docx("", others: ["word/document.xml": strict]))
        XCTAssertEqual(report.checkedParts, [])
        XCTAssertEqual(report.uncheckedParts, ["word/document.xml"])
        XCTAssertEqual(report.missedParts, ["word/document.xml"])
    }

    func testBrokenXMLAndDocumentTypes() throws {
        for text in ["<w:document", "<!DOCTYPE w [<!ENTITY a \"b\">]><w:document xmlns:w=\"\(Self.w)\">&a;</w:document>"] {
            XCTAssertEqual(try report(docx("", others: ["word/document.xml": text])).violations.map(\.kind), [.malformedXML])
        }
    }

    func testGivesUpOnEndlessMistakesAndSaysSo() throws {
        let report = try report(docx(Self.inOrder + String(repeating: "<w:x/><w:y/>", count: PartValidator.maximumRounds)))
        XCTAssertEqual(report.incompleteParts, ["word/document.xml"])
        XCTAssertEqual(report.violations.count, PartValidator.maximumRounds)
        // Repeats of one element take one round.
        XCTAssertEqual(try self.report(docx(Self.inOrder + String(repeating: "<w:x/>", count: 1000))).incompleteParts, [])
    }

    func testChangesInsideAnOldMistakeAreNotCalledChecked() throws {
        let original = try docx("<w:x><w:r/></w:x>" + Self.inOrder)
        let elsewhere = try report(docx("<w:x><w:r/></w:x>" + Self.inOrder + Self.inOrder), original: original)
        XCTAssertEqual(elsewhere.knownViolations, 1)
        XCTAssertEqual(elsewhere.incompleteParts, [])
        XCTAssertEqual(try report(docx("<w:x><w:r><w:t/></w:r></w:x>" + Self.inOrder), original: original).incompleteParts, ["word/document.xml"])
    }

    func testAnyChangeToAnOldMistakeIsNotCalledChecked() throws {
        for (before, after) in [
            // Misplaced and without children: its own attributes are not checked either.
            (Self.swapped, Self.swapped.replacingOccurrences(of: "<w:pStyle w:val=\"A\"/>", with: "<w:pStyle/>")),
            // An element where only text may be.
            ("<w:p><w:r><w:t><w:x/></w:t></w:r></w:p>", "<w:p><w:r><w:t><w:x><w:y/></w:x></w:t></w:r></w:p>"),
        ] {
            let report = try report(docx(after), original: docx(before))
            XCTAssertEqual(report.violations, [], after)
            XCTAssertEqual(report.incompleteParts, ["word/document.xml"], after)
        }
        func broken(_ text: String) throws -> URL { try docx("", others: ["word/document.xml": "<w:document>\(text)"]) }
        XCTAssertEqual(try report(broken("b"), original: broken("a")).incompleteParts, ["word/document.xml"])
        let start = String(repeating: "x", count: 1000)
        XCTAssertEqual(try report(broken(start + "b"), original: broken(start + "a")).incompleteParts, ["word/document.xml"])
    }

    func testAnOldMistakeDoesNotHideAMissingElement() throws {
        func fraction(_ children: String...) -> String {
            "<w:p><w:r><w:f>" + children.map { "<w:\($0)/>" }.joined() + "</w:f></w:r></w:p>"
        }
        let original = try docx(fraction("num", "fPr", "den"))
        let report = try report(docx(fraction("num", "fPr")), original: original)
        XCTAssertEqual(report.violations.map(\.kind), [.missingElement])
        XCTAssertEqual(paths(report), ["/w:document/w:body/w:p/w:r/w:f"])
        // One element put in the wrong place is one mistake, not a missing one as well.
        for original in [nil, try docx(fraction("num", "den"))] {
            XCTAssertEqual(try paths(self.report(docx(fraction("den", "num")), original: original)), ["/w:document/w:body/w:p/w:r/w:f/w:den"])
        }
        let known = try self.report(docx(fraction("den", "num") + Self.inOrder), original: docx(fraction("den", "num")))
        XCTAssertEqual(known.violations, [])
        XCTAssertEqual(known.knownViolations, 1)
        // Taking out one of two in the wrong order loses it for good.
        for left in ["num", "den"] {
            let report = try self.report(docx(fraction(left)), original: docx(fraction("den", "num")))
            XCTAssertEqual(report.violations.map(\.kind), [.missingElement], left)
        }
        // Anything else coming or going leaves the old mistake as it was.
        let lacking = try self.report(docx(fraction("fPr", "num")), original: docx(fraction("num")))
        XCTAssertEqual(lacking.violations, [])
        XCTAssertEqual(lacking.knownViolations, 1)
    }

    // MARK: Missing children, and what comes after them

    private func table(_ children: String...) -> String {
        "<w:tbl>" + children.map { $0.hasPrefix("<") ? $0 : $0 == "tblGrid" || $0 == "mark" ? "<w:\($0) w:val=\"1\"/>" : "<w:\($0)/>" }.joined() + "</w:tbl>"
    }

    private static let row = "<w:tr>\(inOrder)</w:tr>"

    func testEveryMissingElementIsNamed() throws {
        func missing(_ body: String) throws -> [String] {
            let violations = try report(docx(body)).violations
            XCTAssertEqual(Set(violations.map(\.kind)), [.missingElement], body)
            XCTAssertEqual(Set(violations.map(\.path)), ["/w:document/w:body/w:tbl"], body)
            return violations.map { String($0.message.drop { $0 != ":" }.split(separator: " ").last ?? "") }.sorted()
        }
        XCTAssertEqual(try missing(table()), ["w:end.", "w:tblGrid.", "w:tblPr."])
        XCTAssertEqual(try missing(table("mark", "tblPr")), ["w:end.", "w:tblGrid."])
        XCTAssertEqual(try missing(table("tblPr", Self.row, Self.row, "end")), ["w:tblGrid."])
        XCTAssertEqual(try missing(table("tblGrid", "end")), ["w:tblPr."])
        XCTAssertEqual(try missing(table(Self.row)), ["w:end.", "w:tblGrid.", "w:tblPr."])
    }

    func testOneMissingElementDoesNotHideAnother() throws {
        // Left out of each: what the original lacks, what else the new one lacks.
        for (before, after, lost) in [
            (["tblPr", "end"], ["end"], "w:tblPr"),
            (["tblGrid", Self.row, "end"], [Self.row, "end"], "w:tblGrid"),
            (["tblPr", "tblGrid"], ["tblPr"], "w:tblGrid"),
            (["mark", "tblPr", Self.row, "end"], ["mark", "tblPr", Self.row], "w:end"),
        ] {
            func file(_ children: [String]) throws -> URL { try docx("<w:tbl>" + table().dropLast("<w:tbl></w:tbl>".count) + children.map { String(table($0).dropFirst(7).dropLast(8)) }.joined() + "</w:tbl>") }
            let report = try report(file(after), original: file(before))
            XCTAssertEqual(report.violations.map(\.kind), [.missingElement], "\(after)")
            XCTAssertTrue(report.violations.first?.message.contains("Missing child element: \(lost).") == true, "\(report.violations)")
            XCTAssertEqual(report.knownViolations, 1, "\(after)")
            XCTAssertEqual(report.incompleteParts, [], "\(after)")
            // The other way round, one of two mistakes is gone.
            let better = try self.report(file(before), original: file(after))
            XCTAssertEqual(better.violations, [], "\(before)")
            XCTAssertEqual(better.knownViolations, 1, "\(before)")
        }
    }

    func testWhatFollowsAMissingElementIsNotAMistake() throws {
        let original = try docx(table("tblPr", Self.row, Self.row, "end"))
        let new = Self.row.replacingOccurrences(of: " text", with: " new")
        for body in [table("tblPr", new, Self.row, Self.row, "end"), table("tblPr", Self.row, Self.row, new, "end"), table("mark", "tblPr", new, "end")] {
            let report = try report(docx(body), original: original)
            XCTAssertEqual(report.violations, [], body)
            XCTAssertEqual(report.knownViolations, 1, body)
            XCTAssertEqual(report.incompleteParts, [], body)
        }
        // Another table with the same mistake is another mistake.
        let second = try report(docx(table("tblPr", Self.row, Self.row, "end") + table("tblPr", "end")), original: original)
        XCTAssertEqual(second.violations.map(\.path).count, 1)
    }

    func testWhatFollowsAMissingElementIsChecked() throws {
        let wrong = "<w:tr>\(Self.swapped)</w:tr>"
        let original = try docx(table("tblPr", Self.row, "end"))
        XCTAssertEqual(try paths(report(docx(table("tblPr", Self.row, wrong, "end")), original: original)), ["/w:document/w:body/w:tbl/w:tr[2]/w:p/w:pPr/w:pStyle"])
        // So an old mistake there does not look new once the missing element is put in.
        let mended = try report(docx(table("tblPr", "tblGrid", wrong, "end")), original: docx(table("tblPr", wrong, "end")))
        XCTAssertEqual(mended.violations, [])
        XCTAssertEqual(mended.knownViolations, 1)
    }

    func testMissingAndMisplacedElementsTogether() throws {
        // `tblGrid` is in the wrong place, `end` is nowhere, `x` does not belong.
        let report = try report(docx(table("<w:x/>", "tblGrid", "tblPr", Self.row)))
        XCTAssertEqual(report.violations.filter { $0.kind == .unexpectedElement }.map(\.path), ["/w:document/w:body/w:tbl/w:x", "/w:document/w:body/w:tbl/w:tblGrid"])
        let missing = report.violations.filter { $0.kind == .missingElement }
        XCTAssertEqual(missing.count, 1)
        XCTAssertTrue(missing.first?.message.contains("w:end.") == true, "\(missing)")
        XCTAssertEqual(report.incompleteParts, [])
    }

    func testRepeatedUnknownElementsAreReportedOnce() throws {
        func body(_ count: Int) -> String {
            "<w:p><w:r><w:data>" + String(repeating: "<x:f xmlns:x=\"urn:x\"><x:g/></x:f>", count: count) + "</w:data></w:r></w:p>"
        }
        for count in [1, 2, 3] {
            let report = try report(docx(body(count) + Self.swapped))
            XCTAssertEqual(report.violations.count, count + 1)
            XCTAssertEqual(Set(paths(report)).count, count + 1)
            XCTAssertEqual(report.incompleteParts, [])
        }
        XCTAssertEqual(try report(docx(body(3000))).violations.count, 3000)
        XCTAssertEqual(try report(docx(body(3)), original: docx(body(2))).violations.count, 1)
    }

    // MARK: Limits

    func testPartsBeyondTheParsersLimitsAreNotCalledBroken() throws {
        let long = "<w:p><w:r><w:t>" + String(repeating: "x", count: 10_000_001) + "</w:t></w:r></w:p>"
        let deep = String(repeating: "<w:x>", count: 300) + String(repeating: "</w:x>", count: 300)
        XCTAssertEqual(try report(docx(deep)).violations, [])
        XCTAssertEqual(try report(docx(deep)).missedParts, ["word/document.xml"])
        // Whether a long text is beyond them depends on the version of libxml2.
        let text = try report(docx(long))
        XCTAssertEqual(text.violations, [])
        XCTAssertEqual(text.checkedParts + text.missedParts, ["word/document.xml"])
        let other = try report(docx(Self.inOrder, others: ["customXml/item1.xml": deep.replacingOccurrences(of: "w:", with: "")]))
        XCTAssertEqual(other.violations, [])
        XCTAssertEqual(other.uncheckedParts, ["customXml/item1.xml"])
        XCTAssertEqual(other.missedParts, [])
    }

    func testRefusesMoreXMLThanTheLimit() throws {
        let check = try SchemaCheck(schemas: SchemaSet(directory: directory), maximumBytes: 1_048_576)
        let small = try docx(Self.inOrder), large = try docx(String(repeating: Self.inOrder, count: 10_000))
        XCTAssertEqual(try check.check(small).violations, [])
        XCTAssertThrowsError(try check.check(large)) { XCTAssertEqual($0 as? DocxSchemaError, .packageTooLarge(large.path, megabytes: 1)) }
        XCTAssertThrowsError(try check.check(small, original: large)) { XCTAssertEqual($0 as? DocxSchemaError, .packageTooLarge(large.path, megabytes: 1)) }
    }

    func testPartsThatShouldHaveBeenCheckedAreNamed() throws {
        let styles = "<w:styles xmlns:w=\"\(Self.w)\"/>", strict = "<w:styles xmlns:w=\"http://purl.oclc.org/ooxml/wordprocessingml/main\"/>"
        let original = try docx(Self.inOrder, others: ["word/styles.xml": styles])
        for (part, text) in [("word/document.xml", "<document><body/></document>"), ("word/styles.xml", "<styles/>"), ("word/styles.xml", strict)] {
            let changed = try docx(Self.inOrder, others: ["word/styles.xml": styles].merging([part: text]) { $1 })
            XCTAssertEqual(try report(changed, original: original).missedParts, [part])
        }
        XCTAssertEqual(try report(docx(Self.inOrder, others: ["word/styles.xml": strict])).missedParts, ["word/styles.xml"])
        // The package says which part is the main one.
        let relationships = "<Relationships><Relationship Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"/word/main.xml\"/></Relationships>"
        XCTAssertEqual(try report(docx(Self.inOrder, others: ["_rels/.rels": relationships])).missedParts, ["word/main.xml"])
        XCTAssertEqual(try report(docx(Self.inOrder, others: ["_rels/.rels": relationships, "word/main.xml": "<x/>"])).missedParts, ["word/main.xml"])
        for target in ["word/document.xml", "./word/document.xml", "/word/../word/./document.xml"] {
            let relationships = relationships.replacingOccurrences(of: "/word/main.xml", with: target)
            XCTAssertEqual(try report(docx(Self.inOrder, others: ["_rels/.rels": relationships])).missedParts, [], target)
        }
    }

    func testUnusableSchemasAndFiles() throws {
        let empty = directory.appendingPathComponent("empty", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        XCTAssertThrowsError(try SchemaSet(directory: empty)) { XCTAssertEqual($0 as? DocxSchemaError, .schemasNotFound(empty.path)) }
        try Self.schema.replacingOccurrences(of: "type=\"Body\"", with: "type=\"Nothing\"")
            .write(to: empty.appendingPathComponent("wml.xsd"), atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try SchemaSet(directory: empty)) { error in
            guard case .unusableSchemas? = error as? DocxSchemaError else { return XCTFail("\(error)") }
        }
        let text = directory.appendingPathComponent("wml.xsd")
        XCTAssertThrowsError(try report(text)) { XCTAssertEqual($0 as? DocxSchemaError, .unreadablePackage(text.path)) }
        try Self.schema.write(to: directory.appendingPathComponent("wml-2.xsd"), atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try SchemaSet(directory: directory)) { XCTAssertEqual($0 as? DocxSchemaError, .wrongEdition(namespace: Self.w)) }
    }

    func testSaysWhereItCannotWrite() throws {
        let file = directory.appendingPathComponent("wml.xsd")
        XCTAssertThrowsError(try SchemaSet(directory: directory, scratch: file)) { error in
            guard case .scratchNotWritable(let path)? = error as? DocxSchemaError else { return XCTFail("\(error)") }
            XCTAssertTrue(path.hasPrefix(file.path), path)
        }
    }

    func testSchemasAreReadFromTheDirectoryOnly() throws {
        let server = try LocalListener()
        defer { server.close() }
        try Self.schema.replacingOccurrences(of: "<xsd:import namespace=\"http://www.w3.org/XML/1998/namespace\"/>",
                                             with: "<xsd:import namespace=\"http://www.w3.org/XML/1998/namespace\"/><xsd:import namespace=\"urn:other\" schemaLocation=\"http://127.0.0.1:\(server.port)/other.xsd\"/>")
            .write(to: directory.appendingPathComponent("wml.xsd"), atomically: true, encoding: .utf8)
        _ = try? SchemaSet(directory: directory)
        XCTAssertFalse(server.wasContacted)
    }

    func testStandardSchemas() throws {
        guard let path = ProcessInfo.processInfo.environment["DOCX_SCHEMA_DIR"] else { throw XCTSkip("DOCX_SCHEMA_DIR is not set") }
        let check = try SchemaCheck(schemas: SchemaSet(directory: URL(fileURLWithPath: path)))
        let text = "<w:p><w:r><w:t xml:space=\"preserve\"> text</w:t></w:r></w:p>"
        XCTAssertEqual(try check.check(docx(Self.inOrder + text)).violations, [])
        XCTAssertEqual(try paths(check.check(docx(text + Self.swapped))), ["/w:document/w:body/w:p[2]/w:pPr/w:pStyle"])
        let section = "<w:sectPr><w:cols w:space=\"720\"/><w:pgSz w:w=\"11906\" w:h=\"16838\"/></w:sectPr>"
        XCTAssertEqual(try paths(check.check(docx(text + section))), ["/w:document/w:body/w:sectPr/w:pgSz"])

        let properties = "<w:tblPr><w:tblW w:w=\"0\" w:type=\"auto\"/></w:tblPr>", grid = "<w:tblGrid><w:gridCol w:w=\"100\"/></w:tblGrid>"
        func table(_ start: String, rows: Int) -> String {
            "<w:tbl>\(start)" + String(repeating: "<w:tr><w:tc>\(text)</w:tc></w:tr>", count: rows) + "</w:tbl>\(text)"
        }
        XCTAssertEqual(try check.check(docx(table(properties + grid, rows: 2))).violations, [])
        for (start, name) in [(grid, "w:tblGrid"), (properties, "w:tblPr")] {
            let original = try docx(table(start, rows: 2))
            let more = try check.check(docx(table(start, rows: 3)), original: original)
            XCTAssertEqual(more.violations, [], name)
            XCTAssertEqual(more.knownViolations, 1, name)
            let less = try check.check(docx(table("", rows: 2)), original: original)
            XCTAssertEqual(less.violations.map(\.message), ["Element 'w:tbl': Missing child element: \(name)."])
        }
        let picture = "<w:p><w:r><w:drawing><wp:inline xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\"><wp:extent cx=\"1\" cy=\"1\"/><wp:docPr id=\"1\" name=\"a\"/>"
            + "<a:graphic xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><a:graphicData uri=\"x\"><x:a xmlns:x=\"urn:x\"/><x:a xmlns:x=\"urn:x\"/></a:graphicData></a:graphic>"
            + "</wp:inline></w:drawing></w:r></w:p>"
        XCTAssertEqual(try check.check(docx(picture)).violations.count, 2)
    }
}
