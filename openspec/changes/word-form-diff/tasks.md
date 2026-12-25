## 1. Library (ooxml-swift)

- [x] 1.1 Cells are compared by grid position, tables that do not line up are reported once, and author properties are compared: `FormComparison` and `TableGrid.continuations` (pairing by table order and grid position, or not at all; what both copies have is the form). Verify: `MacdocIssue333FormComparisonTests`.
- [ ] 1.2 Release ooxml-swift with `FormComparison`. Needs the maintainer's go-ahead.

## 2. Command line

- [ ] 2.1 Raise the ooxml-swift requirement in Package.swift and add `word form diff` (library compares, command prints; a difference is not a failure). Output is tab-separated and the command is read-only. Verify: `WordFormCommandTests` cover identical copies, one line per category, sanitized values, an unreadable input and unchanged input bytes.
- [ ] 2.2 Regenerate cli-spec.yaml; describe the command in the swiftify skill's step on making a template and in the macdoc skill. Verify: `swift test --filter CLISpec` on macOS.
