import Foundation
import SwiftSoup

/// Presentation MathML → TeX。只認下面 `render` 列出的元素；其他一律丟出錯誤，
/// 由呼叫端保留原始 MathML，不輸出猜的結果。
public enum MathMLConverter {
    /// `<math>` 或帶命名空間前綴的 `<mml:math>`。
    public static func isMath(_ element: Element) -> Bool {
        name(element) == "math"
    }

    /// 有 TeX 註記就用註記；沒有或註記不能用時，才從 MathML 轉。
    public static func convert(_ math: Element) throws -> String {
        if let tex = try annotatedTeX(math) { return tex }
        try rejectUnknownAttributes(math)
        return try renderRow(childElements(of: math)).trimmingCharacters(in: .whitespaces)
    }

    /// 頁面替這個公式附的 TeX 原文：TeX 註記與 `alttext`。
    public static func sourceTexts(of math: Element) throws -> [String] {
        let annotations = try math.getAllElements().array().filter {
            try name($0) == "annotation" && texEncodings.contains($0.attr("encoding").lowercased())
        }.map(wholeText)
        return (annotations + [try math.attr("alttext")]).filter { !$0.allSatisfy(\.isWhitespace) }
    }

    // MARK: - TeX 註記

    private static let texEncodings: Set<String> = [
        "application/x-tex", "application/x-latex", "text/x-tex", "text/x-latex", "tex", "latex",
    ]

    private static func annotatedTeX(_ math: Element) throws -> String? {
        for semantics in math.children().array() where name(semantics) == "semantics" {
            for annotation in semantics.children().array() where name(annotation) == "annotation" {
                guard texEncodings.contains(try annotation.attr("encoding").lowercased()) else { continue }
                if let tex = try? TeXSource.normalize(wholeText(annotation)) { return tex }
            }
        }
        return nil
    }

    // MARK: - 元素

    private static func render(_ element: Element) throws -> String {
        let tag = name(element)
        try rejectUnknownAttributes(element)
        switch tag {
        case "mi":
            return try identifier(element)
        case "mn":
            let digits = try leafText(element).filter { !$0.isWhitespace }
            // TeX 會在逗號後面加空白，1,000 要寫成 1{,}000。
            let number = try symbols(digits).replacingOccurrences(of: ",", with: "{,}")
            let variant = try variant(of: element)
            return variant.isEmpty || variant == "normal" ? number : try styled(number, digits, variant, in: tag)
        case "mo":
            let symbol = try operatorSymbol(leafText(element))
            switch try variant(of: element) {
            case "", "normal": return symbol
            case "bold": return "\\boldsymbol{\(symbol)}"
            case let other: throw unsupportedVariant(other, in: tag)
            }
        case "mtext":
            let command: String
            switch try variant(of: element) {
            case "", "normal": command = "\\text"
            case "bold": command = "\\textbf"
            case "italic": command = "\\textit"
            case let other: throw unsupportedVariant(other, in: tag)
            }
            return try text(leafText(element), command: command)
        case "mspace":
            return try space(element)

        case "mrow", "mpadded":
            return try renderRow(childElements(of: element))
        case "mstyle":
            return try renderRow(childElements(of: element))
        case "semantics":
            // 其餘的子元素是註記，不是畫面上的內容。
            return try childElements(of: element).first.map(render) ?? ""

        case "mfrac":
            let parts = try exactly(2, element)
            let numerator = try render(parts[0]), denominator = try render(parts[1])
            // 線寬 0 是上下並排（例如二項式係數），不是除法。
            if isZeroLength(try element.attr("linethickness")) {
                return "\\genfrac{}{}{0pt}{}{\(numerator)}{\(denominator)}"
            }
            return "\\frac{\(numerator)}{\(denominator)}"
        case "msqrt":
            return "\\sqrt{\(try renderRow(childElements(of: element)))}"
        case "mroot":
            let parts = try exactly(2, element)
            return "\\sqrt[{\(try render(parts[1]))}]{\(try render(parts[0]))}"

        case "msup":
            let parts = try exactly(2, element)
            return "\(try scriptBase(parts[0]))^{\(try superscript(parts[1]))}"
        case "msub":
            let parts = try exactly(2, element)
            return "\(try scriptBase(parts[0]))_{\(try render(parts[1]))}"
        case "msubsup":
            let parts = try exactly(3, element)
            return "\(try scriptBase(parts[0]))_{\(try render(parts[1]))}^{\(try superscript(parts[2]))}"

        case "munder":
            let parts = try exactly(2, element)
            return try under(parts[0], parts[1])
        case "mover":
            let parts = try exactly(2, element)
            return try over(parts[0], parts[1])
        case "munderover":
            let parts = try exactly(3, element)
            if let base = try limitsBase(parts[0]) {
                return "\(base)_{\(try render(parts[1]))}^{\(try render(parts[2]))}"
            }
            return "\\overset{\(try render(parts[2]))}{\(try under(parts[0], parts[1]))}"

        case "mfenced":
            return try fenced(element)
        case "mtable":
            return try table(element)

        default:
            throw MathConversionError.unsupportedElement(tag)
        }
    }

