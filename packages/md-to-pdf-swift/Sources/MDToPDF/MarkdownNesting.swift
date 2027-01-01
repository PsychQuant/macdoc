import cmark_gfm
import cmark_gfm_extensions

/// How deep the elements of a Markdown document may be nested.
///
/// swift-markdown builds its tree with one recursion per level, and the walk over the tree
/// and its release recurse too: a file of a few kilobytes with thousands of nested quotes
/// ends the process with a stack overflow, which cannot be caught. The parser below it,
/// cmark, does not recurse, so the depth is measured there first.
public enum MarkdownNesting {
    /// The most levels a document may have, counted in nodes: the document is one level,
    /// a list takes two for each of its levels, and the text at the end is one.
    ///
    /// A release build used up a stack of 8 MB between 1000 and 1500 levels; this leaves
    /// room for debug builds. Secondary threads have 512 KB unless they ask for more: convert
    /// on the main thread, or on one with a stack of 8 MB.
    public static let limit = 256

    /// Whether a document is nested deeper than `limit`. `MarkdownPDFConverter` checks this
    /// itself; a caller of `MarkdownStyler` or of swift-markdown has to.
    public static func exceedsLimit(_ markdown: String) -> Bool {
        // The parser and the extensions of `Document(parsing:)`.
        cmark_gfm_core_extensions_ensure_registered()
        guard let parser = cmark_parser_new(CMARK_OPT_DEFAULT) else { return false }
        defer { cmark_parser_free(parser) }
        for name in ["table", "strikethrough", "tasklist"] {
            cmark_parser_attach_syntax_extension(parser, cmark_find_syntax_extension(name))
        }
        cmark_parser_feed(parser, markdown, markdown.utf8.count)
        guard let document = cmark_parser_finish(parser) else { return false }
        defer { cmark_node_free(document) }

        var node = document
        var depth = 1
        while true {
            if let child = cmark_node_first_child(node) {
                node = child
                depth += 1
                if depth > limit { return true }
                continue
            }
            // Up to the nearest node with a next one; back at the document, all is seen.
            while cmark_node_next(node) == nil {
                guard depth > 1, let parent = cmark_node_parent(node) else { return false }
                node = parent
                depth -= 1
            }
            guard depth > 1, let next = cmark_node_next(node) else { return false }
            node = next
        }
    }
}
