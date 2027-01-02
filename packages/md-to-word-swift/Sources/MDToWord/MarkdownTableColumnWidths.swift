import Foundation
import OOXMLSwift

/// Column widths for the tables `MarkdownToWordConverter` writes (macdoc#402).
///
/// The tables have a fixed layout, so Word uses exactly the widths in the
/// file. Every column used to be 2400 twips wide, which put a table of four or
/// more columns past the right margin of the default page (9360 twips of text).
///
/// The widths are shared out in four steps:
///
/// 1. Each column has a natural width, its longest cell on one line, and a
///    minimum, its longest word. A cell with line breaks (`<br>`) counts as
///    its widest line.
/// 2. When the natural widths fit in the text area they are used as they are:
///    a table with little content is narrower than the page.
/// 3. Otherwise the table is as wide as the text area. Every column first
///    gets its longest word, or half of an equal share of the page when that
///    is more and the column can use it. The rest is shared among the columns
///    in proportion to what each still lacks of its natural width. So short
///    columns stay on one line, and of two long columns the longer one is the
///    wider. When the half shares and the longest words do not fit together,
///    the columns start from their longest words alone.
/// 4. When even the longest words do not fit side by side, the table is as
///    wide as the text area and some words are cut. A column whose longest
///    word is short enough keeps it; only the columns with the longest words
///    are cut, and they share the room that is left equally. So one long
///    string without white space (an address, a path) is cut, which it would
///    be at any width, and does not make the other columns narrower than
///    their words.
///
/// The widths are for the page the document has when the table is built, the
/// one the converter writes. `MarkdownToWordConverter.fitTableWidths(in:toPageOf:)`
/// computes them again when the page is changed afterwards.
///
/// This package has no font metrics, so text is measured with fixed
/// estimates for the 11 pt body font of the written file (1 em = 220 twips).
/// A real line can be a little wider or narrower than the estimate: Word then
/// wraps the cell one word earlier or later, and the table width stays the same.
enum MarkdownTableColumnWidths {
    /// A Latin letter, digit or other narrow character. The body font's
    /// average is about half an em (110 twips); the rest is room for capital
    /// letters and bold.
    static let narrowCharacterWidth = 120
    /// A narrow character of inline code. The code font is monospaced at
    /// 0.6 em (132 twips).
    static let monospaceCharacterWidth = 135
    /// An East Asian wide character (Han, kana, Hangul, full-width forms,
    /// emoji): one em (220 twips) and the same room to spare as a narrow
    /// character, so it counts as two narrow characters.
    static let wideCharacterWidth = 2 * narrowCharacterWidth
    /// What a column needs besides its text: Word's left and right cell
    /// margins (108 twips each; 115 where a reader follows the default of the
    /// standard) and the border, about 240 twips, plus 120 twips so that an
    /// estimate that is slightly short does not wrap the cell.
    static let columnOverhead = 360

    /// The room a cell's text needs, in twips, without `columnOverhead`.
    struct CellWidth: Equatable {
        /// All of the text on one line; with line breaks in the cell, the
        /// widest of its lines.
        var line = 0
        /// The longest piece that cannot be broken across lines.
        var word = 0
    }

    /// The width between the left and right margins of a page of `section`.
    /// The converter writes a single text column, so this is the widest a
    /// table can be. A section with several text columns is treated the same.
    static func textWidth(of section: SectionProperties) -> Int {
        section.pageSize.width - section.pageMargins.left - section.pageMargins.right - section.pageMargins.gutter
    }

    /// Measures a cell's runs of text in order. A word ends at white space. A
    /// wide character is a word by itself, because a line can break on either
    /// side of it. A word can continue from one run into the next. A line feed
    /// is a line break (`layoutRuns(of:)`): it ends the line and the word, and
    /// the cell is as wide as its widest line.
    static func measure(_ runs: [(text: String, monospace: Bool)]) -> CellWidth {
        var cell = CellWidth()
        var line = 0
        var word = 0
        for run in runs {
            for scalar in run.text.unicodeScalars {
                if scalar == "\n" {
                    line = 0
                    word = 0
                    continue
                }
                let width = characterWidth(scalar, monospace: run.monospace)
                line += width
                cell.line = max(cell.line, line)
                if scalar.properties.isWhitespace {
                    word = 0
                } else if width == wideCharacterWidth {
                    cell.word = max(cell.word, width)
                    word = 0
                } else {
                    word += width
                    cell.word = max(cell.word, word)
                }
            }
        }
        return cell
    }