    // MARK: - 屬性

    /// 只影響外觀細節、略過也不改變公式意思的屬性，每個元素都可能有。
    private static let harmlessAttributes: Set<String> = [
        "id", "class", "style", "title", "role", "tabindex", "href", "xref", "dir", "lang", "other", "intent", "arg", "is",
        "mathcolor", "mathbackground", "mathsize", "color", "background", "fontsize", "fontfamily",
        "displaystyle", "scriptlevel", "scriptminsize", "scriptsizemultiplier",
    ]

    private static let knownAttributes: [String: Set<String>] = {
        let scriptShifts: Set<String> = ["subscriptshift", "superscriptshift"]
        let accents: Set<String> = ["accent", "accentunder", "align"]
        let columns: Set<String> = ["columnalign", "rowalign", "groupalign"]
        return [
            "math": ["display", "mode", "alttext", "altimg", "altimg-width", "altimg-height", "altimg-valign",
                     "overflow", "maxwidth", "baseline"],
            "mi": ["mathvariant"], "mn": ["mathvariant"], "mtext": ["mathvariant"],
            "mo": ["mathvariant", "form", "fence", "separator", "stretchy", "symmetric", "maxsize", "minsize",
                   "largeop", "movablelimits", "accent", "lspace", "rspace", "linebreak", "lineleading",
                   "linebreakstyle", "indentalign", "indentshift", "indenttarget"],
            "mspace": ["width", "height", "depth", "linebreak"],
            "mpadded": ["width", "height", "depth", "lspace", "voffset"],
            "mfrac": ["linethickness", "numalign", "denomalign", "bevelled"],
            "msup": scriptShifts, "msub": scriptShifts, "msubsup": scriptShifts,
            "munder": accents, "mover": accents, "munderover": accents,
            "mfenced": ["open", "close", "separators"],
            "semantics": ["definitionurl", "encoding"],
            "mtable": columns.union(["align", "columnspacing", "rowspacing", "columnwidth", "width", "alignmentscope",
                                     "equalrows", "equalcolumns", "framespacing", "side", "minlabelspacing",
                                     "columnlines", "rowlines", "frame"]),
            "mtr": columns,
            "mtd": columns.union(["rowspan", "columnspan", "colspan"]),
        ]
    }()

    /// 不認得的屬性可能帶有意義（格線、整段粗體），略過它會少掉內容，所以丟出錯誤。
    private static func rejectUnknownAttributes(_ element: Element) throws {
        let tag = name(element)
        for attribute in element.getAttributes()?.asList() ?? [] {
            let key = attribute.getKey().lowercased(), value = attribute.getValue().lowercased()
            if harmlessAttributes.contains(key) || key.contains(":") || key == "xmlns"
                || key.hasPrefix("data-") || key.hasPrefix("aria-") { continue }
            let isKnown = knownAttributes[tag]?.contains(key) == true
            let drawsLines = ["columnlines", "rowlines", "frame"].contains(key)
                && !value.split(whereSeparator: \.isWhitespace).allSatisfy { $0 == "none" }
            guard isKnown, !drawsLines, !(key == "linebreak" && value == "newline") else {
                throw MathConversionError.unsupportedAttribute(element: tag, attribute: key)
            }
        }
    }

    // MARK: - 排成一列

    /// 命令名後面直接接字母會連成另一個命令，只有這種情況補空白。
    private static func renderRow(_ elements: [Element]) throws -> String {
        var row = ""
        for element in elements {
            append(try render(element), to: &row)
        }
        return row
    }

    private static func append(_ next: String, to row: inout String) {
        if let first = next.first, first.isASCII, first.isLetter, endsWithCommandName(row) {
            row += " "
        } else if next.hasPrefix("'"), row.hasSuffix("}"), row.contains("^") {
            // 撇號是上標，直接接在 x^{2} 後面是 double superscript。
            row += "{}"
        }
        row += next
    }

