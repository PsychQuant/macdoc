import Foundation

public enum MathConversionError: Error, Equatable, CustomStringConvertible {
    case unsupportedElement(String)
    case unsupportedAttribute(element: String, attribute: String)
    case wrongChildCount(element: String, expected: Int, actual: Int)
    case strayText(element: String)
    case unreadableCharacter(UInt32)
    case unusableTeX(String)
    case missingSource
    case insideCode

    public var description: String {
        switch self {
        case .unsupportedElement(let name):
            return "不支援 MathML 元素 <\(name)>"
        case .unsupportedAttribute(let element, let attribute):
            return "不支援 <\(element)> 的 \(attribute)"
        case .wrongChildCount(let element, let expected, let actual):
            return "<\(element)> 應有 \(expected) 個子元素，實際有 \(actual) 個"
        case .strayText(let element):
            return "<\(element)> 裡有不在 mi、mn、mo、mtext 裡的文字"
        case .unreadableCharacter(let value):
            return "含有無法對應的字元 U+\(String(value, radix: 16, uppercase: true))"
        case .missingSource:
            return "頁面只有公式的畫面，沒有原始碼"
        case .insideCode:
            return "公式在程式碼裡，Markdown 的程式碼不能放公式"
        case .unusableTeX(let reason):
            return "頁面附的 TeX 不能直接使用：\(reason)"
        }
    }
}

