// SlotDiagnosticsTests.swift — `word reverse --slot` parsing and messages:
// two slots on one paragraph name both slots (macdoc#331), follow-up notes
// for more than five slots of one kind share one line (macdoc#332), and a
// slot paragraph holding tabs, symbols, breaks or pictures gets a warning
// (macdoc#325).

import XCTest
import DocxForm
import OOXMLSwift
@testable import MacDocCLI

final class SlotDiagnosticsTests: XCTestCase {
    static let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    static let w14 = "http://schemas.microsoft.com/office/word/2010/wordml"

    func doc(_ body: String) -> Data {
        Data(("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"\(Self.w)\" xmlns:w14=\"\(Self.w14)\" xmlns:mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:w16se=\"http://schemas.microsoft.com/office/word/2015/wordml/symex\"><w:body>\(body)</w:body></w:document>").utf8)
    }

    func testDuplicateParagraphNamesBoth() {
        XCTAssertThrowsError(try SlotDesignationParser.parse(["first_name=2E9274CB", "second_name=2E9274CB"])) { error in
            XCTAssertEqual((error as? SlotDesignationError)?.description, "slot「second_name」與「first_name」都指向段落 2E9274CB")
        }
        XCTAssertThrowsError(try SlotDesignationParser.parse(["broken"])) { error in
            XCTAssertEqual((error as? SlotDesignationError)?.description, "無效的 slot 指定: broken（格式為 <name>=<paragraph-id>）")
        }
        XCTAssertEqual(try SlotDesignationParser.parse(["a=1", "b=2"]).map(\.name), ["a", "b"])
    }

    func testMissingSlotNameCannotBeSilentlyShiftedPastEquals() throws {
        for argument in ["=title=0000A001", "==title=0000A001", "=0000A001", "title="] {
            XCTAssertThrowsError(try SlotDesignationParser.parse([argument])) { error in
                XCTAssertEqual(error as? SlotDesignationError, .malformed(argument))
            }
        }
        // Only the first separator belongs to the CLI. Preserve the rest of the ID.
        let valid = try SlotDesignationParser.parse(["title=custom=id"])
        XCTAssertEqual(valid.first?.paraId, "custom=id")
    }

    func testAlternateRunsDoNotCountEveryChoiceOrTreatTextAsPictures() {
        let body = """
        <w:p w14:paraId="0000A001">
            <mc:AlternateContent>
                <mc:Choice Requires="w14"><w:r><w:drawing/></w:r></mc:Choice>
                <mc:Choice Requires="w"><w:r><w:pict/><w:tab/></w:r></mc:Choice>
                <mc:Fallback><w:r><w:pict/></w:r></mc:Fallback>
            </mc:AlternateContent>
            <w:r><mc:AlternateContent>
                <mc:Choice Requires="w14"><w:tab/><w:sym w:font="Wingdings" w:char="F06F"/></mc:Choice>
                <mc:Fallback><w:br/></mc:Fallback>
            </mc:AlternateContent></w:r>
            <w:r><mc:AlternateContent>
                <mc:Choice Requires="w14"><w:t>文字</w:t></mc:Choice>
                <mc:Fallback><w:drawing/></mc:Fallback>
            </mc:AlternateContent><w:br/></w:r>
        </w:p>
        """
        let counts = SlotInlineContent.scan(paraIds: ["0000A001"], documentXML: doc(body))
        XCTAssertEqual(counts["0000A001"], SlotInlineContent(tabs: 1, symbols: 1, breaks: 1, objects: 1))
    }

    func testEachAlternateContentPicksItsOwnChoice() {
        let picture = "<mc:AlternateContent><mc:Choice Requires=\"wps\"><w:drawing/></mc:Choice><mc:Fallback><w:pict/></mc:Fallback></mc:AlternateContent>"
        let body = "<w:p w14:paraId=\"0000A001\"><w:r>\(picture)</w:r><w:r>\(picture)\(picture)</w:r></w:p>"
        XCTAssertEqual(SlotInlineContent.scan(paraIds: ["0000A001"], documentXML: doc(body))["0000A001"],
                       SlotInlineContent(objects: 3))
    }

