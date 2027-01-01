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
    /// One-based start lines of malformed records, including a truncated final record,
    /// and lines with fields that are not inside any record.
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

    /// BibTeX reads bytes, so the parser reads Unicode scalars: a brace next to a joiner or
    /// combining mark is one Character that does not equal `"}"`.
    private typealias Scalars = Substring.UnicodeScalarView

    private static func scan(_ content: String, filePath: String?, includeRanges: Bool) -> BibParseResult {
        var entries: [BibEntry] = []
        var entryRanges: [Range<String.Index>] = []
        var comments: [String] = []
        var unreadEntryLines: [Int] = []
        // Substrings retain their source indices, including when adjacent lines
        // use different terminators.
        let lines = content.split(omittingEmptySubsequences: false, whereSeparator: isLineBreak)
        /// Where to go on in line `i`, behind a record that ended there.
        var position: String.Index?
        var outside = Outside()
        var i = 0

        while i < lines.count {
            var line = lines[i].unicodeScalars
            if let position {
                line = line[position...]
            } else {
                if i == 0, line.first == "\u{FEFF}" { line = line.dropFirst() }   // byte order mark
                let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("%") { comments.append(trimmed) }
            }

            // A record starts at any `@type{`, also behind other text on the line.
            let (text, found) = nextRecord(in: line, at: i, of: lines)
            if outside.losesText(text) { unreadEntryLines.append(i + 1) }
            guard let record = found else {
                i += 1
                position = nil
                continue
            }

            // Preserve the delimiter state across lines. A quote in a braced
            // title (e.g. {A 5" disk}) is just text, even on a line by itself.
            let startLine = i
            var delimiters = Delimiters(record)
            var nestedRecord = false
            i = record.bodyLine
            var close = delimiters.scanLine(lines[i].unicodeScalars[record.body...])
            while close == nil && i + 1 < lines.count {
                i += 1
                // At the field level a second record means the first one
                // was never closed. Inside a value or a comment it can be a literal example.
                if record.directive != "comment", delimiters.depth == 1, !delimiters.inQuote, startsRecord(i, of: lines) {
                    nestedRecord = true
                }
                close = delimiters.scanLine(lines[i].unicodeScalars)
            }

            // The text behind a record belongs to its range, unless another record follows on the line.
            var end = lines[i].endIndex
            position = nil
            if let close {
                let behind = content.unicodeScalars.index(after: close)
                position = behind
                if nextRecord(in: lines[i].unicodeScalars[behind...], at: i, of: lines).record != nil { end = behind }
            }
            let isIndent = text.startIndex == lines[startLine].startIndex && text.allSatisfy(\.properties.isWhitespace)
            let range = (isIndent ? text.startIndex : record.start)..<end

            var isRead = false
            if let close, !nestedRecord, !delimiters.hasStrayRecord {
                let body = content[record.body..<close].unicodeScalars
                switch record.directive {
                case nil:
                    if let entry = parseEntry(body, type: record.type, rawText: String(content[range]), lineNumber: startLine + 1) {
                        entries.append(entry)
                        if includeRanges { entryRanges.append(range) }
                        isRead = true
                    }
                case "string": isRead = parseFields(body) != nil
                default: isRead = true
                }
            }
            outside = Outside(isReported: !isRead)
            if !isRead {
                unreadEntryLines.append(startLine + 1)
                // Retain the line numbers of records swallowed by a
                // broken opener. Never reinterpret them as valid input.
                if i > startLine {
                    for line in (startLine + 1)...i where startsRecord(line, of: lines) {
                        unreadEntryLines.append(line + 1)
                    }
                }
            }
            if position == nil { i += 1 }
        }

        let file = BibFile(entries: entries, filePath: filePath, rawContent: content, comments: comments)
        return BibParseResult(file: file, entryRanges: entryRanges, unreadEntryLines: unreadEntryLines)
    }

    /// The line breaks of BibTeX. `Character.isNewline` also accepts U+2028, form feed and
    /// others, which are text inside a value. Swift treats CRLF as one Character.
    private static func isLineBreak(_ ch: Character) -> Bool {
        ch == "\n" || ch == "\r\n" || ch == "\r"
    }

    // MARK: - Finding Records

    /// `@type{` or `@type(`.
    private struct Record {
        let type: String
        /// The index of the `@`.
        let start: String.Index
        /// The index behind the opening delimiter, and the line that holds it.
        let body: String.Index
        let bodyLine: Int
        let isParenthesized: Bool

        /// `comment`, `string` or `preamble`; nil for an entry.
        var directive: String? {
            let name = type.lowercased()
            return ["comment", "string", "preamble"].contains(name) ? name : nil
        }
    }

    /// The first record in a line, or in the rest of one, and the text before it.
    /// Outside the records `%` hides the rest of the line, but not `\%`.
    private static func nextRecord(in line: Scalars, at row: Int, of lines: [Substring]) -> (text: Scalars, record: Record?) {
        for index in line.indices {
            if line[index] == "%", line[..<index].last != "\\" { return (line[..<index], nil) }
            if line[index] == "@", let record = record(at: index, in: line, at: row, of: lines) {
                return (line[..<index], record)
            }
        }
        return (line, nil)
    }

    /// Other uses of `@`, such as an e-mail address or a note, start no record.
    private static func record(at start: String.Index, in line: Scalars, at row: Int, of lines: [Substring]) -> Record? {
        var rest = line[start...].dropFirst().drop(while: \.properties.isWhitespace)
        let type = rest.prefix { !$0.properties.isWhitespace && !"@{}(),=\"#%".unicodeScalars.contains($0) }
        guard !type.isEmpty else { return nil }
        rest = rest[type.endIndex...].drop(while: \.properties.isWhitespace)
        var bodyLine = row
        while rest.isEmpty, bodyLine + 1 < lines.count {
            bodyLine += 1
            rest = lines[bodyLine].unicodeScalars.drop(while: \.properties.isWhitespace)
            guard rest.isEmpty || rest.first == "{" else { return nil }
        }
        guard let opener = rest.first, opener == "{" || opener == "(" else { return nil }
        if opener == "(", let before = line[..<start].last, before.properties.isAlphabetic || before.properties.numericType != nil {
            return nil   // name@host (note)
        }
        return Record(type: String(type), start: start, body: rest.dropFirst().startIndex,
                      bodyLine: bodyLine, isParenthesized: opener == "(")
    }

    /// Whether the line begins with an entry.
    private static func startsRecord(_ row: Int, of lines: [Substring]) -> Bool {
        let line = lines[row].unicodeScalars
        guard let first = line.firstIndex(where: { !$0.properties.isWhitespace }), line[first] == "@",
              let record = record(at: first, in: line, at: row, of: lines) else { return false }
        return record.directive == nil
    }

    /// The text between two records. BibTeX skips it, and it can hold notes. But the
    /// fields behind a brace too many, or behind a type without its opening brace, end up here as well.
    private struct Outside {
        /// One message for each stretch of text is enough, and none behind a record that has its own.
        var isReported = false
        private var depth = 0
        private var hasWords = false

        init(isReported: Bool = false) { self.isReported = isReported }

        mutating func losesText(_ text: Scalars) -> Bool {
            guard !isReported else { return false }
            let start = text.drop(while: \.properties.isWhitespace).prefix(8)
            if start.count == 8, String(start).lowercased() == "@comment" { return false }
            var hasEqualsSign = false
            for ch in text {
                switch ch {
                case "{": depth += 1
                case "}":
                    if depth == 0, hasWords { isReported = true }
                    depth = max(0, depth - 1)
                case "=":
                    hasEqualsSign = true
                    if depth > 0, hasWords { isReported = true }   // a record without its `@`
                default: if ch.properties.isAlphabetic || ch.properties.numericType != nil { hasWords = true }
                }
            }
            if hasEqualsSign, String(text).range(of: Self.field, options: .regularExpression) != nil { isReported = true }
            return isReported
        }

        /// `name = {` or `name = "` anywhere, `name = word` only where a field can start, and either on two lines.
        private static let field =
            #"(^|[\s,{}(])[A-Za-z][\w:+-]*\s*=\s*["{]|(^|[,}])\s*[A-Za-z][\w:+-]*\s*=\s*(\w|$)|^\s*=\s*["{]"#
    }

    // MARK: - Entry Parsing

    private static func parseEntry(_ body: Scalars, type: String, rawText: String, lineNumber: Int) -> BibEntry? {
        // The key is everything before the first comma.
        guard let comma = body.firstIndex(of: ",") else { return nil }
        let key = String(body[..<comma]).trimmingCharacters(in: .whitespacesAndNewlines)
        // Without the comma behind the key, or without a key, a field would become part of it.
        guard !key.isEmpty, !key.contains(where: { isLineBreak($0) }),
              !key.unicodeScalars.contains(where: { $0 == "{" || $0 == "}" }),
              key.range(of: #"(^|\s)[A-Za-z][\w:+-]*\s*=|=\s*""#, options: .regularExpression) == nil,
              let fields = parseFields(body[comma...]) else { return nil }
        return BibEntry(entryType: type, key: key, fields: fields, rawText: rawText, lineNumber: lineNumber)
    }

    /// The fields of a body, or nil if there is anything in it that is not part of a field.
    private static func parseFields(_ body: Scalars) -> OrderedDict? {
        var fields = OrderedDict()
        var rest = body
        while true {
            skipSpaceAndComments(&rest)
            guard let next = rest.first else { return fields }
            if next == "," {
                rest = rest.dropFirst()
                continue
            }
            let name = rest.prefix(while: isNameScalar)
            guard !name.isEmpty else { return nil }
            rest = rest[name.endIndex...]
            skipSpaceAndComments(&rest)
            guard rest.first == "=" else { return nil }
            rest = rest.dropFirst()
            guard let value = readValue(&rest) else { return nil }
            fields[String(name)] = value
        }
    }

    /// The characters of a name in biber, and letters of any script.
    private static func isNameScalar(_ ch: Unicode.Scalar) -> Bool {
        ch.properties.isAlphabetic || ch.properties.numericType != nil || "!$&*+-./:;<>?[]^_`|'".unicodeScalars.contains(ch)
    }

    /// Returns whether there was a `%` comment.
    @discardableResult
    private static func skipSpaceAndComments(_ text: inout Scalars) -> Bool {
        var hasComment = false
        while true {
            text = text.drop(while: \.properties.isWhitespace)
            guard text.first == "%" else { return hasComment }
            hasComment = true
            text = text.drop { $0 != "\n" && $0 != "\r" }
        }
    }

    /// Reads a value: parts in braces, in quotes or bare, joined with `#`. Joined literals are one text, as in
    /// BibTeX. With an abbreviation among them the value stays as written, because only its definition has the text.
    private static func readValue(_ rest: inout Scalars) -> String? {
        skipSpaceAndComments(&rest)
        let source = rest
        var parts: [(text: String, source: String)] = []
        var isLiteral = true, hasComment = false
        while true {
            guard let first = rest.first else { return nil }
            let part: Scalars
            if first == "{" || first == "\"" {
                var delimiters = Delimiters()
                delimiters.expectingValue = true
                guard let close = rest.indices.first(where: {
                    delimiters.consume(rest[$0])
                    return delimiters.depth == 1 && !delimiters.inQuote
                }) else { return nil }
                part = rest[...close]
                parts.append((String(part.dropFirst().dropLast()), String(part)))
            } else {
                guard let end = endOfBareValue(rest) else { return nil }
                part = rest[..<end]
                let text = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
                // Behind a `#` an `=` is the one of the next field: something is missing between them.
                guard !text.isEmpty, parts.isEmpty || !text.contains("=") else { return nil }
                if !text.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) }) { isLiteral = false }
                parts.append((text, text))
            }
            rest = rest[part.endIndex...]
            var next = rest
            let isInterrupted = skipSpaceAndComments(&next)
            guard next.first == "#" else { break }
            next = next.dropFirst()
            hasComment = skipSpaceAndComments(&next) || isInterrupted || hasComment
            rest = next
        }
        if parts.count == 1 { return parts[0].text }
        if isLiteral { return parts.map(\.text).joined() }
        if hasComment { return parts.map(\.source).joined(separator: " # ") }
        return String(source[..<rest.startIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Where a value without delimiters ends: at a comma, a comment or a `#`, or before the next
    /// field if the comma is missing. Nil if it runs into another record, or if it is not clear
    /// which text belongs to the value.
    private static func endOfBareValue(_ text: Scalars) -> String.Index? {
        var delimiters = Delimiters()
        delimiters.expectingValue = true
        for index in text.indices {
            let ch = text[index]
            if delimiters.depth == 1, !delimiters.inQuote {
                if ch == "," || ch == "#" {
                    // A comma in an address: `http://host/a,%20b`.
                    let behind = text[index...].dropFirst()
                    return delimiters.bare?.isURL == true && behind.first == "%" && startsWithCode(behind.dropFirst(), withDigit: true) ? nil : index
                }
                if ch == "%", !delimiters.escaped {
                    switch delimiters.percentSign(at: index, in: text) {
                    case .comment: return index
                    case .unclear: return nil
                    case .text: break
                    }
                }
                if ch == "@", record(at: index, in: text[index...], at: 0, of: []) != nil { return nil }
                if ch == "=", let bare = delimiters.bare {
                    let next = text[index...].dropFirst().first { !$0.properties.isWhitespace }
                    let opensValue = next == "{" || next == "\""
                    // An `=` as in `http://host/?id=5` belongs to the value.
                    if bare.isName || opensValue && !(bare.isURL && bare.isInWord) {
                        // `2020 note =` lacks a comma. In `a study of x = 5` nobody can tell.
                        guard bare.isName, bare.words == 2, bare.beginsWithNumber || opensValue else { return nil }
                        return startOfLastWord(in: text[..<index])
                    }
                }
            }
            delimiters.consume(ch)
            if delimiters.depth < 1 { return nil }
        }
        return text.endIndex
    }

    /// Whether the text begins like that behind the `%` of `%20`. A comment can begin with letters, as in `%added`.
    private static func startsWithCode(_ text: Scalars, withDigit: Bool = false) -> Bool {
        let code = text.prefix(2)
        return code.count == 2 && code.allSatisfy(\.properties.isASCIIHexDigit)
            && (!withDigit || code.contains { ("0"..."9").contains($0) })
    }

    private static func startOfLastWord(in text: Scalars) -> String.Index? {
        guard let last = text.lastIndex(where: { !$0.properties.isWhitespace }),
              let space = text[...last].lastIndex(where: \.properties.isWhitespace) else { return nil }
        return text.index(after: space)
    }

    /// What was read of a value without delimiters, up to the current character.
    private struct BareValue {
        private(set) var words = 0
        /// Whether the last character was part of a word.
        private(set) var isInWord = false
        private(set) var beginsWithNumber = false
        // About the last word. `2020-05-01` is a number, and an abbreviation or the name of a field is a name.
        private(set) var isNumber = false
        private(set) var isName = false
        private(set) var isURL = false

        mutating func consume(_ ch: Unicode.Scalar) {
            if !isInWord {
                words += 1
                isInWord = true
                isNumber = true
                isName = ch.properties.isAlphabetic
                isURL = false
            }
            if !("0"..."9").contains(ch), ch != "-", ch != ".", ch != "/" { isNumber = false }
            if !ch.properties.isAlphabetic, ch.properties.numericType == nil, !"_:+-.".unicodeScalars.contains(ch) { isName = false }
            if ch == "/" { isURL = true }
            if words == 1 { beginsWithNumber = isNumber }
        }

        mutating func endWord() { isInWord = false }
    }

    private enum PercentSign { case comment, text, unclear }

    /// The entry scanner and the field reader must agree about where a
    /// quoted value ends. Braces inside quotes protect literal quote marks.
    private struct Delimiters {
        /// `comment`, `string` or `preamble`; nil for an entry.
        private var directive: String?
        private var isParenthesized = false
        /// 1 directly inside the record.
        private(set) var depth = 1
        private(set) var inQuote = false
        var expectingValue = false
        /// In a preamble there are no fields to check, only texts.
        private(set) var hasStrayRecord = false
        private(set) var escaped = false
        /// Nil outside of a value without delimiters.
        private(set) var bare: BareValue?
        /// Up to the first comma an entry has its key, in which `%` is text
        /// (`doi%2F…`), as `parseEntry` reads it.
        private var inKey = true

        init() {}

        init(_ record: Record) {
            directive = record.directive
            isParenthesized = record.isParenthesized
            expectingValue = directive == "preamble"
        }

        /// Returns the index of the delimiter that closes the record.
        mutating func scanLine(_ line: Scalars) -> String.Index? {
            defer {
                escaped = false
                bare?.endWord()
            }
            for index in line.indices {
                if line[index] == "%", canStartComment, percentSign(at: index, in: line, isLine: true) == .comment {
                    bare = nil
                    return nil
                }
                consume(line[index])
                if depth == 0 { return index }
            }
            return nil
        }

        /// In `@comment` a `%` is text, and so is `\%`.
        private var canStartComment: Bool {
            depth == 1 && !inQuote && !escaped && directive != "comment" && !(directive == nil && inKey)
        }

        /// A `%` hides the rest of the line. But behind a value without delimiters it can be part of the text:
        /// it is in `http://host/a%20b`, and in `50% off, year = 2020` nobody can tell.
        /// In a line alone it cannot be seen what follows the comment. The reader of the fields decides then.
        func percentSign(at index: String.Index, in text: Scalars, isLine: Bool = false) -> PercentSign {
            guard let bare else { return .comment }
            let behind = text[index...].dropFirst()
            if bare.isInWord, bare.isURL, startsWithCode(behind) { return .text }
            if bare.isInWord, !bare.isNumber, !bare.isName { return .unclear }
            if bare.isInWord || bare.isURL, startsWithCode(behind, withDigit: true) { return .unclear }
            // BibTeX knows no more than one word without delimiters.
            guard bare.words == 1 else { return .unclear }
            let line = behind.prefix { $0 != "\n" && $0 != "\r" }
            guard line.contains(",") else { return .comment }
            if String(line).range(of: #",\s*[A-Za-z][\w:+.-]*\s*="#, options: .regularExpression) != nil { return .unclear }
            guard !isLine else { return .comment }
            // If the next field follows without a comma, then the one in the line was meant.
            var next = behind[line.endIndex...]
            skipSpaceAndComments(&next)
            if next.isEmpty, bare.isInWord, line.last(where: { !$0.properties.isWhitespace }) == "," { return .unclear }
            return next.isEmpty || next.first == "," || next.first == "#" ? .comment : .unclear
        }

        mutating func consume(_ ch: Unicode.Scalar) {
            followBareValue(ch)
            if ch == "{" {
                depth += 1
            } else if ch == "}" {
                if depth > 1 || !inQuote && !isParenthesized { depth -= 1 }
            } else if ch == ")" {
                if isParenthesized, depth == 1, !inQuote { depth = 0 }
            } else if ch == "\"", depth == 1, !escaped, inQuote || expectingValue {
                inQuote.toggle()
            } else if ch == "@", depth == 1, !inQuote, directive == "preamble" {
                hasStrayRecord = true
            }
            if !ch.properties.isWhitespace {
                expectingValue = (ch == "=" || ch == "#") && bare == nil && depth == 1 && !inQuote && directive != "comment"
                if ch == ",", depth == 1 { inKey = false }
            }
            escaped = ch == "\\" && !escaped
        }

        private mutating func followBareValue(_ ch: Unicode.Scalar) {
            guard directive == nil || directive == "string" else { return }
            if depth > 1 || inQuote {
                bare?.consume(ch)
            } else if ch == "," || ch == "#" || ch == "=" && bare?.isName == true {
                bare = nil
            } else if ch.properties.isWhitespace {
                bare?.endWord()
            } else {
                if bare == nil, expectingValue, ch != "{", ch != "\"" { bare = BareValue() }
                bare?.consume(ch)
            }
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
