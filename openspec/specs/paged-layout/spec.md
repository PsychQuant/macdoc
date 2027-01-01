# paged-layout Specification

## Purpose

A layout engine that places styled text on pages of a fixed size and answers, for any consumer, how many pages there are, where a character sits, which character sits at a point, and how to draw one page into a CoreGraphics context. It exists so that the Markdown-to-PDF route and the later reader, side-by-side and editing modes share one source of truth for layout.

## Requirements

### Requirement: Page setup

`PageSetup` SHALL hold a paper size and four margins, in points, and SHALL expose the content size as the paper size minus the margins. The constant `PageSetup.a4` SHALL be 210 × 297 mm paper with 72 pt margins on all four sides.

#### Scenario: A4 constant

- **WHEN** `PageSetup.a4` is read
- **THEN** its paper size, margins and content size are the exact A4 values

##### Example: A4 values in points

- **GIVEN** `PageSetup.a4`
- **WHEN** paper size, margins and content size are read
- **THEN** the paper is 595.2756 × 841.8898 pt within 0.001, each margin is 72 pt, and the content size is 451.2756 × 697.8898 pt within 0.001


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/ParagraphDecoration.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/ParagraphDecorationTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PDFWriterTests.swift
-->

---
### Requirement: Pagination into pages

`TextKit1PagedLayout` SHALL place every character of its text on exactly one page whose content area has the content size of its page setup. `pageCount` SHALL be known when the initializer returns. `characterRange(onPage:)` SHALL return, for pages 0 to `pageCount − 1`, contiguous ranges in ascending order whose union is the whole text, and SHALL return nothing for any other page number. A text of length zero SHALL give one page with an empty range.

#### Scenario: Text longer than one page

- **WHEN** a text that needs more lines than one page holds is laid out
- **THEN** the lines continue on the following pages and the page ranges partition the text

##### Example: twelve one-line paragraphs on ten-line pages

- **GIVEN** paper 200 × 205 pt with 20 pt margins (content 160 × 165 pt), and twelve paragraphs 行1 to 行12 joined by single newlines, in the system font at 10 pt with minimum and maximum line height 16 pt and no paragraph spacing
- **WHEN** the layout is created
- **THEN** `pageCount` is 2, page 0 holds 行1 to 行10, page 1 holds 行11 and 行12, the two ranges are contiguous and cover the whole text, `characterRange(onPage: 2)` returns nothing, and `overflowPages` is empty

#### Scenario: Empty text

- **WHEN** a text of length zero is laid out
- **THEN** there is one page with an empty character range

##### Example: empty attributed string

- **GIVEN** an empty attributed string and `PageSetup.a4`
- **WHEN** the layout is created
- **THEN** `pageCount` is 1, `characterRange(onPage: 0)` is empty, and `overflowPages` is empty


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/ParagraphDecoration.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/ParagraphDecorationTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PDFWriterTests.swift
-->

---
### Requirement: Keep-with-next paragraphs

A paragraph carrying the attribute `PagedLayout.keepWithNext` with the value true SHALL NOT be the last paragraph of a page when the paragraph that follows it starts on the next page: the run of consecutive keep-with-next paragraphs that ends the page SHALL move to the next page together. The rule SHALL NOT apply when that run starts at the top of the page.

#### Scenario: Keep-with-next paragraph at the foot of a page

- **WHEN** the last line of a page belongs to a keep-with-next paragraph and the following paragraph starts on the next page
- **THEN** the keep-with-next paragraph is laid out at the top of the next page, followed by that paragraph

##### Example: marked paragraph on the tenth line

- **GIVEN** paper 200 × 205 pt with 20 pt margins, the system font at 10 pt with minimum and maximum line height 16 pt and no paragraph spacing, nine paragraphs 行1 to 行9, then the paragraph 標題 carrying `PagedLayout.keepWithNext`, then the paragraph 內文
- **WHEN** the layout is created
- **THEN** page 0 holds 行1 to 行9 only, and 標題 and 內文 are both on page 1 with 標題 above 內文

##### Example: same text without the attribute

- **GIVEN** the text of the previous example with no paragraph carrying `PagedLayout.keepWithNext`
- **WHEN** the layout is created
- **THEN** 標題 is on page 0 and 內文 is on page 1

#### Scenario: Run starting at the top of a page

- **WHEN** a run of keep-with-next paragraphs fills a page from its first line
- **THEN** the run stays where it is and layout ends

##### Example: ten marked paragraphs fill a page

