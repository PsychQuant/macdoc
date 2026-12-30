// Sources/BiblatexAPA/BibParser.swift
// BibTeX/biblatex parser — handles nested braces, comments, multi-line values.

import Foundation

// MARK: - Data Model

public struct BibEntry: Equatable {
    public let entryType: String   // e.g. "ARTICLE", "PRESENTATION", "REPORT"
    public let key: String         // e.g. "cheng_psychometrika_2025"
    public var fields: OrderedDict  // preserves field order
    public let rawText: String     // original text for lossless round-tripping
    public let lineNumber: Int     // 1-based line number in file

    public init(entryType: String, key: String, fields: OrderedDict, rawText: String, lineNumber: Int) {
        self.entryType = entryType
        self.key = key
        self.fields = fields
        self.rawText = rawText
        self.lineNumber = lineNumber
    }

    public var title: String? { fields.caseInsensitiveValue(forKey: "TITLE") }
    public var date: String? { fields.caseInsensitiveValue(forKey: "DATE") }
    public var doi: String? { fields.caseInsensitiveValue(forKey: "DOI") }
    public var authors: String? { fields.caseInsensitiveValue(forKey: "AUTHOR") }
    public var bibType: String? { fields.caseInsensitiveValue(forKey: "TYPE") }

    /// Normalized entry type (uppercased)
    public var normalizedType: String { entryType.uppercased() }
}

/// Simple ordered dictionary preserving insertion order.
public struct OrderedDict: Equatable {
    public private(set) var keys: [String] = []
    public private(set) var values: [String: String] = [:]

    public init() {}

    public subscript(key: String) -> String? {
        get { values[key] }
        set {
            if let v = newValue {
                if values[key] == nil { keys.append(key) }
                values[key] = v
            } else {
                keys.removeAll { $0 == key }
                values.removeValue(forKey: key)
            }
        }
    }

    public var count: Int { keys.count }
    public var isEmpty: Bool { keys.isEmpty }

    public var pairs: [(key: String, value: String)] {
        keys.compactMap { k in values[k].map { (key: k, value: $0) } }
    }

    /// Case-insensitive field lookup (biblatex field names are case-insensitive).
    public func caseInsensitiveValue(forKey name: String) -> String? {
        let lower = name.lowercased()
        if let key = keys.first(where: { $0.lowercased() == lower }) {
            return values[key]
        }
        return nil
    }
}

// MARK: - Parser

/// Opt-in diagnostics and source positions for editors. Keep the original
/// BibFile representation unchanged for clients built against older versions.
public struct BibParseResult {
    public let file: BibFile
    /// Ranges in file.rawContent in the same order as file.entries.
    public let entryRanges: [Range<String.Index>]
    /// One-based start lines of malformed records, including a truncated final record.
    public let unreadEntryLines: [Int]
}

public struct BibParser {

    /// Parse a .bib file at the given path.
    public static func parse(filePath: String) throws -> BibFile {
        let content = try String(contentsOfFile: filePath, encoding: .utf8)
        return parse(content: content, filePath: filePath)
    }

    /// Parse .bib content string.
    public static func parse(content: String, filePath: String? = nil) -> BibFile {
        scan(content, filePath: filePath, includeRanges: false).file
    }

    public static func parseWithRanges(filePath: String) throws -> BibParseResult {
        let content = try String(contentsOfFile: filePath, encoding: .utf8)
        return parseWithRanges(content: content, filePath: filePath)
    }

    public static func parseWithRanges(content: String, filePath: String? = nil) -> BibParseResult {
        scan(content, filePath: filePath, includeRanges: true)
    }

