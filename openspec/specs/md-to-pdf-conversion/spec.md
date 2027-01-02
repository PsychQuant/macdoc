# md-to-pdf-conversion Specification

## Purpose

Turns GitHub Flavored Markdown into styled text with a source map and, through the paged layout engine, into a PDF, and exposes that as a convert route. It exists so that a Markdown file can become a finished, paginated document inside macdoc, and so that later issues can relate a place on a page to a place in the source.

## Requirements

### Requirement: Markdown syntax does not reach the text layer

The text of the PDF SHALL contain the content of the Markdown source without its syntax characters: heading markers, emphasis and strikethrough delimiters, code delimiters and fences with their language name, link brackets and destinations, block-quote markers, list markers as written in the source, table pipes and delimiter rows, and thematic-break characters.

#### Scenario: Converted document read back as text

- **WHEN** a Markdown document is converted and the text of the PDF is extracted
- **THEN** the content is present and the syntax characters are absent

##### Example: one line per construct

| Source line | Extracted text, whitespace removed, contains | and lacks |
| --- | --- | --- |
| a level-one heading 標題 | 標題 | the number sign |
| 這是 followed by 粗體 between double asterisks, 與, and 斜體 between single asterisks | 這是粗體與斜體 | the asterisk |
| 刪除 between double tildes | 刪除 | the tilde |
| 連結 as link text with the destination https://example.com | 連結 | https://example.com and the square brackets |
| a block quote 引言 | 引言 | the greater-than sign |

Each row is converted on its own with the default theme and page setup, and the string of the first PDF page is read with PDFKit.

##### Example: code and table constructs

- **GIVEN** a document with the sentence 用 code 表示 where the word code is inline code, a fenced code block with the language name swift holding the line let x = 1, a thematic break, and a two-column table with the header cells 項目 and 數值 and one body row 甲 and 1
- **WHEN** it is converted and the text of the PDF is extracted and stripped of whitespace
- **THEN** the text contains 用code表示, letx=1 and 項目數值甲1 in that order, and contains no backtick, no vertical bar, no run of three hyphens and not the word swift


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/SourceMap.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/Theme.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
  - Sources/MacDocCLI/MacDoc+Convert.swift
  - Sources/CLISpec/MacDocCLIMetadata.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownPDFConverterTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/BenchmarkTests.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
-->

---
### Requirement: Block layout of GFM elements

`MarkdownStyler` SHALL produce styled text for every GFM block element: headings of levels 1 to 6, paragraphs, block quotes, ordered and unordered lists with nesting, task lists, fenced and indented code blocks, tables, and thematic breaks. Headings SHALL carry `PagedLayout.keepWithNext`. An ordered list SHALL be numbered from the start number of its first item, increasing by one. A task-list item of an unordered list SHALL begin with ☑ when checked and ☐ when unchecked, in place of the bullet; one of an ordered list SHALL begin with its number followed by the box, and SHALL count in the numbering. A nested list item SHALL start further right than its parent item. A code block SHALL keep its lines and leading spaces unchanged. A table SHALL be laid out header row first, then body rows in source order, each column aligned as its delimiter row says. A table inside a block quote or a list item SHALL start at the indent of the text there and end at the right edge of the content area, with its columns sharing that width equally (an indent of more than half of the content width counts as half), and the bar of a block quote SHALL run beside its tables without a break; a quote that ends with a table SHALL end its bar at the lower border of the table. Text SHALL be laid out with the characters it is written with: hyphens, dots and straight quotation marks SHALL NOT be replaced by dashes, an ellipsis or curly ones. A soft line break SHALL become one space and a hard line break SHALL become a line separator inside the same paragraph. A code block and a block quote SHALL be laid out as paragraphs that break across pages line by line: when one does not fit in the rest of its page, its first lines SHALL stay on that page, the following lines SHALL continue on the next pages, and no line SHALL be lost.

#### Scenario: Headings are kept with what follows

- **WHEN** a heading is styled
- **THEN** its characters carry the keep-with-next attribute and body paragraphs do not

##### Example: heading and paragraph

- **GIVEN** the source with a level-one heading 標題, a blank line, and the paragraph 內文
- **WHEN** `MarkdownStyler` styles it
- **THEN** both characters of 標題 carry `PagedLayout.keepWithNext` with the value true, and neither character of 內文 carries it

#### Scenario: Lists

- **WHEN** ordered, task and nested lists are converted
- **THEN** numbers, boxes and indentation follow the source structure

##### Example: list markers

| Source | Result |
| --- | --- |
| ordered items written 3. 甲 and 3. 乙 | the styled text contains 3. before 甲 and 4. before 乙 |
| a checked task item 完成 and an unchecked task item 未完成 | the styled text contains ☑ before 完成 and ☐ before 未完成, and contains no square bracket |
| ordered items 3. checked 完成, 4. unchecked 未完成 and 5. 甲 without a box | the styled text is the three lines 3. ☑ 完成, 4. ☐ 未完成 and 5. 甲 |
| an unordered item 外 with a nested unordered item 內 | after layout with the default page setup, the rectangle of 內 has a greater min x than the rectangle of 外 |

#### Scenario: Code block text is preserved

- **WHEN** a fenced code block is styled
- **THEN** its lines and leading spaces are unchanged

##### Example: indented second line

