## MODIFIED Requirements

### Requirement: Image handling

An image destination SHALL be resolved against the directory of the Markdown file, or against the current directory of the process when the Markdown text is converted without a file; absolute paths and file URLs SHALL be accepted. The scheme of the destination decides, whatever its letter case: http and https are network destinations, and file is a file URL with or without the two slashes. The path of a file URL is percent-decoded; like any other path it is relative to the directory of the Markdown file unless it starts with a slash. A path SHALL be tried as written first and percent-decoded only when no file has that name. An empty destination, or a file URL with nothing after the scheme and the slashes that belong to it, names no file: it SHALL be treated as an image that is not found, with an empty path. A readable local image SHALL become an attachment whose size in points is its pixel size times 72 divided by its resolution (72 when the file states none), for the image turned upright as its orientation states, scaled down proportionally, never up, until it fits both the width and the height left for its line. An image whose file states an orientation (EXIF orientation 2 to 8) SHALL be shown upright; the PDF SHALL store its pixels as the file does. The width left for a line is the content width less the indent of the list item or block quote the image is in; inside a table cell it is the width of the cell without its padding and borders. The height left is the content height; inside a table cell it is the content height without the padding and the borders of the cell, and in the last row without the margin below the table. When the image is not alone in its paragraph, shares its line with the marker of a list item, or is in a table cell, the height that text takes below its baseline is subtracted too. A table row whose text and image together are taller than a page is reported as a page overflow. Scaling changes the size at which the image is placed, not its pixels: the PDF SHALL store the image with the pixel size of the file, whatever display the converting machine has, unless the caller sets `maximumImagePPI`. With that limit, an image with more pixels per inch at the size it is placed SHALL be scaled down to the limit, as a JPEG when every pixel is opaque and without loss otherwise; an image within the limit SHALL be stored as without one. An image whose header states more than `maximumImagePixels` pixels (134,217,728 by default) SHALL be treated as unreadable and SHALL NOT be decoded. A file SHALL be read and decoded once per document, however often and by whichever of its names (a symbolic or hard link, another letter case on a disk that ignores it) it is referred to. An image whose destination has the scheme http or https SHALL NOT be fetched. A destination with the scheme data, whatever its letter case, holds the image itself: after the scheme a media type, which can be missing, then the word base64 when the data is base64, a comma, and the data. The data SHALL be percent-decoded (a percent sign with two hexadecimal digits after it stands for one byte, any other percent sign for itself) and then, when the last part before the comma is base64 in any letter case, read as base64: the alphabet of RFC 4648 with its padding, and nothing else. The resulting bytes SHALL be decoded as the bytes of an image file are, with the media type as the hint that the extension of a file name is: a raster image among them SHALL be embedded with the size, the orientation, the scaling and the limits (`maximumImagePixels`, `maximumImagePPI`) of the same bytes in a file. A destination with the scheme data that a document holds more than once SHALL be decoded once. No file is read for such an image, so it SHALL be embedded whatever `imageScope` is. When the destination has no comma, when its data is not base64 although it says so, or when the bytes are not a raster image within the limit of pixels, the image is unreadable. In the text laid out and in the warning only the start of the destination up to its first semicolon or comma, at most 64 characters, SHALL stand for an unreadable one; its data SHALL appear in neither. A destination that leads, through any symbolic links, to something other than a regular file (a directory, a device, a named pipe) SHALL be treated as unreadable and SHALL NOT be opened. A file that is replaced while it is being loaded SHALL NOT make the conversion wait: what is opened is checked again, and read through the same file descriptor. By default a destination can name any local file. When the caller sets `imageScope` to the source directory, an image file outside the directory of the Markdown file, once symbolic links are followed, SHALL NOT be opened, and SHALL be recorded as outside the directory whether the file exists or not. Only raster images are embedded: a file, or the data of a destination, that the system cannot decode as a raster image, which includes SVG and PDF, is unreadable as an image. When an image is not embedded — network destination, file outside the allowed directory, file not found, or file or data unreadable as an image — its alternative text SHALL be laid out in its place (when the alternative text is empty: the destination, or the start of a destination with the scheme data) and one warning SHALL be recorded. None of these cases SHALL fail the conversion.

#### Scenario: Local image

- **WHEN** a Markdown file refers to a local image
- **THEN** the image is embedded, scaled down only when it is larger than the content area

##### Example: wide and small images

