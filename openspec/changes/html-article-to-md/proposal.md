## Why

Scholarly articles are often available as HTML, whose headings, paragraphs and tables convert to Markdown more reliably than a PDF's. Today's `convert --to md` cannot be used as full text: it outputs the site's menus and footers along with the article, and it reduces a formula to its characters, so a fraction `a/b` becomes `ab` and `10<sup>-3</sup>` becomes `10-3` (PsychQuant/macdoc#346).

## What Changes

- New library call `HTMLConverter.convertArticle` in html-to-md-swift: article body only, math as TeX, and a list of the formulas it could not convert.
- New module `MathMLToTeX` in the same package: page-supplied TeX and a closed list of MathML elements to single-line TeX.
- New flag `macdoc convert --to md --article file.html`. Without it, output is unchanged byte for byte.

## Non-Goals

- Comparing the Markdown with a PDF or with OCR text (points 3 and 4 of #346). The maintainer moved them to PsychQuant/macdoc#366 on 2026-12-25.
- Publisher-specific selectors, fetching pages, and rewriting the input.
- Math in the plain route. #346 requires that route's output to stay as it is.
- Equation numbers (`mlabeledtr`) and content MathML: kept as source and reported.

## Capabilities

### New Capabilities

- `html-article-conversion`: article-only HTML to Markdown conversion with math as TeX

### Modified Capabilities

(none here) The list of refused options in `md-to-pdf-conversion` gets `article` once that spec's pending changes are archived (task 2.4).

## Impact

- Affected specs: `html-article-conversion` (new)
- Affected code:
  - New: packages/html-to-md-swift/Sources/HTMLToMD/ArticleExtractor.swift, packages/html-to-md-swift/Sources/HTMLToMD/ArticleMath.swift, packages/html-to-md-swift/Sources/MathMLToTeX/MathMLConverter.swift, packages/html-to-md-swift/Sources/MathMLToTeX/TeXSource.swift, packages/html-to-md-swift/Sources/MathMLToTeX/TeXSymbols.swift
  - Modified: packages/html-to-md-swift/Package.swift, packages/html-to-md-swift/Sources/HTMLToMD/HTMLConverter.swift, Sources/MacDocCLI/MacDoc+Convert.swift, Sources/CLISpec/MacDocCLIMetadata.swift, cli-spec.yaml, CONVERSIONS.md, plugins/macdoc/skills/macdoc/SKILL.md
  - Removed: (none)
- Dependencies: none added.
