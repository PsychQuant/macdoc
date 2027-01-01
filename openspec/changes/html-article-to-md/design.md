## Context

`HTMLConverter` walks the whole `body` and has no case for `math`. Pages also carry math in several forms at once: MathML, a TeX annotation inside it, a `math/tex` or `math/mml` script, `\(…\)` in the text, and a rendered HTML copy that KaTeX and MathJax 2 put next to the source.

## Goals / Non-Goals

**Goals:** output that can be read and searched as the article's text; an error or a report wherever something was not converted.

**Non-Goals:** see the proposal.

## Decisions

### The article is found by generic rules, and not finding it is an error

`article`, then `main`, then `[role=main]`; the first kind with any text decides, and within it the element with the most text wins (the outer one on a tie). `nav`, `footer`, `aside` and the roles `navigation`, `contentinfo`, `complementary` are removed first, so a menu inside `main` does not count as text. Things that look like page furniture but are content stay: an `aside` or `footer` with a `doc-*` role, any `doc-*` element that a plain `footer` or `aside` holds (notes, acknowledgements; not links, indexes or page numbers), and a `footer` inside a `blockquote` (its source). Falling back to the whole page was rejected because the caller could not tell the two outcomes apart.

Known limit: when `main` holds the real text and an `article` is only a teaser card, the card is chosen. Telling them apart needs a size threshold or a publisher rule, and both were left out.

### Inline content between blocks is one paragraph, in article mode only

An HTML parser closes a `p` at the first `div` inside it, so the words after a display formula are loose nodes of the container. They are collected up to the next block and rendered together. The plain route writes each of them as a paragraph of its own and keeps doing so, because #346 asks for unchanged output there; the same goes for a table inside a `figure` and for a `caption`.

### Math is converted in article mode only

#346 asks for unchanged output without the flag, so the formula code is reached only through `convertArticle`.

### Page-supplied TeX first, then a closed element list

A TeX annotation is what the author's toolchain wrote, so it wins over a reconstruction from MathML. It is used only if it survives inside `$…$`: braces balance, no bare `$` or second pair of delimiters is left, and no `\tag` ends up inside `aligned`. `\label` is dropped. Otherwise the MathML is converted. An element, an attribute that is not known to be harmless, a letter the TeX font has no glyph for, or a private-use character fails the whole formula rather than producing part of it. A formula of which the page only has the rendered copy is reported too. The formula's source then stays in the Markdown and is reported with its number, the nearest heading and the reason. Byte or line positions are not reported because the HTML parser does not keep them.

The source is written as a code span, like the TeX that could not be used. A code span reads the same everywhere, while a reader without MathML support runs the characters of raw MathML together.

Known limit: text between single `$` signs is not read as math, even on a page that sets MathJax up for it, because the signs may be amounts of money. Such a formula is escaped like other text and not reported.

### Display math is a paragraph of its own

A display formula in a paragraph splits the paragraph, because many readers, `convert --to docx --math omath` among them, refuse `$$…$$` on a line with other text. In headings, list items, table cells and emphasis there is no room for that, so it becomes `$…$`. Every formula stays on one line. In table cells `|` becomes `\vert`, or `\textbar` inside `\text`, since a bare one would end the cell.

### Superscripts and subscripts are always kept

Article mode writes `<sup>` and `<sub>` as raw HTML even without `--html-extensions`, because dropping them changes numbers. `<u>` and `<mark>` still need the flag.

### The converter is its own module

`MathMLToTeX` depends only on SwiftSoup, so it can move to its own package if a second consumer appears.

## Risks / Trade-offs

- [Symbols outside the table stay as Unicode characters] → MathJax and KaTeX accept them; pdfLaTeX may not.
- [`\(` or `$$` in ordinary text could be read as math] → only with the matching closing delimiter in the same text node, and never inside `code` or `pre`.
