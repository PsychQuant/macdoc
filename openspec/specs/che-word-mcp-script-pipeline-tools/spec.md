# che-word-mcp-script-pipeline-tools Specification

## Purpose

The script-pipeline MCP tools of che-word-mcp (export_script / get_script_coverage / execute_script): MCP-surface parity with the macdoc word-reverse CLI, guaranteed structurally by riding the same ooxml-swift transcoder entry points and guarded by a two-layer parity test suite.

## Requirements

### Requirement: Script export rides the CLI's code path

che-word-mcp SHALL provide an `export_script` tool that converts a docx to a full-fidelity `.mdocx.swift` rebuild script by calling the same ooxml-swift transcoder entry points the macdoc CLI uses (ReverseExtractor, ScriptExporter) — the MCP layer SHALL NOT reimplement any transcode logic. The tool SHALL accept optional slot designations (array of {name, para_id}); strict-mode designation failures SHALL surface as MCP tool errors carrying the underlying transcode error description. The script SHALL be written to the caller-supplied output path; on this default path the response carries a summary (DSL-channel parts, form-gap emptiness, slot count, output path), never the script text inline. The default path does not read an oplog sidecar, even when one exists next to the source.

The tool SHALL accept an optional boolean `paragraphs_only` (default false), the MCP face of the CLI's `macdoc word reverse --paragraphs-only`. When it is true, the script SHALL come from the same ooxml-swift entry point the CLI uses for that flag (`ReverseExtractor.paragraphsOnly`) and SHALL carry only the top-level paragraphs of the document body, in document order: each paragraph's plain text and its `pStyle` style id. A paragraph that has a `w14:paraId` keeps it; a paragraph without one gets the synthesized id `p<N>`, where N counts every top-level paragraph from 1 (other body blocks do not consume a number). Both kinds of id are valid slot targets, and a slot designation failure is an MCP error, as on the default path.

Nothing else of the document SHALL be carried. Tables, content controls, body-level bookmark markers and any other body-level block are left out, and so are run and paragraph formatting, section properties, and every other part: headers, footers, style definitions, numbering, notes, comments and media. A rebuild from this script has no byte-equal guarantee. The response SHALL carry `paragraphs_only: true`, `byte_equal: false`, `omitted_body_blocks`, `slot_count` and `output_path`. `omitted_body_blocks` lists the kind of each left-out body-level block in document order, one entry per block, each one of `table`, `contentControl`, `bookmarkMarker` or `rawBlockElement`; it does not report formatting, section properties or other parts. The response SHALL NOT carry the DSL-channel or form-gap fields, which are not measured on this path, nor the script text.

When an oplog sidecar exists next to the source, `paragraphs_only: true` SHALL be refused with an MCP error; this differs on purpose from the CLI, which exports the sidecar's log instead and ignores the flag. A `paragraphs_only` value that is present but not a boolean SHALL be an MCP error; an explicit null counts as absent. In every one of these failures no script file is written.

Known limitations of `paragraphs_only` (these describe defects in ooxml-swift 3.22.0, not required behavior; remove each one when it is fixed):

