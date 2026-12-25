import Foundation
import Testing
import MDToPDF

@MainActor
struct SourceMapTests {
    let styler = MarkdownStyler()

    /// Line 1: a level-one heading 標題. Line 2: empty. Line 3: 第一段, 粗體 as strong
    /// text, 字，有, the word code as inline code, and 。
    private let threeLines = "# 標題\n\n第一段 **粗體** 字，有 `code`。\n"

    /// spec-example: md-to-pdf-conversion / heading, strong text and inline code
    @Test("a character maps to the line and UTF-8 column of its source")
    func forwardLookup() throws {
        let styled = styler.style(threeLines)
        let expected: [(String, Int, SourcePosition)] = [
            ("標題", 0, SourcePosition(line: 1, column: 3)),
            ("標題", 1, SourcePosition(line: 1, column: 6)),
            ("第一段", 0, SourcePosition(line: 3, column: 1)),
            ("粗體", 0, SourcePosition(line: 3, column: 13)),
            ("粗體", 1, SourcePosition(line: 3, column: 16)),
            ("code", 0, SourcePosition(line: 3, column: 32)),
            ("code", 3, SourcePosition(line: 3, column: 32)),
            ("。", 0, SourcePosition(line: 3, column: 38)),
        ]
        for (substring, offset, position) in expected {
            let index = try #require(styled.text.firstIndex(of: substring)) + offset
            #expect(styled.sourceMap.position(ofCharacterAt: index) == position, "\(substring)+\(offset)")
        }
    }

    /// spec-example: md-to-pdf-conversion / list marker and code block line
    @Test("generated characters have no position; code maps by line; escaped text to its node")
    func markersCodeAndEscapes() throws {
        let list = styler.style("- 項目一\n")
        let item = try #require(list.text.firstIndex(of: "項目一"))
        #expect(list.sourceMap.position(ofCharacterAt: item) == SourcePosition(line: 1, column: 3))
        // Everything before 項 is the generated marker.
        #expect(item > 0)
        for index in 0..<item {
            #expect(list.sourceMap.position(ofCharacterAt: index) == nil)
        }

        let code = styler.style("```swift\nlet a = 1\nlet b = 2\n```\n")
        let secondLine = try #require(code.text.firstIndex(of: "let b"))
        let b = secondLine + 4
        #expect(code.sourceMap.position(ofCharacterAt: b) == SourcePosition(line: 3, column: 1))

        let escaped = styler.style("a\\*b\n")
        let afterEscape = try #require(escaped.text.firstIndex(of: "b"))
        #expect(escaped.sourceMap.position(ofCharacterAt: afterEscape) == SourcePosition(line: 1, column: 1))
    }

    /// spec-example: md-to-pdf-conversion / indented code that starts with a fence
    @Test("a code line maps to its source line, whether the block is indented or fenced", arguments: [
        // An indented block: the backticks are its first line of code.
        ("    ```\n    code\n", "```", 1), ("    ```\n    code\n", "code", 2),
        ("    ~~~\n    code\n", "code", 2),
        ("     ```\n     code\n", "code", 2),
        ("\t```\n\tcode\n", "code", 2),
        ("- 甲\n\n      ```\n      code\n", "code", 4),
        ("-\t\t```\n\t\tcode\n", "code", 2),
        ("    ```swift\n    code\n", "code", 2),
        // A fenced block: the fence is on the line before.
        ("```\ncode\n```\n", "code", 2),
        ("   ~~~\n   code\n   ~~~\n", "code", 2),
        ("- ```\n  code\n  ```\n", "code", 2),
        ("```swift\n```swift\n```\n", "```swift", 2),
        ("````\n```\ncode\n````\n", "code", 3),
    ])
    func codeLines(source: String, substring: String, line: Int) throws {
        let styled = styler.style(source)
        let index = try #require(styled.text.firstIndex(of: substring))
        #expect(styled.sourceMap.position(ofCharacterAt: index) == SourcePosition(line: line, column: 1), "\(source.debugDescription)")
    }

    /// spec-example: md-to-pdf-conversion / three kinds of line end
    @Test("a line feed, a carriage return and the two together each end one line", arguments: ["\n", "\r\n", "\r"])
    func lineEnds(lineEnd: String) throws {
        func position(of substring: String, in source: String) throws -> SourcePosition? {
            let styled = styler.style(source.replacingOccurrences(of: "\n", with: lineEnd))
            return styled.sourceMap.position(ofCharacterAt: try #require(styled.text.firstIndex(of: substring)))
        }
        #expect(try position(of: "題", in: threeLines) == SourcePosition(line: 1, column: 6))
        #expect(try position(of: "體", in: threeLines) == SourcePosition(line: 3, column: 16))
        #expect(try position(of: "。", in: threeLines) == SourcePosition(line: 3, column: 38))

        let fenced = "文字\n\n```swift\nlet a = 1\nlet b = 2\n```\n"
        #expect(try position(of: "let a", in: fenced) == SourcePosition(line: 4, column: 1))
        #expect(try position(of: "let b", in: fenced) == SourcePosition(line: 5, column: 1))
    }

    @Test("line ends of different kinds can be mixed in one source")
    func mixedLineEnds() throws {
        let styled = styler.style("a\r\n\rbc\nde")
        // Line 1: a. Line 2: empty. Line 3: bc. Line 4: de.
        for (substring, line) in [("a", 1), ("c", 3), ("e", 4)] {
            let index = try #require(styled.text.firstIndex(of: substring))
            let column = line == 1 ? 1 : 2
            #expect(styled.sourceMap.position(ofCharacterAt: index) == SourcePosition(line: line, column: column), "\(substring)")
        }
    }

    /// spec-example: md-to-pdf-conversion / positions in the three-line source
    @Test("a source position leads to the first character at or after it")
    func reverseLookup() throws {
        let styled = styler.style(threeLines)
        let strong = try #require(styled.text.firstIndex(of: "粗體"))
        let paragraph = try #require(styled.text.firstIndex(of: "第一段"))

        #expect(styled.sourceMap.characterIndex(notBefore: SourcePosition(line: 3, column: 13)) == strong)
        #expect(styled.sourceMap.characterIndex(notBefore: SourcePosition(line: 3, column: 14)) == strong + 1)
        #expect(styled.sourceMap.characterIndex(notBefore: SourcePosition(line: 2, column: 1)) == paragraph)
        #expect(styled.sourceMap.characterIndex(notBefore: SourcePosition(line: 9, column: 1)) == nil)
    }
}