- **GIVEN** the same page and line settings, ten one-line paragraphs all carrying `PagedLayout.keepWithNext`, then the paragraph 內文
- **WHEN** the layout is created
- **THEN** `pageCount` is 2, page 0 holds the ten marked paragraphs and page 1 holds 內文


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/ParagraphDecoration.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/ParagraphDecorationTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PDFWriterTests.swift
-->

---
### Requirement: Table cells are not split

A table row whose height does not exceed the content height SHALL be laid out on one page: every character of every cell of the row SHALL have the same page number.

#### Scenario: Row that does not fit in the rest of the page

- **WHEN** a table row is taller than the space left on the current page but not taller than a page
- **THEN** the whole row is laid out on the next page

##### Example: three-line row after eight lines

- **GIVEN** paper 200 × 205 pt with 20 pt margins, the system font at 10 pt with minimum and maximum line height 16 pt and no paragraph spacing, eight paragraphs 行1 to 行8, then a one-row, two-column text table with no padding and no border whose cells each hold three lines (甲一, 甲二, 甲三 and 乙一, 乙二, 乙三, separated by line separators)
- **WHEN** the layout is created
- **THEN** page 0 holds 行1 to 行8 only, every character of both cells is on page 1, and `overflowPages` is empty


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/ParagraphDecoration.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/ParagraphDecorationTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PDFWriterTests.swift
-->

---
### Requirement: Oversized content is reported

`overflowPages` SHALL list, in ascending order, every page on which a line does not fit the content height, and SHALL be empty when every line fits. Layout SHALL end for any input. A line of a text block that would hang over the bottom edge of the content area SHALL move to the next page. A table row with a single cell that is taller than the content height SHALL continue on the following pages, so that no page overflows. A table row with several cells that is taller than the content height cannot be continued: it SHALL stay on the page where it starts, and that page SHALL be reported.

#### Scenario: Row with several cells taller than a page

- **WHEN** a table row with more than one cell is taller than the content height
- **THEN** layout ends and the page holding the row is listed in `overflowPages`

##### Example: long cell beside a short cell

- **GIVEN** paper 200 × 205 pt with 20 pt margins, the system font at 10 pt with minimum and maximum line height 16 pt, and a one-row, two-column text table with no padding and no border whose first cell holds the character 長 one hundred and fifty times and whose second cell holds 短
- **WHEN** the layout is created
- **THEN** the initializer returns, every character has a page number, and `overflowPages` is [0]

#### Scenario: Single cell taller than a page

- **WHEN** a table row with one cell is taller than the content height
- **THEN** the cell continues on the next page and no page is reported

##### Example: fifteen-line cell in a one-column table

- **GIVEN** paper 200 × 205 pt with 20 pt margins, the system font at 10 pt with minimum and maximum line height 16 pt, and a one-row, one-column text table with no padding and no border whose cell holds the fifteen lines 列1 to 列15 separated by line separators
- **WHEN** the layout is created
- **THEN** `pageCount` is 2, page 0 holds 列1 to 列10, page 1 holds 列11 to 列15, and `overflowPages` is empty


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/ParagraphDecoration.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/ParagraphDecorationTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PDFWriterTests.swift
-->

---
### Requirement: Position of a character

`position(ofCharacterAt:)` SHALL return the page number and the rectangle of the character in page space: origin at the top-left corner of the paper, y downward, points. The horizontal extent SHALL come from the same CoreText line that draws the character and the vertical extent from the line fragment that holds it. An index outside the text SHALL return nothing.

#### Scenario: First character of each page

- **WHEN** the position of the first character of a page is requested
- **THEN** its rectangle starts at the left and top margins of that page

##### Example: positions in the twelve-paragraph text

| Character index | Page | Rectangle |
| --- | --- | --- |
| 0 (行 of 行1) | 0 | min x 20, min y 20, height 16, each within 0.5 pt |
| first character of 行2 | 0 | min x 20, min y 36, within 0.5 pt |
| first character of 行11 | 1 | min x 20, min y 20, within 0.5 pt |
| −1 | nothing | nothing |
| the length of the text | nothing | nothing |

The text and page settings are those of the example "twelve one-line paragraphs on ten-line pages".


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/ParagraphDecoration.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/ParagraphDecorationTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PDFWriterTests.swift
-->

---
### Requirement: Character at a point

`characterIndex(at:onPage:)` SHALL return the index of the character whose rectangle contains the given point of the given page. For a point that lies on no line it SHALL return an index inside `characterRange(onPage:)` taken from the vertically nearest line. For a page number outside the layout it SHALL return nothing. The character returned is the one whose rectangle contains the point, in right-to-left text as in left-to-right text.

#### Scenario: Round trip through a position

