## ADDED Requirements

### Requirement: Text snapshot

`TextKit1PagedLayout` SHALL keep its own copy of the text it is created with. A change the caller makes to the original text afterwards SHALL NOT affect `text`, the page ranges, the position queries, the drawing, or the link annotations the PDF writer adds.

#### Scenario: Caller changes the text after layout

- **WHEN** the caller empties the mutable string it passed to the initializer
- **THEN** the layout still reports and writes the text it laid out

##### Example: text changed after layout

- **GIVEN** a mutable text 見 官方網站 說明 whose characters 官方網站 carry the link https://example.com, laid out with the default page setup
- **WHEN** every character of the mutable text is deleted, and the layout is then written to a PDF
- **THEN** `text` still reads 見 官方網站 說明, page 0 holds the characters 0 to 8, and the PDF page has exactly one link annotation

## MODIFIED Requirements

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