    private static func endsWithCommandName(_ tex: String) -> Bool {
        let beforeName = tex.reversed().drop { $0.isASCII && $0.isLetter }
        guard beforeName.count < tex.count, beforeName.first == "\\" else { return false }
        // 「\\」是換列，後面的字母不是命令名。
        return beforeName.prefix { $0 == "\\" }.count % 2 == 1
    }

    // MARK: - 上下標

    private static func scriptBase(_ element: Element) throws -> String {
        let base = unwrapped(element)
        let tex = try render(base)
        // 撇號本身就是上標，x'^{2} 是 double superscript。
        let isAtom = ["mi", "mn", "mo", "mtext"].contains(name(base)) && !tex.isEmpty
            && !tex.contains("'") && !tex.contains("^")
        return isAtom ? tex : "{\(tex)}"
    }

    private static func superscript(_ element: Element) throws -> String {
        let tex = try render(element)
        guard !tex.isEmpty, tex.allSatisfy({ $0 == "'" }) else { return tex }
        return String(repeating: "\\prime", count: tex.count)
    }

    private static let limitsOperators: Set<String> = [
        "∑", "∏", "∐", "⋃", "⋂", "⋁", "⋀", "⨁", "⨂", "⨀", "∫", "∬", "∭", "∮",
        "lim", "max", "min", "sup", "inf", "limsup", "liminf", "lim sup", "lim inf", "det", "gcd", "Pr",
    ]

    /// 上下限寫在上下標位置的運算子；其他元素傳回 nil。
    private static func limitsBase(_ element: Element) throws -> String? {
        let base = unwrapped(element)
        guard ["mo", "mi"].contains(name(base)),
              limitsOperators.contains(try leafText(base)) else { return nil }
        return try render(base)
    }

    private static let overAccents: [String: String] = [
        "¯": "\\overline", "ˉ": "\\overline", "‾": "\\overline", "―": "\\overline", "_": "\\overline",
        "^": "\\widehat", "ˆ": "\\widehat", "\u{0302}": "\\widehat",
        "~": "\\widetilde", "˜": "\\widetilde", "\u{0303}": "\\widetilde",
        "→": "\\overrightarrow", "\u{20D7}": "\\vec", "←": "\\overleftarrow",
        "˙": "\\dot", ".": "\\dot", "¨": "\\ddot", "ˇ": "\\check", "˘": "\\breve",
        "⏞": "\\overbrace",
    ]

    private static let underAccents: [String: String] = [
        "_": "\\underline", "¯": "\\underline", "‾": "\\underline", "⏟": "\\underbrace",
    ]

    private static func accent(_ element: Element, in table: [String: String]) throws -> String? {
        let mark = unwrapped(element)
        guard name(mark) == "mo" else { return nil }
        return table[try leafText(mark)]
    }

    private static func over(_ base: Element, _ mark: Element) throws -> String {
        if let command = try accent(mark, in: overAccents) { return "\(command){\(try render(base))}" }
        if let limits = try limitsBase(base) { return "\(limits)^{\(try render(mark))}" }
        return "\\overset{\(try render(mark))}{\(try render(base))}"
    }

    private static func under(_ base: Element, _ mark: Element) throws -> String {
        if let command = try accent(mark, in: underAccents) { return "\(command){\(try render(base))}" }
        if let limits = try limitsBase(base) { return "\(limits)_{\(try render(mark))}" }
        return "\\underset{\(try render(mark))}{\(try render(base))}"
    }

    // MARK: - 括號與表格

    private static let delimiters: [String: String] = [
        "": ".", "(": "(", ")": ")", "[": "[", "]": "]", "{": "\\{", "}": "\\}",
        "|": "|", "‖": "\\|", "⟨": "\\langle ", "⟩": "\\rangle ", "〈": "\\langle ", "〉": "\\rangle ",
        "⌊": "\\lfloor ", "⌋": "\\rfloor ", "⌈": "\\lceil ", "⌉": "\\rceil ",
    ]

    private static func fenced(_ element: Element) throws -> String {
        func delimiter(_ attribute: String, default fallback: String) throws -> String {
            let value = element.hasAttr(attribute)
                ? try element.attr(attribute).trimmingCharacters(in: .whitespaces) : fallback
            guard let tex = delimiters[value] else {
                throw MathConversionError.unsupportedAttribute(element: "mfenced", attribute: attribute)
            }
            return tex
        }
        let separators = Array(
            (element.hasAttr("separators") ? try element.attr("separators") : ",").filter { !$0.isWhitespace }
        )
        var content = ""
        for (index, child) in try childElements(of: element).enumerated() {
            if index > 0, let last = separators.last {
                content += try symbols(String(index - 1 < separators.count ? separators[index - 1] : last))
            }
            append(try render(child), to: &content)
        }
        return "\\left\(try delimiter("open", default: "("))\(content)"
            + "\\right\(try delimiter("close", default: ")"))"
    }

