# e2e-conversion-routes Specification

## Purpose

E2E test coverage for all 15 convert routes, flag combinations, and error handling via compiled binary invocation.

## Requirements

### Requirement: Text-output route coverage

The E2E test suite SHALL test every conversion route that produces text output to stdout. Each test SHALL verify exit code 0 and that stdout contains expected content substrings.

#### Scenario: docx to md

- **WHEN** `macdoc convert --to md <fixture.docx>` is run
- **THEN** exit code is 0 and stdout contains the document text in markdown format

#### Scenario: docx to html

- **WHEN** `macdoc convert --to html <fixture.docx>` is run
- **THEN** exit code is 0 and stdout contains HTML markup

#### Scenario: html to md

- **WHEN** `macdoc convert --to md <fixture.html>` is run
- **THEN** exit code is 0 and stdout contains markdown text

#### Scenario: md to html

- **WHEN** `macdoc convert --to html <fixture.md>` is run
- **THEN** exit code is 0 and stdout contains HTML markup

#### Scenario: srt to html

- **WHEN** `macdoc convert --to html <fixture.srt>` is run
- **THEN** exit code is 0 and stdout contains HTML with speaker detection spans

#### Scenario: bib to html

- **WHEN** `macdoc convert --to html <fixture.bib>` is run
- **THEN** exit code is 0 and stdout contains APA-formatted HTML references

#### Scenario: bib to md

- **WHEN** `macdoc convert --to md <fixture.bib>` is run
- **THEN** exit code is 0 and stdout contains APA-formatted markdown references

#### Scenario: bib to json

- **WHEN** `macdoc convert --to json <fixture.bib>` is run
- **THEN** exit code is 0 and stdout contains valid JSON

#### Scenario: pdf to md

- **WHEN** `macdoc convert --to md <fixture.pdf>` is run
- **THEN** exit code is 0 (content verification is lenient due to PDFKit variability)


<!-- @trace
source: add-e2e-tests
updated: 2026-03-21
code:
  - Tests/MacDocCLITests/ConvertRouteTests.swift
  - Tests/MacDocCLITests/FixtureManager.swift
-->

---
### Requirement: Binary-output route coverage

The E2E test suite SHALL test conversion routes that produce binary output (.docx or .pdf) by verifying the output file exists and is non-empty. For the Markdown to PDF route the test SHALL also verify that the output begins with the bytes %PDF.

#### Scenario: html to docx

- **WHEN** `macdoc convert --to docx <fixture.html> --output <temp.docx>` is run
- **THEN** exit code is 0 and the output file exists with size > 0

#### Scenario: md to docx

- **WHEN** `macdoc convert --to docx <fixture.md> --output <temp.docx>` is run
- **THEN** exit code is 0 and the output file exists with size > 0

#### Scenario: pdf to docx

- **WHEN** `macdoc convert --to docx <fixture.pdf> --output <temp.docx>` is run
- **THEN** exit code is 0 and the output file exists with size > 0

#### Scenario: tex to docx

- **WHEN** `macdoc convert --to docx <fixture.tex> --output <temp.docx>` is run
- **THEN** exit code is 0 and the output file exists with size > 0

#### Scenario: md to pdf

- **WHEN** `macdoc convert --to pdf <fixture.md> --output <temp.pdf>` is run
- **THEN** exit code is 0 and the output file exists with size > 0 and begins with the bytes %PDF

##### Example: shared Markdown fixture to PDF

- **GIVEN** the Markdown fixture the suite already uses for the md to docx scenario, and a temporary output path ending in .pdf
- **WHEN** the convert command runs with the target pdf, that fixture and that output path
- **THEN** the exit code is 0, the output file's size is greater than 0, and its first four bytes are %PDF


<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - Tests/MacDocCLITests/ConvertRouteTests.swift
  - Tests/MacDocCLITests/ErrorHandlingTests.swift
  - Tests/MacDocCLITests/FixtureManager.swift
-->

---
### Requirement: Flag combination coverage

The E2E test suite SHALL test key flag combinations on applicable routes.

#### Scenario: --full flag on html output

- **WHEN** `macdoc convert --to html <fixture.md> --full` is run
- **THEN** stdout contains `<!DOCTYPE html>` and `<html`

#### Scenario: --css flag on srt to html

- **WHEN** `macdoc convert --to html <fixture.srt> --css dark` is run
- **THEN** stdout contains CSS rules for dark theme

#### Scenario: --frontmatter flag on docx to md

- **WHEN** `macdoc convert --to md <fixture.docx> --frontmatter` is run
- **THEN** stdout starts with `---` YAML frontmatter block

#### Scenario: --output flag writes to file

- **WHEN** `macdoc convert --to md <fixture.docx> --output <temp.md>` is run
- **THEN** the output file exists and contains the markdown content


<!-- @trace
source: add-e2e-tests
updated: 2026-03-21
code:
  - Tests/MacDocCLITests/ConvertFlagTests.swift
  - Tests/MacDocCLITests/FixtureManager.swift
-->

---
### Requirement: Error handling coverage

The E2E test suite SHALL test error cases and verify non-zero exit codes with appropriate error messages. The pair used for the unsupported-route case SHALL be one that no route handles; Markdown to PDF is a route and SHALL NOT be used for it.

#### Scenario: Missing input file

- **WHEN** `macdoc convert --to md /nonexistent/file.docx` is run
- **THEN** exit code is non-zero and stderr contains error text

#### Scenario: Unsupported format pair

- **WHEN** `macdoc convert --to md <fixture.srt>` is run (unsupported route)
- **THEN** exit code is non-zero and stderr contains error text

##### Example: subtitle fixture to Markdown

- **GIVEN** the SRT fixture the suite already uses for the srt to html scenario
- **WHEN** the convert command runs with the target md and that fixture
- **THEN** the exit code is not 0 and stderr contains 不支援從 .srt 轉換到 md

<!-- @trace
source: idd-305-md-to-pdf-paged-layout
updated: 2026-11-29
code:
  - Tests/MacDocCLITests/ConvertRouteTests.swift
  - Tests/MacDocCLITests/ErrorHandlingTests.swift
  - Tests/MacDocCLITests/FixtureManager.swift
-->
