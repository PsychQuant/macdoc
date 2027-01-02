# md-to-word-swift

Direct Markdown → Word (`.docx`) converter for macdoc.

## Design

- **Source parser:** `swift-markdown`
- **Target model:** `OOXMLSwift.WordDocument`
- **Archive writer:** `OOXMLSwift.DocxWriter`
- **Protocol surface:** `DocConverterSwift.DocumentConverter`

This package keeps the conversion path direct: Markdown AST is mapped into native Word structures instead of routing through HTML.

## Supported features

- headings → Word heading styles
- paragraphs + inline formatting
- ordered / unordered lists
- tables (column widths follow the content; see below)
- hyperlinks
- fenced code blocks (monospace + shaded paragraphs)
- YAML frontmatter → Word document properties

## Table widths

Tables are written with a fixed layout, so Word uses the column widths in the file as they are. A table is never wider than the text area (page width minus the left and right margins, 9360 twips for the page this converter writes).

- A table whose content fits is as wide as its content, not as the page.
- Otherwise the table fills the text area. Columns with more text get more of it, short columns stay on one line, and a column keeps the width of its longest word.
- When even the longest words do not fit side by side, the table still fills the text area and some words are broken. A column whose longest word is short enough keeps it. Only the columns with the longest words are cut, and they share the room that is left equally. So one long string without spaces (a URL, a path) is broken, as it would be at any width, and the other columns stay as wide as their words.

The package has no font metrics. Text is measured with fixed estimates for the 11 pt body font: 120 twips for a Latin letter or digit, 135 for a character of inline code, 240 for an East Asian wide character, plus 360 twips a column for cell margins, border and a little slack. The rules and the constants are in `Sources/MDToWord/MarkdownTableColumnWidths.swift`.

A table inside a block quote or a list item is written at the left margin, without the indent of the text around it. The paragraph in a cell has no space after it, so a row is as tall as its text.

## Usage

```swift
import Foundation
import MDToWord

let converter = MarkdownToWordConverter()
try converter.convertToFile(
    input: URL(fileURLWithPath: "notes.md"),
    output: URL(fileURLWithPath: "notes.docx")
)
```

## Testing

```bash
cd packages/md-to-word-swift
swift test
```
