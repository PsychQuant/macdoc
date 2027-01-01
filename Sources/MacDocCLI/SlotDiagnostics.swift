// SlotDiagnostics.swift — checks and warnings around `word reverse --slot`.
//
// - Parsing `--slot name=paraId` and refusing two slots on one paragraph
//   with both names in the message (macdoc#331). ooxml-swift's exporter also
//   refuses the duplicate, but its message names only the second slot.
// - Warning when a slot's paragraph holds inline content that is not text
//   (tabs, w:sym symbols, line breaks, pictures): the slot value is text only,
//   so that content is gone once a new value is filled in (macdoc#325). On
//   the paragraphs-only path it is gone already: that script keeps text only.

import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import DocxForm
import OOXMLSwift

enum SlotDesignationParser {
    /// Parses `--slot` arguments. Strict: a malformed designation, or two
    /// designations on the same paragraph, fails loudly with a message that
    /// names every slot involved.
    static func parse(_ arguments: [String]) throws -> [SlotDesignation] {
        var designations: [SlotDesignation] = []
        var nameByParaId: [String: String] = [:]
        for raw in arguments {
            let pieces = raw.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pieces.count == 2, !pieces[0].isEmpty, !pieces[1].isEmpty else {
                throw SlotDesignationError.malformed(raw)
            }
            let name = String(pieces[0])
            let paraId = String(pieces[1])
            if let first = nameByParaId[paraId] {
                throw SlotDesignationError.sameParagraph(first: first, second: name, paraId: paraId)
            }
            nameByParaId[paraId] = name
            designations.append(SlotDesignation(name: name, paraId: paraId))
        }
        return designations
    }
}

enum SlotDesignationError: Error, Equatable, CustomStringConvertible {
    case malformed(String)
    case sameParagraph(first: String, second: String, paraId: String)

    var description: String {
        switch self {
        case .malformed(let raw):
            return "無效的 slot 指定: \(TerminalText.sanitize(raw))（格式為 <name>=<paragraph-id>）"
        case .sameParagraph(let first, let second, let paraId):
            return "slot「\(TerminalText.sanitize(second))」與「\(TerminalText.sanitize(first))」都指向段落 \(TerminalText.sanitize(paraId))"
        }
    }
}

/// Inline content of one paragraph that a text-only slot value cannot carry.
struct SlotInlineContent: Equatable {
    var tabs = 0
    var symbols = 0
    var breaks = 0
    var objects = 0

    var isEmpty: Bool { tabs == 0 && symbols == 0 && breaks == 0 && objects == 0 }

    /// "2 個 tab、1 個 w:sym 符號", in a fixed order, kinds with zero left out.
    var summary: String {
        var items: [String] = []
        if tabs > 0 { items.append("\(tabs) 個 tab") }
        if symbols > 0 { items.append("\(symbols) 個 w:sym 符號") }
        if breaks > 0 { items.append("\(breaks) 個換行") }
        if objects > 0 { items.append("\(objects) 個圖或物件") }
        return items.joined(separator: "、")
    }

    /// One stderr line per slot whose paragraph holds such content.
    /// `paragraphsOnly` is the mode the script was made in: it decides when the
    /// content is lost, and whether a slot can name a paragraph without a
    /// `w14:paraId` by its position (`p1`, `p2`, …).
    static func warnings(for designations: [(name: String, paraId: String)],
                         parts: [String: Data], paragraphsOnly: Bool = false) -> [String] {
        guard !designations.isEmpty, let document = parts[DocxPackage.documentPart] else { return [] }
        let counts = scan(paraIds: Set(designations.map(\.paraId)), documentXML: document,
                          positionalIds: paragraphsOnly)
        let consequence = paragraphsOnly
            ? "；--paragraphs-only 的腳本只保留段落文字，這些內容不在腳本裡，不改值也會消失"
            : "；slot 的值只有文字，填入新值後這些內容會消失"
        return designations.compactMap { slot in
            guard let content = counts[slot.paraId], !content.isEmpty else { return nil }
            return "警告: slot「\(TerminalText.sanitize(slot.name))」（\(TerminalText.sanitize(slot.paraId))）的段落有 "
                + content.summary + consequence
        }
    }

