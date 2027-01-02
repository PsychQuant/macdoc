// APAStyler.swift — BibEntry → APAReference semantic model
// Applies APA 7 rules to produce format-agnostic reference data.

import Foundation
import BiblatexAPA

public struct APAStyler {

    /// Entry types laid out as a book. `TRANSLATOR` and `ORIGDATE` are read for
    /// these only, in the reference and in the citation alike (macdoc#394).
    private static let bookTypes: Set<String> = ["BOOK", "COLLECTION", "PROCEEDINGS", "REFERENCE"]

    // MARK: - Public API

    /// Convert a BibEntry into a format-agnostic APAReference.
    public static func style(_ entry: BibEntry) -> APAReference {
        switch entry.normalizedType {
        case "ARTICLE":
            return .article(styleArticle(entry))
        case let type where bookTypes.contains(type):
            return .book(styleBook(entry))
        case "INBOOK", "INCOLLECTION", "INPROCEEDINGS":
            return .chapter(styleChapter(entry))
        case "THESIS", "PHDTHESIS", "MASTERSTHESIS":
            return .thesis(styleThesis(entry))
        case "REPORT":
            return .report(styleReport(entry))
        case "PRESENTATION":
            return .presentation(stylePresentation(entry))
        case "ONLINE", "MISC", "SOFTWARE":
            return .online(styleOnline(entry))
        default:
            return .online(styleOnline(entry))
        }
    }

    /// Format a single BibEntry as an in-text citation: (Author, Year)
    public static func formatCitation(_ entry: BibEntry) -> String {
        let authors = formatCitationAuthors(entry)
        let year = citationYear(entry)
        return "(\(authors), \(year))"
    }

    /// Format a single BibEntry as a narrative citation: Author (Year)
    public static func formatNarrativeCitation(_ entry: BibEntry) -> String {
        let authors = formatCitationAuthors(entry, twoAuthorJoiner: "and")
        let year = citationYear(entry)
        return "\(authors) (\(year))"
    }

    /// The year in a citation; a republished book gives both years, "1936/1952".
    private static func citationYear(_ entry: BibEntry) -> String {
        let year = extractYear(entry)
        guard let original = bookOriginalYear(entry) else { return year }
        return "\(original)/\(year)"
    }

    private static func bookOriginalYear(_ entry: BibEntry) -> String? {
        bookTypes.contains(entry.normalizedType) ? originalYear(entry) : nil
    }

    // MARK: - Per-Type Styling

    private static func styleArticle(_ entry: BibEntry) -> APAArticleRef {
        let title = buildTitle(entry)
        let journal = field(entry, "JOURNALTITLE").map(plainText) ?? ""

        return APAArticleRef(
            authors: formatAuthorsString(entry),
            date: formatDate(entry),
            title: title,
            journal: journal,
            volume: field(entry, "VOLUME").map(plainText),
            issue: field(entry, "NUMBER").map(plainText),
            pages: field(entry, "PAGES").map(normalizePages),
            articleNumber: nonemptyText(entry, "EID"),
            doi: normalizeDOI(entry),
            url: doi(entry) == nil ? field(entry, "URL").map(stripBraces) : nil
        )
    }

    private static func styleBook(_ entry: BibEntry) -> APABookRef {
        let title = buildTitle(entry)

        return APABookRef(
            authors: formatAuthorsString(entry),
            date: formatDate(entry),
            title: title,
            translators: translatorString(entry),
            edition: formatEdition(field(entry, "EDITION")),
            volume: field(entry, "VOLUME").map(plainText),
            publisher: publisherText(entry),
            originalYear: bookOriginalYear(entry),
            doi: normalizeDOI(entry),
            url: doi(entry) == nil ? field(entry, "URL").map(stripBraces) : nil
        )
    }

    private static func styleChapter(_ entry: BibEntry) -> APAChapterRef {
        let chapterTitle = buildTitle(entry)
        let bookTitle = sentenceCaseText(field(entry, "BOOKTITLE") ?? "")
        let editorStr = buildEditorString(entry)
        let pages = field(entry, "PAGES").map { "pp. \(normalizePages($0))" }

        return APAChapterRef(
            authors: formatAuthorsString(entry),
            date: formatDate(entry),
            chapterTitle: chapterTitle,
            editors: editorStr,
            bookTitle: bookTitle,
            edition: formatEdition(field(entry, "EDITION")),
            volume: field(entry, "VOLUME").map { "Vol. \(plainText($0))" },
            pages: pages,
            publisher: publisherText(entry),
            doi: normalizeDOI(entry),
            url: doi(entry) == nil ? field(entry, "URL").map(stripBraces) : nil
        )
    }

    private static func styleThesis(_ entry: BibEntry) -> APAThesisRef {
        let thesisType: String
        if let addon = field(entry, "TITLEADDON"), !addon.isEmpty {
            thesisType = plainText(addon)
        } else if entry.normalizedType == "MASTERSTHESIS" {
            thesisType = "Master's thesis"
        } else if let bibType = field(entry, "TYPE")?.lowercased(), bibType.contains("mathesis") {
            thesisType = "Master's thesis"
        } else {
            thesisType = "Doctoral dissertation"
        }

        let institution = (field(entry, "INSTITUTION") ?? field(entry, "SCHOOL")).map(plainText)

        return APAThesisRef(
            authors: formatAuthorsString(entry),
            date: formatDate(entry),
            title: buildTitle(entry),
            thesisType: thesisType,
            institution: institution,
            doi: normalizeDOI(entry),
            url: doi(entry) == nil ? field(entry, "URL").map(stripBraces) : nil
        )
    }

