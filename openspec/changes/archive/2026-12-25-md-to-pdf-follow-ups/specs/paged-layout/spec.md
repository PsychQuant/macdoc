## MODIFIED Requirements

### Requirement: Supported attributes

The engine SHALL honor exactly these attributes: font, foreground color, background color, underline style, strikethrough style, link, paragraph style (including text tables, and text blocks that hold one paragraph), attachment, `PagedLayout.keepWithNext`, `PagedLayout.paragraphDecoration` and `PagedLayout.imageOrientation`. Any other attribute SHALL have no effect on layout or drawing. A text block that is not a table cell SHALL hold exactly one paragraph: TextKit 1 does not break a text block of several paragraphs across pages, and the layout of such a block is outside this specification. A strikethrough SHALL be drawn as a line across the characters of the run, and across no other character, in the run's foreground color. A background color SHALL fill the rectangles of the characters of its range, and no other place, over the height of the line without the space between paragraphs. An attachment's image SHALL be drawn in the rectangle reserved for it, from the pixels of its largest bitmap representation when it has one, without resampling them for a display. `PagedLayout.imageOrientation` on an attachment, a number from 1 to 8 as in `CGImagePropertyOrientation`, SHALL turn or mirror the image in that rectangle when it is drawn, and SHALL leave the stored pixels as they are; the rectangle is that of the upright image.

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

#### Scenario: Background of a range

- **WHEN** a range of a line has a background color
- **THEN** exactly the place of its characters is filled

##### Example: background of a range

| Text (system font, 14 pt, minimum line height 22 pt, clear foreground, default page setup) | Range with the background sRGB (255, 255, 0) |
| --- | --- |
| ab cdef gh | cdef |
| ab שלום עולם cd | ab, the space after it and שלום |
| aaaa, tab, cdef, right-aligned | cdef |
| the word layout thirty times, separated by spaces, justified | twelve characters from the 71st character on |

In every row each pixel column inside the rectangle of a character of the range is painted, the paint starts at the top of the first line of the range and ends at the bottom of its last line, each within 0.6 pt, and in the first three rows no pixel column inside the rectangle of another character is painted.

### Requirement: Paragraph decoration

A paragraph whose characters carry `PagedLayout.paragraphDecoration` SHALL be placed on pages exactly as the same paragraph without the attribute. On each page, under the text, the engine SHALL paint for every line fragment of such a paragraph on that page the fill color from `fillLeft` to the right edge of the content area, and each bar at its `x` with its `width`, over the full height of the line fragment. Beside a text table the bars SHALL instead run from the top of its first row on the page to the bottom of its last row there, with the padding, borders and margins of the rows, as the decoration of the first cell on the page states them; `barsGapBelow` of the last cell on the page is then limited to the margin below that cell. Horizontal measures count in points from the left edge of the content area. At the last line fragment of a paragraph that ends with a paragraph separator, the fill SHALL end `fillGapBelow` above the bottom of the fragment and the bars `barsGapBelow` above it; each gap SHALL be limited to the paragraph spacing of the paragraph, so that it never reaches into the line.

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