    /// Gives `table` its column widths for a page with `available` twips
    /// between the margins: every cell gets the width of its column
    /// (`w:tcW`; `w:tblGrid` is written from the cells of the first row) and
    /// the table the sum of the columns (`w:tblW`), all in twips. Used when
    /// the converter builds a table and when
    /// `MarkdownToWordConverter.fitTableWidths(in:)` fits it again, so both
    /// measure the cells the same way.
    ///
    /// - Returns: whether a width was changed.
    @discardableResult
    static func assign(to table: inout Table, within available: Int) -> Bool {
        var rows = table.rows
        let widths = fit(rows.map { $0.cells.map { measure(layoutRuns(of: $0)) } }, within: available)
        var changed = false
        for rowIndex in rows.indices {
            var cells = rows[rowIndex].cells
            for column in cells.indices
            where cells[column].properties.width != widths[column] || cells[column].properties.widthType != .dxa {
                cells[column].properties.width = widths[column]
                cells[column].properties.widthType = .dxa
                changed = true
            }
            rows[rowIndex].cells = cells
        }
        let total = widths.reduce(0, +)
        if table.properties.width != total || table.properties.widthType != .dxa {
            table.properties.width = total
            table.properties.widthType = .dxa
            changed = true
        }
        if changed {
            table.rows = rows
        }
        return changed
    }

    /// Whether `table` has the shape of the tables the converter writes, the
    /// only one `assign(to:within:)` can fit: built in memory, fixed layout,
    /// one cell a column (no merged cells) and no table inside a cell.
    static func isWrittenByConverter(_ table: Table) -> Bool {
        guard table.xmlNode == nil, table.properties.layout == .fixed else { return false }
        return table.rows.allSatisfy { row in
            row.cells.allSatisfy { cell in
                cell.properties.gridSpan == nil && cell.properties.verticalMerge == nil && cell.nestedTables.isEmpty
            }
        }
    }

    /// The text of a cell as it is laid out, in reading order: a link is its
    /// label, a formula the characters in it, and inline code is marked as
    /// monospaced. A line break (`<br>` in the Markdown cell) is a line feed,
    /// the only one a cell of the converter can have: the text of a Markdown
    /// table cell is a single line.
    static func layoutRuns(of cell: TableCell) -> [(text: String, monospace: Bool)] {
        func layout(_ run: Run) -> (text: String, monospace: Bool) {
            if run.rawXML == lineBreakRunXML { return ("\n", false) }
            return (run.rawXML.map(stripHTML(from:)) ?? run.text, run.properties.fontName == "Menlo")
        }
        return cell.paragraphs.flatMap { paragraph -> [(text: String, monospace: Bool)] in
            guard !paragraph.hyperlinks.isEmpty else { return paragraph.runs.map(layout) }
            // With links, the converter has given every run a position.
            let runs = paragraph.runs.map { (position: $0.position ?? 0, runs: [layout($0)]) }
            let links = paragraph.hyperlinks.map { (position: $0.position ?? 0, runs: $0.runs.map(layout)) }
            return (runs + links).sorted { $0.position < $1.position }.flatMap(\.runs)
        }
    }