    private static func styleReport(_ entry: BibEntry) -> APAReportRef {
        let titleAddon = field(entry, "TITLEADDON").map(plainText)
        let number: String?
        if let num = field(entry, "NUMBER"), !num.isEmpty {
            let typeLabel = field(entry, "TYPE") ?? ""
            if !typeLabel.isEmpty {
                number = "\(plainText(typeLabel)) \(plainText(num))"
            } else {
                number = "No. \(plainText(num))"
            }
        } else {
            number = nil
        }

        return APAReportRef(
            authors: formatAuthorsString(entry),
            date: formatDate(entry),
            title: buildTitle(entry),
            titleAddon: titleAddon,
            number: number,
            institution: field(entry, "INSTITUTION").map(plainText),
            doi: normalizeDOI(entry),
            url: doi(entry) == nil ? field(entry, "URL").map(stripBraces) : nil
        )
    }

    private static func stylePresentation(_ entry: BibEntry) -> APAPresentationRef {
        let presentationType: String
        if let addon = field(entry, "TITLEADDON"), !addon.isEmpty {
            presentationType = plainText(addon)
        } else {
            presentationType = "Conference presentation"
        }

        return APAPresentationRef(
            authors: formatAuthorsString(entry),
            date: formatDate(entry),
            title: buildTitle(entry),
            presentationType: presentationType,
            conference: field(entry, "EVENTTITLE").map(plainText),
            venue: field(entry, "VENUE").map(plainText),
            doi: normalizeDOI(entry),
            url: doi(entry) == nil ? field(entry, "URL").map(stripBraces) : nil
        )
    }

    private static func styleOnline(_ entry: BibEntry) -> APAOnlineRef {
        let software = entry.normalizedType == "SOFTWARE"
        return APAOnlineRef(
            authors: formatAuthorsString(entry),
            date: formatDate(entry),
            title: buildTitle(entry),
            softwareVersion: software ? nonemptyText(entry, "VERSION") : nil,
            softwareType: software ? nonemptyText(entry, "TITLEADDON") : nil,
            publisher: publisherText(entry),
            doi: normalizeDOI(entry),
            url: doi(entry) == nil ? field(entry, "URL").map(stripBraces) : nil
        )
    }

    // MARK: - Helpers

    private static func nonemptyText(_ entry: BibEntry, _ key: String) -> String? {
        guard let raw = field(entry, key) else { return nil }
        let text = plainText(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// `PUBLISHER` as printed. A publisher that is the author is left out: the name
    /// already opens the reference (macdoc#394).
    private static func publisherText(_ entry: BibEntry) -> String? {
        guard let raw = field(entry, "PUBLISHER") else { return nil }
        let publisher = plainText(raw)
        if let author = nonemptyText(entry, "AUTHOR"),
           author == publisher.trimmingCharacters(in: .whitespacesAndNewlines) {
            return nil
        }
        return publisher
    }

    /// `TRANSLATOR` in running order, "M. Cole" or "M. Cole & B. Dale".
    private static func translatorString(_ entry: BibEntry) -> String? {
        guard let raw = field(entry, "TRANSLATOR") else { return nil }
        let names = formatNamesForIn(parseNameList(raw))
        return names.isEmpty ? nil : names
    }

    private static func doi(_ entry: BibEntry) -> String? {
        entry.doi.flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func normalizeDOI(_ entry: BibEntry) -> String? {
        guard let raw = entry.doi, !raw.isEmpty else { return nil }
        let clean = stripBraces(raw)
        return clean.hasPrefix("http") ? clean : "https://doi.org/\(clean)"
    }

    /// The rendered title of an entry: `TITLE`, plus a standalone `SUBTITLE`
    /// field folded in as `Main title: The subtitle`.
    ///
    /// **Every per-type styling function must call this** rather than inlining
    /// `toSentenceCase(stripBraces(entry.title ?? ""))`. Five of them did inline
    /// it, and each silently dropped `SUBTITLE` (macdoc#183): a real
    /// bibliography rendered 8 `@PRESENTATION` entries with half a title, and
    /// nothing reported an error. There used to be a `buildTitleWithSubtitle`
    /// alias with identical behaviour, which made `buildTitle` read as if it
    /// did NOT handle subtitles — it is gone; this is the only spelling.
    private static func buildTitle(_ entry: BibEntry) -> String {
        var full = sentenceCaseText(entry.title ?? "")
        if let sub = field(entry, "SUBTITLE"), !sub.isEmpty {
            // Neither `.lowercased()` nor `capitalizeFirst`: sentence case already
            // capitalises the first unprotected word, and protected text must
            // survive as written — `{SEM}`, `{GitHub}`, `{iPhone}` (#201).
            full += ": \(sentenceCaseText(sub))"
        }
        return full
    }


    private static func buildEditorString(_ entry: BibEntry) -> String? {
        guard let edRaw = field(entry, "EDITOR"), !edRaw.isEmpty else { return nil }
        let editors = parseNameList(edRaw)
        let edNames = formatNamesForIn(editors)
        let edLabel = editors.count == 1 ? "Ed." : "Eds."
        return "\(edNames) (\(edLabel))"
    }
}
