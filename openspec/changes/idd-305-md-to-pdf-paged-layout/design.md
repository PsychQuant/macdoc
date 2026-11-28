## Context

Issue #304 describes a Markdown reader and editor whose screen matches the PDF it produces. It was split into seven issues; this change is the first (#305) and every later one builds on it: reading mode (#306), .qmd reading (#307), side-by-side mode (#308), unpaged layout (#309), executing .qmd code cells (#310) and editing on the laid-out page (#311).

Current state of the repository:

- The convert command has two routes that end in a PDF: HTML → PDF through an external browser CLI, and handwritten notes → PDF. Neither lays out text.
- Markdown is already parsed with swift-markdown 0.8.0 by the Markdown → HTML and Markdown → Word packages. Its nodes carry a source range (1-based line, 1-based UTF-8 column).
- Converter packages that only macdoc uses live in the repository under packages/, tracked through a per-package line in .gitignore and consumed by a path dependency.

Decisions already made by the maintainer on issues #304 and #305, and not reopened here: paginated layout uses TextKit 1; the first Markdown scope is GFM; the speed target is 100 ms for a 10-page document; the screen of the later viewer must match the PDF pixel for pixel; the five assumptions listed in the #305 decision comment of 2026-11-28.

Measurements taken while diagnosing and proposing (Apple M5 Max, release build, a throwaway program outside the repository; the program is attached to the #305 diagnosis):

| What | Result |
| --- | --- |
| 9-page GFM document, Markdown string → PDF data | 34.8–56.1 ms (first run slowest) |
| 90-page GFM document, same path | 186.9 ms |
| 1800 table cells over 90 pages | no cell split across two pages |
| CJK ideographs stored as Kangxi-radical compatibility characters, TextKit glyph drawing | 504 in 9 pages |
| Same, CoreText line drawing at the TextKit positions | 0 |
| One table row with several cells, taller than the content area | pagination ends; the row stays on one page and what does not fit is squeezed into a line of height zero |
| One table row with a single cell, taller than the content area | TextKit continues it on the next page |
| A line inside a table cell at the foot of a page | TextKit places it as long as its top is inside the page, so it can hang over the bottom edge |
| A table row that fits on a page but not in the space left | TextKit keeps it on the current page, hanging over the bottom edge |
| Page drawn straight into a bitmap vs. the same page written to PDF and rasterized, 72 dpi | 63,699 of 2,003,960 bytes differ |
| Same comparison, 144 dpi | 12,780 of 8,015,840 bytes differ |

## Goals / Non-Goals

**Goals:**

- A layout engine with a small interface that later issues can call without knowing how pages are produced.
- A Markdown → PDF route whose output reads as a finished document: no Markdown syntax in the text, a correct text layer, working links.
- A source map precise enough for later issues to scroll and jump between source and page.
- Honest reporting: anything the converter drops or cannot show produces a warning.

**Non-Goals:**

- Any window, view or application (issue #306 and later).
- Incremental re-layout after an edit (issue #308). The engine in this change lays out a whole document at construction time.
- Unpaged layout and a TextKit 2 implementation (issue #309).
- .qmd input, YAML front matter, footnotes, definition lists and mathematics (issues #307 and #310). A YAML block at the top of a Markdown file is laid out as swift-markdown parses it, with no special handling.
- Command-line options for paper size, margins, fonts or page numbers. The default page style is fixed in this change; the values sit in one structure so that a later change can expose them.
- Page numbers, headers and footers.
- Widow and orphan control for ordinary paragraphs.
- Splitting a table row that is taller than a page. Such a row is reported, not repaired.
- Fetching images over the network.
- Interpreting raw HTML.
- A pixel-equality requirement between drawing a page on screen and rasterizing the PDF. The measurement above shows the two rasters differ, so the maintainer's fallback applies: the later viewer displays the PDF the engine wrote, and that choice belongs to issue #306.
- Byte-identical PDF files across runs. A CoreGraphics PDF carries a creation date and a document identifier.

## Decisions

### Engine seam at styled text

`PagedLayout` takes an `NSAttributedString` and a `PageSetup`; it never sees Markdown. `MDToPDF` owns everything Markdown-specific, including the source map. Character indices everywhere in the engine are UTF-16 offsets into that attributed string, because that is what both text systems use.

Why: issue #307 needs a second front end (.qmd) that produces the same kind of styled text, and issues #306, #308, #309 and #311 change the engine, not the Markdown side. Alternatives: an engine that takes Markdown text (a second front end would then have to change the engine); a custom block model between the two (it would restate the swift-markdown tree). The cost of this choice is that tables are expressed with `NSTextTable`, which TextKit 2 does not lay out the same way; issue #309 has to solve tables for the unpaged implementation.

Depth check: deleting the engine removes pagination, the position queries and all drawing; deleting the front end removes Markdown support. Between the convert route and the engine there is one adapter, `MarkdownPDFConverter`.

### One package, two modules, path dependency

Package directory packages/md-to-pdf-swift, package name `MDToPDF`, two library products `PagedLayout` and `MDToPDF`, each with its own test target. `PagedLayout` depends on nothing outside the system frameworks; `MDToPDF` depends on `PagedLayout` and swift-markdown. The package is tracked in this repository: one new line in .gitignore, and the tracked-files baseline of the packages check gains the new paths. The root manifest consumes it by path, as it does the Markdown → HTML package.

Why: the convention for converters used only by macdoc. If the viewer of issue #306 ends up in another repository, the package is published then. Module names carry no Swift suffix, as the repository rule requires.

### TextKit 1 pagination, one text container per page

`TextKit1PagedLayout` builds an `NSTextStorage`, one `NSLayoutManager`, and adds an `NSTextContainer` of the content size until every glyph is placed. Layout is complete when the initializer returns, so the page count is known. An empty text gives one empty page. TextKit decides three things only: where lines break, the rectangle of each line fragment, and which page a line is on.

### CoreText line drawing and positions

For every line fragment the engine builds one `CTLine` from the characters of that line and draws it at the fragment's origin plus the location TextKit reports for the first glyph. Positions inside a line, in both directions, come from that same `CTLine` (offset for a string index, string index for a position). Queries and drawing therefore cannot disagree, because one object answers both.

Why: drawing glyphs without their string makes CoreGraphics look the character up from the glyph, and for glyphs shared between an ideograph and a Kangxi radical it stores the radical. A `CTLine` carries the string. Alternative: draw with the layout manager and repair the text layer afterwards (no supported way to do that).

Consequence: what the layout manager would have drawn itself has to be drawn by the engine — see the next decision.

### Supported attributes are a closed list

The engine honors exactly these attributes and ignores every other one: font; foreground color; background color; underline style; strikethrough style; link; paragraph style, including text tables and text blocks that hold one paragraph; attachment; and the engine's own two keys, keep-with-next and paragraph decoration. Who draws what:

- Glyphs, foreground color and underline: the `CTLine`.
- Background color, table-cell backgrounds and borders, and the border of a one-paragraph text block (the thematic break): the layout manager's background drawing.
- Paragraph decorations (the background of a code block, the bar of a block quote): the engine, see "Code blocks and block quotes are decorated paragraphs".
- Strikethrough: the engine draws one line across the run, at half the x-height of the run's font, in the run's foreground color.
- Attachments: the engine draws the attachment's image in the rectangle TextKit reserved.
- Slanted text is not an attribute of the engine. CoreText ignores the obliqueness attribute, so `MDToPDF` gives emphasized text a font with the italic trait, or, when the family has none (CJK fonts), the same font with a 12-degree shear matrix.

### Keep-with-next through a custom attribute

`PagedLayout` defines the attribute key `PagedLayout.keepWithNext` (a Boolean on a paragraph). After a page is filled, if its last paragraph carries the attribute and the next paragraph starts on the following page, the engine shortens that page's container so that the run of consecutive keep-with-next paragraphs ending the page moves to the next page, then lays out again from that page. The rule is skipped when the run starts at the top of the page, which also guarantees that the loop ends. `MDToPDF` sets the attribute on headings.

Why a custom key: `NSParagraphStyle` has no keep-with-next setting, and the engine must not know what a heading is.

The rule also covers a marked paragraph that the page end cuts in two, such as a heading long enough to wrap: it moves to the next page as a whole.

In Swift the two keys are `PagedLayoutAttribute.keepWithNext` and `PagedLayoutAttribute.paragraphDecoration`: `PagedLayout` is the protocol, and a protocol cannot hold stored constants. Their key strings are `PagedLayout.keepWithNext` and `PagedLayout.paragraphDecoration`, the names the specifications use.

### Oversized content is reported

TextKit 1 does not end a page cleanly around text blocks (see the measurements above), so after TextKit fills a page the engine corrects where the page ends, by shortening the page's container and laying out again:

- a table row that hangs over the bottom edge, or is cut by the page end, and does not start at the top of the page, moves to the next page as a whole;
- a row with a single cell that starts at the top of a page and is taller than the page continues on the next page from the first line that does not fit;
- any other line that hangs over the bottom edge moves to the next page.

A row with several cells that is taller than a page cannot be continued by TextKit. It is left where it starts, and the page is listed in `overflowPages`, which is computed from the line fragments (a fragment whose bottom lies below the content height, or whose height is zero), not from the container's used rectangle, which proved unreliable. `MDToPDF` turns each listed page into a warning.

The container height that makes TextKit end a page at a given line depends on whether the surrounding lines are in a text block, so the engine tries a few heights between the content above and that line and keeps one only when the page then ends exactly there.

### Code blocks and block quotes are decorated paragraphs

A code block and a block quote are ordinary paragraphs. What sets them apart visually, the background and the bar, is a `ParagraphDecoration` on the paragraph (attribute key `PagedLayout.paragraphDecoration`): a fill color with its left edge, and vertical bars with position, width and color. The engine paints both itself, under the text, over the line fragments of the paragraph that are on the page being drawn; touching pieces are joined before painting so that no hairline shows between lines. Because a line fragment includes the paragraph spacing, a decoration states how much of that spacing at the bottom of the paragraph stays unpainted, separately for the fill and for the bars. A code block is one paragraph per line of code; its padding above and below is paragraph spacing, which the fill covers.

Why not text blocks, which TextKit would paint for us. Measured during implementation with the real styler, on macOS 27.3:

| Text block spanning several paragraphs | What TextKit 1 did |
| --- | --- |
| a 6-line code block whose last line starts 8 pt above the bottom of the content area | placed the whole block, last line hanging 4 pt over the edge; any container height from the top of the block to the top of that line moved the whole block to the next page, so the page could not be ended inside the block |
| a 120-line code block after a heading and ten paragraphs | moved the whole block to the next page, then kept 58 lines; 62 lines were in no page |
| a block quote of forty two-line paragraphs after one paragraph | moved the whole quote to the next page and put all of it on that page, lines on top of each other |
| a 120-line code block at the start of the document | continued over four pages, all lines present |

So TextKit 1 treats a text block of several paragraphs as one unit that is moved, never broken, unless it starts at the top of a page. A text block was also not laid out at all, and nothing was painted, until it stated a width. A decorated paragraph has neither problem: it is paginated like any paragraph.

What stays a text block: table cells (rows are units on purpose, see "Oversized content is reported") and the thematic break, a block of one empty paragraph with a bottom border. A text block that is not a table cell holds one paragraph; anything else is outside the specification. A table inside a block quote is not decorated in this change: its cells sit side by side, and a bar painted per line fragment would be broken at every row.

### Theme fonts are resolved through font descriptors

`Theme` looks a font up through a font descriptor, with a family name in the descriptor's family attribute and any other name in its name attribute. Measured on macOS 27.3 for PingFang TC, with the font file each call returned:

| Call | 1st call of the process | later calls |
| --- | --- | --- |
| `NSFont(name:size:)` with the family name PingFang TC | PingFangUI.ttc | PingFang.ttc |
| `NSFont(name:size:)` with the PostScript name PingFangTC-Regular | PingFang.ttc | PingFang.ttc |
| descriptor with the family name in the name attribute | PingFangUI.ttc | PingFangUI.ttc |
| descriptor with the family name in the family attribute | PingFang.ttc | PingFang.ttc |

PingFangUI.ttc is the system's private interface font. With the first row, the body text of a document came from one file and every later lookup (list markers, table headers) from the other; the two files draw the same character differently (1,875 bytes of a 400 × 410 pixel bitmap of two characters). It showed as a test that failed on one run in three, whenever that test was the first in its process to look the font up. Bold and heavier faces derived from a correctly resolved font stay in the same file.

Still from the interface font: ideographs inside code, because the system monospaced font names it as its fallback. That is the system font's own cascade and is the same on every call (issue #316).

### Images keep their pixels

`MDToPDF` puts an image into its attachment as a bitmap representation of the decoded image, and the engine draws an attachment from the pixels of its largest bitmap representation. Measured with a 4000 × 3000 pixel photograph placed at 451 × 338 pt, on a machine whose main display has a scale of 2:

| How the image reached the PDF | Image object in the PDF | PDF size |
| --- | --- | --- |
| `NSImage(cgImage:size:)`, original image released afterwards | 903 × 677 pixels, 16 bits per channel, lossless | 2,499,854 bytes |
| bitmap representation of the same JPEG | 4000 × 3000 pixels, 8 bits, the JPEG data as it is | 2,395,303 bytes |
| bitmap representation of the same picture as a PNG | 4000 × 3000 pixels, 8 bits, lossless | 18,211,413 bytes |

`NSImage(cgImage:size:)` keeps a snapshot of the image. While the original is alive elsewhere it hands the original back, which is why a test that held the image in a variable saw nothing; once the original is released it hands back a copy made for the main display, at twice the point size on that machine. The stored picture would then depend on the display of the machine that ran the conversion: on a display of scale 1 it would be half as wide again.

A JPEG is stored as its own data, so embedding it costs its file size. Any other format is stored losslessly at full size, which for a photograph is several times the size of the source file; the benchmark record states the numbers.

### Page coordinate space

Queries use page space: origin at the top-left corner of the paper, y downward, points. Pages are numbered from 0. `draw(page:in:)` expects a context in CoreGraphics' default orientation (origin at the bottom-left corner of the paper, y upward, one unit per point) and does its own flipping, so a PDF context right after its begin-page call and a bitmap context scaled by the device scale both work unchanged.

### Default page setup and theme

`PageSetup.a4`: paper 210 × 297 mm (595.2756 × 841.8898 pt), margins 72 pt (2.54 cm) on all four sides. `Theme.default`: body PingFang TC 11 pt; headings in the semibold face at 22, 18, 15, 13, 12 and 11 pt; code in the system monospaced font at 10 pt; 6 pt after each paragraph; link color sRGB (0, 122, 255), a fixed color and not the system's dynamic blue, which changes with the appearance of the machine that runs the conversion. A font named by the theme that is not installed is replaced by the system font of the same size. The type is named `PageSetup`, not `PageGeometry`, because the PDF visual-diff package macdoc already imports has a `PageGeometry`.

### Source map granularity

`SourceMap` maps a character index of the styled text to a `SourcePosition` (line and UTF-8 column, both 1-based, as swift-markdown reports them) and back.

- Characters from a text node: exact per character when the node's source bytes equal its text (no escapes, no entities); otherwise the start of the node.
- Characters from an inline code node or a raw HTML node: the start of the node.
- Characters from a code block: exact line (the line of the node plus one for a fenced block, plus the index of the line inside the block), column 1.
- Characters the converter generates (list markers, task-list boxes, paragraph separators, table structure, the thematic break, image placeholders): no position.
- Reverse lookup: the lowest character index whose position is not before the given position; nothing when no character qualifies.

Why this is enough here: issue #308 scrolls by line and jumps to a word; issue #311 needs more and will extend it.

### Images without network access

An image destination is resolved against the directory of the Markdown file (absolute paths and file URLs are accepted; a tilde is not expanded). A readable local image becomes an attachment scaled down, never up, to fit both the content width and the content height. A destination with an http or https scheme is not fetched. A missing or unreadable file is not fatal. In those three cases the image's alternative text is laid out instead (the destination when the alternative text is empty) and one warning is recorded.

Why: no convert route touches the network unless asked (token counting requires an explicit flag), and a PDF route that downloads would be slow and unpredictable.

A destination that leads to something other than a regular file (a directory, a device, a named pipe) is treated as unreadable and is never opened: opening a pipe without a writer does not return, and a device such as the zero device never ends.

What is not restricted: the destination may lie outside the directory of the Markdown file. An automated review of the first commit of this change proposed accepting only images inside that directory unless a flag allows more. That is not done here, because a relative path into a sibling directory is the ordinary way a Markdown file refers to its images, and because the specification the change was approved with accepts absolute paths and file URLs. It stays a decision for the maintainer, recorded as issue #317; the exposure is described under Risks.

### Link annotations in the PDF writer

`PDFWriter` writes pages by calling `draw(page:in:)` and then, for every range carrying a link attribute, asks the layout for the rectangles and registers a URL for each rectangle with the PDF context. Annotations are written by the writer, not by `draw(page:in:)`, because they exist only in PDF contexts.

### Warnings are data, the route prints them

`MarkdownPDFConverter` returns the PDF data and a list of warnings; it prints nothing. The convert route writes one line per warning to stderr, prefixed with 警告：, and still exits 0. The four warning kinds are a closed list: network image not fetched, image file not found, image unreadable, page content taller than the page.

### Route rejects options that do not apply

The route handles the extensions md and markdown with target pdf. It refuses, before converting, any of these options: css, full, frontmatter, hard-breaks, html-extensions, math, profile, document-config, model, allow-network. The error names every refused option that was given. The stdout flag is refused by the existing binary-output helper. Without an output path the PDF is written beside the input with the extension pdf.

Why refuse instead of ignore: an option silently ignored looks like a bug in the output. The token route already validates its options the same way.

### Timing is recorded, not asserted

`BenchmarkTests` converts the fixture ten-pages.md eleven times in one process and prints the first time and the median of the other ten. It asserts only that the fixture has exactly 10 pages and that every run succeeds. The numbers, the machine, the date and the command go into docs/md-to-pdf-benchmark.md, together with the wall-clock time of the command itself (process start to exit), which has no target.

Why: timing on a continuous-integration machine is unstable, and the repository's own check does not run package tests. The 100 ms target is judged on the recorded median.

### Screen consistency is measured again with the real engine

The pixel comparison of this proposal was made with a throwaway program. Once `draw(page:in:)` exists, the same comparison (72 and 144 dpi, first page of the fixture) is repeated and recorded in docs/md-to-pdf-benchmark.md. If it shows no difference, a follow-up issue is opened to add an equality requirement; if it shows a difference, a note goes onto issue #306 so that the viewer displays the written PDF. Either way this change adds no pixel-equality requirement.

## Implementation Contract

**Behavior**

- Converting a Markdown file with target pdf writes a PDF and prints the path written to stderr, as the other binary routes do.
- Text copied or searched in the PDF matches the source text: no Markdown syntax characters, no compatibility-form ideographs.
- Each warning is one stderr line starting with 警告：; warnings never change the exit code.

**Interfaces** (all public, in the new package)

- `PageSetup`: paper size, four margins, the derived content size; the constant `a4`.
- `PagePosition`: page number (from 0) and a rectangle in page space.
- `PagedLayout` protocol: `pageSetup`, `text`, `pageCount`, `overflowPages`, `characterRange(onPage:)`, `position(ofCharacterAt:)`, `characterIndex(at:onPage:)`, `draw(page:in:)`. A page number or character index out of range gives no result from the queries and no drawing from `draw(page:in:)`; nothing traps.
- `TextKit1PagedLayout`: the one conforming type of this change; initializer taking the text and the page setup.
- `PagedLayout.keepWithNext`: the attribute key.
- `ParagraphDecoration` (fill, its left edge, bars, and the two gaps below) and `PagedLayout.paragraphDecoration`, the attribute key that carries it.
- `PDFWriter`: one throwing function from a `PagedLayout` to PDF data, including link annotations; it throws when CoreGraphics cannot create the PDF context.
- `Theme` and `Theme.default`.
- `SourcePosition`, `SourceMap` with `position(ofCharacterAt:)` and `characterIndex(notBefore:)`.
- `MarkdownStyler`: Markdown string, base directory and theme → styled text, source map and warnings.
- `MarkdownPDFConverter`: `convert(input:)` from a file URL, and `convert(markdown:baseDirectory:)`, both returning PDF data and warnings; an optional theme and page setup with the defaults above.
- `ConversionWarning`: the four cases, each carrying the path, URL or page number it concerns.

**Failure modes**

- Input file missing: the existing input validation message of the convert command.
- Input not valid UTF-8: an error from the converter naming the file; non-zero exit.
- Refused option: validation error naming the options; nothing is written.
- Unwritable output path: the system error surfaces; non-zero exit.
- Missing, unreadable or network image; oversized table row: warning, exit 0. With the default theme, the only content that can be taller than a page is a table row with several cells, which is why the route's message names a table row.

**Acceptance criteria**

- Every Example of the three specs has a test carrying its marker, and those tests pass: the package's own test command for the two new specs, the repository test command for the route and the end-to-end coverage.
- The repository test command passes, including the CLI specification drift test after regenerating cli-spec.yaml, the route probe and the CONVERSIONS.md consistency test.
- The packages tracked-files check passes with the new package listed.
- docs/md-to-pdf-benchmark.md records a median below 100 ms for the 10-page fixture on the recording machine. If the median is 100 ms or more, apply stops and reports instead of recording a pass.

**Scope boundaries**

- In scope: the new package, the route, its tests, the generated and hand-written documentation of the route, the benchmark record.
- Out of scope: everything under Non-Goals; any change to the HTML → PDF route; any change to the Markdown → HTML or Markdown → Word packages; publishing the package as its own repository.

## Risks / Trade-offs

- [TextKit and CoreText could measure a line differently, so a line TextKit considers full overflows the margin when CoreText draws it] → a test lays out long Latin and CJK paragraphs and asserts that no drawn line ends more than 0.5 pt beyond the content width.
- [A decoration the engine must draw itself is forgotten and silently missing] → the supported attributes are a closed list and each has a test that fails when the decoration is absent.
- [AppKit text classes used off the main thread] → engine tests run on the main actor, and the route's conversion function is isolated to the main actor (the convert command's asynchronous run method does not by itself run there).
- [A large image that is not a JPEG is stored losslessly at full size and inflates the file: a 4000 × 3000 photograph as a PNG of 12.2 MB gives a PDF of 18.2 MB] → accepted for this change; the benchmark record states the sizes, and reducing them (storing a resampled or re-encoded copy on request) is left to issue #314. A JPEG is stored as it is.
- [The keep-with-next loop re-lays out pages and could be slow for documents with many headings] → the benchmark fixture has a heading on every page; the recorded time includes this cost.
- [`NSTextTable` column widths, cell alignment and inline styles inside cells are only measured for simple tables] → the specification states only what was measured (cells are not split, header first, alignment honored); anything else is implementation detail that later issues may tighten.
- [A Markdown file names any local image path, also outside its own directory, and the image is embedded in the PDF; someone who converts a file from an untrusted source and passes the PDF on can hand over a picture they did not mean to] → only files that decode as images are embedded, only regular files are opened, and network destinations are never fetched; restricting destinations to the directory of the Markdown file is left to issue #317, see "Images without network access".
- [An image's orientation tag is not applied, so a photograph stored sideways is embedded sideways] → not handled in this change; recorded as a known limitation in the benchmark record's notes and left to issue #313.
- [A table inside a block quote loses the quote's bar] → accepted for this change, see "Code blocks and block quotes are decorated paragraphs"; issue #315.
- [The benchmark numbers come from one fast machine] → the record names the machine; the target is not presented as a guarantee for other hardware.
- [The first measurement of screen versus PDF rasters could be an artifact of the throwaway program] → it is repeated with the real engine and recorded before anyone relies on it.

## Open Questions

- Whether the later viewer draws pages itself or displays the written PDF is decided in issue #306, informed by the repeated measurement.
- How the unpaged implementation of issue #309 lays out tables.