    /// Counts, per requested paragraph id, the run children that are not
    /// text: `w:tab`/`w:ptab`, `w:sym`/`w16se:symEx`, `w:br`/`w:cr`, and
    /// pictures or embedded objects (`w:drawing`, `w:pict`, `w:object`,
    /// `w14:contentPart`). Of each `mc:AlternateContent`, nested ones
    /// included, only the first alternative that holds an element is read:
    /// the others are different representations of the same content. The
    /// fallback is read when every choice is empty. The wrapper itself is not
    /// a picture. Tab stops in
    /// `w:pPr` are not run children and are not counted. Paragraphs nested in
    /// a counted picture (text boxes) belong to the picture. A paragraph id
    /// that is not found, or a document that cannot be parsed, yields no entry.
    ///
    /// With `positionalIds`, a paragraph directly in `w:body` that has no
    /// paragraph id answers to `p<N>`, N counting those paragraphs from 1 with
    /// or without an id: the ids `ReverseExtractor.paragraphsOnly` makes up.
    static func scan(paraIds: Set<String>, documentXML: Data,
                     positionalIds: Bool = false) -> [String: SlotInlineContent] {
        guard !paraIds.isEmpty else { return [:] }
        let delegate = Scanner(targets: paraIds, positionalIds: positionalIds)
        let parser = XMLParser(data: documentXML)
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        guard parser.parse() else { return [:] }
        return delegate.results
    }

    private final class Scanner: NSObject, XMLParserDelegate {
        let targets: Set<String>
        let positionalIds: Bool
        var results: [String: SlotInlineContent] = [:]
        /// Local names of the open elements inside the target paragraph,
        /// starting with the paragraph itself; empty outside a target.
        private var stack: [String] = []
        private var current: (paraId: String, content: SlotInlineContent)?
        /// Positions in `stack` of the open alternate-content wrappers that
        /// already had an alternative with content.
        private var chosenAlternatives: Set<Int> = []
        /// Depth of a counted object or an unused alternative we are skipping.
        private var skipFromDepth: Int?
        /// Local names of the open elements outside a target paragraph.
        private var outside: [String] = []
        private var bodyParagraphs = 0

        init(targets: Set<String>, positionalIds: Bool) {
            self.targets = targets
            self.positionalIds = positionalIds
        }

        private static func localName(_ qualified: String) -> String {
            qualified.split(separator: ":").last.map(String.init) ?? qualified
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let local = Self.localName(elementName)
            if current == nil {
                let inBody = local == "p" && outside.last == "body"
                if inBody { bodyParagraphs += 1 }
                let written = attributeDict.first(where: { Self.localName($0.key) == "paraId" })?.value
                guard local == "p",
                      let paraId = written ?? (positionalIds && inBody ? "p\(bodyParagraphs)" : nil),
                      targets.contains(paraId) else {
                    outside.append(local)
                    return
                }
                current = (paraId, SlotInlineContent())
                stack = [local]
                return
            }
            defer { stack.append(local) }
            if skipFromDepth != nil { return }
            if stack.last == "AlternateContent" {
                if chosenAlternatives.contains(stack.count - 1) { skipFromDepth = stack.count }
                return
            }
            // An alternative can wrap whole runs or stand for children inside
            // one run, so its elements count as children of what is around the
            // wrapper. Any element but a further wrapper settles the choice.
            var parent = stack.count - 1
            if local != "AlternateContent" {
                while parent > 1, stack[parent] == "Choice" || stack[parent] == "Fallback",
                      stack[parent - 1] == "AlternateContent" {
                    chosenAlternatives.insert(parent - 1)
                    parent -= 2
                }
            }
            guard stack[parent] == "r" else { return }
            switch local {
            case "tab", "ptab": current?.content.tabs += 1
            case "sym", "symEx": current?.content.symbols += 1
            case "br", "cr": current?.content.breaks += 1
            case "drawing", "pict", "object", "contentPart":
                current?.content.objects += 1
                skipFromDepth = stack.count
            default: break
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            guard current != nil else {
                outside.removeLast()
                return
            }
            if stack.last == "AlternateContent" { chosenAlternatives.remove(stack.count - 1) }
            stack.removeLast()
            if let depth = skipFromDepth, stack.count <= depth { skipFromDepth = nil }
            if stack.isEmpty, let finished = current {
                // A paragraph id carried twice keeps the first paragraph.
                if results[finished.paraId] == nil { results[finished.paraId] = finished.content }
                current = nil
            }
        }
    }
}