/// 頁面附的 TeX 整理成可以放進 `$…$` 的單行內容。
public enum TeXSource {
    public static func normalize(_ source: String) throws -> String {
        var tex = source
        // 有些出版商附的是整份 LaTeX 文件，只取 document 環境裡的公式。
        if let begin = tex.range(of: "\\begin{document}") {
            guard let end = tex.range(of: "\\end{document}", range: begin.upperBound..<tex.endIndex) else {
                throw MathConversionError.unusableTeX("LaTeX 文件不完整")
            }
            tex = String(tex[begin.upperBound..<end.lowerBound])
        }
        // 換行要壓成空白，所以註解要先拿掉，否則會吃掉後面的內容。
        tex = tex.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map(removingComment)
            .joined(separator: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        for (open, close) in [("$$", "$$"), ("\\[", "\\]"), ("\\(", "\\)"), ("$", "$")]
        where tex.count > open.count + close.count && tex.hasPrefix(open) && tex.hasSuffix(close) {
            tex = tex.dropFirst(open.count).dropLast(close.count).trimmingCharacters(in: .whitespaces)
            break
        }
        // 標籤只給 \ref 用；KaTeX 不認。留一個空白，\alpha\label{a}x 才不會變成 \alphax。
        tex = tex.replacingOccurrences(of: #"(?<!\\)((?:\\\\)*)\\label\s*\{[^{}]*\}"#, with: "$1 ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")

        tex = try unwrappingDisplayEnvironment(trimmingEnds(tex))
        guard !tex.isEmpty else { throw MathConversionError.unusableTeX("內容是空的") }
        try validate(tex)
        return tex
    }

    /// 把不成對的 `[`、`]`（例如 `[0,1)`）換成 `\lbrack`、`\rbrack`，供 Markdown 連結標籤使用。
    /// 成對的不動：`\sqrt[3]{x}` 與 `\\[2pt]` 的方括號不能換。
    public static func replacingUnmatchedBrackets(in tex: String) -> String {
        var characters = tex.map(String.init)
        var open: [Int] = []
        for (index, character) in characters.enumerated() {
            if character == "[" { open.append(index) }
            if character == "]", open.popLast() == nil { characters[index] = "\\rbrack " }
        }
        for index in open { characters[index] = "\\lbrack " }
        // 結尾的 $ 前面有空白時 Pandoc 不當成公式。
        return characters.joined().trimmingCharacters(in: .whitespaces)
    }

    /// 把 `|` 與 `\|` 換成 `\vert` 與 `\Vert`，供 Markdown 表格使用。
    /// `array` 的欄位設定裡 `|` 是格線，不能換，整段原樣傳回。
    public static func replacingVerticalBars(in tex: String) -> String {
        guard !tex.contains("\\begin{array}") else { return tex }
        var result = ""
        var escaped = false
        // \text 的大括號裡是文字模式，\vert 不能用。
        var isTextGroup: [Bool] = []
        for character in tex {
            if escaped {
                result += character == "|" ? "\\Vert " : "\\\(character)"
                escaped = false
                continue
            }
            switch character {
            case "\\":
                escaped = true
            case "{":
                let opensText = result.range(of: textCommandAtEnd, options: .regularExpression) != nil
                isTextGroup.append(opensText || isTextGroup.last == true)
                result += "{"
            case "}":
                _ = isTextGroup.popLast()
                result += "}"
            case "|":
                result += isTextGroup.last == true ? "\\textbar{}" : "\\vert "
            default:
                result.append(character)
            }
        }
        return (escaped ? result + "\\" : result).trimmingCharacters(in: .whitespaces)
    }

    private static let textCommandAtEnd =
        #"\\(text|textbf|textit|textrm|textsf|texttt|textnormal|mbox|hbox)\s*$"#

    public static func hasTag(_ tex: String) -> Bool {
        tex.range(of: #"\\tag(?![A-Za-z])"#, options: .regularExpression) != nil
    }

    /// 自己就是展示公式的環境，寫在文字裡不必加界線。
    public static let displayEnvironments: [String] =
        ["equation", "displaymath", "align", "gather", "eqnarray", "multline", "alignat", "flalign"]
        .flatMap { [$0, $0 + "*"] }

    /// `equation`、`align` 這些環境自己就是展示公式，不能再放進 `$$…$$`。
    private static func unwrappingDisplayEnvironment(_ source: String) throws -> String {
        let replacements: [(name: String, inner: String?)] = [
            ("equation", nil), ("displaymath", nil), ("math", nil), ("align", "aligned"), ("gather", "gathered"),
        ]
        var tex = source
        for (base, inner) in replacements {
            for name in [base, base + "*"] {
                let begin = "\\begin{\(name)}", end = "\\end{\(name)}"
                guard tex.hasPrefix(begin), tex.hasSuffix(end), tex.count >= begin.count + end.count else { continue }
                let body = trimmingEnds(String(tex.dropFirst(begin.count).dropLast(end.count)))
                if inner != nil, hasTag(body) {
                    throw MathConversionError.unusableTeX("\(name) 裡的 \\tag 放不進 $$")
                }
                tex = inner.map { "\\begin{\($0)}\(body)\\end{\($0)}" } ?? body
            }
        }
        for name in replacements.map(\.name) + ["eqnarray", "multline", "alignat", "flalign"] {
            if tex.contains("\\begin{\(name)}") || tex.contains("\\begin{\(name)*}") {
                throw MathConversionError.unusableTeX("\(name) 環境不能放進 $$")
            }
        }
        return tex
    }

    private static func removingComment(_ line: Substring) -> String {
        var escaped = false
        for index in line.indices {
            if escaped { escaped = false; continue }
            if line[index] == "\\" { escaped = true }
            if line[index] == "%" { return String(line[..<index]) }
        }
        return String(line)
    }

    /// 去掉頭尾的空白。結尾的「\ 」去掉空白後剩下單獨的反斜線，會跳脫後面的 $ 或 \end，一起拿掉。
    private static func trimmingEnds(_ source: String) -> String {
        var tex = source.trimmingCharacters(in: .whitespaces)
        while tex.reversed().prefix(while: { $0 == "\\" }).count % 2 == 1 {
            tex = tex.dropLast().trimmingCharacters(in: .whitespaces)
        }
        return tex
    }

    private static func validate(_ tex: String) throws {
        var depth = 0
        var escaped = false
        for character in tex {
            if escaped {
                escaped = false
                // 兩個以上的公式放在同一段原始碼裡。
                if "()[]".contains(character) { throw MathConversionError.unusableTeX("裡面還有公式的界線") }
                continue
            }
            switch character {
            case "\\": escaped = true
            case "{": depth += 1
            case "}":
                depth -= 1
                if depth < 0 { throw MathConversionError.unusableTeX("大括號不成對") }
            case "$": throw MathConversionError.unusableTeX("裡面還有 $")
            default: break
            }
        }
        if depth != 0 { throw MathConversionError.unusableTeX("大括號不成對") }
        if escaped { throw MathConversionError.unusableTeX("結尾有單獨的反斜線") }
    }
}