| Image file beside the Markdown file | Attachment size with the default page setup | Warnings |
| --- | --- | --- |
| wide.png, 2000 × 1000 pixels, no stated resolution | 451.2756 × 225.6378 pt within 0.01 | none |
| small.png, 100 × 50 pixels, no stated resolution | 100 × 50 pt | none |
| tall.png, 500 × 2000 pixels, no stated resolution | 174.4725 × 697.8898 pt within 0.01 | none |

#### Scenario: Image that is not embedded

- **WHEN** an image is a network destination, is missing, or cannot be read
- **THEN** its alternative text takes its place and a warning is recorded

##### Example: three images that are replaced by text

| Destination | Alternative text | Text laid out | Warning |
| --- | --- | --- | --- |
| https://example.com/a.png | 示意圖 | 示意圖 | network image not fetched, carrying the URL |
| missing.png, which does not exist | empty | missing.png | image not found, carrying the resolved path |
| broken.png, a file holding the text not an image | 壞圖 | 壞圖 | image unreadable, carrying the resolved path |

##### Example: image written into the destination

As base64 the letter A 100000 times is 75000 bytes of zeros, which are no image. The third destination has no comma.

| Destination, followed by the letter A 100000 times | Alternative text | Text laid out | Warning |
| --- | --- | --- | --- |
| data:image/png;base64, | empty | data:image/png | image unreadable, carrying data:image/png |
| DATA:image/png;base64, | 圖表 | 圖表 | image unreadable, carrying DATA:image/png |
| data: | empty | the first 64 characters of the destination | image unreadable, carrying the same 64 characters |

##### Example: named pipe as an image

- **GIVEN** a directory holding pipe.png, a named pipe with no writer, and folder.png, a directory, beside a Markdown source
- **WHEN** a source holding only the image pipe.png with the alternative text 管線 is styled, and a source holding only the image folder.png with the alternative text 資料夾
- **THEN** each call returns without opening the destination, lays out the alternative text, embeds no attachment, and records exactly one image-unreadable warning carrying the resolved path

#### Scenario: Raster image written into the destination

- **WHEN** a destination with the scheme data holds a raster image, as base64 or as percent-encoded bytes
- **THEN** the image is embedded as the same bytes in a file are, and data that is no such image is replaced by text, with a warning that carries the start of the destination and not the data

##### Example: bitmap written into the destination

- **GIVEN** the bytes of a PNG file of 100 × 50 pixels with no stated resolution, and their base64, which starts with the letter i

| Destination of an image with the alternative text 圖 | Result |
| --- | --- |
| data:image/png;base64, followed by the base64 | one attachment of 100 × 50 pt, no warning; neither the alternative text nor any part of the destination is laid out |
| DATA:image/png;BASE64, followed by the base64 | the same |
| data:;base64, followed by the base64 | the same |
| the first destination, given in angle brackets by a reference definition | the same |
| data:image/png;base64, followed by the base64 with its first letter written %69 | the same |
| data:image/png, followed by every byte of the file written as a percent sign and two hexadecimal digits | the same |

The PDF of the first row holds an image object of 100 × 50 pixels, and its conversion records no warning.

##### Example: data that is no bitmap

- **GIVEN** the base64 of a PNG file of 100 × 50 pixels, and an SVG drawing of one rectangle

| Destination | Start of the destination |
| --- | --- |
| data:image/svg+xml, followed by every byte of the drawing written as a percent sign and two hexadecimal digits | data:image/svg+xml |
| data:image/svg+xml;base64, followed by the base64 of the drawing | data:image/svg+xml |
| data:text/plain;base64, followed by the base64 of the text not an image | data:text/plain |
| data:image/png;base64, followed by the base64 of the PNG with an exclamation mark put into its middle | data:image/png |
| data:image/png;base64, followed by the first 41 characters of the base64 of the PNG | data:image/png |
| data:image/png;base64 followed, without a comma, by the first 40 characters of the base64 of the PNG | data:image/png |
| data:image/png;base64, with nothing after the comma | data:image/png |

In every row no attachment is embedded and exactly one image-unreadable warning is recorded, carrying the start of the destination. With the alternative text 圖表 the text laid out is 圖表; with an empty alternative text it is the start of the destination.

##### Example: limits and orientation of a bitmap in the destination