- **WHEN** the center of a character's rectangle is passed back together with its page
- **THEN** the same character index is returned

##### Example: mixed CJK and Latin line

- **GIVEN** `PageSetup.a4` and the text 一文用 abc 生力 in PingFang TC at 14 pt
- **WHEN** for each character other than the two spaces, `position(ofCharacterAt:)` is read and the center of its rectangle is passed to `characterIndex(at:onPage:)` with page 0
- **THEN** each call returns the index it started from

##### Example: points off the text

| Point (page space) | Page | Result |
| --- | --- | --- |
| x 100, y 199 (bottom margin) | 0 | an index inside `characterRange(onPage: 0)` |
| x 100, y 30 | 7 | nothing |

The text and page settings are those of the example "twelve one-line paragraphs on ten-line pages".

#### Scenario: Right-to-left line

- **WHEN** the center of the rectangle of a character of a right-to-left line is given
- **THEN** that character's index is returned

##### Example: centers of Hebrew characters

- **GIVEN** the text שלום עולם in the system font at 14 pt, with the default page setup
- **WHEN** for each of its eight letters the rectangle is requested and its center is passed back with page 0
- **THEN** every rectangle has a width above 0 and lies between x = 72 and x = 523.28 within 0.5, and each center returns the index of its own letter


<!-- @trace
source: idd-305-fix1
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/BidiAndTabTests.swift
-->

---
### Requirement: Page drawing

`draw(page:in:)` SHALL draw the content of one page into a context that uses CoreGraphics' default orientation (origin at the bottom-left corner of the paper, y upward, one unit per point). Drawing the same page into two equal bitmap contexts SHALL produce identical bytes. A page number outside the layout SHALL draw nothing. No drawn text line SHALL extend more than 0.5 pt beyond the right edge of the content area. This holds for right-to-left paragraphs and for text after a tab: every line SHALL be drawn where the layout placed it, starting at the visual left edge of the line, with tab stops measured from the left edge of the line fragment as the layout measures them. The text of a right-to-left paragraph written to a PDF SHALL be extractable in full.

#### Scenario: Deterministic drawing

- **WHEN** one page is drawn twice into two equal bitmap contexts
- **THEN** the two bitmaps are byte-identical and contain ink

##### Example: same page drawn twice

- **GIVEN** the twelve-paragraph text, and two 400 × 410 pixel sRGB bitmaps filled with white and scaled by 2
- **WHEN** page 0 is drawn into each
- **THEN** the two buffers are identical and at least one pixel is not white

#### Scenario: Page number out of range

- **WHEN** a page number outside the layout is drawn
- **THEN** the context is left unchanged

##### Example: page 5 of a two-page layout

- **GIVEN** the twelve-paragraph text and a 400 × 410 pixel bitmap filled with white and scaled by 2
- **WHEN** `draw(page: 5, in:)` is called
- **THEN** every pixel is still white

#### Scenario: Lines stay inside the content width

- **WHEN** paragraphs long enough to wrap are drawn
- **THEN** no ink lies more than 0.5 pt to the right of the content area

##### Example: long Latin and CJK paragraphs

- **GIVEN** paper 200 × 205 pt with 20 pt margins, one paragraph of forty repetitions of the word layout separated by spaces and one paragraph of two hundred repetitions of the character 文, in PingFang TC at 10 pt, and a 400 × 410 pixel bitmap filled with white and scaled by 2
- **WHEN** every page is drawn into its own bitmap
- **THEN** no bitmap has a non-white pixel whose x is greater than 361

#### Scenario: Right-to-left paragraph

- **WHEN** a paragraph whose base direction is right-to-left is drawn and written to a PDF
- **THEN** no ink lies beyond the right edge of the content area and the PDF text holds every letter

##### Example: thirty repetitions of a Hebrew phrase

- **GIVEN** the phrase שלום עולם thirty times, joined by spaces, in the system font at 11 pt, with the default page setup
- **WHEN** page 0 is drawn into a bitmap at one pixel per point, and the layout is written to a PDF
- **THEN** the rightmost pixel that is not white has an x of at most 524, and the text PDFKit extracts from the page holds as many non-whitespace characters as the source

#### Scenario: Tab inside an indented paragraph

- **WHEN** a line starts with a tab and its paragraph has a head indent
- **THEN** the character after the tab is at the tab stop measured from the left edge of the content area

##### Example: tab after a head indent

| Head indent of the paragraph holding a tab followed by foo (system monospaced font, 10 pt, default page setup) | min x of the rectangle of f |
| --- | --- |
| 0 | 100 within 0.01 |
| 6 | 100 within 0.01 |
| 19 | 100 within 0.01 |
| 30 | 128 within 0.01 |