- **GIVEN** a fenced code block whose two lines are func f() { and, indented by four spaces, return 1
- **WHEN** `MarkdownStyler` styles it
- **THEN** the styled text contains func f() {, a newline, four spaces and return 1 as one contiguous string

#### Scenario: Table order and alignment

- **WHEN** a table is converted
- **THEN** cells appear header first in source order and a right-aligned column sits further right than the same column left-aligned

##### Example: right-aligned second column

- **GIVEN** a table with the header cells 項目 and 數值 and one body row 甲 and 1, converted twice with the default page setup: once with the second column's delimiter marked for right alignment, once marked for left alignment
- **WHEN** the rectangle of the character 1 is read from each layout
- **THEN** its min x is greater in the right-aligned layout, and in both layouts the character order in the styled text is 項目, 數值, 甲, 1

#### Scenario: Line breaks

- **WHEN** a paragraph holds a soft break and a hard break
- **THEN** the soft break is a space and the hard break a line separator

##### Example: plain punctuation

- **GIVEN** the paragraph `執行 macdoc --help... "x" it's 'y' ---`
- **WHEN** it is styled
- **THEN** the text is those characters unchanged, and the last hyphen maps to its own line and column of the source

##### Example: soft and hard break

| Source paragraph | Styled text |
| --- | --- |
| 甲, a newline, 乙 | 甲, one space, 乙 |
| 甲, two spaces and a newline, 乙 | 甲, U+2028, 乙 |

#### Scenario: Code block or block quote longer than the rest of the page

- **WHEN** a code block or a block quote does not fit in the rest of its page
- **THEN** it starts on that page and continues on the following pages, every line is present, and no warning is recorded

##### Example: long listing from the middle of a page

- **GIVEN** a level-one heading 標題, the ten paragraphs 段落1 to 段落10, a fenced code block of 120 lines line001ofthelisting to line120ofthelisting, and the paragraph 結尾
- **WHEN** it is converted with the default theme and page setup, and the text of every page is extracted with PDFKit and stripped of whitespace
- **THEN** no warning is recorded, the PDF has 3 pages, the first page contains 標題 and line001ofthelisting, each of the 120 lines is in the text of the pages, and the last page contains 結尾

##### Example: forty quoted paragraphs

- **GIVEN** the paragraph 開頭, a block quote of forty paragraphs whose n-th paragraph is 引言, the two-digit number n, and 段，這一段寫得長一點，讓它佔滿一整行以上的寬度，才看得出引言跨頁時每一行都還在。, and the paragraph 結尾
- **WHEN** it is converted with the default theme and page setup, and the text of every page is extracted with PDFKit and stripped of whitespace
- **THEN** no warning is recorded, the PDF has 3 pages, the first page contains 開頭 and 引言01段, and each of 引言01段 to 引言40段 is in the text of the pages

#### Scenario: Table in an indented block

- **WHEN** a table is inside a block quote or a list item
- **THEN** it starts at the text of that block, and the bars of the quotes run beside it

##### Example: table in a block quote

- **GIVEN** a block quote of the paragraph 前, a two-column table with the header a and b and one body row 1 and 2, and the paragraph 後
- **WHEN** it is laid out with the default page setup
- **THEN** the left border of the table is 13 pt right of the content area's left edge, within 0.5 pt, no ink is more than 0.5 pt beyond its right edge, the pixels 1.5 pt right of the left edge form one bar in the color sRGB (153, 153, 153) from the top of 前 to 後, and the same table outside a quote has its left border at the left edge within 0.5 pt

##### Example: quote that ends with a table

- **GIVEN** a block quote holding only the table of the example "table in a block quote", followed by the paragraph 後面
- **WHEN** it is laid out with the default page setup
- **THEN** the bar ends 6 pt above the line of 後面, within 0.5 pt, where the lower border of the table ends

##### Example: table in nested containers

| Source holding the same table | After layout with the default page setup |
| --- | --- |
| two nested block quotes, between the paragraphs 前 and 後 | one bar at 1.5 pt and one at 14.5 pt, and the left border at 26 pt within 0.5 pt |
| a list item 項目 | the left border at the left edge of 項 within 1 pt, no ink more than 0.5 pt beyond the content area |

##### Example: quoted table on several pages

- **GIVEN** a block quote holding a two-column table with sixty body rows
- **WHEN** it is laid out with the default page setup
- **THEN** it takes more than one page, no page overflows, both cells of every row are on the same page, and on every page the bar has the same top and bottom as the left border of the table, within 1 pt

<!-- @trace
source: md-to-pdf-follow-ups
updated: 2026-12-25
code:
  - packages/md-to-pdf-swift/Package.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/Theme.swift
  - Sources/MacDocCLI/MacDoc+Convert.swift
  - Sources/CLISpec/MacDocCLIMetadata.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
  - Tests/MacDocCLITests/CLISpecContractTests.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
  - docs/md-to-pdf-benchmark.md
  - .claude/rules/cli-design/convert-entry-point.md
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownNesting.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/CodeFontTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageLoadingTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageResolutionTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageScopeTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/IndentedTableTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownNestingTests.swift
-->

---
### Requirement: Inline styles

`MarkdownStyler` SHALL express inline elements through the attributes the layout engine supports: strong text in a font heavier than the surrounding text; emphasized text in a font that either carries the italic trait or has a non-zero horizontal shear; strikethrough text with the single strikethrough style; inline code in a monospaced font with a background color; link text with the link attribute set to its destination. Inline code inside strong or emphasized text SHALL stay in the monospaced font at the same size, in the heavier weight or the slant of the text around it; inline code in a heading or a table header without strong text SHALL keep the regular weight. Only destinations with the scheme http, https or mailto, in any letter case, and destinations without a scheme SHALL become links. The text of any other link, and of one whose destination is empty or is no URL, SHALL be laid out like the text around it, without the link attribute and the link color, and one warning carrying the destination as written, or its first 200 Unicode scalars and an ellipsis when it is longer, SHALL be recorded unless the destination is empty.

#### Scenario: Attributes of styled inline elements

- **WHEN** inline elements are styled
- **THEN** each carries the attribute that expresses it

##### Example: one inline element at a time

| Source | Characters | Attribute in the styled text |
| --- | --- | --- |
| 粗 between double asterisks, inside the paragraph 甲粗乙 | 粗 | a font whose weight trait is greater than the weight trait of the font of 甲 |
| 斜 between single asterisks | 斜 | a font with the italic trait, or a font matrix with a non-zero horizontal shear |
| 刪 between double tildes | 刪 | strikethrough style single |
| the word code as inline code | code | a font with the monospace trait, and a background color |
| 連 as link text with the destination https://example.com | 連 | link attribute https://example.com |

#### Scenario: Inline code inside strong or emphasized text

- **WHEN** inline code is inside strong text, emphasized text, or both
- **THEN** its font has that weight and slant and is still monospaced

##### Example: strong and slanted code

| Source of the word code as inline code | Font of code, compared with that in 甲 code |
| --- | --- |
| inside strong text | a greater weight trait, no slant |
| inside emphasized text | the same weight trait, and the italic trait or a non-zero horizontal shear |
| inside both | a greater weight trait, and the italic trait or a non-zero horizontal shear |
| in a level-one heading | the same weight trait |

In every row the font has the monospace trait, and in the first three rows the same size.

#### Scenario: Scheme of a link

- **WHEN** a link has a destination
- **THEN** its scheme decides whether it is written

##### Example: schemes of links

| Destination of the link text 甲粗, 粗 as strong text | Result |
| --- | --- |
| https://example.com, HTTPS://EXAMPLE.COM, http://example.com, mailto:a@example.com, other.md, #section, //example.com/x | link attribute, no warning |
| none, as in `[甲]()` | no link attribute, the color of body text, no warning |
| javascript:alert(1), JavaScript:x, file:///etc/hosts, smb://h/s | no link attribute, the color of body text, 粗 still heavier, exactly one link-not-written warning carrying the destination |
| x: followed by 198 and by 199 letters | the same; the warning carries all 200 characters of the first, and the first 200 and … for the second |

<!-- @trace
source: md-to-pdf-follow-ups
updated: 2026-12-25
code:
  - packages/md-to-pdf-swift/Package.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/Theme.swift
  - Sources/MacDocCLI/MacDoc+Convert.swift
  - Sources/CLISpec/MacDocCLIMetadata.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
  - Tests/MacDocCLITests/CLISpecContractTests.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
  - docs/md-to-pdf-benchmark.md
  - .claude/rules/cli-design/convert-entry-point.md
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownNesting.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/CodeFontTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageLoadingTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageResolutionTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageScopeTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/IndentedTableTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownNestingTests.swift
-->

---
### Requirement: Source map

`MarkdownStyler` SHALL return a `SourceMap` that maps a character index of the styled text to a `SourcePosition` (line and UTF-8 column, both counted from 1) and back. A line ends at a line feed, at a carriage return, or at a carriage return followed by a line feed.

- A character from a text node SHALL map to its own position when the source bytes of the node equal the node's text, and to the start of the node otherwise.
- A character from an inline code node or a raw HTML node SHALL map to the start of the node.
- A character from a code block SHALL map to column 1 of the source line it came from, whether the block is fenced or indented, and whether or not its first line of code looks like a fence.
- A character the styler generated (list markers, task boxes, paragraph separators, table structure, the thematic break, the space of a soft break, the line separator of a hard break, the attachment of an image, and the text laid out in place of an image that is not embedded) SHALL map to nothing.
- `characterIndex(notBefore:)` SHALL return the lowest character index whose position is not before the given position, comparing line first and column second, and nothing when no character qualifies.

#### Scenario: Forward lookup

- **WHEN** the position of a character of the styled text is requested
- **THEN** the line and column of its source are returned

##### Example: heading, strong text and inline code

- **GIVEN** a three-line source: line 1 is a level-one heading 標題 (number sign, space, 標題); line 2 is empty; line 3 is 第一段, a space, 粗體 between double asterisks, a space, 字，有, a space, the word code as inline code between single backticks, and 。

| Character | Source position |
| --- | --- |
| 標 | line 1, column 3 |
| 題 | line 1, column 6 |
| 第 | line 3, column 1 |
| 粗 | line 3, column 13 |
| 體 | line 3, column 16 |
| c of code | line 3, column 32 |
| e of code | line 3, column 32 |
| 。 | line 3, column 38 |

##### Example: list marker and code block line

| Source | Character | Source position |
| --- | --- | --- |
| an unordered item written hyphen, space, 項目一 | the generated bullet | nothing |
| the same item | 項 | line 1, column 3 |
| a fenced block: line 1 the fence with the language swift, line 2 let a = 1, line 3 let b = 2, line 4 the fence | b on the second code line | line 3, column 1 |
| the text a, a backslash-escaped asterisk, b on one line | b | line 1, column 1 |

#### Scenario: Reverse lookup

- **WHEN** a source position is given
- **THEN** the first character at or after it is returned

##### Example: positions in the three-line source

| Position | Result |
| --- | --- |
| line 3, column 13 | the index of 粗 |
| line 3, column 14 | the index of 體 |
| line 2, column 1 | the index of 第 |
| line 9, column 1 | nothing |

The source is the one of the example "heading, strong text and inline code".

#### Scenario: Code that looks like a fence

- **WHEN** the first line of code of a block starts with three backticks or tildes
- **THEN** every code line maps to its own source line

##### Example: indented code that starts with a fence

| Source lines | Characters | Source position |
| --- | --- | --- |
| four spaces and three backticks; four spaces and code | the three backticks | line 1, column 1 |
| the same | code | line 2, column 1 |
| a tab and three backticks; a tab and code | code | line 2, column 1 |
| four spaces, three backticks and swift; four spaces and code | code | line 2, column 1 |
| a list item 甲; an empty line; six spaces and three backticks; six spaces and code | code | line 4, column 1 |
| a fence of three backticks; code; the closing fence | code | line 2, column 1 |
| three backticks and swift; three backticks and swift; the closing fence | the second line | line 2, column 1 |
| a fence of four backticks; three backticks; code; the closing fence | code | line 3, column 1 |

#### Scenario: Line ends

- **WHEN** a source uses carriage returns, alone or before line feeds
- **THEN** every position is the one of the same source with line feeds

##### Example: three kinds of line end

| Source, once with each kind of line end | Characters | Source position |
| --- | --- | --- |
| the one of the example "heading, strong text and inline code" | 題 | line 1, column 6 |
| the same | 體 | line 3, column 16 |
| the same | 。 | line 3, column 38 |
| 文字; an empty line; a fence with the language swift; let a = 1; let b = 2; the closing fence | the first code line | line 4, column 1 |
| the same | the second code line | line 5, column 1 |

<!-- @trace
source: md-to-pdf-follow-ups
updated: 2026-12-25
code:
  - packages/md-to-pdf-swift/Package.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/Theme.swift
  - Sources/MacDocCLI/MacDoc+Convert.swift
  - Sources/CLISpec/MacDocCLIMetadata.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
  - Tests/MacDocCLITests/CLISpecContractTests.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
  - docs/md-to-pdf-benchmark.md
  - .claude/rules/cli-design/convert-entry-point.md
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownNesting.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/CodeFontTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageLoadingTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageResolutionTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageScopeTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/IndentedTableTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownNestingTests.swift
-->

---
### Requirement: Image handling

An image destination SHALL be resolved against the directory of the Markdown file, or against the current directory of the process when the Markdown text is converted without a file; absolute paths and file URLs SHALL be accepted. The scheme of the destination decides, whatever its letter case: http and https are network destinations, and file is a file URL with or without the two slashes. The path of a file URL is percent-decoded; like any other path it is relative to the directory of the Markdown file unless it starts with a slash. A path SHALL be tried as written first and percent-decoded only when no file has that name. An empty destination, or a file URL with nothing after the scheme and the slashes that belong to it, names no file: it SHALL be treated as an image that is not found, with an empty path. A readable local image SHALL become an attachment whose size in points is its pixel size times 72 divided by its resolution (72 when the file states none), for the image turned upright as its orientation states, scaled down proportionally, never up, until it fits both the width and the height left for its line. An image whose file states an orientation (EXIF orientation 2 to 8) SHALL be shown upright; the PDF SHALL store its pixels as the file does. The width left for a line is the content width less the indent of the list item or block quote the image is in; inside a table cell it is the width of the cell without its padding and borders. The height left is the content height; inside a table cell it is the content height without the padding and the borders of the cell, and in the last row without the margin below the table. When the image is not alone in its paragraph, shares its line with the marker of a list item, or is in a table cell, the height that text takes below its baseline is subtracted too. A table row whose text and image together are taller than a page is reported as a page overflow. Scaling changes the size at which the image is placed, not its pixels: the PDF SHALL store the image with the pixel size of the file, whatever display the converting machine has, unless the caller sets `maximumImagePPI`. With that limit, an image with more pixels per inch at the size it is placed SHALL be scaled down to the limit, as a JPEG when every pixel is opaque and without loss otherwise; an image within the limit SHALL be stored as without one. An image whose header states more than `maximumImagePixels` pixels (134,217,728 by default) SHALL be treated as unreadable and SHALL NOT be decoded. A file SHALL be read and decoded once per document, however often and by whichever of its names (a symbolic or hard link, another letter case on a disk that ignores it) it is referred to. An image whose destination has the scheme http or https SHALL NOT be fetched. A destination with the scheme data, whatever its letter case, holds the image itself: after the scheme a media type, which can be missing, then the word base64 when the data is base64, a comma, and the data. The data SHALL be percent-decoded (a percent sign with two hexadecimal digits after it stands for one byte, any other percent sign for itself) and then, when the last part before the comma is base64 in any letter case, read as base64: the alphabet of RFC 4648 with its padding, and nothing else. The resulting bytes SHALL be decoded as the bytes of an image file are, with the media type as the hint that the extension of a file name is: a raster image among them SHALL be embedded with the size, the orientation, the scaling and the limits (`maximumImagePixels`, `maximumImagePPI`) of the same bytes in a file. A destination with the scheme data that a document holds more than once SHALL be decoded once. No file is read for such an image, so it SHALL be embedded whatever `imageScope` is. When the destination has no comma, when its data is not base64 although it says so, or when the bytes are not a raster image within the limit of pixels, the image is unreadable. In the text laid out and in the warning only the start of the destination up to its first semicolon or comma, at most 64 characters, SHALL stand for an unreadable one; its data SHALL appear in neither. A destination that leads, through any symbolic links, to something other than a regular file (a directory, a device, a named pipe) SHALL be treated as unreadable and SHALL NOT be opened. A file that is replaced while it is being loaded SHALL NOT make the conversion wait: what is opened is checked again, and read through the same file descriptor. By default a destination can name any local file. When the caller sets `imageScope` to the source directory, an image file outside the directory of the Markdown file, once symbolic links are followed, SHALL NOT be opened, and SHALL be recorded as outside the directory whether the file exists or not. Only raster images are embedded: a file, or the data of a destination, that the system cannot decode as a raster image, which includes SVG and PDF, is unreadable as an image. When an image is not embedded — network destination, file outside the allowed directory, file not found, or file or data unreadable as an image — its alternative text SHALL be laid out in its place (when the alternative text is empty: the destination, or the start of a destination with the scheme data) and one warning SHALL be recorded. None of these cases SHALL fail the conversion.

#### Scenario: Local image

- **WHEN** a Markdown file refers to a local image
- **THEN** the image is embedded, scaled down only when it is larger than the content area

##### Example: wide and small images

| Image file beside the Markdown file | Attachment size with the default page setup | Warnings |
| --- | --- | --- |
| wide.png, 2000 × 1000 pixels, no stated resolution | 451.2756 × 225.6378 pt within 0.01 | none |
| small.png, 100 × 50 pixels, no stated resolution | 100 × 50 pt | none |
| tall.png, 500 × 2000 pixels, no stated resolution | 174.4725 × 697.8898 pt within 0.01 | none |

#### Scenario: Image that is not embedded

- **WHEN** an image is a network destination, is missing, or cannot be read
- **THEN** its alternative text takes its place and a warning is recorded

##### Example: three images that are replaced by text

| Destination | Alternative text | Text laid out | Warning |
| --- | --- | --- | --- |
| https://example.com/a.png | 示意圖 | 示意圖 | network image not fetched, carrying the URL |
| missing.png, which does not exist | empty | missing.png | image not found, carrying the resolved path |
| broken.png, a file holding the text not an image | 壞圖 | 壞圖 | image unreadable, carrying the resolved path |

##### Example: image written into the destination

As base64 the letter A 100000 times is 75000 bytes of zeros, which are no image. The third destination has no comma.

| Destination, followed by the letter A 100000 times | Alternative text | Text laid out | Warning |
| --- | --- | --- | --- |
| data:image/png;base64, | empty | data:image/png | image unreadable, carrying data:image/png |
| DATA:image/png;base64, | 圖表 | 圖表 | image unreadable, carrying DATA:image/png |
| data: | empty | the first 64 characters of the destination | image unreadable, carrying the same 64 characters |

##### Example: named pipe as an image

- **GIVEN** a directory holding pipe.png, a named pipe with no writer, and folder.png, a directory, beside a Markdown source
- **WHEN** a source holding only the image pipe.png with the alternative text 管線 is styled, and a source holding only the image folder.png with the alternative text 資料夾
- **THEN** each call returns without opening the destination, lays out the alternative text, embeds no attachment, and records exactly one image-unreadable warning carrying the resolved path

#### Scenario: Raster image written into the destination

- **WHEN** a destination with the scheme data holds a raster image, as base64 or as percent-encoded bytes
- **THEN** the image is embedded as the same bytes in a file are, and data that is no such image is replaced by text, with a warning that carries the start of the destination and not the data

##### Example: bitmap written into the destination

- **GIVEN** the bytes of a PNG file of 100 × 50 pixels with no stated resolution, and their base64, which starts with the letter i

| Destination of an image with the alternative text 圖 | Result |
| --- | --- |
| data:image/png;base64, followed by the base64 | one attachment of 100 × 50 pt, no warning; neither the alternative text nor any part of the destination is laid out |
| DATA:image/png;BASE64, followed by the base64 | the same |
| data:;base64, followed by the base64 | the same |
| the first destination, given in angle brackets by a reference definition | the same |
| data:image/png;base64, followed by the base64 with its first letter written %69 | the same |
| data:image/png, followed by every byte of the file written as a percent sign and two hexadecimal digits | the same |

The PDF of the first row holds an image object of 100 × 50 pixels, and its conversion records no warning.

##### Example: data that is no bitmap

- **GIVEN** the base64 of a PNG file of 100 × 50 pixels, and an SVG drawing of one rectangle

| Destination | Start of the destination |
| --- | --- |
| data:image/svg+xml, followed by every byte of the drawing written as a percent sign and two hexadecimal digits | data:image/svg+xml |
| data:image/svg+xml;base64, followed by the base64 of the drawing | data:image/svg+xml |
| data:text/plain;base64, followed by the base64 of the text not an image | data:text/plain |
| data:image/png;base64, followed by the base64 of the PNG with an exclamation mark put into its middle | data:image/png |
| data:image/png;base64, followed by the first 41 characters of the base64 of the PNG | data:image/png |
| data:image/png;base64 followed, without a comma, by the first 40 characters of the base64 of the PNG | data:image/png |
| data:image/png;base64, with nothing after the comma | data:image/png |

In every row no attachment is embedded and exactly one image-unreadable warning is recorded, carrying the start of the destination. With the alternative text 圖表 the text laid out is 圖表; with an empty alternative text it is the start of the destination.

##### Example: limits and orientation of a bitmap in the destination

| PNG file whose base64 follows data:image/png;base64, | Setting | Result |
| --- | --- | --- |
| 100 × 50 pixels | `maximumImagePixels` 5000 | embedded, no warning |
| 100 × 50 pixels | `maximumImagePixels` 4999 | no attachment, one image-unreadable warning carrying data:image/png |
| the same file with a header that states 20000 × 20000 pixels, alternative text 大圖 | the defaults | the text 大圖, no attachment, one image-unreadable warning carrying data:image/png |
| 2000 × 1000 pixels, opaque | `maximumImagePPI` 150 | an image object of 940 × 470 pixels in the PDF, JPEG, no warning |
| 2000 × 1000 pixels, opaque | no `maximumImagePPI` | an image object of 2000 × 1000 pixels in the PDF, no JPEG, no warning |
| 80 × 40 pixels, stating the orientation 6 | the defaults | an attachment of 40 × 80 pt, no warning |

##### Example: one destination repeated

- **GIVEN** two PNG files of 2000 × 1000 pixels, one grey and one darker, and a source of three paragraphs: two images that take their destination, data:image/png;base64, followed by the base64 of the first file, from one reference definition, and an image whose destination holds the second file in the same way
- **WHEN** the source is styled without `maximumImagePPI` and with 150, and the first two paragraphs with the definition are converted with the defaults
- **THEN** each styling records no warning and gives three attachments, of which the first two share one image and the third has another; the first PDF page holds one image object

#### Scenario: Pixels of an embedded image

- **WHEN** a local image larger than the content area is embedded
- **THEN** the PDF stores it with the pixel size of the file

##### Example: wide image keeps its pixels

- **GIVEN** wide.png, 2000 × 1000 pixels with no stated resolution, beside a Markdown source that holds only that image
- **WHEN** it is converted with the default theme and page setup
- **THEN** the resources of the first PDF page hold exactly one image object, 2000 pixels wide and 1000 pixels high

#### Scenario: Image as tall as the content area

- **WHEN** an image is scaled down to the content height
- **THEN** it takes a page of its own and the text continues on the page after it

##### Example: portrait image as tall as the page

- **GIVEN** portrait.png, 1170 × 2532 pixels with no stated resolution, beside a Markdown source made of the paragraph 前言, the image, and the five paragraphs 段落1 to 段落5
- **WHEN** it is converted with the default theme and page setup, and the text of every page is extracted with PDFKit and stripped of whitespace
- **THEN** no warning is recorded, the PDF has 3 pages, the first page contains 前言, and the last page contains 段落1 to 段落5

#### Scenario: Image inside an indented block

- **WHEN** a wide image is inside a list item, a block quote or a table cell
- **THEN** it is scaled to the width left for its line and no ink passes the right edge of the content area

##### Example: wide image inside a list item, a block quote and a table cell

| Source holding wide.png (2000 × 1000 pixels) | After layout with the default page setup |
| --- | --- |
| a list item 項目 with the image as its second paragraph | the image ends at x = 523.28 within 0.51 pt |
| a block quote holding only the image | the image ends at x = 523.28 within 0.51 pt |
| a two-column table whose first header cell holds the image | the image ends at x = 293.14 within 1 pt, the inside of the first cell |

The image is one color. In every row its pixels are on page 0, over the width and height of the attachment within 1 pt, no ink is beyond x = 523.78, and no page overflows.

#### Scenario: Destination forms

- **WHEN** a destination is percent-encoded, empty, or a file URL
- **THEN** it resolves as the requirement states

##### Example: literal and percent-encoded file names

| Files beside the source | Destination | Result |
| --- | --- | --- |
| a file named a%20b.png, 10 pixels wide | a%20b.png | embedded, 10 pt wide, no warning |
| a file named c d.png, 20 pixels wide | c%20d.png | embedded, 20 pt wide, no warning |
| neither e%20f.png nor e f.png | e%20f.png | image not found, carrying the resolved path that ends in e f.png |

##### Example: empty destination and file URL without slashes

| Destination | Result |
| --- | --- |
| empty, with the alternative text 圖 | 圖 is laid out, no attachment, one image-not-found warning with an empty path |
| file: followed by the absolute path of p.png (30 pixels wide), no base directory | embedded, 30 pt wide, no warning |
| FILE:// followed by the same absolute path | embedded, 30 pt wide, no warning |

##### Example: relative file URLs

| Destination, with p q.png (30 pixels wide) beside the Markdown file | Result |
| --- | --- |
| file:p%20q.png | embedded, 30 pt wide, no warning |
| FILE:p%20q.png | the same |
| file://p%20q.png | the same |
| file:./p%20q.png | the same |
| file:missing.png | image not found, carrying the path of missing.png beside the Markdown file |
| file: | image not found, with an empty path |
| file:// | image not found, with an empty path |

#### Scenario: Tall image

- **WHEN** an image taller than the page is inside a table cell, or shares its line with text
- **THEN** it is scaled so that the whole line stays inside the content area

##### Example: tall image inside a table cell

| Source holding tall.png (100 × 2000 pixels, one color) |
| --- |
| a two-column table whose first header cell holds the image, and one body row |
| a one-column table whose header cell holds the image, and one body row |
| a one-column table whose header cell holds the image and gypq as inline code, and one body row |
| a two-column table whose first body cell holds the image |
| a one-column table whose body cell holds the image |
| a paragraph, a two-column table whose first body cell holds 前, the image and 後, and a paragraph |

With the default page setup, for every row no warning is recorded, no page overflows, all ink, the borders of the table included, is between y = 71.5 and y = 770.39, and the image is on exactly one page, more than 650 pt high and as high as its attachment within 1 pt.

##### Example: tall image with text on its line

| Source holding tall.png (100 × 2000 pixels) |
| --- |
| a paragraph: the image, gypq |
| a list item: 前, the image |
| a list item holding only the image |
| a checked task item numbered 3 holding only the image |
| a block quote: the image, gypq as inline code |
| a link around the image and gypq |

With the default page setup, for every row there is one page, no page overflows, its ink is between y = 71.5 and y = 770.39, and the image is more than 680 pt high.

##### Example: wide image in a quoted table

- **GIVEN** a block quote holding a two-column table whose second body cell holds wide.png, 2000 × 1000 pixels
- **WHEN** it is laid out with the default page setup
- **THEN** the image is as wide as half of the content width less 13 pt, minus 10 pt for padding and borders, within 0.01 pt, and no ink is beyond x = 523.78

#### Scenario: Large images

- **WHEN** an image states more pixels than the limit, or a document refers to one file several times
- **THEN** the first is not decoded, and the second is decoded once

##### Example: limit of the number of pixels

| Image | `maximumImagePixels` | Result |
| --- | --- | --- |
| 100 × 50 pixels | 5000 | embedded, no warning |
| 100 × 50 pixels | 4999 | alternative text, one image-unreadable warning |
| a PNG whose header states 20000 × 20000 pixels | the default | alternative text, one image-unreadable warning |

##### Example: one file referred to three times

- **GIVEN** wide.png, 2000 × 1000 pixels, referred to in a paragraph as wide.png, in a block quote as ./wide.png and in a list item as wide.png
- **WHEN** the source is converted with the defaults
- **THEN** the three attachments have three widths and share one decoded image, and the first PDF page holds one image object; a symbolic and a hard link to wide.png share its image too, another file with the same pixels does not

#### Scenario: Orientation

- **WHEN** the file of an image states an orientation
- **THEN** the image is upright on the page

##### Example: eight orientations

- **GIVEN** an 80 × 40 pixel PNG with a different color in each quarter, stating the orientation 1 to 8 in turn
- **WHEN** it is laid out and drawn
- **THEN** the attachment is 80 × 40 pt for 1 to 4 and 40 × 80 pt for 5 to 8, and each quarter has the color it has in the upright image ImageIO makes of the file

##### Example: turned images

| Image with orientation 6 | Attachment size | Stored in the PDF |
| --- | --- | --- |
| a PNG of 2000 × 1000 pixels | 348.9449 × 697.8898 pt within 0.01 | |
| a JPEG of 80 × 40 pixels stating 144 dpi horizontally and 72 dpi vertically | 40 × 40 pt | one JPEG image object of 80 × 40 pixels |

#### Scenario: Limit of the resolution

- **WHEN** the caller sets `maximumImagePPI`
- **THEN** only images with more pixels per inch are scaled down

##### Example: limit of the pixels per inch

| Image | `maximumImagePPI` | Image object in the PDF |
| --- | --- | --- |
| 2000 × 1000 pixels, opaque, placed 451.28 pt wide | 150 | 940 × 470 pixels, JPEG |
| 2000 × 1000 pixels, half transparent | 150 | 940 × 470 pixels, no JPEG |
| 100 × 50 pixels, placed 100 pt wide | 150 | 100 × 50 pixels, no JPEG |
| 2000 × 1000 pixels, opaque | none, or the largest number the type holds | 2000 × 1000 pixels, no JPEG |

#### Scenario: Scope of the source directory

- **WHEN** the caller limits images to the source directory
- **THEN** a file outside it is not embedded, however the destination names it

##### Example: images inside and outside the folder

- **GIVEN** the folders doc, doc/sub, out and doc2, the images doc/in.png, doc/sub/in.png, out/x.png and doc2/y.png, the symbolic link doc/link.png to ../out/x.png and the symbolic link doc/folder to ../out, and sources whose directory is doc

| Destination | Source directory only | Any file |
| --- | --- | --- |
| in.png, sub/in.png, sub/../in.png, the absolute path of in.png | embedded, no warning | |
| none.png, which does not exist | one image-not-found warning | |
| ../out/x.png, its absolute path and its file URL, link.png, folder/x.png, ../doc2/y.png | alternative text, one outside-directory warning | embedded, no warning |
| ../out/none.png, which does not exist; a symbolic link in doc to it; two symbolic links in doc that lead to each other | alternative text, one outside-directory warning | |
| a symbolic link in doc to sub/none.png, which does not exist | one image-not-found warning | |

##### Example: bitmap in the destination with the scope of the source directory

- **GIVEN** a source in an empty directory that holds two paragraphs: the image 甲, whose destination is data:image/png;base64, followed by the base64 of a PNG file of 100 × 50 pixels, and the image 乙 with the destination ../none.png
- **WHEN** the source is styled with `imageScope` set to the source directory
- **THEN** 甲 is the only attachment, 100 × 50 pt, 乙 is laid out as text, and the only warning is the outside-directory warning of 乙

<!-- @trace
source: idd-369-data-image-destinations
updated: 2027-01-02
code:
  - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/DataImageTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageLoadingTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/TestSupport.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
  - CONVERSIONS.md
  - README.md
  - docs/md-to-pdf-benchmark.md
-->

---
### Requirement: Raw HTML is shown literally

Raw HTML in the source, inline or as a block, SHALL be laid out as its literal text in the monospaced font and SHALL NOT be interpreted.

#### Scenario: Inline and block HTML

- **WHEN** a document holds raw HTML
- **THEN** the tags appear as text in the PDF

##### Example: line break tag and div

- **GIVEN** a paragraph 文字, a br tag, 後面, and after a blank line a div element holding 區塊
- **WHEN** it is converted and the text of the PDF is extracted and stripped of whitespace
- **THEN** the text contains the literal br tag between 文字 and 後面, and the literal opening div tag, 區塊, and the literal closing div tag


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/SourceMap.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/Theme.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
  - Sources/MacDocCLI/MacDoc+Convert.swift
  - Sources/CLISpec/MacDocCLIMetadata.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownPDFConverterTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/BenchmarkTests.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
-->

---
### Requirement: Page overflow warning

When the layout reports a page on which a line does not fit the content height, the converter SHALL record one warning per such page carrying the page number, and SHALL still return the PDF.

#### Scenario: Table row taller than a page

- **WHEN** a table row cannot fit on one page
- **THEN** the conversion succeeds and a page-overflow warning is recorded

##### Example: one very long cell

- **GIVEN** a two-column table whose single body row has a first cell holding the sentence 這一格的文字非常長。 four hundred times
- **WHEN** it is converted with the default theme and page setup
- **THEN** PDF data is returned and the warnings contain exactly one page-overflow warning

##### Example: tall image after text in one cell

- **GIVEN** the image tall.png of 100 × 2000 pixels, and the sentence 這一格先有文字。 ten times followed by the image, in the single body row of a two-column table as its first cell, and in the single body row of a one-column table
- **WHEN** each table is converted with the default theme and page setup
- **THEN** PDF data is returned, and the warnings are exactly one page-overflow warning for the second page

<!-- @trace
source: idd-305-fix2
updated: 2026-12-25
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - Sources/MacDocCLI/MacDoc+Convert.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/TestSupport.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/TestSupport.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
  - docs/md-to-pdf-benchmark.md
  - packages/md-to-pdf-swift/Sources/PagedLayout/LaidOutLine.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/LineBuilder.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/LineGeometryTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImagePlacementTests.swift
-->

---
### Requirement: Default page setup and theme

Without arguments the converter SHALL use `PageSetup.a4` and `Theme.default`. Both SHALL be replaceable by the caller. A theme font that is not installed SHALL be replaced by the system font of the same size and SHALL NOT fail the conversion. A theme font name SHALL be accepted as a family name or as a PostScript name, and both SHALL resolve to the installed font of that name, so that all text set in one theme font comes from one font file. Characters the code font does not have, such as CJK ideographs, SHALL be set in the body font of the theme, in code blocks, inline code and raw HTML, except in a code font that has no italic face and is slanted for emphasis; the other characters of code stay monospaced.

#### Scenario: Defaults and overrides

- **WHEN** a document is converted with and without an explicit page setup or theme
- **THEN** the PDF pages have the requested paper size and the conversion succeeds

##### Example: page size and missing font

| Call | Result |
| --- | --- |
| the paragraph 內文, no arguments | one page, media box 595.2756 × 841.8898 pt within 0.01 |
| the paragraph 內文, page setup with paper 300 × 400 pt and 20 pt margins | one page, media box 300 × 400 pt within 0.01 |
| the paragraph 內文, a theme whose body font is named NoSuchFont-Regular | PDF data is returned and its extracted text contains 內文 |

#### Scenario: Font named by its family

- **WHEN** a theme names a font by its family name
- **THEN** the font resolves to the same font file as the PostScript name of the family's regular face

##### Example: family name and PostScript name

- **GIVEN** the default theme, whose body font is named by the family PingFang TC, and a second theme that names the body font PingFangTC-Regular
- **WHEN** the body font of each theme is resolved, and a source with the level-one heading 標題, the paragraph 甲粗乙 with 粗 as strong text, and a one-column table with the header 欄 and the body cell 值 is styled with the default theme
- **THEN** the two body fonts come from the same font file, and the fonts of 標題, 甲, 粗, 欄 and 值 come from that file too

#### Scenario: Characters the code font does not have

- **WHEN** code holds CJK ideographs
- **THEN** they are set in the body font

##### Example: ideographs in code

| Source, default theme | Ideograph | Font |
| --- | --- | --- |
| a code block holding let x = 1 // 註解 | 註 | the font, and the font file, of the paragraph 內文 |
| inline code 變數 a | 變 | the same |
| the raw HTML tag b with the attribute 屬性 | 屬 | the same |

The word let of the code block is in a font with the monospace trait, and iiii and MMMM are equally wide in the code font.

<!-- @trace
source: md-to-pdf-follow-ups
updated: 2026-12-25
code:
  - packages/md-to-pdf-swift/Package.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/Theme.swift
  - Sources/MacDocCLI/MacDoc+Convert.swift
  - Sources/CLISpec/MacDocCLIMetadata.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
  - Tests/MacDocCLITests/CLISpecContractTests.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
  - docs/md-to-pdf-benchmark.md
  - .claude/rules/cli-design/convert-entry-point.md
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownNesting.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/CodeFontTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageLoadingTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageResolutionTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageScopeTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/IndentedTableTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownNestingTests.swift
-->

---
### Requirement: Convert route for Markdown to PDF

The convert command SHALL convert an input with the extension md or markdown to the target pdf. The output is a file: the path given by the output option, or the input path with the extension replaced by pdf. The route SHALL print the path written to stderr in the form used by the other binary routes. It SHALL refuse the stdout flag with the message of the binary-output helper. Before converting, it SHALL refuse these options when given, naming each in this order: css, full, frontmatter, hard-breaks, html-extensions, article, math, profile, document-config, model, allow-network; nothing is written in that case. It SHALL accept the flag images-within-folder, which limits image files to the folder of the Markdown file and leaves an image that is written into its destination (scheme data) embedded, and the option image-ppi with a positive whole number, which limits the pixels per inch of images; without them the converter's defaults apply. A number below 1 SHALL be refused, and every other route SHALL refuse both by name. Each warning of the converter SHALL be printed as one stderr line and SHALL leave the exit code at 0. In the warnings, in the line that reports the path written, and in the message of a failed read or write, these characters SHALL be printed as a backslash, the letter u and the hexadecimal code point in braces, never as the character itself: the control characters (U+0000 to U+001F and U+007F to U+009F), the line separator U+2028, the paragraph separator U+2029, and the direction controls U+061C, U+200E, U+200F, U+202A to U+202E and U+2066 to U+2069. The texts of the warnings are:

- network image not fetched: 警告：不下載網路圖片，改顯示替代文字： followed by the URL
- image not found: 警告：找不到圖片： followed by the path
- image unreadable: 警告：無法讀取圖片： followed by the path, or by the start of a destination with the scheme data
- image outside the folder: 警告：圖片在 Markdown 檔的資料夾之外，改顯示替代文字： followed by the path
- link not written: 警告：不寫入這種連結，只保留文字： followed by the destination
- page overflow: 警告：第 N 頁有表格列超過一頁的高度，內容可能沒有完整顯示, where N counts pages from 1

#### Scenario: Conversion to a file

- **WHEN** the route runs on a Markdown file
- **THEN** a PDF is written beside the input or at the output path, and the path is reported

##### Example: default and explicit output paths

| Invocation | Result |
| --- | --- |
| target pdf, input note.md in a temporary directory | exit 0, note.pdf exists beside it and begins with the bytes %PDF, stderr contains 已寫入: |
| target pdf, input note.markdown, output option out.pdf | exit 0, out.pdf exists and begins with %PDF |

#### Scenario: Refused options

- **WHEN** the route is given options that have no meaning for it
- **THEN** it fails before writing and names them

##### Example: css and full together

- **GIVEN** an input note.md in a temporary directory
- **WHEN** the route runs with target pdf, the css option set to dark and the full flag
- **THEN** the exit code is not 0, stderr contains Markdown → PDF 不支援這些選項：--css, --full, and note.pdf does not exist

##### Example: stdout flag

- **GIVEN** an input note.md in a temporary directory
- **WHEN** the route runs with target pdf and the stdout flag
- **THEN** the exit code is not 0, stderr contains pdf 是二進位格式，不支援 stdout 輸出, and note.pdf does not exist

#### Scenario: Warning on stderr

- **WHEN** the converter records a warning
- **THEN** the route prints it and still succeeds

##### Example: network image

- **GIVEN** an input note.md holding an image with the alternative text 圖 and the destination https://example.com/a.png
- **WHEN** the route runs with target pdf
- **THEN** the exit code is 0, note.pdf exists, and stderr contains 警告：不下載網路圖片，改顯示替代文字：https://example.com/a.png

#### Scenario: Control characters in a warning

- **WHEN** an image destination holds control characters
- **THEN** the warning is one line and holds them in escaped form

##### Example: destination with an escape sequence and a newline

- **GIVEN** an input note.md holding an image whose destination is a%1B[31mb%0Ac.png, which names no file
- **WHEN** the route runs with target pdf
- **THEN** the exit code is 0, stderr holds exactly one line starting with 警告：, that line ends with /a\u{1B}[31mb\u{A}c.png, and stderr holds no escape character

##### Example: line separators and direction controls

- **GIVEN** an input note.md holding an image whose destination is a, b, c, d, e, f and g.png with the percent-encoded characters U+2028, U+2029, U+202E, U+2066, U+200F and U+061C between them, in this order, which names no file
- **WHEN** the route runs with target pdf
- **THEN** the exit code is 0, and stderr contains /a\u{2028}b\u{2029}c\u{202E}d\u{2066}e\u{200F}f\u{61C}g.png

#### Scenario: Control characters in a file name

- **WHEN** the name of the input or output file holds such characters
- **THEN** the message about the file holds them in escaped form

##### Example: control characters in the route's own paths

| Input whose name is n, U+001B, [31m, U+202E and .md | Result |
| --- | --- |
| holding a paragraph | exit 0, stderr contains 已寫入: and /n\u{1B}[31m\u{202E}.pdf |
| holding a paragraph, with an output path in a folder that does not exist, both named with the two characters | the exit code is not 0 |
| holding the bytes 63 61 66 E9 0A | the exit code is not 0, stderr contains 無法以 UTF-8 讀取檔案: and /n\u{1B}[31m\u{202E}.md |

In every row stderr holds neither U+001B nor U+202E.

#### Scenario: Options for images

- **WHEN** images-within-folder or image-ppi is given
- **THEN** this route applies it, and any other route refuses it

##### Example: image outside the folder

| Input note.md holding an image with the destination ../none.png, with the flag images-within-folder | Result |
| --- | --- |
| target pdf | exit 0, exactly one line starting with 警告：, and it starts with 警告：圖片在 Markdown 檔的資料夾之外，改顯示替代文字： |
| target docx | the exit code is not 0, stderr contains --images-within-folder 只支援 Markdown 轉 PDF, nothing is written |

##### Example: image written into the Markdown file, with the flag

- **GIVEN** an input note.md holding one image whose destination is data:image/png;base64, followed by the base64 of a PNG file 120 pixels wide, and no image file beside it
- **WHEN** the route runs with target pdf, with the flag images-within-folder and without it
- **THEN** each time the exit code is 0, stderr holds no 警告：, and the first page of note.pdf holds an image object 120 pixels wide

##### Example: numbers that are no limit

| Option image-ppi | Target | Result |
| --- | --- | --- |
| 0 or -3 | pdf | the exit code is not 0, stderr contains --image-ppi 必須是正整數： and the number, nothing is written |
| 150 | docx | the exit code is not 0, stderr contains --image-ppi 只支援 Markdown 轉 PDF, nothing is written |
| 150 | pdf | exit 0, note.pdf exists |

#### Scenario: Link that is not written

- **WHEN** a link has a scheme that is not allowed
- **THEN** the route says so and still succeeds

##### Example: link to a local file

- **GIVEN** an input note.md holding the link text 甲 with the destination file:///etc/hosts
- **WHEN** the route runs with target pdf
- **THEN** the exit code is 0, stderr holds exactly one line starting with 警告：, which is 警告：不寫入這種連結，只保留文字：file:///etc/hosts, and the PDF page contains 甲 and no annotation

<!-- @trace
source: idd-369-data-image-destinations
updated: 2027-01-02
code:
  - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/DataImageTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageLoadingTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/TestSupport.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
  - CONVERSIONS.md
  - README.md
  - docs/md-to-pdf-benchmark.md
-->

---
### Requirement: Route documentation

The CLI metadata overlay SHALL list the route as a conversion labelled Markdown → PDF, from md and markdown, to pdf, with file output and the converter md-to-pdf-swift. CONVERSIONS.md and the generated CLI specification SHALL carry the same label.

#### Scenario: Label present in the generated specification and the conversion table

- **WHEN** the committed CLI specification and CONVERSIONS.md are read
- **THEN** both contain the label Markdown → PDF

##### Example: committed files

- **GIVEN** the committed cli-spec.yaml and CONVERSIONS.md
- **WHEN** they are searched for the label Markdown → PDF
- **THEN** cli-spec.yaml holds one conversion with that label whose sources are md and markdown and whose target is pdf, and the Converter Details table of CONVERSIONS.md holds one row with that label


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/SourceMap.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/Theme.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
  - Sources/MacDocCLI/MacDoc+Convert.swift
  - Sources/CLISpec/MacDocCLIMetadata.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownPDFConverterTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/BenchmarkTests.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
-->

---
### Requirement: Timing measurement

The package SHALL contain a fixed GFM document, ten-pages.md, that the default theme and page setup lay out on exactly 10 pages, and a measurement that converts it from a string in memory to PDF data in memory eleven times in one process and reports the first time and the median of the other ten. The measurement SHALL fail only when a conversion fails or the page count is not 10; it SHALL NOT fail on a time or on a warning. The measurement SHALL be the only test of its suite, and the recorded numbers SHALL come from running that suite by itself, so that its first conversion is the first use of fonts and layout in the process. That the fixture records no warning SHALL be checked by a separate test. The reported times, the machine, the date, the commit and the command SHALL be recorded in docs/md-to-pdf-benchmark.md.

No executable check: the 100 ms target for the recorded first time is judged on the recorded number, because a timing assertion is unstable on shared test machines and the repository's own check does not run package tests.

#### Scenario: Fixture page count

- **WHEN** the fixture is converted with the defaults
- **THEN** the PDF has exactly 10 pages

##### Example: ten pages

- **GIVEN** the fixture ten-pages.md of the package's test resources
- **WHEN** it is converted with the default theme and page setup
- **THEN** every one of the eleven conversions gives a PDF of 10 pages

#### Scenario: Fixture without warnings

- **WHEN** the fixture is converted with the defaults
- **THEN** no warning is recorded

##### Example: ten-page fixture without warnings

- **GIVEN** the fixture ten-pages.md of the package's test resources
- **WHEN** it is converted once with the default theme and page setup
- **THEN** the conversion records no warning and the PDF has 10 pages


<!-- @trace
source: idd-305-fix1
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - Sources/MacDocCLI/MacDoc+Convert.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownPDFConverterTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/BenchmarkTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/FixtureChecks.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
-->

---
### Requirement: Input encoding

The converter SHALL read a Markdown file as UTF-8. A file that is not valid UTF-8 SHALL fail the conversion with an error that names the file; nothing is written. A byte order mark at the start of the file SHALL be dropped before parsing, and source positions SHALL count from the character after it, so that line 1 has the same columns with and without the mark.

#### Scenario: File that is not UTF-8

- **WHEN** a file holds bytes that are not valid UTF-8
- **THEN** the conversion fails with an error naming the file

##### Example: Latin-1 file

- **GIVEN** a file latin1.md holding the five bytes 63 61 66 E9 0A
- **WHEN** it is converted
- **THEN** the converter throws the not-UTF-8 error carrying the path of latin1.md

#### Scenario: Byte order mark

- **WHEN** a file starts with a byte order mark
- **THEN** the mark is not part of the text and does not shift source positions

##### Example: file with a byte order mark

- **GIVEN** a file holding the bytes EF BB BF followed by a level-one heading 標題
- **WHEN** it is converted and the text of the PDF is extracted and stripped of whitespace
- **THEN** the text is exactly 標題, and in the styled text of the same source without the mark the character 標 maps to line 1, column 3

<!-- @trace
source: idd-305-fix1
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - Sources/MacDocCLI/MacDoc+Convert.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownPDFConverterTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/BenchmarkTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/FixtureChecks.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
-->

---
### Requirement: Nesting limit

A document nested deeper than 256 levels SHALL fail the conversion with an error that names the limit and says that a list counts two levels for each of its own, before it is styled; nothing is written. Levels are counted in nodes of the parsed document: the document is the first, every element inside another one adds one, and the text itself counts too, so that a list takes two levels for each of its own. The check SHALL be available to callers that style a document without the converter. The measurement of the depth SHALL NOT recurse.

#### Scenario: Depth of a document

- **WHEN** a document is checked
- **THEN** only one with more than 256 levels exceeds the limit

##### Example: nesting at the limit

| Source | Exceeds the limit |
| --- | --- |
| 253 nested block quotes holding x (the document, 253 quotes, a paragraph, its text) | no |
| 254 nested block quotes holding x | yes |
| 126 nested lists (the document, 126 lists with one item each, a paragraph, its text) | no |
| 127 nested lists | yes |
| an empty document | no |
| shallow blocks followed by 254 nested block quotes | yes |
| five times 100 nested block quotes with a paragraph after each | no |

#### Scenario: Conversion of deep documents

- **WHEN** a deeply nested document is converted
- **THEN** it succeeds within the limit and fails with the error beyond it

##### Example: deep but accepted, and too deep

| Source | Result |
| --- | --- |
| 100 or 253 nested block quotes, or 50 or 126 nested lists | PDF data |
| 10,000 nested block quotes, 1000 nested lists, or 10,000 nested emphases | the nesting-too-deep error carrying 256 |

##### Example: ten thousand nested quotes

- **GIVEN** an input note.md holding 10,000 nested block quotes around x
- **WHEN** the convert route runs with target pdf
- **THEN** the exit code is 1, stderr contains Markdown 的巢狀超過 256 層（清單每一層算兩層），無法轉換, and note.pdf does not exist

<!-- @trace
source: md-to-pdf-follow-ups
updated: 2026-12-25
code:
  - packages/md-to-pdf-swift/Package.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
  - packages/md-to-pdf-swift/Sources/MDToPDF/Theme.swift
  - Sources/MacDocCLI/MacDoc+Convert.swift
  - Sources/CLISpec/MacDocCLIMetadata.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
  - Tests/MacDocCLITests/CLISpecContractTests.swift
  - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
  - docs/md-to-pdf-benchmark.md
  - .claude/rules/cli-design/convert-entry-point.md
  - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownNesting.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/CodeFontTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageLoadingTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageResolutionTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageScopeTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/IndentedTableTests.swift
  - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownNestingTests.swift
-->