    /// The width of each column, in twips, for a table whose cells need
    /// `rows` (one array per row) on a page with `available` twips between the
    /// margins. The widths never add up to more than `available`, unless it
    /// is less than a twip a column.
    static func fit(_ rows: [[CellWidth]], within available: Int) -> [Int] {
        let count = rows.map(\.count).max() ?? 0
        guard count > 0 else { return [] }
        // An empty column is as wide as one with a single character.
        var natural = [Int](repeating: narrowCharacterWidth + columnOverhead, count: count)
        var minimum = natural
        for row in rows {
            for (column, cell) in row.enumerated() {
                natural[column] = max(natural[column], cell.line + columnOverhead)
                minimum[column] = max(minimum[column], cell.word + columnOverhead)
            }
        }
        // A page without room between its margins is treated as one with a
        // twip a column. The longest words cannot fit on it, so the equal
        // split below gives every column at least one twip.
        let available = max(available, count)

        if natural.reduce(0, +) <= available {
            return natural
        }
        if minimum.reduce(0, +) >= available {
            return fairShare(available, among: minimum)
        }

        // Every column starts from its floor: its longest word, or half of an
        // equal share of the page when that is more and the column can use it.
        let halfShare = available / count / 2
        var floors = zip(minimum, natural).map { max($0, min($1, halfShare)) }
        if floors.reduce(0, +) > available {
            floors = minimum
        }
        // The rest goes to the columns that are still short of their natural
        // width, in proportion to how much each of them lacks.
        let lacking = zip(natural, floors).map { max($0 - $1, 0) }
        return zip(floors, share(available - floors.reduce(0, +), by: lacking)).map(+)
    }

    /// `available` split among columns that want `wanted` and cannot all have
    /// it (max-min fairness). The columns are taken from the smallest want to
    /// the largest. A column gets what it wants as long as every column still
    /// left could get as much. From the first column for which that is not so,
    /// the columns still left share what remains equally; the twips lost to
    /// rounding down go to the first of them in table order. The parts add up
    /// to `available`, and no column that gets less than it wants gets less
    /// than a column that gets all of it (the rounding twip apart).
    private static func fairShare(_ available: Int, among wanted: [Int]) -> [Int] {
        var parts = wanted
        var remaining = available
        let ascending = wanted.indices.sorted { (wanted[$0], $0) < (wanted[$1], $1) }
        for (position, column) in ascending.enumerated() {
            let left = ascending.count - position
            if wanted[column] * left <= remaining {
                remaining -= wanted[column]
                continue
            }
            let level = remaining / left
            var extra = remaining - level * left
            for cut in ascending[position...].sorted() {
                parts[cut] = level + (extra > 0 ? 1 : 0)
                extra -= 1
            }
            break
        }
        return parts
    }

    /// `total` split in proportion to `weights`, in whole twips that add up
    /// to `total`. The twips lost to rounding down go to the first columns
    /// that have a weight.
    private static func share(_ total: Int, by weights: [Int]) -> [Int] {
        let weightTotal = weights.reduce(0, +)
        guard weightTotal > 0 else { return weights.map { _ in 0 } }
        var parts = weights.map { total * $0 / weightTotal }
        var left = total - parts.reduce(0, +)
        for index in parts.indices where left > 0 && weights[index] > 0 {
            parts[index] += 1
            left -= 1
        }
        return parts
    }

    private static func characterWidth(_ scalar: Unicode.Scalar, monospace: Bool) -> Int {
        switch scalar.value {
        case 0x1100...0x115F,   // Hangul Jamo
             0x2E80...0x303E,   // CJK radicals, symbols and punctuation
             0x3041...0x33FF,   // kana, Bopomofo, CJK compatibility
             0x3400...0x4DBF,   // CJK extension A
             0x4E00...0xA4CF,   // CJK unified ideographs, Yi
             0xAC00...0xD7A3,   // Hangul syllables
             0xF900...0xFAFF,   // CJK compatibility ideographs
             0xFE30...0xFE6F,   // CJK compatibility and small forms
             0xFF00...0xFF60,   // full-width forms
             0xFFE0...0xFFE6,   // full-width signs
             0x1F300...0x1FAFF, // emoji and pictographs
             0x20000...0x3FFFD: // CJK extension B and later
            return wideCharacterWidth
        default:
            break
        }
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .enclosingMark, .format, .control:
            return 0
        default:
            return monospace ? monospaceCharacterWidth : narrowCharacterWidth
        }
    }
}
