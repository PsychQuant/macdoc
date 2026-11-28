## ADDED Requirements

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

## MODIFIED Requirements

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
