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

`MarkdownStyler` SHALL produce styled text for every GFM block element: headings of levels 1 to 6, paragraphs, block quotes, ordered and unordered lists with nesting, task lists, fenced and indented code blocks, tables, and thematic breaks. Headings SHALL carry `PagedLayout.keepWithNext`. An ordered list SHALL be numbered from the start number of its first item, increasing by one. A task-list item SHALL begin with ☑ when checked and ☐ when unchecked. A nested list item SHALL start further right than its parent item. A code block SHALL keep its lines and leading spaces unchanged. A table SHALL be laid out header row first, then body rows in source order, each column aligned as its delimiter row says. A soft line break SHALL become one space and a hard line break SHALL become a line separator inside the same paragraph. A code block and a block quote SHALL be laid out as paragraphs that break across pages line by line: when one does not fit in the rest of its page, its first lines SHALL stay on that page, the following lines SHALL continue on the next pages, and no line SHALL be lost.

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
### Requirement: Inline styles

`MarkdownStyler` SHALL express inline elements through the attributes the layout engine supports: strong text in a font heavier than the surrounding text; emphasized text in a font that either carries the italic trait or has a non-zero horizontal shear; strikethrough text with the single strikethrough style; inline code in a monospaced font with a background color; link text with the link attribute set to its destination.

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
### Requirement: Source map

`MarkdownStyler` SHALL return a `SourceMap` that maps a character index of the styled text to a `SourcePosition` (line and UTF-8 column, both counted from 1) and back.

- A character from a text node SHALL map to its own position when the source bytes of the node equal the node's text, and to the start of the node otherwise.
- A character from an inline code node or a raw HTML node SHALL map to the start of the node.
- A character from a code block SHALL map to column 1 of the source line it came from.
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
### Requirement: Image handling

An image destination SHALL be resolved against the directory of the Markdown file, or against the current directory of the process when the Markdown text is converted without a file; absolute paths and file URLs SHALL be accepted. The scheme of the destination decides, whatever its letter case: http and https are network destinations, and file is a file URL with or without the two slashes. A path SHALL be tried as written first and percent-decoded only when no file has that name. An empty destination names no file: it SHALL be treated as an image that is not found, with an empty path. A readable local image SHALL become an attachment whose size in points is its pixel size times 72 divided by its resolution (72 when the file states none), scaled down proportionally, never up, until it fits both the width left for its line and the content height. The width left for a line is the content width less the indent of the list item or block quote the image is in; inside a table cell it is the width of the cell without its padding and borders. Scaling changes the size at which the image is placed, not its pixels: the PDF SHALL store the image with the pixel size of the file, whatever display the converting machine has. An image whose destination has the scheme http or https SHALL NOT be fetched. A destination that leads, through any symbolic links, to something other than a regular file (a directory, a device, a named pipe) SHALL be treated as unreadable and SHALL NOT be opened. Only raster images are embedded: a file the system cannot decode as a raster image, which includes SVG and PDF files, is unreadable as an image. When an image is not embedded — network destination, file not found, or file unreadable as an image — its alternative text SHALL be laid out in its place (the destination when the alternative text is empty) and one warning SHALL be recorded. None of these cases SHALL fail the conversion.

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

##### Example: named pipe as an image

- **GIVEN** a directory holding pipe.png, a named pipe with no writer, and folder.png, a directory, beside a Markdown source
- **WHEN** a source holding only the image pipe.png with the alternative text 管線 is styled, and a source holding only the image folder.png with the alternative text 資料夾
- **THEN** each call returns without opening the destination, lays out the alternative text, embeds no attachment, and records exactly one image-unreadable warning carrying the resolved path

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
| a list item 項目 with the image as its second paragraph | the rightmost ink of page 0 is at most 523.78 pt, and no page overflows |
| a block quote holding only the image | the same |
| a two-column table whose first header cell holds the image | the same |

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
### Requirement: Default page setup and theme

Without arguments the converter SHALL use `PageSetup.a4` and `Theme.default`. Both SHALL be replaceable by the caller. A theme font that is not installed SHALL be replaced by the system font of the same size and SHALL NOT fail the conversion. A theme font name SHALL be accepted as a family name or as a PostScript name, and both SHALL resolve to the installed font of that name, so that all text set in one theme font comes from one font file.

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
### Requirement: Convert route for Markdown to PDF

The convert command SHALL convert an input with the extension md or markdown to the target pdf. The output is a file: the path given by the output option, or the input path with the extension replaced by pdf. The route SHALL print the path written to stderr in the form used by the other binary routes. It SHALL refuse the stdout flag with the message of the binary-output helper. Before converting, it SHALL refuse these options when given, naming each in this order: css, full, frontmatter, hard-breaks, html-extensions, math, profile, document-config, model, allow-network; nothing is written in that case. Each warning of the converter SHALL be printed as one stderr line and SHALL leave the exit code at 0. A control character in a path or URL (U+0000 to U+001F and U+007F to U+009F) SHALL be printed as a backslash, the letter u and its hexadecimal code point in braces, never as the character itself:

- network image not fetched: 警告：不下載網路圖片，改顯示替代文字： followed by the URL
- image not found: 警告：找不到圖片： followed by the path
- image unreadable: 警告：無法讀取圖片： followed by the path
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