    /// Content that only an extension element, a nested wrapper or a later
    /// alternative holds still gets a warning.
    func testAlternateContentKeepsItsWarning() {
        func content(_ alternatives: String) -> SlotInlineContent? {
            let body = "<w:p w14:paraId=\"0000A001\"><w:r><w:t>甲</w:t><mc:AlternateContent>\(alternatives)</mc:AlternateContent></w:r></w:p>"
            return SlotInlineContent.scan(paraIds: ["0000A001"], documentXML: doc(body))["0000A001"]
        }
        XCTAssertEqual(content("<mc:Choice Requires=\"w16se\"><w16se:symEx w16se:font=\"Segoe UI Symbol\" w16se:char=\"2610\"/></mc:Choice><mc:Fallback><w:t>☐</w:t></mc:Fallback>"),
                       SlotInlineContent(symbols: 1))
        XCTAssertEqual(content("<mc:Choice Requires=\"w14\"><w14:contentPart r:id=\"rId9\"/></mc:Choice><mc:Fallback><w:pict/></mc:Fallback>"),
                       SlotInlineContent(objects: 1))
        XCTAssertEqual(content("<mc:Choice Requires=\"w14\"/><mc:Fallback><w:pict/><w:tab/></mc:Fallback>"),
                       SlotInlineContent(tabs: 1, objects: 1))
        XCTAssertEqual(content("<mc:Choice Requires=\"w14\"> </mc:Choice><mc:Choice Requires=\"wps\"><w:drawing/></mc:Choice><mc:Fallback><w:pict/></mc:Fallback>"),
                       SlotInlineContent(objects: 1))
        XCTAssertEqual(content("<mc:Choice Requires=\"w14\"><mc:AlternateContent><mc:Choice Requires=\"wps\"><w:drawing/></mc:Choice><mc:Fallback><w:pict/></mc:Fallback></mc:AlternateContent><w:tab/></mc:Choice><mc:Fallback><w:pict/></mc:Fallback>"),
                       SlotInlineContent(tabs: 1, objects: 1))
        XCTAssertEqual(content("<mc:Choice Requires=\"w14\"><mc:AlternateContent><mc:Choice Requires=\"wps\"/><mc:Fallback/></mc:AlternateContent></mc:Choice><mc:Fallback><w:pict/></mc:Fallback>"),
                       SlotInlineContent(objects: 1))
        // A choice that holds text was read; its alternatives are not counted.
        XCTAssertEqual(content("<mc:Choice Requires=\"w14\"><w:t>乙</w:t></mc:Choice><mc:Fallback><w:tab/></mc:Fallback>"),
                       SlotInlineContent())
    }

    func testScanCountsRunChildrenOnly() {
        let body = "<w:p w14:paraId=\"0000A001\"><w:pPr><w:tabs><w:tab w:val=\"right\" w:pos=\"9000\"/></w:tabs></w:pPr>"
            + "<w:r><w:t>節標題</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>(1)</w:t></w:r></w:p>"
            + "<w:p w14:paraId=\"0000A002\"><w:r><w:sym w:font=\"Wingdings\" w:char=\"F06F\"/><w:t> 個人型</w:t><w:br/></w:r>"
            + "<w:hyperlink><w:r><w:tab/></w:r></w:hyperlink></w:p>"
            + "<w:p w14:paraId=\"0000A003\"><w:r><w:t>純文字</w:t></w:r></w:p>"
            + "<w:p w14:paraId=\"0000A004\"><w:r><mc:AlternateContent><mc:Choice Requires=\"wps\"><w:drawing><w:txbxContent><w:p w14:paraId=\"0000A005\"><w:r><w:tab/></w:r></w:p></w:txbxContent></w:drawing></mc:Choice><mc:Fallback><w:pict/></mc:Fallback></mc:AlternateContent></w:r>"
            + "<w:r><w:drawing/></w:r></w:p>"
        let counts = SlotInlineContent.scan(paraIds: ["0000A001", "0000A002", "0000A003", "0000A004", "0000A005", "FFFFFFFF"], documentXML: doc(body))
        XCTAssertEqual(counts["0000A001"], SlotInlineContent(tabs: 1))
        XCTAssertEqual(counts["0000A002"], SlotInlineContent(tabs: 1, symbols: 1, breaks: 1))
        XCTAssertEqual(counts["0000A003"], SlotInlineContent())
        XCTAssertEqual(counts["0000A004"], SlotInlineContent(objects: 2))
        // A paragraph inside a picture is part of the picture; not scanned on its own while nested.
        XCTAssertNil(counts["0000A005"])
        XCTAssertNil(counts["FFFFFFFF"])

        let warnings = SlotInlineContent.warnings(
            for: [(name: "heading", paraId: "0000A001"), (name: "plain", paraId: "0000A003"), (name: "box", paraId: "0000A002")],
            parts: [DocxPackage.documentPart: doc(body)])
        XCTAssertEqual(warnings, [
            "警告: slot「heading」（0000A001）的段落有 1 個 tab；slot 的值只有文字，填入新值後這些內容會消失",
            "警告: slot「box」（0000A002）的段落有 1 個 tab、1 個 w:sym 符號、1 個換行；slot 的值只有文字，填入新值後這些內容會消失",
        ])
        XCTAssertEqual(SlotInlineContent.scan(paraIds: ["0000A001"], documentXML: Data("<not xml".utf8)), [:])
    }