| PNG file whose base64 follows data:image/png;base64, | Setting | Result |
| --- | --- | --- |
| 100 × 50 pixels | `maximumImagePixels` 5000 | embedded, no warning |
| 100 × 50 pixels | `maximumImagePixels` 4999 | no attachment, one image-unreadable warning carrying data:image/png |
| the same file with a header that states 20000 × 20000 pixels, alternative text 大圖 | the defaults | the text 大圖, no attachment, one image-unreadable warning carrying data:image/png |
| 2000 × 1000 pixels, opaque | `maximumImagePPI` 150 | an image object of 940 × 470 pixels in the PDF, JPEG, no warning |
| 2000 × 1000 pixels, opaque | no `maximumImagePPI` | an image object of 2000 × 1000 pixels in the PDF, no JPEG, no warning |
| 80 × 40 pixels, stating the orientation 6 | the defaults | an attachment of 40 × 80 pt, no warning |

##### Example: one destination repeated

- **GIVEN** two PNG files of 2000 × 1000 pixels, one grey and one darker, and a source of three paragraphs: two images that take their destination, data:image/png;base64, followed by the base64 of the first file, from one reference definition, and an image whose destination holds the second file in the same way
- **WHEN** the source is styled without `maximumImagePPI` and with 150, and the first two paragraphs with the definition are converted with the defaults
- **THEN** each styling records no warning and gives three attachments, of which the first two share one image and the third has another; the first PDF page holds one image object

#### Scenario: Pixels of an embedded image

- **WHEN** a local image larger than the content area is embedded
- **THEN** the PDF stores it with the pixel size of the file

##### Example: wide image keeps its pixels

- **GIVEN** wide.png, 2000 × 1000 pixels with no stated resolution, beside a Markdown source that holds only that image
- **WHEN** it is converted with the default theme and page setup
- **THEN** the resources of the first PDF page hold exactly one image object, 2000 pixels wide and 1000 pixels high

#### Scenario: Image as tall as the content area

- **WHEN** an image is scaled down to the content height
- **THEN** it takes a page of its own and the text continues on the page after it

##### Example: portrait image as tall as the page

- **GIVEN** portrait.png, 1170 × 2532 pixels with no stated resolution, beside a Markdown source made of the paragraph 前言, the image, and the five paragraphs 段落1 to 段落5
- **WHEN** it is converted with the default theme and page setup, and the text of every page is extracted with PDFKit and stripped of whitespace
- **THEN** no warning is recorded, the PDF has 3 pages, the first page contains 前言, and the last page contains 段落1 to 段落5

#### Scenario: Image inside an indented block

- **WHEN** a wide image is inside a list item, a block quote or a table cell
- **THEN** it is scaled to the width left for its line and no ink passes the right edge of the content area

##### Example: wide image inside a list item, a block quote and a table cell

| Source holding wide.png (2000 × 1000 pixels) | After layout with the default page setup |
| --- | --- |
| a list item 項目 with the image as its second paragraph | the image ends at x = 523.28 within 0.51 pt |
| a block quote holding only the image | the image ends at x = 523.28 within 0.51 pt |
| a two-column table whose first header cell holds the image | the image ends at x = 293.14 within 1 pt, the inside of the first cell |

The image is one color. In every row its pixels are on page 0, over the width and height of the attachment within 1 pt, no ink is beyond x = 523.78, and no page overflows.

#### Scenario: Destination forms

- **WHEN** a destination is percent-encoded, empty, or a file URL
- **THEN** it resolves as the requirement states

##### Example: literal and percent-encoded file names

| Files beside the source | Destination | Result |
| --- | --- | --- |
| a file named a%20b.png, 10 pixels wide | a%20b.png | embedded, 10 pt wide, no warning |
| a file named c d.png, 20 pixels wide | c%20d.png | embedded, 20 pt wide, no warning |
| neither e%20f.png nor e f.png | e%20f.png | image not found, carrying the resolved path that ends in e f.png |

##### Example: empty destination and file URL without slashes

| Destination | Result |
| --- | --- |
| empty, with the alternative text 圖 | 圖 is laid out, no attachment, one image-not-found warning with an empty path |
| file: followed by the absolute path of p.png (30 pixels wide), no base directory | embedded, 30 pt wide, no warning |
| FILE:// followed by the same absolute path | embedded, 30 pt wide, no warning |

##### Example: relative file URLs

