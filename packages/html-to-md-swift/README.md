# HTMLToMDSwift

Native macOS HTML → Markdown converter written in Swift.
Streaming conversion, no Markdown AST.

## Architecture

- **Layer 3 converter** in the macdoc ecosystem
- Implements `DocumentConverter` from `common-converter-swift`
- Uses `markdown-swift` for Markdown-safe formatting
- Uses `SwiftSoup` for HTML parsing

## Current coverage

### Block elements
- `h1` ... `h6`
- `p`
- `ul` / `ol` / `li`
- `blockquote`
- `pre > code`
- `hr`
- `table`
- wrapper blocks like `div`, `section`, `article`

### Inline elements
- `strong`, `b`
- `em`, `i`
- `del`, `s`, `strike`
- `code`
- `a[href]`
- `img[src]`
- `br`
- optional raw HTML preservation for `u`, `sup`, `sub`, `mark`

## Usage

```swift
import HTMLToMDSwift
import CommonConverterSwift

let converter = HTMLConverter()
let markdown = try converter.convertToString(input: htmlURL)
```

### Article only, with math (macdoc#346)

```swift
let result = try HTMLConverter().convertArticle(input: htmlURL)
result.markdown         // article body; formulas as $…$ / $$…$$
result.unconvertedMath  // formulas kept as source, with index, heading and reason
```

- The body is the first of `article`, `main`, `[role=main]` that has text; among several of one
  kind, the one with the most text. `nav`, `footer`, `aside` and their ARIA roles are dropped,
  except `doc-*` notes (also inside a plain `footer`) and a quotation's `footer`. No publisher-specific selectors.
- A page with none of the three throws `HTMLArticleError.articleNotFound`; it never falls back to
  the whole page.
- Formulas come from a TeX annotation, `script[type^="math/tex"]`, `\(…\)` / `\[…\]` / `$$…$$` /
  `\begin{equation}`-like text, a `math/mml` script, `data-latex` or `data-mathml`, or the closed
  list of MathML elements in `MathMLConverter`. Anything else keeps its source in a code span and is
  reported, as is a formula inside `code`.
- Text between single `$` signs is **not** read as math, because it may be an amount of money. On a
  page that uses them as delimiters the formulas stay escaped text and are **not** reported.
- Page-supplied TeX is kept as the page wrote it, commands such as `\input` included. Read it before
  compiling output from a page you do not trust.
- Inline content between two blocks is one paragraph. Tables inside a `figure` are output as tables,
  with the table's `caption` before them.
- Known limits: an `article` that is only a teaser card wins over the `main` that holds the text, and
  a menu inside the article's `header` stays unless it is marked as `nav`.
- Display math becomes its own paragraph; in headings, lists, tables and emphasis it is `$…$`.
- `<sup>` / `<sub>` are kept as raw HTML, so `10<sup>-3</sup>` does not become `10-3`.
- `convert(input:output:options:)` is unchanged.

## Design notes

The parser necessarily builds an HTML DOM through SwiftSoup, but Markdown output is emitted in document order and streamed through `StreamingOutput`. The converter does not build an intermediate Markdown tree.