    private static func table(_ element: Element) throws -> String {
        let rows = try childElements(of: element).map { row -> String in
            // mlabeledtr 帶公式編號，matrix 放不下，所以不收。
            guard name(row) == "mtr" else { throw MathConversionError.unsupportedElement(name(row)) }
            try rejectUnknownAttributes(row)
            let cells = try childElements(of: row).map { cell -> String in
                guard name(cell) == "mtd" else { throw MathConversionError.unsupportedElement(name(cell)) }
                try rejectUnknownAttributes(cell)
                for attribute in ["rowspan", "columnspan", "colspan"] where cell.hasAttr(attribute) {
                    guard try cell.attr(attribute) == "1" else {
                        throw MathConversionError.unsupportedAttribute(element: "mtd", attribute: attribute)
                    }
                }
                return try renderRow(childElements(of: cell))
            }.joined(separator: " & ")
            // 「\\」後面的 [ 與 * 會被讀成換列的參數。
            return cells.hasPrefix("[") || cells.hasPrefix("*") ? "{}" + cells : cells
        }
        return "\\begin{matrix}\(rows.joined(separator: " \\\\ "))\\end{matrix}"
    }

    // MARK: - 文字與符號

    private static let variants: [String: String] = [
        "normal": "\\mathrm", "bold": "\\mathbf", "bold-italic": "\\boldsymbol",
        "double-struck": "\\mathbb", "script": "\\mathcal", "fraktur": "\\mathfrak",
        "sans-serif": "\\mathsf", "monospace": "\\mathtt",
    ]

    private static let functionNames: Set<String> = [
        "arccos", "arcsin", "arctan", "arg", "cos", "cosh", "cot", "coth", "csc", "deg", "det", "dim",
        "exp", "gcd", "hom", "inf", "ker", "lim", "liminf", "limsup", "ln", "log", "max", "min", "Pr",
        "sec", "sin", "sinh", "sup", "tan", "tanh",
    ]

    private static func identifier(_ element: Element) throws -> String {
        let text = try leafText(element)
        let variant = try variant(of: element)
        let compact = text.filter { !$0.isWhitespace }
        let isName = compact.count > 1 && compact.allSatisfy(\.isLetter)
        if isName, variant.isEmpty || variant == "normal", functionNames.contains(compact) { return "\\\(compact)" }

        let content = try symbols(text)
        if variant.isEmpty { return isName ? "\\mathrm{\(content)}" : content }
        if variant == "italic" { return isName ? "\\mathit{\(content)}" : content }
        // ∞ 這類符號沒有正體與斜體之分，包起來只會變難讀。
        if variant == "normal", !text.contains(where: \.isLetter) { return content }
        return try styled(content, compact, variant, in: "mi")
    }

    private static func variant(of element: Element) throws -> String {
        try element.attr("mathvariant").trimmingCharacters(in: .whitespaces).lowercased()
    }

    private static func unsupportedVariant(_ variant: String, in element: String) -> MathConversionError {
        .unsupportedAttribute(element: element, attribute: "mathvariant=\(variant)")
    }

    /// `characters` 是轉換前的字元：有些 TeX 字型只有拉丁字母，套在其他字元上不會有效果。
    private static func styled(
        _ tex: String, _ characters: String, _ variant: String, in element: String
    ) throws -> String {
        guard let command = variants[variant] else { throw unsupportedVariant(variant, in: element) }
        let isLatin = characters.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        if variant == "bold", !isLatin { return "\\boldsymbol{\(tex)}" }
        // \mathbb 與 \mathcal 的字型只有大寫字母，其他字元會印成別的符號。
        let isCapital = characters.allSatisfy { ("A"..."Z").contains($0) }
        if ["double-struck", "script"].contains(variant) ? !isCapital : variant == "fraktur" && !isLatin {
            throw unsupportedVariant(variant, in: element)
        }
        return "\(command){\(tex)}"
    }

    private static func operatorSymbol(_ text: String) throws -> String {
        let compact = text.filter { !$0.isWhitespace }
        guard compact.count > 1, compact.allSatisfy(\.isLetter) else { return try symbols(text) }
        return functionNames.contains(compact) ? "\\\(compact)" : "\\operatorname{\(try symbols(text))}"
    }

