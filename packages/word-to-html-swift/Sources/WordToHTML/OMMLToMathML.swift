import Foundation

/// Converts a Word formula (`m:oMath`) to MathML.
///
/// A formula with an element this type does not know is not converted at all:
/// a partly converted formula would read as a different one. Its visible text
/// is kept so that the caller can say what is missing.
enum OMMLToMathML {
    enum Formula: Equatable {
        /// The content of a `<math>` element; empty for an empty formula.
        case mathML(String)
        case unsupported(text: String)
    }

    /// `m:oMath` holds one formula, `m:oMathPara` one or more.
    static func formulas(in xml: String) -> [Formula] {
        guard let root = parse(xml) else { return [.unsupported(text: visibleText(in: xml))] }
        guard root.localName == "oMathPara" else { return [formula(from: root)] }
        return root.childElements.filter { $0.localName == "oMath" }.map(formula(from:))
    }

    private static func formula(from element: XMLElement) -> Formula {
        do {
            return .mathML(try Renderer().nodes(in: element).joined())
        } catch {
            return .unsupported(text: visibleText(of: element))
        }
    }

    /// The characters of the formulas, without their structure.
    static func visibleText(in xml: String) -> String {
        guard let root = parse(xml) else {
            return xml.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        }
        return visibleText(of: root)
    }

    private static func visibleText(of element: XMLElement) -> String {
        if element.localName == "t" { return element.stringValue ?? "" }
        if ["del", "moveFrom"].contains(element.localName) { return "" }
        return element.childElements.map(visibleText).joined()
    }

    /// The prefixes of the fragment may be declared further up in the
    /// document, so they are declared again here.
    private static func parse(_ xml: String) -> XMLElement? {
        let pattern = try? NSRegularExpression(pattern: "[<\\s/]([A-Za-z_][\\w.-]*):[A-Za-z_]")
        let matches = pattern?.matches(in: xml, range: NSRange(xml.startIndex..., in: xml)) ?? []
        let prefixes = Set(matches.compactMap { Range($0.range(at: 1), in: xml).map { String(xml[$0]) } })
        let declarations = prefixes.subtracting(["xml", "xmlns"]).sorted()
            .map { " xmlns:\($0)=\"urn:\($0)\"" }.joined()
        let wrapped = "<root\(declarations)>\(xml)</root>"
        let document = try? XMLDocument(data: Data(wrapped.utf8), options: [.nodePreserveWhitespace])
        return document?.rootElement()?.childElements.first
    }
}

private extension XMLElement {
    var childElements: [XMLElement] { (children ?? []).compactMap { $0 as? XMLElement } }
}

// MARK: - Rendering

private struct UnsupportedOMML: Error {}

private struct Renderer {
    /// In an equation array `&` marks the alignment, elsewhere it is a character.
    var ampersandAligns = false
    /// Stands for an alignment mark in the nodes of an equation.
    private static let alignmentMark = "&"

    /// Elements that carry no visible content. Deleted text is one of them.
    private static let ignored: Set<String> = [
        "bookmarkStart", "bookmarkEnd", "commentRangeStart", "commentRangeEnd", "commentReference",
        "proofErr", "permStart", "permEnd", "del", "moveFrom", "moveFromRangeStart", "moveFromRangeEnd",
        "moveToRangeStart", "moveToRangeEnd", "lastRenderedPageBreak",
    ]

    func nodes(in element: XMLElement) throws -> [String] {
        try element.childElements.flatMap(render)
    }

    private func render(_ element: XMLElement) throws -> [String] {
        let name = element.localName ?? ""
        if name.hasSuffix("Pr") || Self.ignored.contains(name) { return [] }

        // Only the equation itself can hold alignment marks.
        var inner = self
        inner.ampersandAligns = false

        switch name {
        case "r":
            return try run(element)
        case "ins", "moveTo", "sdt", "sdtContent", "oMath":
            return try nodes(in: element)
        case "box":
            return [try inner.part("e", of: element)]
        default:
            return [try inner.structure(name, element)]
        }
    }