- When the body has a content control, a bookmark marker or another non-table block at its top level, paragraphs after it can carry the text and `w14:paraId` of a later paragraph, while the style id stays the one of the paragraph that belongs there (PsychQuant/ooxml-swift#242). Every such block before a paragraph adds to the shift, so several paragraphs can be missing and several repeated, and the order of the texts can change. At the end of the body some paragraphs lose their own `w14:paraId` and get a synthesized `p<N>`, against the rule above. A slot can point at the wrong paragraph, and a slot that names a lost id is refused. The export itself reports no error or warning. One bookmark that spans whole paragraphs is enough: with the body `bookmarkStart`, ONE, TWO, `bookmarkEnd`, THREE, FOUR, FIVE and the ids `00000001` to `00000005`, the script holds `00000002` TWO, `00000003` THREE, `00000005` FIVE, `p4` FOUR, `p5` FIVE. With two content controls before A, B, C, D, E and no ids, it holds C, D, E, D, E. Bookmarks inside a paragraph, a block after the last paragraph, and bodies whose only other blocks are tables are not affected.
- A paragraph's text is taken only from the `w:t` elements of its direct runs. Tabs, line breaks, and text inside hyperlinks, inline content controls or tracked insertions are missing from the script, and the response does not report them.

The tool SHALL accept an optional boolean `from_oplog`, the MCP face of the CLI's `macdoc word reverse --from-oplog`. When it is true, the tool SHALL NOT run ReverseExtractor on the current docx bytes; it SHALL load the operation log from the oplog sidecar next to the source (`<docx>.oplog.jsonl`, or the legacy `<stem>.oplog.jsonl`) through the same ooxml-swift sidecar loader the CLI uses, and pass that log and any slot designations to ScriptExporter. The script then reflects the recorded edit history rather than a rebuild of the current bytes. On this path the response SHALL carry `from_oplog`, the number of recorded operations it exported (`op_count`), the slot count and the output path, and SHALL NOT carry the DSL-channel or form-gap fields, which describe ReverseExtractor's classification. As on the default path, the script text SHALL NOT appear in the response.

`from_oplog` is a strict, explicit opt-in. When no sidecar exists, the tool SHALL return an MCP error naming the canonical sidecar path and SHALL NOT fall back to the reverse-extracted script; this differs on purpose from the CLI's default with no flag, which prefers a sidecar when one exists and otherwise reverse-extracts. When the sidecar exists but cannot be read or decoded (for example a line that is not valid JSON), the failure SHALL surface as an MCP error. `from_oplog: true` together with `paragraphs_only: true` SHALL be refused with an MCP error, because the paragraphs-only path refuses when a sidecar exists while this path requires one. A `from_oplog` value that is present but not a boolean SHALL be an MCP error; an explicit null counts as absent. In every one of these failures no script file is written.

#### Scenario: Export is byte-identical to the CLI

- **GIVEN** a real Word docx with no oplog sidecar next to it, and identical inputs (same source, same slot designations)
- **WHEN** `export_script` runs and the macdoc CLI word-reverse runs on the same source
- **THEN** the two produced `.mdocx.swift` files are byte-identical

#### Scenario: Strict slot failure surfaces as a tool error

- **WHEN** `export_script` is called with a slot naming a paragraph id that does not exist in the document
- **THEN** the tool returns an MCP error whose message contains the transcoder's slot-designation failure reason, and no script file is written

#### Scenario: Export from the oplog sidecar

- **GIVEN** a docx with an oplog sidecar that recorded the operations that built it
- **WHEN** `export_script` is called with `from_oplog: true`
- **THEN** the script is written from the recorded operations, the response carries `from_oplog: true`, `op_count` equal to the number of recorded operations, `slot_count` and `output_path`
- **AND** the response carries neither the DSL-channel nor the form-gap field
- **AND** slot designations given in the same call are applied as on the full-fidelity path

#### Scenario: Missing sidecar is an error, not a fallback

- **GIVEN** a docx with no oplog sidecar next to it
- **WHEN** `export_script` is called with `from_oplog: true`
- **THEN** the tool returns an MCP error naming the canonical sidecar path
- **AND** no script file is written, including no reverse-extracted script

#### Scenario: Unreadable sidecar is an error

- **GIVEN** a docx whose oplog sidecar exists but has a line that is not valid JSON
- **WHEN** `export_script` is called with `from_oplog: true`
- **THEN** the tool returns an MCP error
- **AND** no script file is written

#### Scenario: from_oplog and paragraphs_only are mutually exclusive

- **WHEN** `export_script` is called with both `from_oplog: true` and `paragraphs_only: true`
- **THEN** the tool returns an MCP error and no script file is written

#### Scenario: Paragraphs-only export states what it left out

- **GIVEN** a docx with a table between its paragraphs, no `w14:paraId`, and no oplog sidecar next to it
- **WHEN** `export_script` is called with `paragraphs_only: true`
- **THEN** the script holds each top-level paragraph's text and style id under the ids `p1`, `p2`, `p3` and so on, the table does not consume a number, and neither the table's text nor any raw-channel part is in the script
- **AND** the response carries `paragraphs_only: true`, `byte_equal: false`, `omitted_body_blocks` equal to `["table"]`, `slot_count` and `output_path`
- **AND** the response carries neither the DSL-channel nor the form-gap field

#### Scenario: Paragraphs-only rebuild keeps the paragraphs, not the bytes

- **GIVEN** a script exported with `paragraphs_only: true` from that docx
- **WHEN** `execute_script` rebuilds a docx from it
- **THEN** the rebuilt paragraphs have the source's texts and style ids in the source's order
- **AND** `execute_script` with byte-equal verification against the source reports `verified: false` and writes no file

#### Scenario: Paragraphs-only slots can name a synthesized id

- **GIVEN** a docx whose paragraphs have no `w14:paraId`
- **WHEN** `export_script` is called with `paragraphs_only: true` and a slot naming `p1`
- **THEN** the slot becomes a parameter of the script, and a new value given at the call site appears in the rebuilt first paragraph
- **AND** a slot naming an id that no paragraph has is an MCP error, and no script file is written

#### Scenario: Paragraphs-only is refused next to an oplog sidecar

- **GIVEN** a docx with an oplog sidecar next to it
- **WHEN** `export_script` is called with `paragraphs_only: true`
- **THEN** the tool returns an MCP error that mentions the sidecar, and no script file is written

#### Scenario: Mistyped paragraphs_only is an error

- **WHEN** `export_script` is called with `paragraphs_only` set to a string
- **THEN** the tool returns an MCP error naming `paragraphs_only`, and no script file is written
- **AND** a call with `paragraphs_only: null` takes the default full-fidelity path


<!-- @trace
source: che-word-mcp-script-pipeline-parity
updated: 2026-07-16
code:
  - mcp/che-word-mcp/Sources/CheWordMCP/ScriptPipelineTools.swift
  - mcp/che-word-mcp/Sources/CheWordMCP/Server.swift
  - mcp/che-word-mcp/Tests/CheWordMCPTests/ScriptPipelineParityTests.swift
-->

<!-- @trace
source: idd-237
updated: 2026-12-11
code:
  - mcp/che-word-mcp/Sources/CheWordMCP/ScriptPipelineTools.swift
  - mcp/che-word-mcp/Sources/CheWordMCP/Server.swift
  - mcp/che-word-mcp/Tests/CheWordMCPTests/Issue169ExportScriptFromOplogTests.swift
-->

<!-- @trace
source: idd-349
updated: 2026-12-25
code:
  - mcp/che-word-mcp/Sources/CheWordMCP/ScriptPipelineTools.swift
  - mcp/che-word-mcp/Tests/CheWordMCPTests/Issue227ScriptCoverageReasonsTests.swift
-->

---
### Requirement: Coverage report matches the CLI numbers

che-word-mcp SHALL provide a `get_script_coverage` tool returning the dual-track coverage of a docx: one row per XML part (part path, channel `dsl` or `raw`, byte count, DSL ratio in [0,1]) plus the aggregate ratio, computed by the same coverage APIs as the CLI coverage report.

#### Scenario: JPA template coverage parity

- **GIVEN** the real JPA template (env-gated fixture)
- **WHEN** `get_script_coverage` runs on it
- **THEN** word/document.xml reports channel `dsl` with ratio 1.0 and the aggregate matches the CLI-reported aggregate for the same file


<!-- @trace
source: che-word-mcp-script-pipeline-parity
updated: 2026-07-16
code:
  - mcp/che-word-mcp/Sources/CheWordMCP/ScriptPipelineTools.swift
  - mcp/che-word-mcp/Sources/CheWordMCP/Server.swift
  - mcp/che-word-mcp/Tests/CheWordMCPTests/ScriptPipelineParityTests.swift
-->

---
### Requirement: Script execution rebuilds with verifiable byte equality

che-word-mcp SHALL provide an `execute_script` tool that rebuilds a docx from a `.mdocx.swift` script by calling the shared transcode execution entry point defined in `ooxml-script-transcode`. The tool SHALL NOT reimplement the orchestration — parsing, replay, package writing, and part comparison all belong to that shared entry point, which is the same code the `macdoc word render` CLI command calls.

When the caller passes a reference docx path, the tool SHALL verify Stage-B byte equality of the rebuilt XML part set against the reference and return the verdict; on a false verdict the response SHALL name the broken parts. When the caller passes no reference, the response SHALL omit the verdict fields rather than report an empty broken-parts list. Script parse failures SHALL surface as MCP tool errors with the transcoder's location-bearing reason.

The MCP tool name `execute_script` and the CLI command name `macdoc word render` designate the same operation on two faces. The names differ because the MCP tool name is an established part of a published tool schema; the CLI name is the one already fixed by `mdocx-grammar`.

#### Scenario: Rebuild verifies byte-equal against the reference

- **GIVEN** a script exported from a reference docx with no content substitution
- **WHEN** `execute_script` runs with verification against that reference
- **THEN** the rebuilt docx is written and the response reports verified true with no broken parts

#### Scenario: Slot substitution through the MCP surface

- **GIVEN** a slotted script whose call-site argument was replaced with new text
- **WHEN** `execute_script` runs
- **THEN** the rebuilt docx carries the new text at the designated position and every non-slot XML part remains byte-equal to the reference

#### Scenario: Response shape is unchanged by the move to the shared entry point

- **GIVEN** any inputs accepted by `execute_script` before the orchestration was promoted to the shared transcode module
- **WHEN** `execute_script` runs on those inputs
- **THEN** the response carries the same fields and values as before the promotion
- **AND** the verdict fields remain absent when no reference is supplied

#### Scenario: CLI and MCP faces agree on the same script

- **GIVEN** one rebuild script and one reference document
- **WHEN** `execute_script` runs and `macdoc word render` runs on the same script with the same reference
- **THEN** both report the same verification verdict and the same set of differing parts


<!-- @trace
source: script-pipeline-surface
updated: 2026-08-19
code:
  - .agents/skills/spectra-analyze/SKILL.md
  - .agents/skills/spectra-commit/SKILL.md
  - .agents/skills/spectra-propose/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
  - .agents/skills/spectra-ask/SKILL.md
  - .agents/skills/spectra-debug/SKILL.md
  - .agents/skills/spectra-drift/SKILL.md
  - mcp/che-keynote-mcp/
  - .agents/skills/spectra-audit/SKILL.md
  - .agents/skills/spectra-discuss/SKILL.md
  - .codex/hooks.json
  - .agents/skills/spectra-verify/SKILL.md
  - .agents/skills/spectra-archive/SKILL.md
  - .agents/skills/umbrella-open/SKILL.md
  - .agents/skills/spectra-ingest/SKILL.md
-->

---
### Requirement: Two-layer parity guard

The test suite SHALL guard MCP/CLI parity at two layers. Layer 1 (ungated, CI-runnable): an in-process test SHALL run export → execute through the MCP handler functions on a synthetic authoring-built docx and assert Stage-B byte equality of the rebuilt part set. Layer 2 (gated): when both the real-template fixture gate and a macdoc CLI binary are available, a test SHALL run the same source through the MCP handlers and the CLI and assert the exported scripts and rebuilt part sets are byte-identical; without either gate it SHALL skip loudly naming the missing gate.

#### Scenario: Ungated parity always runs

- **WHEN** the suite runs with no environment gates set
- **THEN** the Layer-1 parity test executes (not skipped) and passes only if the rebuilt part set is byte-equal to its reference

#### Scenario: Gated cross-check skips loudly

- **WHEN** the Layer-2 test runs without the macdoc binary path configured
- **THEN** it reports a skip naming the missing gate rather than passing or failing silently

<!-- @trace
source: che-word-mcp-script-pipeline-parity
updated: 2026-07-16
code:
  - mcp/che-word-mcp/Sources/CheWordMCP/ScriptPipelineTools.swift
  - mcp/che-word-mcp/Sources/CheWordMCP/Server.swift
  - mcp/che-word-mcp/Tests/CheWordMCPTests/ScriptPipelineParityTests.swift
-->