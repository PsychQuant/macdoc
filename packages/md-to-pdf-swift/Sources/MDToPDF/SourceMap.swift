/// A place in the Markdown source: line and UTF-8 column, both counted from 1, as
/// swift-markdown reports them.
public struct SourcePosition: Hashable, Comparable, Sendable {
    public var line: Int
    public var column: Int

    public init(line: Int, column: Int) {
        self.line = line
        self.column = column
    }

    public static func < (lhs: SourcePosition, rhs: SourcePosition) -> Bool {
        (lhs.line, lhs.column) < (rhs.line, rhs.column)
    }
}

/// Relates character indices of the styled text (UTF-16 offsets) to positions in the
/// Markdown source.
///
/// Granularity:
/// - a character from a text node maps to its own position when the node's source bytes
///   equal its text, and to the start of the node otherwise (escapes, entities);
/// - a character from inline code or raw HTML maps to the start of the node;
/// - a character from a code block maps to column 1 of its source line;
/// - a character the styler generated (list markers, separators, table structure) maps
///   to nothing.
public struct SourceMap: Sendable {
    /// A run of characters of the styled text that came from one place of the source.
    struct Segment: Sendable {
        var range: Range<Int>
        var origin: Origin
    }

    enum Origin: Sendable {
        /// Every character maps to its own column: the column of the first character
        /// plus the UTF-8 offset of the character inside the run.
        case exact(line: Int, column: Int, utf8Offsets: [Int])
        /// Every character maps to the same position.
        case fixed(SourcePosition)
    }

    /// Segments in ascending, non-overlapping order of character index.
    let segments: [Segment]

    init(segments: [Segment] = []) {
        self.segments = segments
    }

    /// The UTF-8 offset of every UTF-16 unit of a string, counted from its start. Both
    /// units of a surrogate pair carry the offset of their scalar.
    static func utf8Offsets(of text: String) -> [Int] {
        var offsets: [Int] = []
        offsets.reserveCapacity(text.utf16.count)
        var offset = 0
        for scalar in text.unicodeScalars {
            for _ in 0..<scalar.utf16.count {
                offsets.append(offset)
            }
            offset += scalar.utf8.count
        }
        return offsets
    }

    private func segment(containing index: Int) -> Segment? {
        var low = 0
        var high = segments.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let range = segments[middle].range
            if index < range.lowerBound {
                high = middle - 1
            } else if index >= range.upperBound {
                low = middle + 1
            } else {
                return segments[middle]
            }
        }
        return nil
    }

    /// The source position of a character, or nil for a generated character or an index
    /// outside the text.
    public func position(ofCharacterAt index: Int) -> SourcePosition? {
        guard let segment = segment(containing: index) else { return nil }
        switch segment.origin {
        case .fixed(let position):
            return position
        case .exact(let line, let column, let utf8Offsets):
            return SourcePosition(line: line, column: column + utf8Offsets[index - segment.range.lowerBound])
        }
    }

    /// The lowest character index whose position is not before `position`, or nil when
    /// no character qualifies.
    public func characterIndex(notBefore position: SourcePosition) -> Int? {
        for segment in segments {
            switch segment.origin {
            case .fixed(let fixed):
                if fixed >= position { return segment.range.lowerBound }
            case .exact(let line, let column, let utf8Offsets):
                if line > position.line { return segment.range.lowerBound }
                guard line == position.line else { continue }
                if let offset = utf8Offsets.firstIndex(where: { column + $0 >= position.column }) {
                    return segment.range.lowerBound + offset
                }
            }
        }
        return nil
    }
}