The content area starts at x = 72 and the default tab stops are 28 pt apart.


<!-- @trace
source: idd-305-fix1
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/BidiAndTabTests.swift
-->

---
### Requirement: Supported attributes

The engine SHALL honor exactly these attributes: font, foreground color, background color, underline style, strikethrough style, link, paragraph style (including text tables, and text blocks that hold one paragraph), attachment, `PagedLayout.keepWithNext` and `PagedLayout.paragraphDecoration`. Any other attribute SHALL have no effect on layout or drawing. A text block that is not a table cell SHALL hold exactly one paragraph: TextKit 1 does not break a text block of several paragraphs across pages, and the layout of such a block is outside this specification. A strikethrough SHALL be drawn as one line across the run in the run's foreground color. An attachment's image SHALL be drawn in the rectangle reserved for it, from the pixels of its largest bitmap representation when it has one, without resampling them for a display.

#### Scenario: Each supported attribute changes the drawing, an unsupported one does not

- **WHEN** the same text is drawn with and without one attribute
- **THEN** the bitmaps differ for a supported drawing attribute and are identical for an unsupported one

##### Example: one attribute at a time

| Attribute added to the text 測試 (PingFang TC 14 pt, black) | Bitmap compared with the plain text |
| --- | --- |
| strikethrough style single | differs |
| underline style single | differs |
| background color sRGB (255, 255, 0) | differs, and contains pixels of exactly that color |
| foreground color sRGB (255, 0, 0) | differs |
| shadow | identical |

Each row draws page 0 into a 400 × 410 pixel sRGB bitmap filled with white and scaled by 2, on paper 200 × 205 pt with 20 pt margins.

#### Scenario: Attachment image

- **WHEN** a text holds an image attachment
- **THEN** the image is drawn where the layout reserved space for it

##### Example: red square attachment

- **GIVEN** a text made of one attachment whose image is a 20 × 20 pt square of sRGB (255, 0, 0), on paper 200 × 205 pt with 20 pt margins
- **WHEN** page 0 is drawn into a 400 × 410 pixel sRGB bitmap filled with white and scaled by 2
- **THEN** at least 1,500 pixels have exactly the color (255, 0, 0)

#### Scenario: Attachment image in the PDF

- **WHEN** a text holding an image attachment with a bitmap representation is written to a PDF
- **THEN** the PDF stores the image with the pixel size of that representation

##### Example: image of 400 by 300 pixels at 40 by 30 points

- **GIVEN** a text made of one attachment whose image has one bitmap representation of 400 × 300 pixels and a size of 40 × 30 pt, on paper 200 × 205 pt with 20 pt margins
- **WHEN** `PDFWriter` writes the layout
- **THEN** the resources of the first PDF page hold exactly one image object, 400 pixels wide and 300 pixels high


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/ParagraphDecoration.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/ParagraphDecorationTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PDFWriterTests.swift
-->

---
### Requirement: Paragraph decoration

A paragraph whose characters carry `PagedLayout.paragraphDecoration` SHALL be placed on pages exactly as the same paragraph without the attribute. On each page, under the text, the engine SHALL paint for every line fragment of such a paragraph on that page the fill color from `fillLeft` to the right edge of the content area, and each bar at its `x` with its `width`, over the full height of the line fragment. Horizontal measures count in points from the left edge of the content area. At the last line fragment of a paragraph that ends with a paragraph separator, the fill SHALL end `fillGapBelow` above the bottom of the fragment and the bars `barsGapBelow` above it; each gap SHALL be limited to the paragraph spacing of the paragraph, so that it never reaches into the line.

#### Scenario: Decorated paragraphs across a page break

- **WHEN** decorated paragraphs need more lines than one page holds
- **THEN** the pages break where they break for the same paragraphs without a decoration, and every page paints the fill and the bars of the lines it holds

##### Example: twelve decorated lines on two pages

- **GIVEN** paper 200 × 205 pt with 20 pt margins, and twelve paragraphs 行1 to 行12 in the system font at 10 pt with minimum and maximum line height 16 pt, no paragraph spacing, and a first-line and head indent of 30 pt, each carrying a decoration with the fill sRGB (255, 255, 0), `fillLeft` 10, and one bar at `x` 0 with width 4 and color sRGB (255, 0, 0)
- **WHEN** the layout is created and each page is drawn into a 200 × 205 pixel sRGB bitmap filled with white, at one pixel per point
- **THEN** `pageCount` is 2, page 0 holds 行1 to 行10, page 1 holds 行11 and 行12, `overflowPages` is empty, and the pixel columns hold:

