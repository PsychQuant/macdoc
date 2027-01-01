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

Executing a raw-channel-slotted script SHALL apply each substitution as run-level surgery on the carried XML: the designated `<w:p>` element — located with the same structure-aware scanning as designation, including paragraphs nested inside `<w:txbxContent>` and self-closing forms — keeps its paragraph properties, and its remaining children are replaced by a single run carrying the dominant text run's run properties and one text element with the substituted value (XML-escaped; values containing characters forbidden by XML 1.0 SHALL be refused, not written), except where the requirement "Raw-channel slot formatting favors visible text and keeps remaining blanks" is in effect. Every byte of the carried part outside the designated paragraphs, and every other part, SHALL remain identical to the unslotted rebuild, and the substituted part SHALL remain well-formed XML — the execution SHALL verify well-formedness after surgery and fail loudly rather than write a corrupt part. Execution SHALL apply the designation guards again at import time (unknown slot name bound in the directive, paraId no longer locatable, or carried by more than one `<w:p>` SHALL fail loudly, never silently skip). When a provided slot value equals the exported default, the execution SHALL leave the carried part untouched for that slot (identity shortcut), so an all-default execution reproduces the reference byte-equal and the existing byte-equal verification applies unchanged.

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

### Requirement: Reverse warns about inline content a slot value cannot carry

When `word reverse --slot` designates a paragraph that holds inline content other than text, the CLI SHALL write one warning line per such slot to stderr, naming the slot, the paragraph id, and the kind and count of that content (tabs, symbols, breaks, pictures or objects). The script SHALL still be produced. The counts are advisory: of each `mc:AlternateContent` they SHALL cover only the first alternative that holds an element, the fallback included when every choice is empty, and the compatibility wrapper itself SHALL NOT be counted as a picture.

#### Scenario: designated paragraph holds a tab

- **GIVEN** a paragraph whose runs hold text and one `w:tab`
- **WHEN** the operator designates a slot on that paragraph
- **THEN** stderr carries one warning that names the slot and reports one tab, and the script is written

#### Scenario: compatibility alternatives are not added up

- **GIVEN** a paragraph with an `mc:AlternateContent` that holds several `mc:Choice` elements and a fallback, either inside a run or around whole runs
- **WHEN** the CLI counts the inline content of the paragraph
- **THEN** only the first alternative that holds an element contributes, and its tabs, symbols, breaks and objects are counted by element

##### Example: what one wrapper inside a run contributes

| First choice | Fallback | Counted |
| ------------ | -------- | ------- |
| `w:drawing` | `w:pict`, `w:tab` | 1 object |
| `w:t` | `w:drawing` | nothing |
| `w16se:symEx` | `w:t` | 1 symbol |
| empty | `w:pict` | 1 object |
| a nested wrapper whose first choice holds `w:drawing` | `w:pict` | 1 object |

### Requirement: Raw-channel slot formatting favors visible text and keeps remaining blanks

For a changed raw-channel value, the executor SHALL take the main formatting from the longest run that contains at least one character other than whitespace or `_`, comparing total text length and keeping the first on ties. If no run qualifies, it SHALL use the longest run, falling back to the paragraph mark when no run exists.

**Status: pending, not in effect.** The rules live in ooxml-swift (PsychQuant/ooxml-swift#305, for PsychQuant/macdoc#343) and are in no release yet: neither 3.21.0, which this repository pins, nor 3.22.0 has them. Until tasks 9.1 to 9.4 are done, every changed value becomes a single run with the formatting of the longest run, blank or not.

When all runs contain only whitespace or underscores, the output SHALL stay a single run. Otherwise the placeholder run is the longest nonempty whitespace-only run with a direct `w:rPr/w:u` whose `w:val` is not `none`; historical properties inside `w:rPrChange` do not count. If a placeholder run exists, each non-leading sequence of at least three U+0020 spaces in the value, trailing spaces included, SHALL form its own run with the placeholder run's properties, and all other text SHALL keep the main formatting. Every generated `w:t` SHALL have `xml:space="preserve"`.

#### Scenario: a partially filled line preserves only its remaining blank

- **GIVEN** a plain label and a longer run of underlined spaces
- **WHEN** the value is `甲欄：12   乙欄：x`
- **THEN** the two text runs remain plain and only the three middle spaces carry the placeholder formatting
- **AND** leading spaces, one or two intervening spaces, and a template without underlined blanks do not trigger a split

### Requirement: Changed slot values occupy one line

For raw, operation-level and DSL slots, the importer SHALL reject a changed value containing LF, CR or a horizontal tab. The error SHALL identify the slot and the resulting document SHALL NOT be published.

**Status: pending, not in effect.** The check lives in ooxml-swift (PsychQuant/ooxml-swift#306, for PsychQuant/macdoc#325) and is in no release yet: neither 3.21.0, which this repository pins, nor 3.22.0 has it. Until tasks 9.1 to 9.4 are done, `word render` writes these characters into `w:t` as they are and reports success.

Unchanged defaults SHALL remain replayable: the exporter SHALL represent a paragraph whose own text contains such a character in a form that keeps the original text, so that an unchanged default can be told apart from a changed value. A DSL-only script exported by an older version, with a tab or line break in a default, keeps no original text to compare and needs a fresh export from the source document.

#### Scenario: changed text contains a tab or newline

- **GIVEN** a slot named `title` whose default is one line of plain text
- **WHEN** a replacement contains a tab, LF, CR or CRLF
- **THEN** rendering fails, reports `title` and leaves the output path unchanged
- **AND** the corresponding value separated by ordinary spaces succeeds
