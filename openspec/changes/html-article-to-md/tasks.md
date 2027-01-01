## 1. Library

- [x] 1.1 Only the article is converted: `ArticleExtractor` and `HTMLConverter.convertArticle` (the article is found by generic rules, and not finding it is an error). Verify: `HTMLArticleTests` cover the kept and removed elements, the candidate order and the error.
- [x] 1.2 Math becomes TeX: the `MathMLToTeX` module (the converter is its own module; page-supplied TeX first, then a closed element list; display math is a paragraph of its own). Verify: `MathMLConverterTests` and `TeXSourceTests`.
- [x] 1.3 Unconverted math is kept and reported through `ArticleConversion.unconvertedMath`; superscripts and subscripts are always kept. Verify: `HTMLArticleTests`.
- [x] 1.4 Existing output is unchanged (math is converted in article mode only). Verify: the 11 existing `HTMLConverterTests` pass unmodified, and `testPlainConvertLeavesMathUntouched` passes.
- [x] 1.5 Inline content between blocks is one paragraph, in article mode only; a table inside a figure and its caption are output. Verify: `testInlineNodesBetweenBlocksAreOneParagraph`, `testWhitespaceBetweenInlineNodes`, `testBlocksFlattenedIntoOneLineStayApart` and `testTableInAFigure`.

## 2. Command line (after PsychQuant/macdoc#305 merges, which edits the same files)

- [ ] 2.1 (written; the tests have not run on macOS yet) Add `--article` to `convert`, refused outside HTML to Markdown and on `--to tokens`; print the report to stderr. Verify: `ConvertFlagTests` cover the article-only output, the error with no output file, one stderr line for an unsupported formula, and the refusal for a .docx input and for `--to docx`; `TokenCountCommandTests` covers `--to tokens`, and `MarkdownPDFRouteTests` the list of refused options.
- [ ] 2.2 (written; the check has not run on macOS yet) Regenerate cli-spec.yaml and update the overlay, CONVERSIONS.md, the convert entry-point rule and the macdoc skill. Verify: `swift test --filter CLISpec` on macOS.
- [ ] 2.3 Convert one open-access article and check that it has no menu or footer and that its formulas are readable. The article is not committed.
- [ ] 2.4 When the pending changes to `md-to-pdf-conversion` are archived, add `article` after `html-extensions` to the refused options in its requirement "Convert route for Markdown to PDF".