| Page | Pixels of exactly (255, 255, 0) in column 179 | Pixels of exactly (255, 0, 0) in column 21 | Pixels of exactly (255, 255, 0) in column 27 and in column 180 |
| --- | --- | --- | --- |
| 0 | 160 | 160 | 0 |
| 1 | 32 | 32 | 0 |

#### Scenario: Gap below the last line

- **WHEN** a decoration states a gap below
- **THEN** that height at the bottom of the paragraph is left unpainted, taken from the paragraph spacing only

##### Example: gap below the last line

- **GIVEN** the paper, font, line height and indent of the example "twelve decorated lines on two pages", a paragraph spacing of 8 pt, and the two paragraphs 行1 and 行2 with a paragraph separator between them and none after 行2, both carrying a decoration with the fill sRGB (255, 255, 0), `fillLeft` 10, and one bar at `x` 0 with width 4 and color sRGB (255, 0, 0)
- **WHEN** page 0 is drawn as in that example

| `fillGapBelow` | `barsGapBelow` | Pixels of exactly (255, 255, 0) in column 179 | Pixels of exactly (255, 0, 0) in column 21 |
| --- | --- | --- | --- |
| 0 | 0 | 40 | 40 |
| 8 | 0 | 32 | 40 |
| 0 | 8 | 40 | 32 |
| 20 | 20 | 32 | 32 |

The line fragment of 行1 is 24 pt high (the line and its paragraph spacing); the one of 行2 is 16 pt high, because the text does not end with a paragraph separator.


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/ParagraphDecoration.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/ParagraphDecorationTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PDFWriterTests.swift
-->

---
### Requirement: PDF text layer

`PDFWriter` SHALL write one PDF page per layout page, each with a media box equal to the paper size, by calling `draw(page:in:)`. The text extracted from the PDF SHALL contain the characters of the source text unchanged; in particular it SHALL contain no code point of the range U+2E80 to U+2FDF that the source text does not contain.

#### Scenario: CJK ideographs keep their code points

- **WHEN** a text of common ideographs is written to PDF and its text is extracted
- **THEN** the extracted text equals the source text

##### Example: twenty-three ideographs in PingFang TC

- **GIVEN** the text 一文用生力二人入八十大小山工心手日月木水火土金 in PingFang TC at 14 pt and `PageSetup.a4`
- **WHEN** the PDF is written and the string of its first page is read with PDFKit and trimmed of whitespace
- **THEN** the string equals the source text, and the PDF has one page whose media box is 595.2756 × 841.8898 pt within 0.01


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/ParagraphDecoration.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/ParagraphDecorationTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PDFWriterTests.swift
-->

---
### Requirement: PDF link annotations

For every range of the text carrying a link attribute, `PDFWriter` SHALL add to the page holding it at least one link annotation with that URL, whose rectangle covers the characters of the range on one line.

#### Scenario: Linked words

- **WHEN** a text with a linked range is written to PDF
- **THEN** the page has a link annotation with the URL of the range over those characters

##### Example: one linked word

- **GIVEN** the text 見 官方網站 說明 in PingFang TC at 14 pt, with the link https://example.com/doc on the four characters 官方網站, and `PageSetup.a4`
- **WHEN** the PDF is written and the annotations of its first page are read with PDFKit
- **THEN** exactly one annotation is a link, its URL is https://example.com/doc, and its rectangle intersects the rectangle that `position(ofCharacterAt:)` reports for 官 once converted to PDF coordinates

<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/ParagraphDecoration.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
  - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/ParagraphDecorationTests.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PDFWriterTests.swift
-->

---
### Requirement: Text snapshot

`TextKit1PagedLayout` SHALL keep its own copy of the text it is created with. A change the caller makes to the original text afterwards SHALL NOT affect `text`, the page ranges, the position queries, the drawing, or the link annotations the PDF writer adds.

#### Scenario: Caller changes the text after layout

- **WHEN** the caller empties the mutable string it passed to the initializer
- **THEN** the layout still reports and writes the text it laid out

##### Example: text changed after layout

- **GIVEN** a mutable text 見 官方網站 說明 whose characters 官方網站 carry the link https://example.com, laid out with the default page setup
- **WHEN** every character of the mutable text is deleted, and the layout is then written to a PDF
- **THEN** `text` still reads 見 官方網站 說明, page 0 holds the characters 0 to 8, and the PDF page has exactly one link annotation

<!-- @trace
source: idd-305-fix1
updated: 2026-11-29
code:
  - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
  - packages/md-to-pdf-swift/Tests/PagedLayoutTests/BidiAndTabTests.swift
-->
