## Purpose

Convert the article of an HTML page, without the site around it, to Markdown whose formulas are readable TeX, and say what could not be converted.

## ADDED Requirements

### Requirement: Only the article is converted

Article conversion SHALL output the contents of one element: from the first of `article`, `main` and `[role=main]` that has an element with text, the element with the most text. Before choosing, it SHALL remove `nav`, `footer` and `aside` elements and elements with the role `navigation`, `contentinfo` or `complementary`, except an `aside` or `footer` whose role begins with `doc-` and a `footer` inside a `blockquote`. Elements with a `doc-` role inside a removed element SHALL stay, unless navigation holds them or the role is that of a link (`doc-noteref`, `doc-backlink`, `doc-biblioref`, `doc-glossref`), an index (`doc-toc`, `doc-index`, `doc-pagelist`) or a page mark (`doc-pagebreak`, `doc-pageheader`, `doc-pagefooter`). When no such element has text, it SHALL fail and SHALL NOT output the page.

#### Scenario: Site furniture is left out

- **WHEN** a page with a site header, a menu, an `article` and a site footer is converted
- **THEN** the output holds the article's headings and paragraphs and none of the other text

#### Scenario: No article

- **WHEN** `macdoc convert --to md --article page.html --output out.md` runs on a page without `article`, `main` or `[role=main]`
- **THEN** the exit code is not 0, stderr says in Traditional Chinese that no article was found, and out.md does not exist

### Requirement: Inline content between blocks is one paragraph

Consecutive text, formulas and inline elements between two block elements, or between a block element and the edge of their container, SHALL be one paragraph, with white space collapsed as in HTML: a run of it is one space, and there is none at the start or end of the paragraph. White space just inside a bold, italic, link or similar element SHALL be written outside its markers. `figure`, `figcaption`, `caption`, `dl`, `dt`, `dd` and `details` SHALL count as blocks, so that a table inside a figure is output as a table; a table's `caption` SHALL be a paragraph before the table. Where there is no room for a block (a list item or a table cell), the blocks SHALL be joined with a space between them.

#### Scenario: Explanation after a display formula

- **WHEN** a container holds text, a display formula in an element of its own, and more text with inline formulas and emphasis
- **THEN** the output has three paragraphs: the text before, the formula, and all of the text after it

##### Example: blocks and inline content

| Source, inside `article` | Output paragraphs |
| --- | --- |
| `<div>Let <div>\[y\]</div> where \(a\) is the <i>slope</i>.</div>` | `Let`, `$$y$$`, `where $a$ is the _slope_.` |
| `<p>x<i> y</i>.</p>` | `x _y_.` |
| `<td><p>0.05</p><p>0.06</p></td>` | the cell `0.05 0.06` |

#### Scenario: Table in a figure

- **WHEN** a `figure` holds a table with a `caption`, and a `figcaption`
- **THEN** the output has the caption, the table with its rows and columns, and the `figcaption`, in document order

### Requirement: Math becomes TeX

Article conversion SHALL write each formula as `$…$`, or as `$$…$$` in a paragraph of its own when the page marks it as display math. Display math in a heading, list item, table cell or inline markup SHALL be written as `$…$`. The source SHALL be, in this order, a TeX annotation, a `math/tex` script, `data-latex` or `\(…\)`, `\[…\]`, `$$…$$` or `\begin{equation}`-like text, and otherwise the MathML elements `mi mn mo mtext mspace mrow mpadded mstyle semantics mfrac msqrt mroot msup msub msubsup munder mover munderover mfenced mtable mtr mtd`. MathML that MathJax 2 moved into a `math/mml` script SHALL be read from there, and MathML in `data-mathml` from that attribute. Page-supplied TeX with unbalanced braces, a bare `$` or further formula delimiters SHALL NOT be used, and an `equation`, `align` or `gather` environment around it SHALL be replaced by a form that is valid inside `$$`. A `\label` SHALL be dropped, and the formula SHALL NOT end with a lone backslash. A `<` in a formula SHALL be followed by a space when a letter, `/`, `!` or `?` comes next, so that Markdown readers do not take it for a tag. A `$` in ordinary text SHALL be escaped, so text between single `$` signs is neither converted nor reported. A rendered copy that KaTeX or MathJax 2 placed next to a formula's source, and an image whose alternative text is that source and which shares its container with nothing but the formula, SHALL NOT be output.

#### Scenario: MathML

- **WHEN** an article contains the MathML of a over b
- **THEN** the output contains the TeX for it

##### Example: conversions

| Source | Output |
| --- | --- |
| `<math><mfrac><mi>a</mi><mi>b</mi></mfrac></math>` | `$\frac{a}{b}$` |
| `<math display="block"><msup><mi>x</mi><mn>2</mn></msup></math>` | `$$x^{2}$$` |
| `<script type="math/tex">x_1</script>` | `$x_1$` |
| `<math>` with the annotation `\hat{x}` | `$\hat{x}$` |
| `\[x=1.\ \label{a}\]` in the text | `$$x=1.$$` |
| `\begin{align}a&amp;=b\ \end{align}` in the text | `$$\begin{aligned}a&=b\end{aligned}$$` |
| `<math><mi>a</mi><mo>&lt;</mo><mi>b</mi></math>` | `$a< b$` |
| `<math><mi>Reaction Time</mi></math>` | `$\mathrm{Reaction\ Time}$` |

### Requirement: Unconverted math is kept and reported

A formula with an element, attribute or character outside the supported list, with only a rendered copy in the page, or inside `code` or `pre`, SHALL stay in the output as its source, and SHALL be reported with its number among the article's formulas, the nearest preceding heading and the reason. The source SHALL be an inline code span, or plain text where the formula is already inside code; it SHALL NOT be raw HTML. The CLI SHALL write one stderr line per such formula and still exit with 0.

#### Scenario: Unsupported element

- **WHEN** the second formula of an article, under the heading Methods, contains `menclose`
- **THEN** the output holds that formula's MathML in a code span, and stderr has one line naming formula 2, Methods and `menclose`

#### Scenario: Formula inside code

- **WHEN** a `code` element holds the MathML of a over b
- **THEN** the code span holds that MathML, not its TeX, and the formula is reported

### Requirement: Existing output is unchanged

Without `--article`, `macdoc convert --to md` on an HTML file SHALL output the same bytes as before this change. `--article` SHALL be refused on every other route. Markdown to PDF and `--to tokens`, which name all the options they refuse in one message, SHALL name `--article` there, after `--html-extensions`.

#### Scenario: Another route

- **WHEN** `macdoc convert --to md --article file.docx` runs
- **THEN** the exit code is not 0 and stderr names `--article`
