## Purpose

Show which numbered formulas of a PDF are present in its re-typeset version and put each pair side by side for a person to check, without claiming that any pair is equal.

## ADDED Requirements

### Requirement: Numbered formulas are matched by number

`macdoc pdf compare --formulas` SHALL collect, from the text layer of each PDF, the lines whose last token is an equation number in parentheses, not counting numbers with a part of four digits or more, numbers with a leading 0, or numbers with a decimal point that come right after another number, and match the two PDFs by that number. It SHALL report a number found only in the original as missing and one found only in the reproduction as extra, each with its page. It SHALL report how many lines were left out because their number follows another number.

#### Scenario: Numbers that are not equation numbers

- **WHEN** a line ends with a year, a standard error or a standard deviation in parentheses
- **THEN** it is not collected as a formula

##### Example: last tokens of a line

| Line | Collected as |
| --- | --- |
| `y = a + b (3)` | 3 |
| `y = a + b (2.14)` | 2.14 |
| `as shown by others (2020)` | not collected |
| `Group A 0.31 (0.12)` | not collected |
| `Group A 3.42 (1.05)` | not collected, and counted as left out |

#### Scenario: A formula is missing

- **GIVEN** an original page with formulas (1) and (2) and a reproduction with only (1)
- **WHEN** the comparison runs
- **THEN** the report has one missing entry, for (2), with its page in the original

### Requirement: Count and order are reported

The report SHALL give the number of collected lines in each PDF. Among the numbers with exactly one candidate line in each PDF, it SHALL list as out of order every number that another such number precedes in one PDF and follows in the other. A different page number alone SHALL NOT be reported.

#### Scenario: Two formulas change places

- **GIVEN** an original with formulas (1), (2), (3) in this order and a reproduction with (2), (1), (3)
- **WHEN** the comparison runs
- **THEN** the report gives 3 lines for each PDF and lists (1) and (2), but not (3), as out of order

#### Scenario: A formula appears twice in the reproduction

- **GIVEN** an original with (1) and (2) and a reproduction with (1), (2) and (2)
- **WHEN** the comparison runs
- **THEN** the report gives 2 lines for the original and 3 for the reproduction, and (2) is undecidable

### Requirement: Nothing undecided is reported as passed

A number with exactly one candidate line in each PDF SHALL be reported as awaiting human confirmation. A number with more than one candidate line in either PDF SHALL be reported as undecidable with the pages of its candidates. A PDF without a text layer SHALL make the whole check undecidable, and pages without one in an otherwise readable PDF SHALL be listed as not checked. The report SHALL state that formulas without a recognised number were not checked, and SHALL NOT state that any formula is equal or passed.

#### Scenario: Same content in another font

- **WHEN** formula (1) is in both PDFs, set in different fonts
- **THEN** it is reported as awaiting human confirmation, not as an error

#### Scenario: A number also ends a sentence

- **WHEN** the original has formula (3) and another line ending with "(3)"
- **THEN** (3) is reported as undecidable with both pages

### Requirement: Pairs are written side by side

When an output directory is given, the command SHALL write one image per pair awaiting confirmation, showing the full-width strip between the neighbouring numbered lines from the original on the left and from the reproduction on the right.

#### Scenario: One pair

- **WHEN** formula (1) is matched and `--output` is given
- **THEN** the directory has one image for (1), and the JSON report names it

### Requirement: Existing compare output is unchanged

Without `--formulas`, `macdoc pdf compare` SHALL behave as before. With it, the exit code SHALL be 0 whenever the comparison ran.

#### Scenario: Missing formula

- **WHEN** a formula is missing from the reproduction
- **THEN** the exit code is 0 and the report lists it
