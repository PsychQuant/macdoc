import Foundation
import Testing
import MDToPDF

@MainActor
struct MarkdownNestingTests {
    private func quotes(_ count: Int) -> String {
        String(repeating: ">", count: count) + " x"
    }

    private func lists(_ count: Int) -> String {
        (0..<count).map { String(repeating: "  ", count: $0) + "- a" }.joined(separator: "\n")
    }

    /// spec-example: md-to-pdf-conversion / nesting at the limit
    @Test("the document, the elements around the text and the text itself count one level each")
    func limit() {
        // The document, 253 quotes, a paragraph and its text.
        #expect(MarkdownNesting.limit == 256)
        #expect(!MarkdownNesting.exceedsLimit(quotes(253)))
        #expect(MarkdownNesting.exceedsLimit(quotes(254)))
        #expect(!MarkdownNesting.exceedsLimit(""))
        // A list is two levels: the list and its item.
        #expect(!MarkdownNesting.exceedsLimit(lists(126)))
        #expect(MarkdownNesting.exceedsLimit(lists(127)))
        // What stands after a deep element is looked at too.
        #expect(MarkdownNesting.exceedsLimit("甲\n\n\(quotes(3))\n\n- 乙\n\n\(quotes(254))\n"))
        #expect(!MarkdownNesting.exceedsLimit(String(repeating: "\(quotes(100))\n\n甲\n\n", count: 5)))
    }

    /// spec-example: md-to-pdf-conversion / deep but accepted, and too deep
    @Test("a document nested too deep fails with an error, not with a stack overflow")
    func conversion() throws {
        let converter = MarkdownPDFConverter()
        for markdown in [quotes(100), quotes(253), lists(50), lists(126)] {
            #expect(try converter.convert(markdown: markdown).data.starts(with: Data("%PDF".utf8)))
        }
        let emphasis = String(repeating: "*a ", count: 10_000) + "b" + String(repeating: "*", count: 10_000)
        for markdown in [quotes(10_000), lists(1000), emphasis] {
            #expect(throws: MarkdownPDFError.nestingTooDeep(limit: 256)) {
                try converter.convert(markdown: markdown)
            }
        }
    }
}