    private func structure(_ name: String, _ element: XMLElement) throws -> String {
        switch name {
        case "f":
            return try fraction(element)
        case "sSub":
            return try "<msub>\(part("e", of: element))\(part("sub", of: element))</msub>"
        case "sSup":
            return try "<msup>\(part("e", of: element))\(part("sup", of: element))</msup>"
        case "sSubSup":
            return try "<msubsup>\(part("e", of: element))\(part("sub", of: element))\(part("sup", of: element))</msubsup>"
        case "sPre":
            return try "<mmultiscripts>\(part("e", of: element))<mprescripts/>\(part("sub", of: element))\(part("sup", of: element))</mmultiscripts>"
        case "rad":
            if try isOn("degHide", in: element) || isEmpty("deg", of: element) {
                return try "<msqrt>\(part("e", of: element))</msqrt>"
            }
            return try "<mroot>\(part("e", of: element))\(part("deg", of: element))</mroot>"
        case "nary":
            return try nary(element)
        case "d":
            return try delimiter(element)
        case "func":
            return try "<mrow>\(part("fName", of: element))<mo>&#x2061;</mo>\(part("e", of: element))</mrow>"
        case "limLow":
            return try "<munder>\(part("e", of: element))\(part("lim", of: element))</munder>"
        case "limUpp":
            return try "<mover>\(part("e", of: element))\(part("lim", of: element))</mover>"
        case "acc":
            let character = property("chr", of: element) ?? "\u{0302}"
            return try over(element, Self.spacingAccents[character] ?? character, isAccent: true)
        case "bar":
            return try property("pos", of: element) == "top" ? over(element, "¯") : under(element, "_")
        case "groupChr":
            let character = property("chr", of: element) ?? "⏟"
            return try property("pos", of: element) == "top" ? over(element, character) : under(element, character)
        case "m":
            let rows = try children("mr", of: element).map { row in
                try children("e", of: row).map { "<mtd>\(try nodes(in: $0).joined())</mtd>" }.joined()
            }
            return table(rows)
        case "eqArr":
            return try equationArray(element)
        case "borderBox":
            return try "<mrow style=\"border: 1px solid; padding: 0.2em;\">\(part("e", of: element))</mrow>"
        case "phant":
            let content = try part("e", of: element)
            return property("show", of: element).map(Self.isOff) == true ? "<mphantom>\(content)</mphantom>" : content
        default:
            throw UnsupportedOMML()
        }
    }

    // MARK: Runs

    private func run(_ element: XMLElement) throws -> [String] {
        var text = ""
        for child in element.childElements {
            switch child.localName ?? "" {
            case "t": text += child.stringValue ?? ""
            case "br", "tab": text += " "
            case let name where name.hasSuffix("Pr") || Self.ignored.contains(name): break
            default: throw UnsupportedOMML()
            }
        }
        guard !text.isEmpty else { return [] }
        if isOn("nor", in: element) {
            return ["<mtext>\(Self.escape(text.replacingOccurrences(of: " ", with: "\u{00A0}")))</mtext>"]
        }

        let style = property("sty", of: element)
        let alphabet = MathAlphabet(script: property("scr", of: element), style: style)
        var nodes: [String] = []
        var rest = Substring(text)
        while let first = rest.first {
            let length: Int
            if first.isASCII, first.isNumber {
                length = rest.range(of: "^[0-9]+(\\.[0-9]+)?", options: .regularExpression)
                    .map { rest.distance(from: $0.lowerBound, to: $0.upperBound) } ?? 1
                nodes.append("<mn>\(alphabet.apply(to: rest.prefix(length)))</mn>")
            } else if first.isLetter {
                // Upright letters form a word such as `sin`; italic ones are
                // variables that stand next to each other.
                length = style == "p" ? rest.prefix(while: \.isLetter).count : 1
                let variant = style == "p" && length == 1 ? " mathvariant=\"normal\"" : ""
                nodes.append("<mi\(variant)>\(Self.escape(alphabet.apply(to: rest.prefix(length))))</mi>")
            } else {
                length = 1
                nodes.append(operatorNode(first))
            }
            rest = rest.dropFirst(length)
        }
        return nodes
    }