    private static func text(_ value: String, command: String) throws -> String {
        let hasContent = value.contains { !$0.isWhitespace }
        guard hasContent else { return value.isEmpty ? "" : "\\;" }
        var escaped = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": escaped += "\\textbackslash{}"
            case "{", "}", "$", "%", "#", "&", "_": escaped += "\\\(scalar)"
            case "^", "~": throw MathConversionError.unreadableCharacter(scalar.value)
            case "\u{00A0}": escaped += " "
            default:
                try rejectPrivateUse(scalar)
                escaped.unicodeScalars.append(scalar)
            }
        }
        return "\(command){\(escaped)}"
    }

    private static func space(_ element: Element) throws -> String {
        let width = try element.attr("width").trimmingCharacters(in: .whitespaces)
        if width.isEmpty || width.hasPrefix("-") || isZeroLength(width) { return "" }
        if width.hasSuffix("em"), let ems = Double(width.dropLast(2)), ems >= 1 { return "\\quad " }
        return "\\;"
    }

    private static func isZeroLength(_ value: String) -> Bool {
        let number = value.trimmingCharacters(in: .whitespaces).prefix { $0.isNumber || $0 == "." }
        return Double(number) == 0
    }

    /// 逐字元轉成 TeX。沒列在 `TeXSymbols` 的非 ASCII 字元（例如中文）原樣保留。
    /// 兩個字之間的空白寫成「\ 」，其餘的空白不影響公式，略過。
    private static func symbols(_ text: String) throws -> String {
        let words = text.split(whereSeparator: \.isWhitespace)
        var result = ""
        for (index, word) in words.enumerated() {
            if index > 0, words[index - 1].last?.isLetter == true, word.first?.isLetter == true { result += "\\ " }
            try appendSymbols(of: word, to: &result)
        }
        return result
    }

    private static func appendSymbols(of word: Substring, to result: inout String) throws {
        for scalar in word.unicodeScalars {
            if TeXSymbols.invisible.contains(scalar) { continue }
            try rejectPrivateUse(scalar)
            // 單獨的 ^ 可能是次方也可能是重音，不猜。
            if scalar == "^" { throw MathConversionError.unreadableCharacter(scalar.value) }
            let next = TeXSymbols.table[scalar] ?? String(scalar)
            if let first = next.first, first.isASCII, first.isLetter, endsWithCommandName(result) {
                result += " "
            }
            result += next
        }
    }

    /// 私有區字元的長相由網頁字型決定，離開原頁就讀不出來。
    private static func rejectPrivateUse(_ scalar: Unicode.Scalar) throws {
        if scalar.properties.generalCategory == .privateUse || scalar == "\u{FFFD}" {
            throw MathConversionError.unreadableCharacter(scalar.value)
        }
    }

    // MARK: - 樹的走訪

    private static func name(_ element: Element) -> String {
        let tag = element.tagName().lowercased()
        return tag.split(separator: ":").last.map(String.init) ?? tag
    }

    /// 只包一個看得見的子元素的 `mrow` 等同於那個子元素。
    private static func unwrapped(_ element: Element) -> Element {
        var current = element
        while name(current) == "mrow" {
            let visible = current.children().array().filter { !isInvisibleOperator($0) }
            guard visible.count == 1 else { break }
            current = visible[0]
        }
        return current
    }

    private static func isInvisibleOperator(_ element: Element) -> Bool {
        guard name(element) == "mo", element.children().isEmpty() else { return false }
        let scalars = wholeText(element).unicodeScalars.filter { !$0.properties.isWhitespace }
        return !scalars.isEmpty && scalars.allSatisfy(TeXSymbols.invisible.contains)
    }

    /// 容器的子元素。直接放在容器裡的文字不合 MathML，略過它會少掉內容，所以丟出錯誤。
    private static func childElements(of element: Element) throws -> [Element] {
        guard wholeText(element).allSatisfy(\.isWhitespace) else {
            throw MathConversionError.strayText(element: name(element))
        }
        return element.children().array()
    }

    private static func exactly(_ count: Int, _ element: Element) throws -> [Element] {
        let children = try childElements(of: element)
        guard children.count == count else {
            throw MathConversionError.wrongChildCount(
                element: name(element), expected: count, actual: children.count
            )
        }
        return children
    }

    /// 葉節點的文字，去掉頭尾空白並把中間的空白壓成一個；裡面還有元素時丟出錯誤。
    private static func leafText(_ element: Element) throws -> String {
        if let child = element.children().array().first {
            throw MathConversionError.unsupportedElement(name(child))
        }
        let raw = wholeText(element)
        if name(element) == "mtext" {
            return raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        }
        return raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func wholeText(_ element: Element) -> String {
        element.textNodes().map { $0.getWholeText() }.joined()
    }
}
