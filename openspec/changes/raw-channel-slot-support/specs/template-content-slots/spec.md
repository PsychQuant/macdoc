## ADDED Requirements

### Requirement: Raw-channel slot designation by paraId

When a document's `word/document.xml` rides the raw channel (no DSL upgrade), slot designation by paragraph id SHALL still succeed as long as the designated `w14:paraId` is carried by exactly one `<w:p>` element inside the carried part's XML, determined by structure-aware scanning (element nesting and attribute positions, never bare token search — `w14:paraId` also legitimately appears on `<w:tr>` elements and inside text content). The exported script SHALL represent each such slot as a `// @slot-raw <name> <paraId>` directive with the paragraph's concatenated `<w:t>` text as its default value. The designation SHALL fail loudly in each of these cases (closed list): (a) the paraId is absent from both the DSL log and the raw part — the error naming both lookup domains; (b) the paraId is carried by more than one `<w:p>` element — the error naming the count, no first-match guessing; (c) the paraId occurs in the raw part but not on any `<w:p>` element (e.g. only on a `<w:tr>`, or only inside text content) — the error naming the actual carrier.

#### Scenario: slot on a table-bearing official form

- **GIVEN** a document containing at least one table, whose coverage report shows the main part on the raw channel with a DSL ratio of zero
- **WHEN** the operator designates a slot with a paraId present exactly once in the document part
- **THEN** the export succeeds and the script contains a `// @slot-raw` directive carrying the paragraph's current text as the default

#### Scenario: unknown paraId names both lookup domains

- **WHEN** the operator designates a slot whose paraId exists neither as a body-paragraph op in the DSL log nor inside the raw document part
- **THEN** the export refuses with a slot-designation failure whose reason names both the DSL log and the raw part as searched domains

#### Scenario: duplicate paraId refuses

- **GIVEN** a raw document part in which two `<w:p>` elements carry the designated paraId
- **WHEN** the operator designates a slot with that paraId
- **THEN** the export refuses with a slot-designation failure naming the duplicate occurrence count

#### Scenario: paraId on a non-paragraph element refuses

- **GIVEN** a raw document part in which the designated paraId appears only on a `<w:tr>` element (Word writes `w14:paraId` on table rows too)
- **WHEN** the operator designates a slot with that paraId
- **THEN** the export refuses with a slot-designation failure naming the actual carrier instead of corrupting the table

#### Scenario: paraId occurring only inside text content refuses

- **GIVEN** a raw document part where the literal string `w14:paraId="X"` appears only inside a `<w:t>` text node
- **WHEN** the operator designates a slot with paraId X
- **THEN** the export refuses (absence case) — text content is never a designation anchor

### Requirement: Raw-channel slot substitution preserves everything outside the designated paragraph

A raw slot SHALL locate its designated `<w:p>` by the same structure-aware scan used for designation, including paragraphs nested in `<w:txbxContent>` and self-closing paragraphs. It SHALL retain the paragraph properties and rebuild the remaining children using the formatting rules below. Text SHALL be XML-escaped. The executor SHALL reject characters forbidden by XML 1.0, unknown slot names, missing or duplicate target paragraphs, and malformed XML after substitution. Every byte outside the designated paragraphs and every other part SHALL remain identical to the unslotted rebuild. A value equal to its exported default SHALL leave the carried XML untouched.

For changed values, select the longest run containing at least one character other than whitespace or `_`. Compare total text length and keep the first on ties. If none qualify, use the longest run, falling back to the paragraph mark when no run exists. A plain run can supply the main formatting even when another run has explicit properties.

When all runs contain only whitespace or underscores, preserve the previous single-run behavior. In a paragraph with visible text, the default output is one run. For an underlined placeholder, select the longest nonempty whitespace-only run with a direct `w:rPr/w:u` whose `w:val` is not `none`. Ignore historical properties inside `w:rPrChange`. If such a run exists, each non-leading sequence of at least three U+0020 spaces SHALL form its own run using that placeholder's properties. This includes trailing spaces. All other text retains the main formatting. Every generated `w:t` SHALL have `xml:space="preserve"`.

#### Scenario: a partially filled line preserves only its remaining blank

- **GIVEN** a plain label and a longer run of underlined spaces
- **WHEN** the value is `手機：0912   電子郵件：x`
- **THEN** the two text runs remain plain and only the three middle spaces carry the placeholder formatting
- **AND** leading spaces, one or two intervening spaces, and a template without underlined blanks do not trigger a split

#### Scenario: all-default execution stays byte-equal

- **GIVEN** a raw-channel-slotted script executed with every slot at its default value
- **WHEN** the output is verified against the reference document
- **THEN** every XML part is byte-identical to the reference

#### Scenario: substituted value changes only the designated paragraph

- **GIVEN** a raw-channel-slotted script executed with a new value for one slot
- **WHEN** the designated paragraph's fragment is excised from both the reference part and the output part
- **THEN** the two remainders are byte-identical and the output carries the new value inside the designated paragraph

##### Example: two-run paragraph collapses to the dominant run

- **GIVEN** a designated paragraph containing run A ("申請修正第", plain) and run B ("2", underlined), where run A's text is longer
- **WHEN** the slot executes with the value "3"
- **THEN** the paragraph carries a single run with run A's run properties and the text "3", the paragraph properties are unchanged, and all sibling paragraphs are byte-identical

#### Scenario: substitution on a paragraph containing a nested text-box paragraph

- **GIVEN** a designated `<w:p>` that contains a `<w:txbxContent>` with its own inner `<w:p>`
- **WHEN** the slot executes with a new value
- **THEN** the surgery replaces the entire designated paragraph (depth-aware close matching, not first `</w:p>`), the output part parses as well-formed XML, and sibling content is byte-identical

### Requirement: Changed slot values occupy one line

For raw, operation-level and DSL slots, the importer SHALL reject a changed value containing LF, CR or a horizontal tab. The error SHALL identify the slot and the resulting document SHALL NOT be published. Untouched defaults from the updated exporter remain replayable. An older DSL-only script with a tab or line break in a default has no original text to compare, so it requires a fresh export from the source document. The exporter SHALL preserve enough of the original text to distinguish an unchanged default containing such characters from a changed value.

#### Scenario: changed text contains a tab or newline

- **GIVEN** a slot named `applicant` whose default is a plain name
- **WHEN** a replacement contains a tab, LF, CR or CRLF
- **THEN** rendering fails, reports `applicant` and leaves the output path unchanged
- **AND** the corresponding value separated by ordinary spaces succeeds

#### Scenario: compatibility alternatives in a designated paragraph

- **GIVEN** a paragraph with multiple `mc:Choice` alternatives and a fallback
- **WHEN** the CLI reports the inline content lost by replacing the paragraph
- **THEN** it estimates counts from the first choice only, whether the wrapper is inside a run or encloses runs
- **AND** it counts tabs, symbols, breaks and objects by their elements, without counting a compatibility wrapper itself as a picture