    private static func scan(_ content: String, filePath: String?, includeRanges: Bool) -> BibParseResult {
        var entries: [BibEntry] = []
        var entryRanges: [Range<String.Index>] = []
        var comments: [String] = []
        var unreadEntryLines: [Int] = []
        // Substrings retain their source indices, including when adjacent lines
        // use different terminators.
        let lines = content.split(omittingEmptySubsequences: false, whereSeparator: isLineBreak)
        var remainder: Substring?
        var i = 0

        while i < lines.count {
            var line = remainder ?? lines[i]
            remainder = nil
            if line.startIndex == content.startIndex, line.first == "\u{FEFF}" {
                line = line.dropFirst()   // byte order mark
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Skip empty lines and pure comment lines
            if trimmed.isEmpty || trimmed.hasPrefix("%") {
                if trimmed.hasPrefix("%") {
                    comments.append(trimmed)
                }
                i += 1
                continue
            }

            // Detect entry start: @TYPE{key,
            if trimmed.hasPrefix("@") {
                let startLine = i
                // Preserve the delimiter state across lines. A quote in a braced
                // title (e.g. {A 5" disk}) is just text, even on a line by itself.
                let directive = trimmed.range(
                    of: #"^@\s*(?i:comment|string|preamble)\b"#, options: .regularExpression
                ).map { trimmed[$0].dropFirst().trimmingCharacters(in: .whitespaces).lowercased() }
                var delimiters = Delimiters(directive: directive)
                var nestedRecord = false
                delimiters.scanLine(line)
                while delimiters.depth > 0 && i + 1 < lines.count {
                    i += 1
                    // At the field level a second record means the first one
                    // was never closed. Inside a value it can be a literal example.
                    if delimiters.depth == 1, !delimiters.inQuote, looksLikeRecord(lines[i]) {
                        nestedRecord = true
                    }
                    delimiters.scanLine(lines[i])
                }

                let range = line.startIndex..<(delimiters.recordEnd ?? lines[i].endIndex)
                let entryText = String(content[range])
                if let next = delimiters.nextRecord {
                    remainder = lines[i][next...]
                }
                let closed = delimiters.depth == 0 && !delimiters.inQuote
                if !closed || directive == nil {
                    if closed, !nestedRecord, let entry = parseEntry(entryText, lineNumber: startLine + 1) {
                        entries.append(entry)
                        if includeRanges { entryRanges.append(range) }
                    } else {
                        unreadEntryLines.append(startLine + 1)
                        // Retain the line numbers of records swallowed by a
                        // broken opener. Never reinterpret them as valid input.
                        for line in (startLine + 1)..<(i + 1) where looksLikeRecord(lines[line]) {
                            unreadEntryLines.append(line + 1)
                        }
                    }
                }
            }

            if remainder == nil { i += 1 }
        }

        let file = BibFile(entries: entries, filePath: filePath, rawContent: content, comments: comments)
        return BibParseResult(file: file, entryRanges: entryRanges, unreadEntryLines: unreadEntryLines)
    }

    /// The line breaks of BibTeX. `Character.isNewline` also accepts U+2028, form feed and
    /// others, which are text inside a value. Swift treats CRLF as one Character.
    private static func isLineBreak(_ ch: Character) -> Bool {
        ch == "\n" || ch == "\r\n" || ch == "\r"
    }

    // MARK: - Entry Parsing

    private static func looksLikeRecord(_ line: Substring) -> Bool {
        guard line.first(where: { !$0.isWhitespace }) == "@" else { return false }
        return line.range(
            of: #"^\s*@\s*(?!(?i:comment|string|preamble)\b)\w+\s*[{(]"#, options: .regularExpression
        ) != nil
    }

    private static func parseEntry(_ text: String, lineNumber: Int) -> BibEntry? {
        // Match @TYPE{key, ... }
        // Allow flexible whitespace
        guard let atIndex = text.firstIndex(of: "@") else { return nil }
        let afterAt = text[text.index(after: atIndex)...]

        guard let braceIndex = afterAt.firstIndex(of: "{") else { return nil }
        let entryType = String(afterAt[afterAt.startIndex..<braceIndex])
            .trimmingCharacters(in: .whitespaces)

        let afterBrace = afterAt[afterAt.index(after: braceIndex)...]

        // Find the key (everything before first comma)
        guard let commaIndex = afterBrace.firstIndex(of: ",") else { return nil }
        let key = String(afterBrace[afterBrace.startIndex..<commaIndex])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Parse fields from the remainder
        let fieldsText = String(afterBrace[afterBrace.index(after: commaIndex)...])
        guard !entryType.isEmpty, !key.isEmpty, let fields = parseFields(fieldsText) else { return nil }

        return BibEntry(
            entryType: entryType,
            key: key,
            fields: fields,
            rawText: text,
            lineNumber: lineNumber
        )
    }

    private static func parseFields(_ text: String) -> OrderedDict? {
        var fields = OrderedDict()
        var remaining = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Remove trailing }
        if remaining.unicodeScalars.last == "}" {
            remaining.unicodeScalars.removeLast()
        }

        while true {
            remaining = remaining.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let next = remaining.unicodeScalars.first, next != "}" else { break }

            // Skip commas and whitespace between fields
            if next == "," {
                remaining.unicodeScalars.removeFirst()
                continue
            }

            // Skip comment lines within entry
            if next == "%" {
                remaining = afterComment(remaining)
                continue
            }

            // Match: FIELD = {value} or FIELD = "value" or FIELD = number
            guard let eqIndex = remaining.firstIndex(of: "=") else {
                // Concatenated values remain outside the supported subset.
                if remaining.hasPrefix("#") { break }
                return nil
            }
            let fieldName = String(remaining[remaining.startIndex..<eqIndex])
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if fieldName.isEmpty { return nil }

            remaining = String(remaining[remaining.index(after: eqIndex)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            while remaining.unicodeScalars.first == "%" {
                remaining = afterComment(remaining).trimmingCharacters(in: .whitespacesAndNewlines)
            }

            // Extract value
            guard let (value, rest) = extractValue(from: remaining) else { return nil }
            fields[fieldName] = value
            remaining = rest
        }

        return fields
    }

    /// What follows the `%` comment that `text` starts with.
    private static func afterComment(_ text: String) -> String {
        guard let end = text.firstIndex(where: isLineBreak) else { return "" }
        return String(text[text.index(after: end)...])
    }

    /// The entry scanner and the field reader must agree about where a
    /// quoted value ends. Braces inside quotes protect literal quote marks.
    ///
    /// Reads Unicode scalars, as BibTeX reads bytes: a brace next to a joiner or
    /// combining mark is one Character that does not equal `"}"`.
    private struct Delimiters {
        /// `comment`, `string` or `preamble`; nil for an entry.
        var directive: String?
        var depth = 0
        var inQuote = false
        var expectingValue = false
        var escaped = false
        /// Up to the first comma an entry has its key, in which `%` is text
        /// (`doi%2F…`), as `parseEntry` reads it.
        var inKey = true

        var recordEnd: String.Index?
        var nextRecord: String.Index?

        mutating func scanLine(_ line: Substring) {
            let scalars = line.unicodeScalars
            for index in scalars.indices {
                let ch = scalars[index]
                if ch == "%", startsComment { break }
                consume(ch)
                if ch == "}", depth <= 0 {
                    // A trailing % comment belongs to this line. Only resume
                    // when the next non-space character starts a new record.
                    let end = scalars.index(after: index)
                    if let next = scalars[end...].firstIndex(where: { !$0.properties.isWhitespace }), scalars[next] == "@" {
                        recordEnd = end
                        nextRecord = next
                    }
                    break
                }
            }
            escaped = false
        }

        /// Whether a `%` here hides the rest of the line. In `@comment` it is text.
        private var startsComment: Bool {
            depth == 1 && !inQuote && directive != "comment" && !(directive == nil && inKey)
        }

        mutating func consume(_ ch: Unicode.Scalar) {
            if ch == "{" {
                depth += 1
            } else if ch == "}" {
                if !inQuote || depth > 1 { depth -= 1 }
            } else if ch == "\"", depth == 1, !escaped, inQuote || expectingValue {
                inQuote.toggle()
            }
            if !ch.properties.isWhitespace {
                let opensValue = ch == "=" || ch == "#" || ch == "{" && directive == "preamble"
                expectingValue = opensValue && depth == 1 && !inQuote && directive != "comment"
                if ch == ",", depth == 1 { inKey = false }
            }
            escaped = ch == "\\" && !escaped
        }
    }

    /// Return nil on truncation instead of constructing a reversed String range.
    private static func extractValue(from text: String) -> (value: String, remaining: String)? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars
        guard let first = s.first, first != "," else { return nil }

        if first == "{" || first == "\"" {
            var delimiters = Delimiters(depth: 1, expectingValue: true)
            for idx in s.indices {
                delimiters.consume(s[idx])
                if delimiters.depth == 1, !delimiters.inQuote {
                    let inner = String(s[s.index(after: s.startIndex)..<idx])
                    let rest = String(s[s.index(after: idx)...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    return (inner, rest)
                }
            }
            return nil
        } else {
            // Numeric or simple value: until a comma, comment or closing brace
            // that is not part of a value joined with #, as in jul # ", 2020".
            var delimiters = Delimiters(depth: 1)
            var endIdx = s.endIndex
            for idx in s.indices {
                if delimiters.depth == 1, !delimiters.inQuote, [",", "}", "%"].contains(s[idx]) {
                    endIdx = idx
                    break
                }
                delimiters.consume(s[idx])
            }
            let value = String(s[s.startIndex..<endIdx])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rest = endIdx < s.endIndex ? String(s[endIdx...]) : ""
            return (value, rest)
        }
    }
}

// MARK: - BibFile

public struct BibFile {
    public let entries: [BibEntry]
    public let filePath: String?
    public let rawContent: String
    public let comments: [String]

    public func entry(forKey key: String) -> BibEntry? {
        entries.first { $0.key == key }
    }

    public func search(query: String) -> [BibEntry] {
        let q = query.lowercased()
        return entries.filter { entry in
            entry.key.lowercased().contains(q) ||
            (entry.title?.lowercased().contains(q) ?? false) ||
            (entry.authors?.lowercased().contains(q) ?? false) ||
            entry.entryType.lowercased().contains(q)
        }
    }

    public var articleEntries: [BibEntry] {
        entries.filter { $0.normalizedType == "ARTICLE" }
    }

    public var presentationEntries: [BibEntry] {
        entries.filter { $0.normalizedType == "PRESENTATION" }
    }

    public var reportEntries: [BibEntry] {
        entries.filter { $0.normalizedType == "REPORT" }
    }
}
