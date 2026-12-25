import Foundation

public enum MathConversionError: Error, Equatable, CustomStringConvertible {
    case unsupportedElement(String)
    case unsupportedAttribute(element: String, attribute: String)
    case wrongChildCount(element: String, expected: Int, actual: Int)
    case strayText(element: String)
    case unreadableCharacter(UInt32)
    case unusableTeX(String)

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
        // 結尾的「\ 」被修成單獨的反斜線，會跳脫後面的 $。
        if trailingBackslashCount(tex) % 2 == 1 { tex.removeLast() }
        tex = tex.trimmingCharacters(in: .whitespaces)

        tex = try unwrappingDisplayEnvironment(tex)
        guard !tex.isEmpty else { throw MathConversionError.unusableTeX("內容是空的") }
        try validate(tex)
        return tex
    }

    /// 把 `|` 與 `\|` 換成 `\vert` 與 `\Vert`，供 Markdown 表格使用。
    /// `array` 的欄位設定裡 `|` 是格線，不能換，整段原樣傳回。
    public static func replacingVerticalBars(in tex: String) -> String {
        guard !tex.contains("\\begin{array}") else { return tex }
        var result = ""
        var escaped = false
        for character in tex {
            if escaped {
                result += character == "|" ? "\\Vert " : "\\\(character)"
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                result += character == "|" ? "\\vert " : String(character)
            }
        }
        return (escaped ? result + "\\" : result).trimmingCharacters(in: .whitespaces)
    }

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
                let body = tex.dropFirst(begin.count).dropLast(end.count)
                    .replacingOccurrences(of: #"\\label\s*\{[^{}]*\}"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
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

    private static func trailingBackslashCount(_ tex: String) -> Int {
        tex.reversed().prefix { $0 == "\\" }.count
    }

    private static func validate(_ tex: String) throws {
        var depth = 0
        var escaped = false
        for character in tex {
            if escaped { escaped = false; continue }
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
    }
}
