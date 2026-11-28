## MODIFIED Requirements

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