    /// `--paragraphs-only` is mostly used on documents without `w14:paraId`,
    /// where a slot names a paragraph by its position.
    func testPositionalIdsReachParagraphsWithoutAnId() {
        let tab = "<w:r><w:tab/></w:r>"
        let body = "<w:p><w:r><w:t>一</w:t></w:r></w:p>"
            + "<w:tbl><w:tr><w:tc><w:p>\(tab)</w:p></w:tc></w:tr></w:tbl>"
            + "<w:p w14:paraId=\"0000A001\">\(tab)\(tab)</w:p><w:p>\(tab)</w:p>"
        let ids: Set<String> = ["p1", "p2", "p3", "p4", "0000A001"]
        XCTAssertEqual(
            SlotInlineContent.scan(paraIds: ids, documentXML: doc(body), positionalIds: true),
            ["p1": SlotInlineContent(), "0000A001": SlotInlineContent(tabs: 2), "p3": SlotInlineContent(tabs: 1)])
        XCTAssertEqual(SlotInlineContent.scan(paraIds: ids, documentXML: doc(body)),
                       ["0000A001": SlotInlineContent(tabs: 2)])
        XCTAssertEqual(
            SlotInlineContent.warnings(for: [(name: "h", paraId: "p3")],
                                       parts: [DocxPackage.documentPart: doc(body)], paragraphsOnly: true),
            ["警告: slot「h」（p3）的段落有 1 個 tab；--paragraphs-only 的腳本只保留段落文字，這些內容不在腳本裡，不改值也會消失"])
    }

    func testAlternateContentAroundRunsCountsOnce() {
        let body = "<w:p w14:paraId=\"0000A001\"><mc:AlternateContent><mc:Choice Requires=\"wps\"><w:r><w:drawing/></w:r></mc:Choice>"
            + "<mc:Fallback><w:r><w:pict/><w:tab/></w:r></mc:Fallback></mc:AlternateContent><w:r><w:tab/></w:r></w:p>"
        XCTAssertEqual(SlotInlineContent.scan(paraIds: ["0000A001"], documentXML: doc(body))["0000A001"],
                       SlotInlineContent(tabs: 1, objects: 1))
    }

    func tableBody(_ ids: [String]) -> String {
        "<w:tbl><w:tblPr/><w:tblGrid><w:gridCol w:w=\"3000\"/></w:tblGrid>"
            + ids.map { "<w:tr><w:tc><w:tcPr><w:tcW w:w=\"3000\" w:type=\"dxa\"/></w:tcPr><w:p w14:paraId=\"\($0)\"><w:r><w:t>值</w:t></w:r></w:p></w:tc></w:tr>" }.joined()
            + "</w:tbl><w:p w14:paraId=\"0000B0D1\"><w:r><w:t>本文</w:t></w:r></w:p>"
    }

    func testFiveTableFieldsStaySeparate() {
        let ids = (1...5).map { String(format: "0000C%03X", $0) }
        let slots = ids.enumerated().map { (name: "f\($0.offset)", paraId: $0.element) } + [(name: "intro", paraId: "0000B0D1")]
        let notes = SlotFollowUp.notes(for: slots, parts: [DocxPackage.documentPart: doc(tableBody(ids))])
        XCTAssertEqual(notes.count, 5, "\(notes)")
        XCTAssertEqual(notes[0], "note: slot「f0」（0000C001）是 table-field；render 之後可用 macdoc word form apply --field 0000C001 整理格式")
    }

    func testMoreThanFiveTableFieldsShareOneLine() {
        let ids = (1...6).map { String(format: "0000C%03X", $0) }
        let slots = [(name: "intro", paraId: "0000B0D1")] + ids.enumerated().map { (name: "f\($0.offset)", paraId: $0.element) }
        let notes = SlotFollowUp.notes(for: slots, parts: [DocxPackage.documentPart: doc(tableBody(ids))])
        XCTAssertEqual(notes, ["note: 6 個 slot 是 table-field（f0、f1、f2、f3、f4、f5）；render 之後可用 macdoc word form apply --field 整理格式"])
    }

    func testFlagUsage() {
        XCTAssertEqual(ParagraphKind.tableField.applyOption?.flagUsage, "--field")
        XCTAssertEqual(ParagraphKind.checkboxLine.applyOption?.flagUsage, "--checkbox-font <字型>")
    }
}
