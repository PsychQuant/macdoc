## MODIFIED Requirements

### Requirement: macdoc docx subcommand exposes four operations

The `macdoc docx` top-level subcommand SHALL be registered as the 6th subcommand on `MacDocCLI` and SHALL declare exactly five inner subcommands: the four manifest operations `apply`, `plan`, `verify`, `diff`, and `validate`. The `Docx` subcommand file SHALL be `Sources/MacDocCLI/MacDoc+Docx.swift` and SHALL delegate all business logic to `DocxWorkflowLib`; the file SHALL NOT contain manifest decoding, anchor resolution, Edit construction, or verification logic directly. `validate` SHALL be in `Sources/MacDocCLI/MacDoc+Docx+Validate.swift` and delegate to `DocxSchema`.

Inner subcommand surfaces SHALL be:

- `macdoc docx apply <manifest.json> --in <baseline.docx> --out <output.docx>` — runs the full executor + verify chain.
- `macdoc docx plan <manifest.json> --in <baseline.docx>` — resolves anchors and prints planned Edit sequence; no `output` write.
- `macdoc docx verify --in <baseline.docx> --out <output.docx> --manifest <manifest.json>` — runs only the verify chain against two existing documents (skip apply).
- `macdoc docx diff <a.docx> <b.docx>` — prints structural differences between two documents using foundation diff machinery.
- `macdoc docx validate <in.docx> [--schemas <dir>] [--original <docx>]` — checks against the WordprocessingML schema; writes nothing.

#### Scenario: macdoc docx --help lists five inner subcommands

- **WHEN** `macdoc docx --help` is run
- **THEN** stdout MUST list exactly the five subcommand names `apply`, `plan`, `verify`, `diff`, `validate` (in any documented order)

#### Scenario: apply with valid manifest writes output and exits 0

- **GIVEN** a baseline.docx, a valid manifest.json with at least one runtime-functional step, and a writable output.docx path
- **WHEN** `macdoc docx apply manifest.json --in baseline.docx --out output.docx` is invoked
- **THEN** output.docx MUST be written, MUST be a valid OOXML container, AND the CLI exit code MUST be 0

#### Scenario: plan does not write output

- **GIVEN** a manifest with steps that would mutate the baseline
- **WHEN** `macdoc docx plan manifest.json --in baseline.docx` is invoked
- **THEN** no file MUST be written to the working directory
- **AND** stdout MUST contain a representation of the planned Edit sequence (one line per resolved step)

#### Scenario: validate claims no more than it checked

- **WHEN** `macdoc docx validate` finds no violation
- **THEN** the exit code is 0 and stdout says that following the schema does not mean Word opens the file
- **AND** text taken from the file adds no line of its own to the output
- **AND** the exit code is not 0 when there is a violation, when a part could not be checked to the end, when a missed part is named, or when without `--original` no part could be checked
