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
- line breaks: a Markdown hard break and the HTML `<br>` element both become a line break in the paragraph (`<w:br/>`)
- ordered / unordered lists
- tables (column widths follow the content; see below), with `<br>` for a line break inside a cell
- hyperlinks
- fenced code blocks (monospace + shaded paragraphs)
- YAML frontmatter → Word document properties

## Line breaks and inline HTML

A Markdown hard break (two trailing spaces or a backslash at the end of a line) is a line break inside the paragraph, `<w:r><w:br/></w:r>`. The HTML line-break element is written the same way, wherever inline text is allowed: body text, headings, list items, block quotes, link labels and table cells. A cell of a Markdown table is a single line of source, so `<br>` is the only way to break a line in it:

```markdown
| Item | Note |
|------|------|
| first line<br>second line | one<br>two<br>three |
```

- `<br>`, `<br/>` and `<br />` are read, in any letter case, with or without attributes. A closing `</br>` is not.
- The end of the source line after a `<br>` belongs to that break, also with a space or a tab in between: it adds neither a space nor, with `hardLineBreaks`, a second break.
- `<sup>` and `<sub>` become superscript and subscript. Every other inline tag is removed and the text between the tags is kept. No other HTML is interpreted. An HTML block is left out as a whole, as before; a paragraph whose first line is nothing but `<br>` is such a block, up to the next blank line.
- `<br>` inside inline code or a code block is text.
- The document title taken from the first heading has a space where the heading has a line break.

## Table widths

Tables are written with a fixed layout, so Word uses the column widths in the file as they are. The widths are computed for the page the converter writes (US Letter with one-inch margins), and a table is never wider than its text area (page width minus the left and right margins, 9360 twips). For a page that is changed afterwards, see [After changing the page](#after-changing-the-page).

- A table whose content fits is as wide as its content, not as the page. A cell with line breaks (`<br>`) counts as its widest line, and a word ends at a break.
- Otherwise the table fills the text area. Columns with more text get more of it, short columns stay on one line, and a column keeps the width of its longest word.
- When even the longest words do not fit side by side, the table still fills the text area and some words are broken. A column whose longest word is short enough keeps it. Only the columns with the longest words are cut, and they share the room that is left equally. So one long string without spaces (a URL, a path) is broken, as it would be at any width, and the other columns stay as wide as their words.

The package has no font metrics. Text is measured with fixed estimates for the 11 pt body font the converter writes: 120 twips for a Latin letter or digit, 135 for a character of inline code, 240 for an East Asian wide character, plus 360 twips a column for cell margins, border and a little slack. The rules and the constants are in `Sources/MDToWord/MarkdownTableColumnWidths.swift`.

A table inside a block quote or a list item is written at the left margin, without the indent of the text around it. The paragraph in a cell has no space after it, so a row is as tall as its text.

### After changing the page

Because the layout is fixed, a table keeps its widths when the page size or the margins of the converted document are changed afterwards, and it can then end past the right margin. `MarkdownToWordConverter.fitTableWidths(in:toPageOf:)` measures the tables again, exactly as during the conversion, and shares the columns out for another page. It returns whether a width changed, and leaves a document alone whose tables already have the widths for that page.

```swift
var document = try converter.convertToDocument(input: URL(fileURLWithPath: "notes.md"))
document.sectionProperties.pageSize = .a4
MarkdownToWordConverter.fitTableWidths(in: &document)   // for the page the document has now
try DocxWriter.write(document, to: URL(fileURLWithPath: "notes.docx"))
```

A formatting profile (`WordDocument.applyFormattingProfile(_:context:)`) replaces page size and margins. Fit the tables *before* the profile is applied, for the page it gives:

```swift
var profiled = converted                       // a copy, to learn the page of the profile
try profiled.applyFormattingProfile(profile, context: .newDocument)
var document = converted
MarkdownToWordConverter.fitTableWidths(in: &document, toPageOf: profiled.sectionProperties)
try document.applyFormattingProfile(profile, context: .newDocument)
```

Fitting after the profile works as well, but `word/document.xml` is then written again from the typed model, which drops what that model does not hold of the profile's section (`w:code` of `w:pgSz`). The macdoc CLI fits before: `macdoc convert --to docx file.md` with `--profile official`, or with `official` as the configured default, writes tables that fit the page of the written file.

Limits:

- Only tables directly in the body, as the converter writes them (fixed layout, no merged cells), are fitted. A table inside a cell or a content control is left alone.
- The text is still measured for the converter's 11 pt body font. A profile can set another size in its styles, and that size is not read. At 12 pt a Latin letter is about 120 twips wide on average and a wide character exactly 240, so the estimates have no room to spare: a cell can wrap a word earlier than estimated. The table is as wide as computed either way and stays inside the margins.
- A section with more than one text column is not considered: the room is always the width between the left and right margins.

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
