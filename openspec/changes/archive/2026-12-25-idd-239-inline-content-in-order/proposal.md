## Problem

Converting a .docx with tracked changes loses text (#239). An insertion by one author that holds a deletion by another is missing from the Markdown output. Word to HTML also loses formulas, simple fields, inline content controls, line breaks and tabs (#367), and Word to Markdown joins the words around a line break (PsychQuant/word-to-md-swift#6).

## Root Cause

The typed model of ooxml-swift stores inline content by kind. A `w:ins` with anything but plain runs inside stays raw XML, and a run joins all its `w:t` into one string. A converter that reads `runs` and `hyperlinks` misses the first and cannot place the breaks of the second.

## Proposed Solution

- ooxml-swift lists inline content in source order, with formatting, containers and tracked changes (PsychQuant/ooxml-swift#290). The raw XML is kept and written as before.
- Word to Markdown and Word to HTML read that list and write the text with all revisions accepted.
- Word to HTML writes formulas as MathML. A formula it cannot convert leaves a visible marker with its text.

## Non-Goals

- Choosing the original or marked-up text on the command line, and stating in the output that revisions were pending: this waits for PsychQuant/che-word-mcp#282.
- Tracked insertion and deletion of table rows.
- Block-level content controls in Word to HTML, which are still skipped.

## Impact

- Affected specs: `docx-revision-parsing` (added requirements)
- Affected code: packages/word-to-html-swift; ooxml-swift and word-to-md-swift in their own repositories
