## 1. Library (pdf-to-latex-swift, macOS)

- [ ] 1.1 Numbered formulas are matched by number (the unit is an equation number). Verify: tests on generated PDFs with a missing, an extra and a reordered number.
- [ ] 1.2 Nothing undecided is reported as passed (a number that occurs twice is undecided; three outcomes per number). Verify: tests with a repeated number, a different font and a PDF without a text layer.
- [ ] 1.3 Pairs are written side by side (the image is a full-width strip). Verify: a test that both numbers' lines lie inside the image's strips.
- [ ] 1.4 Release pdf-to-latex-swift. Needs the maintainer's go-ahead.

## 2. Command line

- [ ] 2.1 Add `--formulas` to `pdf compare`; existing compare output is unchanged (exit code follows the existing compare). Verify: CLI tests with and without the flag.
- [ ] 2.2 Regenerate cli-spec.yaml and update the macdoc skill. Verify: `swift test --filter CLISpec` on macOS.