    private func operatorNode(_ character: Character) -> String {
        switch character {
        case "&" where ampersandAligns: return Self.alignmentMark
        case "-": return "<mo>−</mo>"
        case "(", ")", "[", "]", "{", "}", "|", "‖", "⟨", "⟩":
            // Typed as text, Word does not stretch them.
            return "<mo stretchy=\"false\">\(character)</mo>"
        case _ where character.isWhitespace: return "<mtext>\u{00A0}</mtext>"
        default: return "<mo>\(Self.escape(String(character)))</mo>"
        }
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: Structures

    private func fraction(_ element: XMLElement) throws -> String {
        let numerator = try part("num", of: element)
        let denominator = try part("den", of: element)
        switch property("type", of: element) {
        case "lin", "skw": return "<mrow>\(numerator)<mo>/</mo>\(denominator)</mrow>"
        case "noBar": return "<mfrac linethickness=\"0\">\(numerator)\(denominator)</mfrac>"
        default: return "<mfrac>\(numerator)\(denominator)</mfrac>"
        }
    }

    private func nary(_ element: XMLElement) throws -> String {
        let character = property("chr", of: element) ?? "∫"
        let isIntegral = "∫∬∭∮∯∰∱∲∳".contains(character)
        let limitsAreStacked = property("limLoc", of: element).map { $0 == "undOvr" } ?? !isIntegral
        let sub = try isOn("subHide", in: element) || isEmpty("sub", of: element) ? nil : part("sub", of: element)
        let sup = try isOn("supHide", in: element) || isEmpty("sup", of: element) ? nil : part("sup", of: element)

        let sign = "<mo>\(Self.escape(character))</mo>"
        let tag: String
        switch (sub, sup) {
        case (nil, nil): return try "<mrow>\(sign)\(part("e", of: element))</mrow>"
        case (_, nil): tag = limitsAreStacked ? "munder" : "msub"
        case (nil, _): tag = limitsAreStacked ? "mover" : "msup"
        default: tag = limitsAreStacked ? "munderover" : "msubsup"
        }
        return try "<mrow><\(tag)>\(sign)\(sub ?? "")\(sup ?? "")</\(tag)>\(part("e", of: element))</mrow>"
    }

    private func delimiter(_ element: XMLElement) throws -> String {
        func fence(_ character: String) -> String {
            character.isEmpty ? "" : "<mo fence=\"true\" stretchy=\"true\">\(Self.escape(character))</mo>"
        }
        let separator = fence(property("sepChr", of: element) ?? "|")
        let content = try children("e", of: element).map { try group(nodes(in: $0)) }.joined(separator: separator)
        return "<mrow>\(fence(property("begChr", of: element) ?? "("))\(content)\(fence(property("endChr", of: element) ?? ")"))</mrow>"
    }

    private func over(_ element: XMLElement, _ character: String, isAccent: Bool = false) throws -> String {
        try "<mover\(isAccent ? " accent=\"true\"" : "")>\(part("e", of: element))<mo>\(Self.escape(character))</mo></mover>"
    }

    private func under(_ element: XMLElement, _ character: String) throws -> String {
        try "<munder>\(part("e", of: element))<mo>\(Self.escape(character))</mo></munder>"
    }

    /// Columns are aligned right, left, right, … as at the marks in Word.
    private func equationArray(_ element: XMLElement) throws -> String {
        var aligned = self
        aligned.ampersandAligns = true
        let rows = try children("e", of: element).map { equation in
            try aligned.nodes(in: equation)
                .split(separator: Self.alignmentMark, omittingEmptySubsequences: false)
                .enumerated()
                .map { "<mtd style=\"\($0.offset.isMultiple(of: 2) ? "text-align: right; padding-right: 0;" : "text-align: left; padding-left: 0;")\">\($0.element.joined())</mtd>" }
                .joined()
        }
        return table(rows)
    }

    private func table(_ rows: [String]) -> String {
        "<mtable>\(rows.map { "<mtr>\($0)</mtr>" }.joined())</mtable>"
    }

    /// Word stores accents as combining characters; MathML places the
    /// spacing form over the base.
    private static let spacingAccents = [
        "\u{0300}": "`", "\u{0301}": "´", "\u{0302}": "^", "\u{0303}": "~", "\u{0304}": "¯", "\u{0305}": "¯",
        "\u{0306}": "˘", "\u{0307}": "˙", "\u{0308}": "¨", "\u{030A}": "˚", "\u{030C}": "ˇ",
        "\u{20D6}": "←", "\u{20D7}": "→", "\u{20DB}": "⃛", "\u{20E1}": "↔",
    ]