| Destination, with p q.png (30 pixels wide) beside the Markdown file | Result |
| --- | --- |
| file:p%20q.png | embedded, 30 pt wide, no warning |
| FILE:p%20q.png | the same |
| file://p%20q.png | the same |
| file:./p%20q.png | the same |
| file:missing.png | image not found, carrying the path of missing.png beside the Markdown file |
| file: | image not found, with an empty path |
| file:// | image not found, with an empty path |

#### Scenario: Tall image

- **WHEN** an image taller than the page is inside a table cell, or shares its line with text
- **THEN** it is scaled so that the whole line stays inside the content area

##### Example: tall image inside a table cell

| Source holding tall.png (100 × 2000 pixels, one color) |
| --- |
| a two-column table whose first header cell holds the image, and one body row |
| a one-column table whose header cell holds the image, and one body row |
| a one-column table whose header cell holds the image and gypq as inline code, and one body row |
| a two-column table whose first body cell holds the image |
| a one-column table whose body cell holds the image |
| a paragraph, a two-column table whose first body cell holds 前, the image and 後, and a paragraph |

With the default page setup, for every row no warning is recorded, no page overflows, all ink, the borders of the table included, is between y = 71.5 and y = 770.39, and the image is on exactly one page, more than 650 pt high and as high as its attachment within 1 pt.

##### Example: tall image with text on its line

| Source holding tall.png (100 × 2000 pixels) |
| --- |
| a paragraph: the image, gypq |
| a list item: 前, the image |
| a list item holding only the image |
| a checked task item numbered 3 holding only the image |
| a block quote: the image, gypq as inline code |
| a link around the image and gypq |

With the default page setup, for every row there is one page, no page overflows, its ink is between y = 71.5 and y = 770.39, and the image is more than 680 pt high.

##### Example: wide image in a quoted table

- **GIVEN** a block quote holding a two-column table whose second body cell holds wide.png, 2000 × 1000 pixels
- **WHEN** it is laid out with the default page setup
- **THEN** the image is as wide as half of the content width less 13 pt, minus 10 pt for padding and borders, within 0.01 pt, and no ink is beyond x = 523.78

#### Scenario: Large images

- **WHEN** an image states more pixels than the limit, or a document refers to one file several times
- **THEN** the first is not decoded, and the second is decoded once

##### Example: limit of the number of pixels

| Image | `maximumImagePixels` | Result |
| --- | --- | --- |
| 100 × 50 pixels | 5000 | embedded, no warning |
| 100 × 50 pixels | 4999 | alternative text, one image-unreadable warning |
| a PNG whose header states 20000 × 20000 pixels | the default | alternative text, one image-unreadable warning |

##### Example: one file referred to three times

- **GIVEN** wide.png, 2000 × 1000 pixels, referred to in a paragraph as wide.png, in a block quote as ./wide.png and in a list item as wide.png
- **WHEN** the source is converted with the defaults
- **THEN** the three attachments have three widths and share one decoded image, and the first PDF page holds one image object; a symbolic and a hard link to wide.png share its image too, another file with the same pixels does not

#### Scenario: Orientation

- **WHEN** the file of an image states an orientation
- **THEN** the image is upright on the page

##### Example: eight orientations

- **GIVEN** an 80 × 40 pixel PNG with a different color in each quarter, stating the orientation 1 to 8 in turn
- **WHEN** it is laid out and drawn
- **THEN** the attachment is 80 × 40 pt for 1 to 4 and 40 × 80 pt for 5 to 8, and each quarter has the color it has in the upright image ImageIO makes of the file

##### Example: turned images

| Image with orientation 6 | Attachment size | Stored in the PDF |
| --- | --- | --- |
| a PNG of 2000 × 1000 pixels | 348.9449 × 697.8898 pt within 0.01 | |
| a JPEG of 80 × 40 pixels stating 144 dpi horizontally and 72 dpi vertically | 40 × 40 pt | one JPEG image object of 80 × 40 pixels |

#### Scenario: Limit of the resolution

- **WHEN** the caller sets `maximumImagePPI`
- **THEN** only images with more pixels per inch are scaled down

##### Example: limit of the pixels per inch

| Image | `maximumImagePPI` | Image object in the PDF |
| --- | --- | --- |
| 2000 × 1000 pixels, opaque, placed 451.28 pt wide | 150 | 940 × 470 pixels, JPEG |
| 2000 × 1000 pixels, half transparent | 150 | 940 × 470 pixels, no JPEG |
| 100 × 50 pixels, placed 100 pt wide | 150 | 100 × 50 pixels, no JPEG |
| 2000 × 1000 pixels, opaque | none, or the largest number the type holds | 2000 × 1000 pixels, no JPEG |

