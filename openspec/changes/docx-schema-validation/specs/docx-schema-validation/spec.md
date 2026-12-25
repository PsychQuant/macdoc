## ADDED Requirements

### Requirement: WordprocessingML parts are checked against caller-supplied schemas

`SchemaCheck` SHALL validate every XML part whose root element is in the Transitional WordprocessingML namespace against the schemas in a directory the caller names. It SHALL list the other XML parts as unchecked, and name as missed those without which the document cannot be said to follow the schema: the main part, a part in the Strict namespace, and a part the original has in the Transitional one. The schemas SHALL NOT be part of the repository. A directory without a schema for that namespace, or with more than one file for any namespace, SHALL be refused.

#### Scenario: Swapped paragraph properties are reported

- **WHEN** a part holds `w:pPr` with `w:jc` before `w:pStyle`
- **THEN** the report has one violation with the part's name, the path of `w:pStyle` and the kind `unexpectedElement`

#### Scenario: A Strict document is not called valid

- **WHEN** the main part is in the Strict namespace
- **THEN** it is listed as unchecked and as missed, and no part is listed as checked

#### Scenario: A part that has lost its namespace

- **WHEN** a part is in the Transitional namespace in the original and in none in the new file
- **THEN** it is listed as missed

### Requirement: Extension content does not cause violations

Before validating, the check SHALL resolve markup compatibility: it drops elements and attributes in namespaces that `mc:Ignorable` names, keeps the content of `mc:ProcessContent` elements, and replaces each `mc:AlternateContent` with the first `mc:Choice` whose required namespaces the schemas define, or else with `mc:Fallback`. Elements and attributes in Microsoft's Office extension namespaces SHALL be dropped whether or not they are declared ignorable.

#### Scenario: Paragraph ids

- **WHEN** a paragraph has `w14:paraId` and the part does not declare `w14` ignorable
- **THEN** no violation is reported for it

#### Scenario: The branch a reader would take is the one checked

- **WHEN** a `mc:Choice` requires a namespace the schemas do not define and the `mc:Fallback` holds a misplaced element
- **THEN** the violation in the fallback is reported and the part is listed as having a skipped choice

### Requirement: Only what the original does not have is reported

With an original, the check SHALL validate only the parts whose bytes differ from it, and SHALL report only violations it does not have, comparing by element path without positions and by kind. It SHALL count the others. A violation already in the original SHALL NOT keep a later one in the same part from being reported.

#### Scenario: A mistake the original has

- **GIVEN** an original with one swapped `w:pPr`
- **WHEN** a paragraph that follows the schema is inserted before it
- **THEN** no violation is reported and one known violation is counted

#### Scenario: A new mistake behind an old one

- **GIVEN** an original whose body holds an element that does not belong there
- **WHEN** a paragraph with a swapped `w:pPr` is added after it
- **THEN** the swapped `w:pPr` is reported

#### Scenario: A missing element beside an old mistake

- **GIVEN** an original where one child of an element is misplaced and no required child is missing
- **WHEN** a required child of that element is removed
- **THEN** the missing child is reported

#### Scenario: A change out of reach

- **WHEN** an element that is misplaced in both files differs in its attributes or content
- **THEN** the part is listed as incompletely checked