    // MARK: Helpers

    /// One node: elements such as `mfrac` count their children.
    private func group(_ nodes: [String]) -> String {
        nodes.count == 1 ? nodes[0] : "<mrow>\(nodes.joined())</mrow>"
    }

    private func part(_ name: String, of element: XMLElement) throws -> String {
        try group(children(name, of: element).first.map(nodes) ?? [])
    }

    private func isEmpty(_ name: String, of element: XMLElement) throws -> Bool {
        try children(name, of: element).first.map(nodes)?.isEmpty ?? true
    }

    private func children(_ name: String, of element: XMLElement) -> [XMLElement] {
        element.childElements.filter { $0.localName == name }
    }

    /// The `m:val` of a property in the element's own `m:…Pr`; nil when absent,
    /// "" when the property has no value.
    private func property(_ name: String, of element: XMLElement) -> String? {
        for properties in children("\(element.localName ?? "")Pr", of: element) {
            if let match = children(name, of: properties).first {
                return (match.attributes ?? []).first { $0.localName == "val" }?.stringValue ?? ""
            }
        }
        return nil
    }

    private func isOn(_ name: String, in element: XMLElement) -> Bool {
        property(name, of: element).map { !Self.isOff($0) } ?? false
    }

    private static func isOff(_ value: String) -> Bool {
        ["0", "false", "off"].contains(value)
    }
}

/// Bold, script and similar letters. Browsers support `mathvariant` only for
/// upright letters, so the styled Unicode characters are written instead.
private struct MathAlphabet {
    private let upper: UInt32?
    private let lower: UInt32?
    private let digits: UInt32?

    init(script: String?, style: String?) {
        switch (script, style) {
        case ("double-struck", _): (upper, lower, digits) = (0x1D538, 0x1D552, 0x1D7D8)
        case ("script", _): (upper, lower, digits) = (0x1D49C, 0x1D4B6, nil)
        case ("fraktur", _): (upper, lower, digits) = (0x1D504, 0x1D51E, nil)
        case ("sans-serif", _): (upper, lower, digits) = (0x1D5A0, 0x1D5BA, 0x1D7E2)
        case ("monospace", _): (upper, lower, digits) = (0x1D670, 0x1D68A, 0x1D7F6)
        case (_, "b"): (upper, lower, digits) = (0x1D400, 0x1D41A, 0x1D7CE)
        case (_, "bi"): (upper, lower, digits) = (0x1D468, 0x1D482, 0x1D7CE)
        default: (upper, lower, digits) = (nil, nil, nil)
        }
    }

    func apply(to text: Substring) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map(styled)))
    }

    private func styled(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        let base: UInt32?, first: Unicode.Scalar
        switch scalar {
        case "A"..."Z": (base, first) = (upper, "A")
        case "a"..."z": (base, first) = (lower, "a")
        case "0"..."9": (base, first) = (digits, "0")
        default: return scalar
        }
        guard let base else { return scalar }
        let value = base + scalar.value - first.value
        return Self.encodedElsewhere[value] ?? Unicode.Scalar(value) ?? scalar
    }

    /// Unicode leaves these positions empty because the letters existed before.
    private static let encodedElsewhere: [UInt32: Unicode.Scalar] = [
        0x1D49D: "ℬ", 0x1D4A0: "ℰ", 0x1D4A1: "ℱ", 0x1D4A3: "ℋ", 0x1D4A4: "ℐ", 0x1D4A7: "ℒ", 0x1D4A8: "ℳ",
        0x1D4AD: "ℛ", 0x1D4BA: "ℯ", 0x1D4BC: "ℊ", 0x1D4C4: "ℴ",
        0x1D506: "ℭ", 0x1D50B: "ℌ", 0x1D50C: "ℑ", 0x1D515: "ℜ", 0x1D51D: "ℨ",
        0x1D53A: "ℂ", 0x1D53F: "ℍ", 0x1D545: "ℕ", 0x1D547: "ℙ", 0x1D548: "ℚ", 0x1D549: "ℝ", 0x1D551: "ℤ",
    ]
}