#### Scenario: Scope of the source directory

- **WHEN** the caller limits images to the source directory
- **THEN** a file outside it is not embedded, however the destination names it

##### Example: images inside and outside the folder

- **GIVEN** the folders doc, doc/sub, out and doc2, the images doc/in.png, doc/sub/in.png, out/x.png and doc2/y.png, the symbolic link doc/link.png to ../out/x.png and the symbolic link doc/folder to ../out, and sources whose directory is doc

| Destination | Source directory only | Any file |
| --- | --- | --- |
| in.png, sub/in.png, sub/../in.png, the absolute path of in.png | embedded, no warning | |
| none.png, which does not exist | one image-not-found warning | |
| ../out/x.png, its absolute path and its file URL, link.png, folder/x.png, ../doc2/y.png | alternative text, one outside-directory warning | embedded, no warning |
| ../out/none.png, which does not exist; a symbolic link in doc to it; two symbolic links in doc that lead to each other | alternative text, one outside-directory warning | |
| a symbolic link in doc to sub/none.png, which does not exist | one image-not-found warning | |

##### Example: bitmap in the destination with the scope of the source directory

- **GIVEN** a source in an empty directory that holds two paragraphs: the image 甲, whose destination is data:image/png;base64, followed by the base64 of a PNG file of 100 × 50 pixels, and the image 乙 with the destination ../none.png
- **WHEN** the source is styled with `imageScope` set to the source directory
- **THEN** 甲 is the only attachment, 100 × 50 pt, 乙 is laid out as text, and the only warning is the outside-directory warning of 乙

### Requirement: Convert route for Markdown to PDF

The convert command SHALL convert an input with the extension md or markdown to the target pdf. The output is a file: the path given by the output option, or the input path with the extension replaced by pdf. The route SHALL print the path written to stderr in the form used by the other binary routes. It SHALL refuse the stdout flag with the message of the binary-output helper. Before converting, it SHALL refuse these options when given, naming each in this order: css, full, frontmatter, hard-breaks, html-extensions, article, math, profile, document-config, model, allow-network; nothing is written in that case. It SHALL accept the flag images-within-folder, which limits image files to the folder of the Markdown file and leaves an image that is written into its destination (scheme data) embedded, and the option image-ppi with a positive whole number, which limits the pixels per inch of images; without them the converter's defaults apply. A number below 1 SHALL be refused, and every other route SHALL refuse both by name. Each warning of the converter SHALL be printed as one stderr line and SHALL leave the exit code at 0. In the warnings, in the line that reports the path written, and in the message of a failed read or write, these characters SHALL be printed as a backslash, the letter u and the hexadecimal code point in braces, never as the character itself: the control characters (U+0000 to U+001F and U+007F to U+009F), the line separator U+2028, the paragraph separator U+2029, and the direction controls U+061C, U+200E, U+200F, U+202A to U+202E and U+2066 to U+2069. The texts of the warnings are:

- network image not fetched: 警告：不下載網路圖片，改顯示替代文字： followed by the URL
- image not found: 警告：找不到圖片： followed by the path
- image unreadable: 警告：無法讀取圖片： followed by the path, or by the start of a destination with the scheme data
- image outside the folder: 警告：圖片在 Markdown 檔的資料夾之外，改顯示替代文字： followed by the path
- link not written: 警告：不寫入這種連結，只保留文字： followed by the destination
- page overflow: 警告：第 N 頁有表格列超過一頁的高度，內容可能沒有完整顯示, where N counts pages from 1

#### Scenario: Conversion to a file

- **WHEN** the route runs on a Markdown file
- **THEN** a PDF is written beside the input or at the output path, and the path is reported

##### Example: default and explicit output paths

| Invocation | Result |
| --- | --- |
| target pdf, input note.md in a temporary directory | exit 0, note.pdf exists beside it and begins with the bytes %PDF, stderr contains 已寫入: |
| target pdf, input note.markdown, output option out.pdf | exit 0, out.pdf exists and begins with %PDF |

#### Scenario: Refused options

- **WHEN** the route is given options that have no meaning for it
- **THEN** it fails before writing and names them

##### Example: css and full together

- **GIVEN** an input note.md in a temporary directory
- **WHEN** the route runs with target pdf, the css option set to dark and the full flag
- **THEN** the exit code is not 0, stderr contains Markdown → PDF 不支援這些選項：--css, --full, and note.pdf does not exist

