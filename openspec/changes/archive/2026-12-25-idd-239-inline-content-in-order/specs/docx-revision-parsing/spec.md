## ADDED Requirements

### Requirement: Inline content is readable in source order with a revision view

ooxml-swift SHALL provide `Paragraph.inlineFragments(showing:)`, a read-only list of a paragraph's inline content in source order. Each fragment SHALL carry its content (text, line/page/column break, tab, symbol, formula, picture, note reference, field code, or an uninterpreted element by name), the formatting of its run, the hyperlinks, fields, content controls and ruby elements around it, and the tracked changes around it, outermost first.

`RevisionView` SHALL select the content: `.accepted` leaves out deleted and moved-away content, `.original` leaves out inserted and moved-in content, and `.all` lists everything. `[BodyChild].blocks(showing:)` SHALL join a paragraph whose mark is not part of the view with the next paragraph, whose properties apply to both.

Reading the list SHALL NOT change the model or the bytes written by `DocxWriter`.

#### Scenario: Deletion nested in an insertion

- **WHEN** a paragraph is `<w:ins w:author="A"><w:r><w:t>Alpha </w:t></w:r><w:del w:author="B"><w:r><w:delText>beta </w:delText></w:r></w:del><w:r><w:t>gamma.</w:t></w:r></w:ins>`
- **THEN** the text of the fragments is `Alpha gamma.` for `.accepted`, empty for `.original`, and `Alpha beta gamma.` for `.all`

#### Scenario: Break between two texts of one run

- **WHEN** a run is `<w:t>a</w:t><w:br/><w:t>bc</w:t>`
- **THEN** the fragments are the text `a`, a line break and the text `bc`

#### Scenario: Deleted paragraph mark

- **WHEN** the mark of a paragraph is deleted and another paragraph follows
- **THEN** `blocks(showing: .accepted)` lists one block with the content of both paragraphs, and `blocks(showing: .original)` lists two

### Requirement: Word to Markdown and Word to HTML show the text with all revisions accepted

`macdoc convert --to md` and `macdoc convert --to html` for a .docx SHALL write the content of the `.accepted` view, in source order. Deleted and moved-away text SHALL NOT appear; inserted and moved-in text SHALL appear whatever else the tracked change contains.

#### Scenario: Four paragraphs with tracked changes

- **GIVEN** a document with the paragraphs: an insertion and a deletion by A; an insertion by A with a deletion by B inside; a deleted paragraph; and a sentence with the word `not ` deleted
- **WHEN** it is converted to Markdown or HTML
- **THEN** the output has the paragraphs `Base text. Inserted by A. End.`, `Alpha gamma.` and `Four conditions were ambiguous.`, and nothing else

#### Scenario: Line breaks and tabs

- **WHEN** a run is `<w:t>one</w:t><w:br/><w:t>two</w:t><w:tab/><w:t>three</w:t>`
- **THEN** Markdown has a hard line break and HTML has `<br />` between `one` and `two`, and both have a space between `two` and `three`
- **AND** the break is a space in a Markdown heading or table cell
