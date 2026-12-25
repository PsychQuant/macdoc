## Context

`pdf ocr` transcribes whole pages, so the pipeline has no bounding box for a formula. Both PDFs do have a text layer in the usual case, and a printed equation number is ordinary text there even when the formula around it is not readable. On 2026-12-25 the maintainer confirmed the scope: check only count, numbering and position, and output images side by side.

## Goals / Non-Goals

**Goals:** every statement in the report can be decided without a threshold; nothing undecided is reported as passed.

**Non-Goals:** see the proposal.

## Decisions

### The unit is an equation number

A candidate is a text line, as PDFKit's line selection gives it, whose last token is a number in parentheses: `(3)`, `(2.14)`, `(A.1)`, `(5a)`. The same rule runs on both PDFs. Reading the numbers from the transcription's TeX instead was rejected: the check would then compare the transcription with itself.

### A number that occurs twice is undecided

A sentence can end a line with "(3)". Choosing between two candidates would need a guess about layout, so a number with more than one candidate in either PDF is reported as 無法判定, with the pages of all its candidates.

### Three outcomes per number

- In the original only: 缺少. In the reproduction only: 多出.
- Exactly one candidate in each: 待人工確認, with both pages and an image.
- Otherwise: 無法判定.

Numbers whose order differs between the two PDFs are listed as well. The reproduction's page breaks may differ, so a different page number alone is not a finding.

### The image is a full-width strip

Each side is the page's full width, from the bottom of the previous text line that does not overlap the candidate line to the top of the next. Finding the formula's own outline would again be a guess. A strip that is too tall still shows the formula.

### Exit code follows the existing compare

`pdf compare` exits with 0 when the comparison ran, whatever it found, and `--formulas` keeps that. Callers read the JSON report.

## Risks / Trade-offs

- [Unnumbered formulas are not covered] → the report says so in every run.
- [A scanned original has no text layer] → reported as 無法判定 for the whole document, not as "0 formulas".