##### Example: stdout flag

- **GIVEN** an input note.md in a temporary directory
- **WHEN** the route runs with target pdf and the stdout flag
- **THEN** the exit code is not 0, stderr contains pdf 是二進位格式，不支援 stdout 輸出, and note.pdf does not exist

#### Scenario: Warning on stderr

- **WHEN** the converter records a warning
- **THEN** the route prints it and still succeeds

##### Example: network image

- **GIVEN** an input note.md holding an image with the alternative text 圖 and the destination https://example.com/a.png
- **WHEN** the route runs with target pdf
- **THEN** the exit code is 0, note.pdf exists, and stderr contains 警告：不下載網路圖片，改顯示替代文字：https://example.com/a.png

#### Scenario: Control characters in a warning

- **WHEN** an image destination holds control characters
- **THEN** the warning is one line and holds them in escaped form

##### Example: destination with an escape sequence and a newline

- **GIVEN** an input note.md holding an image whose destination is a%1B[31mb%0Ac.png, which names no file
- **WHEN** the route runs with target pdf
- **THEN** the exit code is 0, stderr holds exactly one line starting with 警告：, that line ends with /a\u{1B}[31mb\u{A}c.png, and stderr holds no escape character

##### Example: line separators and direction controls

- **GIVEN** an input note.md holding an image whose destination is a, b, c, d, e, f and g.png with the percent-encoded characters U+2028, U+2029, U+202E, U+2066, U+200F and U+061C between them, in this order, which names no file
- **WHEN** the route runs with target pdf
- **THEN** the exit code is 0, and stderr contains /a\u{2028}b\u{2029}c\u{202E}d\u{2066}e\u{200F}f\u{61C}g.png

#### Scenario: Control characters in a file name

- **WHEN** the name of the input or output file holds such characters
- **THEN** the message about the file holds them in escaped form

##### Example: control characters in the route's own paths

| Input whose name is n, U+001B, [31m, U+202E and .md | Result |
| --- | --- |
| holding a paragraph | exit 0, stderr contains 已寫入: and /n\u{1B}[31m\u{202E}.pdf |
| holding a paragraph, with an output path in a folder that does not exist, both named with the two characters | the exit code is not 0 |
| holding the bytes 63 61 66 E9 0A | the exit code is not 0, stderr contains 無法以 UTF-8 讀取檔案: and /n\u{1B}[31m\u{202E}.md |

In every row stderr holds neither U+001B nor U+202E.

#### Scenario: Options for images

- **WHEN** images-within-folder or image-ppi is given
- **THEN** this route applies it, and any other route refuses it

##### Example: image outside the folder

| Input note.md holding an image with the destination ../none.png, with the flag images-within-folder | Result |
| --- | --- |
| target pdf | exit 0, exactly one line starting with 警告：, and it starts with 警告：圖片在 Markdown 檔的資料夾之外，改顯示替代文字： |
| target docx | the exit code is not 0, stderr contains --images-within-folder 只支援 Markdown 轉 PDF, nothing is written |

##### Example: image written into the Markdown file, with the flag

- **GIVEN** an input note.md holding one image whose destination is data:image/png;base64, followed by the base64 of a PNG file 120 pixels wide, and no image file beside it
- **WHEN** the route runs with target pdf, with the flag images-within-folder and without it
- **THEN** each time the exit code is 0, stderr holds no 警告：, and the first page of note.pdf holds an image object 120 pixels wide

##### Example: numbers that are no limit

| Option image-ppi | Target | Result |
| --- | --- | --- |
| 0 or -3 | pdf | the exit code is not 0, stderr contains --image-ppi 必須是正整數： and the number, nothing is written |
| 150 | docx | the exit code is not 0, stderr contains --image-ppi 只支援 Markdown 轉 PDF, nothing is written |
| 150 | pdf | exit 0, note.pdf exists |

#### Scenario: Link that is not written

- **WHEN** a link has a scheme that is not allowed
- **THEN** the route says so and still succeeds

##### Example: link to a local file

- **GIVEN** an input note.md holding the link text 甲 with the destination file:///etc/hosts
- **WHEN** the route runs with target pdf
- **THEN** the exit code is 0, stderr holds exactly one line starting with 警告：, which is 警告：不寫入這種連結，只保留文字：file:///etc/hosts, and the PDF page contains 甲 and no annotation
