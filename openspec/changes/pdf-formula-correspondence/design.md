## Context

`pdf ocr` transcribes whole pages, so the pipeline has no bounding box for a formula. Both PDFs do have a text layer in the usual case, and a printed equation number is ordinary text there even when the formula around it is not readable. On 2026-12-25 the maintainer confirmed the scope: check only count, numbering and position, and output images side by side.

## Goals / Non-Goals

**Goals:** every statement in the report can be decided without a threshold; nothing undecided is reported as passed.

**Non-Goals:** see the proposal.

## Decisions

### The unit is an equation number

A candidate is a text line, as PDFKit's line selection gives it, whose last token is a number in parentheses: `(3)`, `(2.14)`, `(A.1)`, `(5a)`. Dot leaders before the parentheses and full-width characters are accepted. Not counted are a number with a part of four digits or more, since a line of prose often ends with a year (`(2020a)`), and one that starts with 0, since table cells often end with a standard error (`(0.12)`); this gives up the formulas of a chapter 0. The same rule runs on both PDFs. Reading the numbers from the transcription's TeX instead was rejected: the check would then compare the transcription with itself.

### A number that occurs twice is undecided

A sentence can end a line with "(3)". Choosing between two candidates would need a guess about layout, so a number with more than one candidate in either PDF is reported as 無法判定, with the pages of all its candidates.

### Three outcomes per number

- In the original only: 缺少. In the reproduction only: 多出.
- Exactly one candidate in each: 待人工確認, with both pages and an image.
- Otherwise: 無法判定.

Numbers whose order differs between the two PDFs are listed as well. The reproduction's page breaks may differ, so a different page number alone is not a finding.

### The image is a full-width strip

Each side is the page's full width, from the nearest other numbered line above to the nearest below, or to the page's edge. A numbered line that shares no horizontal extent with this one is in another column and does not count. Finding the formula's own outline would again be a guess, and stopping at the next text line would cut a fraction or a matrix, whose rows are lines of their own. A strip that is too tall still shows the formula. A row of the formula itself that ends like a number, as in `… (2)`, does cut it: nothing on the page tells it from a neighbouring formula.

### Exit code follows the existing compare

`pdf compare` exits with 0 when the comparison ran, whatever it found, and `--formulas` keeps that. Callers read the JSON report.

## Risks / Trade-offs

- [Formulas without a number, or with one the rule does not recognise, such as a number on the left, are not covered] → the report says so in every run.
- [A scanned original has no text layer] → reported as 無法判定 for the whole document, not as "0 formulas". When only some pages have none, the report lists them as not checked and says that a formula reported as extra (or missing) may be on them.
