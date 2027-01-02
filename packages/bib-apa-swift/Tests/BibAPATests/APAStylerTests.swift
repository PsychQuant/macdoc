import XCTest
import BiblatexAPA
@testable import BibAPA

final class APAStylerTests: XCTestCase {

    func testArticleNumberIsNotAPageRange() {
        for (pages, expected) in [("", "Article e12-34"), ("   ", "Article e12-34"), ("10--19", "10–19")] {
            let entry = makeEntry(type: "ARTICLE", fields: ["eid": "{e12-34}", "PAGES": pages])
            guard case .article(let article) = APAStyler.style(entry) else { return XCTFail("Expected article") }
            XCTAssertEqual(article.articleNumber, "e12-34")
            XCTAssertEqual(article.locator, expected)
        }
        let empty = makeEntry(type: "ARTICLE", fields: ["EID": "  "])
        guard case .article(let article) = APAStyler.style(empty) else { return XCTFail("Expected article") }
        XCTAssertNil(article.locator)
    }

    func testOnlySoftwareAddsVersionAndType() {
        let cases = [
            ("software", "2.0", " ", " (Version 2.0)"),
            ("SOFTWARE", "", "{R} package", " [R package]"),
            ("SOFTWARE", " ", " ", ""),
            ("ONLINE", "2.0", "Manual", ""),
            ("MISC", "2.0", "Manual", ""),
        ]
        for (type, version, addon, expected) in cases {
            let entry = makeEntry(type: type, fields: [
                "TITLE": "Toolkit", "version": version, "titleaddon": addon,
            ])
            guard case .online(let ref) = APAStyler.style(entry) else { return XCTFail("Expected online reference") }
            XCTAssertEqual(ref.title, "Toolkit")
            XCTAssertEqual(ref.titleSuffix, expected)
        }
    }

    func testNarrativeJoinerPreservesAmpersandsInsideNames() {
        let entry = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "{Arts & Sciences} and Doe, Jane", "DATE": "2001",
        ])
        XCTAssertEqual(APAStyler.formatNarrativeCitation(entry), "Arts & Sciences and Doe (2001)")
        XCTAssertEqual(APAStyler.formatCitation(entry), "(Arts & Sciences & Doe, 2001)")
        XCTAssertEqual(formatCitationAuthors(entry), "Arts & Sciences & Doe")
    }

    func testOthersIsEtAlInBothCitationForms() {
        for (author, narrative, parenthetical) in [
            ("Smith, John and others", "Smith et al. (2001)", "(Smith et al., 2001)"),
            ("Smith, John and {others}", "Smith and others (2001)", "(Smith & others, 2001)"),
            ("Smith, John and Others, Jane", "Smith and Others (2001)", "(Smith & Others, 2001)"),
        ] {
            let entry = makeEntry(type: "ARTICLE", fields: ["AUTHOR": author, "DATE": "2001"])
            XCTAssertEqual(APAStyler.formatNarrativeCitation(entry), narrative)
            XCTAssertEqual(APAStyler.formatCitation(entry), parenthetical)
        }
    }

    func testAuthorListMayBeWrappedAroundAnd() {
        for separator in [" and ", " and\n", "\n\tand ", "\r\n  and\t"] {
            let entry = makeEntry(type: "ARTICLE", fields: [
                "AUTHOR": "Satorra, Albert\(separator)Bentler, Peter M.", "DATE": "2001",
            ])
            XCTAssertEqual(APAStyler.formatNarrativeCitation(entry), "Satorra and Bentler (2001)", separator.debugDescription)
        }
    }

    // MARK: - Style produces correct case

    func testStyleArticle() {
        let entry = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Cheng, Che",
            "TITLE": "Some Article Title",
            "JOURNALTITLE": "Psychometrika",
            "DATE": "2025",
        ])
        let ref = APAStyler.style(entry)
        guard case .article(let article) = ref else {
            XCTFail("Expected .article"); return
        }
        XCTAssertEqual(article.journal, "Psychometrika")
        XCTAssertEqual(article.date, "2025")
    }

    func testStylePresentation() {
        let entry = makeEntry(type: "PRESENTATION", fields: [
            "AUTHOR": "Cheng, Che",
            "TITLE": "Test Talk",
            "TITLEADDON": "Oral presentation",
            "EVENTTITLE": "Conference Name",
            "VENUE": "Taipei, Taiwan",
            "EVENTDATE": "2025-05-01/2025-05-03",
            "DATE": "2025",
        ])
        let ref = APAStyler.style(entry)
        guard case .presentation(let pres) = ref else {
            XCTFail("Expected .presentation"); return
        }
        XCTAssertEqual(pres.presentationType, "Oral presentation")
        XCTAssertEqual(pres.conference, "Conference Name")
        XCTAssertEqual(pres.venue, "Taipei, Taiwan")
        XCTAssertEqual(pres.date, "2025, May 1–3")
    }

    func testStyleThesis() {
        let entry = makeEntry(type: "THESIS", fields: [
            "AUTHOR": "Cheng, Che",
            "TITLE": "My Thesis Title",
            "INSTITUTION": "National Taiwan University",
            "TYPE": "mathesis",
            "DATE": "2020",
        ])
        let ref = APAStyler.style(entry)
        guard case .thesis(let thesis) = ref else {
            XCTFail("Expected .thesis"); return
        }
        XCTAssertEqual(thesis.thesisType, "Master's thesis")
        XCTAssertEqual(thesis.institution, "National Taiwan University")
    }

    // MARK: - Helpers

    func makeEntry(type: String, fields: [String: String]) -> BibEntry {
        var dict = OrderedDict()
        for (k, v) in fields { dict[k] = v }
        return BibEntry(entryType: type, key: "test", fields: dict, rawText: "", lineNumber: 1)
    }

    // MARK: - SUBTITLE reaches every entry type (macdoc#183)

    /// `buildTitle` has always folded a standalone `SUBTITLE` field into the
    /// rendered title, but only `styleArticle` and `styleBook` called it. Four
    /// other per-type functions inlined `toSentenceCase(stripBraces(title))`
    /// and dropped the field silently — a real bibliography lost the subtitle
    /// of 8 `@PRESENTATION` entries. `styleChapter` is a fifth instance the
    /// issue's table did not list.
    func testSubtitleIsFoldedIntoTheTitleForEveryEntryType() {
        func title(_ type: String, extra: [String: String] = [:]) -> String {
            var fields = [
                "AUTHOR": "Cheng, Che",
                "TITLE": "Main Title",
                "SUBTITLE": "The Subtitle",
                "DATE": "2025",
            ]
            fields.merge(extra) { _, new in new }
            switch APAStyler.style(makeEntry(type: type, fields: fields)) {
            case .article(let r):      return r.title
            case .book(let r):         return r.title
            case .chapter(let r):      return r.chapterTitle
            case .thesis(let r):       return r.title
            case .report(let r):       return r.title
            case .presentation(let r): return r.title
            case .online(let r):       return r.title
            @unknown default:          return ""
            }
        }
        let cases: [(String, [String: String])] = [
            ("ARTICLE", ["JOURNALTITLE": "Psychometrika"]),
            ("BOOK", [:]),
            ("INCOLLECTION", ["BOOKTITLE": "A Handbook"]),
            ("THESIS", ["INSTITUTION": "NTU"]),
            ("REPORT", ["INSTITUTION": "Academia Sinica"]),
            ("PRESENTATION", ["EVENTTITLE": "A Conference"]),
            ("ONLINE", ["URL": "https://example.com"]),
            ("MISC", ["URL": "https://example.com"]),
        ]
        for (type, extra) in cases {
            XCTAssertEqual(title(type, extra: extra), "Main title: The subtitle", "\(type) must fold SUBTITLE into the title")
        }
    }

    /// An entry without `SUBTITLE` renders exactly as before — the fix must not
    /// append a stray colon.
    func testATitleWithoutASubtitleIsUnchanged() {
        let entry = makeEntry(type: "PRESENTATION", fields: [
            "AUTHOR": "Cheng, Che", "TITLE": "Main Title", "EVENTTITLE": "A Conference", "DATE": "2025",
        ])
        guard case .presentation(let pres) = APAStyler.style(entry) else { XCTFail("Expected .presentation"); return }
        XCTAssertEqual(pres.title, "Main title")
    }

    // MARK: - LaTeX leaks into rendered fields (macdoc#197)

    /// Only fields that went through `toSentenceCase` lost their mid-string
    /// protective braces, and no field decoded accent macros or `\&`. These are
    /// the two entries from the issue's reproduction, asserted field by field.
    func testMidStringBracesAndEscapesAreRemovedFromEveryField() {
        let entry = makeEntry(type: "PRESENTATION", fields: [
            "AUTHOR": "Doe, Jane",
            "TITLE": "A Talk About {GitHub} and {SEM}",
            "TITLEADDON": "Invited talk",
            "EVENTTITLE": "Research \\& Evaluation {SIG} Webinar, {SITE} 2026",
            "VENUE": "Online",
            "EVENTDATE": "2026-08-27",
            "DATE": "2026",
        ])
        guard case .presentation(let pres) = APAStyler.style(entry) else { XCTFail("Expected .presentation"); return }
        XCTAssertEqual(pres.title, "A talk about GitHub and SEM")
        XCTAssertEqual(pres.conference, "Research & Evaluation SIG Webinar, SITE 2026")
        XCTAssertEqual(pres.presentationType, "Invited talk")
    }

    func testAccentMacrosAreDecodedInEveryField() {
        let entry = makeEntry(type: "PRESENTATION", fields: [
            "AUTHOR": "Doe, Jane",
            "TITLE": "The {Cram\\'{e}r-Rao} Bound and {Sch\\\"{o}nemann}'s Problem",
            "TITLEADDON": "Oral presentation",
            "EVENTTITLE": "Soci\\'{e}t\\'{e} de Statistique Annual Meeting",
            "VENUE": "Montr\\'{e}al, Canada",
            "EVENTDATE": "2025-10-18/2025-10-19",
            "DATE": "2025",
        ])
        guard case .presentation(let pres) = APAStyler.style(entry) else { XCTFail("Expected .presentation"); return }
        XCTAssertEqual(pres.title, "The Cramér-Rao bound and Schönemann's problem")
        XCTAssertEqual(pres.conference, "Société de Statistique Annual Meeting")
        XCTAssertEqual(pres.venue, "Montréal, Canada")
    }

    func testOtherPlainFieldsLoseBracesAndDecode() {
        let article = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "T", "DATE": "2020",
            "JOURNALTITLE": "Journal of {R} \\& {SAS} Users",
        ])
        guard case .article(let a) = APAStyler.style(article) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(a.journal, "Journal of R & SAS Users")

        let thesis = makeEntry(type: "THESIS", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "T", "DATE": "2020", "TYPE": "phdthesis",
            "INSTITUTION": "Universit\\\"{a}t {Z}\\\"{u}rich",
        ])
        guard case .thesis(let th) = APAStyler.style(thesis) else { XCTFail("Expected .thesis"); return }
        XCTAssertEqual(th.institution, "Universität Zürich")
    }

    func testAuthorNamesAreDecodedBeforeParsing() {
        let entry = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Sch\\\"{o}nemann, J\\\"{o}rg and {\\'E}mile, Zo\\\"{e}",
            "TITLE": "T", "JOURNALTITLE": "J", "DATE": "2020",
        ])
        guard case .article(let a) = APAStyler.style(entry) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(a.authors, "Schönemann, J., & Émile, Z.")
    }

    func testURLIsNotDecoded() {
        let url = "https://example.org/a\\_b?q=1\\%20"
        let entry = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "T", "JOURNALTITLE": "J", "DATE": "2020", "URL": url,
        ])
        guard case .article(let a) = APAStyler.style(entry) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(a.url, url, "biblatex treats URL as verbatim; decoding would change the address")
    }

    func testDecodeLaTeXForms() {
        let cases: [(String, String)] = [
            ("Cram\\'er", "Cramér"), ("Cram\\'{e}r", "Cramér"), ("Cram{\\'e}r", "Cram{é}r"),
            ("Cram{\\'{e}}r", "Cram{é}r"), ("\\\"{o}", "ö"), ("\\`{a}", "à"), ("\\^{o}", "ô"),
            ("\\~{n}", "ñ"), ("\\c{c}", "ç"), ("\\c c", "ç"), ("\\v{s}", "š"), ("\\'{\\i}", "í"),
            ("\\ss", "ß"), ("Stra\\ss{}e", "Straße"), ("{\\o}", "{ø}"), ("\\aa", "å"), ("\\l{}", "ł"),
            ("A \\& B", "A & B"), ("50\\%", "50%"), ("\\$5", "$5"), ("\\#1", "#1"), ("a\\_b", "a_b"),
            ("\\unknown{x}", "\\unknown{x}"), ("no macros here", "no macros here"),
        ]
        for (input, expected) in cases {
            XCTAssertEqual(decodeLaTeX(input), expected, "decodeLaTeX(\(input))")
        }
    }

    func testPlainTextRemovesProtectiveBracesButKeepsEscapedOnes() {
        XCTAssertEqual(plainText("{SIG} and {Cram\\'{e}r}"), "SIG and Cramér")
        XCTAssertEqual(plainText("set \\{a, b\\}"), "set {a, b}")
        XCTAssertEqual(plainText("Plain text"), "Plain text")
    }

    // MARK: - #197 verify round 1 (Codex): parser boundaries and remaining fields

    func testDotlessIOnlyMatchesTheWholeCommandName() {
        XCTAssertEqual(decodeLaTeX("\\'\\input"), "\\'\\input", "\\input is not \\i; keep it verbatim")
        XCTAssertEqual(decodeLaTeX("\\'\\i"), "í")
        XCTAssertEqual(decodeLaTeX("\\'\\i{}"), "í")
        XCTAssertEqual(decodeLaTeX("\\'{\\i{}}"), "í")
    }

    func testAccentArgumentsFollowTeXSpacingAndNesting() {
        XCTAssertEqual(decodeLaTeX("\\c  c"), "ç", "control words skip all following spaces")
        XCTAssertEqual(decodeLaTeX("\\v\ts"), "š", "including tabs")
        XCTAssertEqual(decodeLaTeX("\\'{{e}}"), "é", "nested group")
        XCTAssertEqual(plainText("\\'{{e}}"), "é", "must not leak as \\'e after braces are removed")
        XCTAssertEqual(decodeLaTeX("Stra\\ss e"), "Straße", "a letter macro swallows the following space")
    }

    func testUnknownCommandsSurviveTheRenderedOutput() {
        XCTAssertEqual(plainText("\\emph{Nice} work"), "\\emph{Nice} work")
        XCTAssertEqual(sentenceCaseText("A \\emph{Nice} Title"), "A \\emph{Nice} title")
        XCTAssertEqual(plainText("\\unknown{a {b} c}"), "\\unknown{a {b} c}")
    }

    func testMalformedInputDoesNotCrashOrLeakBraces() {
        XCTAssertEqual(plainText("abc\\"), "abc\\")
        XCTAssertFalse(plainText("\\'{e").contains("{"))
        XCTAssertEqual(plainText("}{"), "")
    }

    func testPrivateUseCharactersInInputAreNotRewritten() {
        XCTAssertEqual(plainText("A\u{E000}B\u{E001}C {x}"), "A\u{E000}B\u{E001}Cx".replacingOccurrences(of: "Cx", with: "C x"))
        XCTAssertEqual(plainText("set \\{a\\} and \u{E000}"), "set {a} and \u{E000}")
    }

    func testEditorsVolumeNumberAndCorporateAuthorsAreDecoded() {
        let chapter = makeEntry(type: "INCOLLECTION", fields: [
            "AUTHOR": "{Soci\\'{e}t\\'{e} de Statistique}", "TITLE": "C", "DATE": "2020",
            "BOOKTITLE": "B", "EDITOR": "Sch\\\"{o}nemann, J\\\"{o}rg", "VOLUME": "{12}", "PUBLISHER": "P",
        ])
        guard case .chapter(let c) = APAStyler.style(chapter) else { XCTFail("Expected .chapter"); return }
        XCTAssertEqual(c.authors, "Société de Statistique.")
        XCTAssertEqual(c.editors, "J. Schönemann (Ed.)")
        XCTAssertEqual(c.volume, "Vol. 12")

        let article = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "T", "JOURNALTITLE": "J", "DATE": "2020",
            "VOLUME": "{7}", "NUMBER": "{3}", "DOI": "10.1000/a\\_b",
        ])
        guard case .article(let a) = APAStyler.style(article) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(a.volume, "7")
        XCTAssertEqual(a.issue, "3")
        XCTAssertEqual(a.doi, "https://doi.org/10.1000/a\\_b", "DOI is verbatim; never decode it")

        let report = makeEntry(type: "REPORT", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "T", "DATE": "2020", "TYPE": "Technical Report", "NUMBER": "{A}",
        ])
        guard case .report(let r) = APAStyler.style(report) else { XCTFail("Expected .report"); return }
        XCTAssertEqual(r.number, "Technical Report A")
    }

    // MARK: - #197 verify round 2 (Codex)

    func testSymbolAccentArgumentMayFollowWhitespace() {
        XCTAssertEqual(plainText("\\' e"), "é")
        XCTAssertEqual(plainText("\\'\te"), "é")
        XCTAssertEqual(plainText("\\\" {o}"), "ö")
    }

    func testUnknownCommandKeepsSpacedArgumentsVerbatim() {
        XCTAssertEqual(plainText("\\unknown {x}"), "\\unknown {x}")
        XCTAssertEqual(sentenceCaseText("A \\emph {Nice} Title"), "A \\emph {Nice} title")
        XCTAssertEqual(plainText("\\unknown text"), "\\unknown text", "no group: nothing consumed")
        XCTAssertEqual(sentenceCaseText("See {\\emph{X}} Now"), "See \\emph{X} now", "unknown command inside a protected group")
    }

    func testPlaceholderPoolExhaustionDoesNotCrash() {
        let everyBMPPrivateUse = String(String.UnicodeScalarView((0xE000...0xF8FF).compactMap(Unicode.Scalar.init)))
        let input = everyBMPPrivateUse + " \\{x\\}"
        XCTAssertEqual(plainText(input), everyBMPPrivateUse + " {x}", "falls back to the supplementary private-use planes")
    }

    func testEditionAndPagesAreDecoded() {
        let book = makeEntry(type: "BOOK", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "T", "DATE": "2020", "PUBLISHER": "P", "EDITION": "{2}",
        ])
        guard case .book(let b) = APAStyler.style(book) else { XCTFail("Expected .book"); return }
        XCTAssertEqual(b.edition, "2nd ed.")

        let article = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "T", "JOURNALTITLE": "J", "DATE": "2020", "PAGES": "{1--51}",
        ])
        guard case .article(let a) = APAStyler.style(article) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(a.pages, "1–51")
    }

    // MARK: - #197 verify round 3 (Codex)

    func testZeroArgumentTextCommandsDoNotSwallowAProtectedGroup() {
        XCTAssertEqual(plainText("Using \\LaTeX {SEM}"), "Using LaTeX SEM")
        XCTAssertEqual(plainText("\\LaTeX{} and \\BibTeX"), "LaTeX and BibTeX")
        XCTAssertEqual(plainText("A\\ldots B"), "A… B")
        XCTAssertEqual(sentenceCaseText("Typesetting With \\LaTeX {SEM}"), "Typesetting with LaTeX SEM")
    }

    func testAccentOverLetterMacro() {
        XCTAssertEqual(plainText("\\'{\\aa}"), "ǻ")
        XCTAssertEqual(plainText("\\'\\o"), "ǿ")
        XCTAssertEqual(plainText("\\'{\\ae}"), "ǽ")
        XCTAssertEqual(plainText("\\'\\o berg"), "ǿberg", "the space ends the control word")
        XCTAssertEqual(plainText("\\'\\o{} berg"), "ǿ berg", "an explicit {} keeps the space")
    }

    func testFullPlaceholderExhaustionDegradesWithoutCrashing() {
        let pool = [0xE000...0xF8FF, 0xF0000...0xFFFFD, 0x100000...0x10FFFD]
        let everyPrivateUse = String(String.UnicodeScalarView(pool.joined().compactMap(Unicode.Scalar.init)))
        // Documented degradation: with no free stand-in, literal braces are removed
        // together with the protective ones. It must not crash.
        XCTAssertEqual(plainText(everyPrivateUse + " \\{x\\}"), everyPrivateUse + " x")
    }

    // MARK: - Protected text in subtitles (macdoc#201)

    func testSubtitleKeepsProtectedText() {
        let entry = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "Main {SEM} Title", "JOURNALTITLE": "J", "DATE": "2020",
            "SUBTITLE": "The {SEM} Approach for {GitHub} Users",
        ])
        guard case .article(let a) = APAStyler.style(entry) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(a.title, "Main SEM title: The SEM approach for GitHub users")
    }

    // MARK: - A leading protected segment is the first word (macdoc#203)

    func testLeadingProtectedSegmentCountsAsTheFirstWord() {
        XCTAssertEqual(toSentenceCase("{SEM} Models Today"), "SEM models today")
        XCTAssertEqual(toSentenceCase("{GitHub} As A Platform"), "GitHub as a platform")
        XCTAssertEqual(toSentenceCase("Models Of {SEM}"), "Models of SEM", "unchanged when the title starts unprotected")
        let entry = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "Main", "JOURNALTITLE": "J", "DATE": "2020",
            "SUBTITLE": "{GitHub} Basics For All",
        ])
        guard case .article(let a) = APAStyler.style(entry) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(a.title, "Main: GitHub basics for all")
    }

    // MARK: - Math keeps its letter case (macdoc#362)

    func testSentenceCaseLeavesMathAlone() {
        for (title, expected) in [
            ("On the $F(x)$ Test", "On the $F(x)$ test"),
            ("$$ f''(x) $$ and Bounds", "$$ f''(x) $$ and bounds"),
            ("$2$ Groups Of $N$ People", "$2$ Groups of $N$ people"),
            ("Bounds For $P(A | B)$: The $Q$-Test", "Bounds for $P(A | B)$: The $Q$-test"),
            ("The $\\Sigma X_{AB}$ Of {SEM} Models", "The $\\Sigma X_{AB}$ of SEM models"),
            ("Prove $\\mathrm{Var}(X)$ And $\\{A, B\\}$ Rules", "Prove $\\mathrm{Var}(X)$ and ${A, B}$ rules"),
            ("{On $F$ Tests} And More", "On $F$ Tests and more"),
            ("A \\$5 Question And A \\$6 Answer", "A $5 question and a $6 answer"),
            ("A $5 Question", "A $5 question"),
            // A capital joined to math is a symbol, not a one-letter word.
            ("The H$_2$O Molecule", "The H$_2$O molecule"),
            ("Voltage-Gated K$^+$ Channels", "Voltage-gated K$^+$ channels"),
            ("Vitamin B$_{12}$ And C$_4$ Plants", "Vitamin B$_{12}$ and C$_4$ plants"),
            ("K$^+$ Channels In A $T$ Cell", "K$^+$ channels in a $T$ cell"),
            ("Costs Of A{\\$5} Bill", "Costs of a$5 bill"),
        ] {
            XCTAssertEqual(sentenceCaseText(title), expected)
        }
        XCTAssertEqual(plainText("Journal of $X_{AB}$ {SEM}"), "Journal of $X_{AB}$ SEM", "math keeps its braces")
    }

    // MARK: - " and " inside braces does not split names (macdoc#202)

    func testCorporateNameContainingAndIsOneAuthor() {
        let report = makeEntry(type: "REPORT", fields: [
            "AUTHOR": "{Research and Development Council}", "TITLE": "Annual report",
            "INSTITUTION": "X", "DATE": "2020",
        ])
        guard case .report(let r) = APAStyler.style(report) else { XCTFail("Expected .report"); return }
        XCTAssertEqual(r.authors, "Research and Development Council.")

        let mixed = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Doe, Jane and {Research and Development Council}", "TITLE": "T",
            "JOURNALTITLE": "J", "DATE": "2020",
        ])
        guard case .article(let a) = APAStyler.style(mixed) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(a.authors, "Doe, J., & Research and Development Council.")

        let chapter = makeEntry(type: "INCOLLECTION", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "C", "BOOKTITLE": "B", "PUBLISHER": "P", "DATE": "2020",
            "EDITOR": "{Science and Technology Board}",
        ])
        guard case .chapter(let c) = APAStyler.style(chapter) else { XCTFail("Expected .chapter"); return }
        XCTAssertEqual(c.editors, "Science and Technology Board (Ed.)")
    }

    // MARK: - #201/#202/#203 verify (Codex) edge cases

    func testSubtitleStartingWithLowercaseProtectedTextIsNotCapitalized() {
        let entry = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "Main", "JOURNALTITLE": "J", "DATE": "2020",
            "SUBTITLE": "{iPhone} Methods",
        ])
        guard case .article(let a) = APAStyler.style(entry) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(a.title, "Main: iPhone methods")

        let plain = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "Main", "JOURNALTITLE": "J", "DATE": "2020",
            "SUBTITLE": "the methods",
        ])
        guard case .article(let p) = APAStyler.style(plain) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(p.title, "Main: The methods", "an unprotected first word is still capitalised")
    }

    func testProtectedSegmentsWithoutLettersDoNotConsumeTheFirstWord() {
        XCTAssertEqual(toSentenceCase("{123} Models Today"), "123 Models today")
        XCTAssertEqual(toSentenceCase("{!!!} Models Today"), "!!! Models today")
        XCTAssertEqual(toSentenceCase("{123A} Models Today"), "123A models today")
    }

    func testNameSplittingWithEscapedAndUnbalancedBraces() {
        XCTAssertEqual(parseNameList("Doe, Jane and Roe, Rick \\{x\\}").map(\.lastName), ["Doe", "Roe"],
                       "an escaped brace does not change the depth")
        // Documented lenient recovery: an unclosed brace keeps the rest as one name.
        XCTAssertEqual(parseNameList("{Unclosed and Doe, Jane").count, 1)
    }

    // MARK: - Hyphenated initials keep the author's capitalization (macdoc#247)

    func testHyphenatedInitialsKeepEachSegmentsCase() {
        XCTAssertEqual(formatInitials("Xiao-ming"), "X.-m.", "APA 7: retain the author's preferred capitalization")
        XCTAssertEqual(formatInitials("Mei-Hua"), "M.-H.")
        XCTAssertEqual(formatInitials("Hau-Hung"), "H.-H.")
        XCTAssertEqual(formatInitials("Sarah Michelle"), "S. M.", "non-hyphenated names are unchanged")
        XCTAssertEqual(formatInitials("bell"), "b.", "a name the author writes in lower case stays lower case")
        XCTAssertEqual(formatInitials("jean-pierre"), "j.-p.", "hyphenated and plain names follow the same rule")

        let entry = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Wang, Xiao-ming and Lin, Mei-Hua",
            "TITLE": "T", "JOURNALTITLE": "J", "DATE": "2020",
        ])
        guard case .article(let a) = APAStyler.style(entry) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(a.authors, "Wang, X.-m., & Lin, M.-H.")
    }

    // MARK: - TeX quote ligatures (macdoc#248)

    func testTeXQuoteLigaturesBecomeTypographicQuotes() {
        XCTAssertEqual(decodeLaTeX("Belief in ``effort does not help''"), "Belief in \u{201C}effort does not help\u{201D}")
        XCTAssertEqual(decodeLaTeX("children's"), "children's", "a single quote is left as written")
        XCTAssertEqual(decodeLaTeX("Cram\\'{e}r ``x''"), "Cramér \u{201C}x\u{201D}", "accents and ligatures in one string")
        XCTAssertEqual(decodeLaTeX("``Big'' $f''(x)$ and ``small''"), "\u{201C}Big\u{201D} $f''(x)$ and \u{201C}small\u{201D}",
                       "two primes in math are not a quote")
        XCTAssertEqual(decodeLaTeX("a $5 ``deal''"), "a $5 \u{201C}deal\u{201D}", "a lone dollar sign opens no math")
        XCTAssertEqual(decodeLaTeX("a $5 ``deal'' for \\$6 ``x''"), "a $5 \u{201C}deal\u{201D} for $6 \u{201C}x\u{201D}",
                       "an escaped dollar sign closes no math")
        XCTAssertEqual(decodeLaTeX("$$f''(x)$$"), "$$f''(x)$$", "`$$` is one delimiter")
        XCTAssertEqual(decodeLaTeX("``A'' $$f''$$ ``B''"), "\u{201C}A\u{201D} $$f''$$ \u{201C}B\u{201D}")
        XCTAssertEqual(decodeLaTeX("a $$ ``x''"), "a $$ \u{201C}x\u{201D}", "a lone `$$` opens no math")
        XCTAssertEqual(decodeLaTeX("$a\\$b''$ ``x''"), "$a$b''$ \u{201C}x\u{201D}", "an escaped dollar sign inside math")
        XCTAssertEqual(decodeLaTeX("On $\\text{sign of $x$}$ and $f''(x)$ ``bounds''"),
                       "On $\\text{sign of $x$}$ and $f''(x)$ \u{201C}bounds\u{201D}", "a dollar sign in a group closes no outer math")
        XCTAssertEqual(decodeLaTeX("$\\{x : \\text{$x>0$}, f''(x)<0\\}$"), "${x : \\text{$x>0$}, f''(x)<0}$", "an escaped brace is no group")
        XCTAssertEqual(decodeLaTeX("The $\\text{if $x$}$ rule: ``deal'' and $y$"), "The $\\text{if $x$}$ rule: \u{201C}deal\u{201D} and $y$")
        XCTAssertEqual(decodeLaTeX("$\\mbox{if $x$} f''$ and ``q''"), "$\\mbox{if $x$} f''$ and \u{201C}q\u{201D}")
        XCTAssertEqual(decodeLaTeX("$$\\text{$$} f''$$ ``q''"), "$$\\text{$$} f''$$ \u{201C}q\u{201D}")
        XCTAssertEqual(decodeLaTeX("{$5 ``deal''} for $6"), "{$5 \u{201C}deal\u{201D}} for $6", "math does not leave its group")

        let entry = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Doe, Jane", "TITLE": "Belief in ``Effort Does Not Help''",
            "JOURNALTITLE": "J", "DATE": "2020",
        ])
        guard case .article(let a) = APAStyler.style(entry) else { XCTFail("Expected .article"); return }
        XCTAssertEqual(a.title, "Belief in \u{201C}effort does not help\u{201D}")
    }

    // MARK: - Editors, short given names, in press, translated books (macdoc#394)

    func testTwoEditorsOfAChapterAreJoinedWithAnAmpersand() {
        let two = makeEntry(type: "INCOLLECTION", fields: [
            "AUTHOR": "Roe, Jan", "TITLE": "A chapter", "BOOKTITLE": "A book",
            "EDITOR": "Lee, Ann and Kim, Bo", "DATE": "2018",
        ])
        guard case .chapter(let chapter) = APAStyler.style(two) else { return XCTFail("Expected chapter") }
        XCTAssertEqual(chapter.editors, "A. Lee & B. Kim (Eds.)")

        let one = makeEntry(type: "INCOLLECTION", fields: [
            "AUTHOR": "Roe, Jan", "TITLE": "A chapter", "BOOKTITLE": "A book",
            "EDITOR": "Lee, Ann", "DATE": "2018",
        ])
        guard case .chapter(let single) = APAStyler.style(one) else { return XCTFail("Expected chapter") }
        XCTAssertEqual(single.editors, "A. Lee (Ed.)", "one editor is unchanged")
    }

    func testTwoLetterGivenNameIsInitialisedLikeAnyOtherName() {
        XCTAssertEqual(formatInitials("Bo"), "B.", "a two-letter name is a name, not a pair of initials")
        XCTAssertEqual(formatInitials("Bo Ra"), "B. R.")
        XCTAssertEqual(formatInitials("J."), "J.", "an initial that is already written stays")
        XCTAssertEqual(formatInitials("J"), "J.")
        XCTAssertEqual(formatInitials("A. B."), "A. B.")

        let entry = makeEntry(type: "BOOK", fields: [
            "AUTHOR": "Zed, Ann and Abel, Bo", "TITLE": "T", "DATE": "2010",
        ])
        guard case .book(let book) = APAStyler.style(entry) else { return XCTFail("Expected book") }
        XCTAssertEqual(book.authors, "Zed, A., & Abel, B.")
    }

    func testEntryWithoutAuthorIsCitedByItsEditors() {
        for (editor, parenthetical, narrative) in [
            ("Lee, Ann and Kim, Bo", "(Lee & Kim, 2018)", "Lee and Kim (2018)"),
            ("Lee, Ann", "(Lee, 2018)", "Lee (2018)"),
            ("Lee, Ann and Kim, Bo and Park, Cy", "(Lee et al., 2018)", "Lee et al. (2018)"),
            ("Lee, Ann and others", "(Lee et al., 2018)", "Lee et al. (2018)"),
        ] {
            let entry = makeEntry(type: "COLLECTION", fields: ["EDITOR": editor, "TITLE": "A volume", "DATE": "2018"])
            XCTAssertEqual(APAStyler.formatCitation(entry), parenthetical)
            XCTAssertEqual(APAStyler.formatNarrativeCitation(entry), narrative)
        }

        let both = makeEntry(type: "INCOLLECTION", fields: [
            "AUTHOR": "Roe, Jan", "EDITOR": "Lee, Ann and Kim, Bo", "TITLE": "A chapter", "DATE": "2018",
        ])
        XCTAssertEqual(APAStyler.formatCitation(both), "(Roe, 2018)", "an author still comes first")

        let neither = makeEntry(type: "COLLECTION", fields: ["TITLE": "A volume", "DATE": "2018"])
        XCTAssertEqual(APAStyler.formatCitation(neither), "(Unknown, 2018)", "no author and no editor is unchanged")
    }

    func testPublisherThatIsTheAuthorIsOmitted() {
        for publisher in ["Acme Institute", "{Acme Institute}", " Acme Institute "] {
            let fields = ["AUTHOR": "{Acme Institute}", "TITLE": "A guide", "DATE": "2020", "PUBLISHER": publisher]
            guard case .book(let book) = APAStyler.style(makeEntry(type: "BOOK", fields: fields)) else { return XCTFail("Expected book") }
            XCTAssertNil(book.publisher, publisher)
            guard case .online(let software) = APAStyler.style(makeEntry(type: "SOFTWARE", fields: fields)) else { return XCTFail("Expected online") }
            XCTAssertNil(software.publisher, publisher)
            var chapterFields = fields
            chapterFields["BOOKTITLE"] = "A book"
            guard case .chapter(let chapter) = APAStyler.style(makeEntry(type: "INBOOK", fields: chapterFields)) else { return XCTFail("Expected chapter") }
            XCTAssertNil(chapter.publisher, publisher)
        }

        let other = makeEntry(type: "BOOK", fields: [
            "AUTHOR": "{Acme Institute}", "TITLE": "A guide", "DATE": "2020", "PUBLISHER": "Acme Press",
        ])
        guard case .book(let kept) = APAStyler.style(other) else { return XCTFail("Expected book") }
        XCTAssertEqual(kept.publisher, "Acme Press", "a different publisher is printed")

        let noAuthor = makeEntry(type: "BOOK", fields: ["TITLE": "A guide", "DATE": "2020", "PUBLISHER": "Acme Press"])
        guard case .book(let anonymous) = APAStyler.style(noAuthor) else { return XCTFail("Expected book") }
        XCTAssertEqual(anonymous.publisher, "Acme Press")
    }

    func testInPressStandsInForAMissingDate() {
        for state in ["inpress", "{inpress}", "InPress"] {
            let entry = makeEntry(type: "ARTICLE", fields: [
                "AUTHOR": "Lee, Ann", "TITLE": "T", "JOURNALTITLE": "J", "PUBSTATE": state,
            ])
            guard case .article(let article) = APAStyler.style(entry) else { return XCTFail("Expected article") }
            XCTAssertEqual(article.date, "in press", state)
            XCTAssertEqual(APAStyler.formatCitation(entry), "(Lee, in press)", state)
            XCTAssertEqual(APAStyler.formatNarrativeCitation(entry), "Lee (in press)", state)
        }

        let dated = makeEntry(type: "ARTICLE", fields: [
            "AUTHOR": "Lee, Ann", "TITLE": "T", "JOURNALTITLE": "J", "PUBSTATE": "inpress", "DATE": "2020",
        ])
        guard case .article(let withDate) = APAStyler.style(dated) else { return XCTFail("Expected article") }
        XCTAssertEqual(withDate.date, "2020", "a date that is given is printed")
        XCTAssertEqual(APAStyler.formatCitation(dated), "(Lee, 2020)")

        for fields in [["AUTHOR": "Lee, Ann", "TITLE": "T"], ["AUTHOR": "Lee, Ann", "TITLE": "T", "PUBSTATE": "submitted"]] {
            let entry = makeEntry(type: "ARTICLE", fields: fields)
            guard case .article(let article) = APAStyler.style(entry) else { return XCTFail("Expected article") }
            XCTAssertEqual(article.date, "n.d.")
            XCTAssertEqual(APAStyler.formatCitation(entry), "(Lee, n.d.)")
        }
    }

    func testTranslatedBookCarriesItsTranslatorAndOriginalYear() {
        let fields = [
            "AUTHOR": "Roe, Jan", "TITLE": "The Book", "TRANSLATOR": "Cole, Mai",
            "DATE": "1952", "ORIGDATE": "1936", "PUBLISHER": "Acme Press",
        ]
        let entry = makeEntry(type: "BOOK", fields: fields)
        guard case .book(let book) = APAStyler.style(entry) else { return XCTFail("Expected book") }
        XCTAssertEqual(book.translators, "M. Cole")
        XCTAssertEqual(book.translatorNote, "M. Cole, Trans.")
        XCTAssertEqual(book.originalYear, "1936")
        XCTAssertEqual(book.originalPublicationNote, "(Original work published 1936)")
        XCTAssertEqual(APAStyler.formatCitation(entry), "(Roe, 1936/1952)")
        XCTAssertEqual(APAStyler.formatNarrativeCitation(entry), "Roe (1936/1952)")

        var pair = fields
        pair["TRANSLATOR"] = "Cole, Mai and Dale, Bo"
        guard case .book(let two) = APAStyler.style(makeEntry(type: "BOOK", fields: pair)) else { return XCTFail("Expected book") }
        XCTAssertEqual(two.translatorNote, "M. Cole & B. Dale, Trans.")

        var plain = fields
        plain["TRANSLATOR"] = nil
        plain["ORIGDATE"] = nil
        let untranslated = makeEntry(type: "BOOK", fields: plain)
        guard case .book(let ordinary) = APAStyler.style(untranslated) else { return XCTFail("Expected book") }
        XCTAssertNil(ordinary.translatorNote)
        XCTAssertNil(ordinary.originalPublicationNote)
        XCTAssertEqual(APAStyler.formatCitation(untranslated), "(Roe, 1952)")
    }

    func testOriginalYearNeedsADifferentPublicationYear() {
        // The original year is printed only beside a publication year it differs from.
        for (date, origdate) in [("1952", "1952"), ("1952-03", "1952"), ("", "1936"), ("1952", ""), ("1952", "early")] {
            var fields = ["AUTHOR": "Roe, Jan", "TITLE": "The Book", "ORIGDATE": origdate]
            if !date.isEmpty { fields["DATE"] = date }
            let entry = makeEntry(type: "BOOK", fields: fields)
            guard case .book(let book) = APAStyler.style(entry) else { return XCTFail("Expected book") }
            XCTAssertNil(book.originalYear, "\(date) / \(origdate)")
            XCTAssertFalse(APAStyler.formatCitation(entry).contains("/"), "\(date) / \(origdate)")
        }

        let full = makeEntry(type: "BOOK", fields: [
            "AUTHOR": "Roe, Jan", "TITLE": "The Book", "DATE": "1952-03-01", "ORIGDATE": "1936-05",
        ])
        XCTAssertEqual(APAStyler.formatCitation(full), "(Roe, 1936/1952)", "only the years are cited")
    }

    // MARK: - Three or more names after "In" and before "Trans." (macdoc#394)

    func testEditorsAfterInTakeAnAmpersandBeforeTheLastName() {
        for (editor, expected) in [
            ("Lee, Ann", "A. Lee (Ed.)"),
            ("Lee, Ann and Kim, Bo", "A. Lee & B. Kim (Eds.)"),
            ("Lee, Ann and Kim, Bo and Park, Cy", "A. Lee, B. Kim, & C. Park (Eds.)"),
            ("Lee, Ann and Kim, Bo and Park, Cy and Dale, Di", "A. Lee, B. Kim, C. Park, & D. Dale (Eds.)"),
        ] {
            let entry = makeEntry(type: "INCOLLECTION", fields: [
                "AUTHOR": "Roe, Jan", "TITLE": "A chapter", "BOOKTITLE": "A book", "EDITOR": editor, "DATE": "2018",
            ])
            guard case .chapter(let chapter) = APAStyler.style(entry) else { return XCTFail("Expected chapter") }
            XCTAssertEqual(chapter.editors, expected, editor)
        }
    }

    func testNamesInRunningOrderAreJoinedLikeAuthors() {
        let names = parseNameList("Lee, Ann and Kim, Bo and Park, Cy and Dale, Di")
        XCTAssertEqual(formatNamesForIn([]), "")
        XCTAssertEqual(formatNamesForIn(Array(names.prefix(1))), "A. Lee")
        XCTAssertEqual(formatNamesForIn(Array(names.prefix(2))), "A. Lee & B. Kim", "two names: no comma")
        XCTAssertEqual(formatNamesForIn(Array(names.prefix(3))), "A. Lee, B. Kim, & C. Park")
        XCTAssertEqual(formatNamesForIn(names), "A. Lee, B. Kim, C. Park, & D. Dale")
    }

    func testThreeTranslatorsTakeAnAmpersandBeforeTheLastName() {
        let entry = makeEntry(type: "BOOK", fields: [
            "AUTHOR": "Roe, Jan", "TITLE": "The Book", "TRANSLATOR": "Cole, Mai and Dale, Bo and Park, Cy",
            "DATE": "1952", "ORIGDATE": "1936",
        ])
        guard case .book(let book) = APAStyler.style(entry) else { return XCTFail("Expected book") }
        XCTAssertEqual(book.translators, "M. Cole, B. Dale, & C. Park")
        XCTAssertEqual(book.translatorNote, "M. Cole, B. Dale, & C. Park, Trans.")
    }

    // MARK: - Limits of the translator, original year and short-name rules (macdoc#394)

    func testChapterAndArticleDoNotReadTranslatorOrOriginalYear() {
        // Only the types laid out as a book read TRANSLATOR and ORIGDATE. A chapter
        // and an article cite the publication year alone, as they did before.
        for type in ["INCOLLECTION", "INBOOK", "ARTICLE"] {
            let entry = makeEntry(type: type, fields: [
                "AUTHOR": "Roe, Jan", "TITLE": "A study", "BOOKTITLE": "A book", "JOURNALTITLE": "Journal of Fixtures",
                "TRANSLATOR": "Cole, Mai", "DATE": "1952", "ORIGDATE": "1936",
            ])
            XCTAssertEqual(APAStyler.formatCitation(entry), "(Roe, 1952)", type)
            XCTAssertEqual(APAStyler.formatNarrativeCitation(entry), "Roe (1952)", type)
        }
    }

    func testTwoCapitalLettersAsAGivenNameStillPrintAsWritten_todaysBehaviourNotAClaimOfCorrectness() {
        // "JK" is taken as initials already written and gets one period. Whether it
        // should read "J. K." is open; this only keeps a change from going unnoticed.
        XCTAssertEqual(formatInitials("JK"), "JK.")
        let entry = makeEntry(type: "BOOK", fields: ["AUTHOR": "Roe, JK", "TITLE": "T", "DATE": "2010"])
        guard case .book(let book) = APAStyler.style(entry) else { return XCTFail("Expected book") }
        XCTAssertEqual(book.authors, "Roe, JK.")
    }

    func testEveryBookLikeTypeReadsTranslatorAndOriginalYear() {
        for type in ["COLLECTION", "PROCEEDINGS", "REFERENCE"] {
            let entry = makeEntry(type: type, fields: [
                "EDITOR": "Lee, Ann", "TITLE": "The Volume", "TRANSLATOR": "Cole, Mai",
                "DATE": "1952", "ORIGDATE": "1936", "PUBLISHER": "Acme Press",
            ])
            guard case .book(let book) = APAStyler.style(entry) else { return XCTFail("Expected book for \(type)") }
            XCTAssertEqual(book.translatorNote, "M. Cole, Trans.", type)
            XCTAssertEqual(book.originalPublicationNote, "(Original work published 1936)", type)
            XCTAssertEqual(APAStyler.formatCitation(entry), "(Lee, 1936/1952)", type)
            XCTAssertEqual(APAStyler.formatNarrativeCitation(entry), "Lee (1936/1952)", type)
        }
    }

    // MARK: - Editors that open a reference keep the period of the last name

    func testEditorsThatOpenAReferenceKeepThePeriodBeforeTheLabel() {
        for (editor, expected) in [
            ("Lee, Ann", "Lee, A. (Ed.)."),
            ("Lee, Ann and Kim, Bo", "Lee, A., & Kim, B. (Eds.)."),
            ("Lee, Ann and Kim, Bo and Park, Cy", "Lee, A., Kim, B., & Park, C. (Eds.)."),
            ("Lee, Ann and Kim, Bo Ra", "Lee, A., & Kim, B. R. (Eds.)."),
            ("Lee, Ann and Kim, B. R.", "Lee, A., & Kim, B. R. (Eds.)."),
            ("Lee, Ann and Kim, Bo-Ra", "Lee, A., & Kim, B.-R. (Eds.)."),
            ("Lee, Ann and Kim, Jr., Bo", "Lee, A., & Kim, B., Jr. (Eds.)."),
        ] {
            let entry = makeEntry(type: "COLLECTION", fields: ["EDITOR": editor, "TITLE": "A handbook", "DATE": "2018"])
            XCTAssertEqual(formatAuthorsString(entry), expected, editor)
        }

        // More than twenty editors: the ellipsis form ends the same way.
        let many = (1...21).map { "Fam\($0), Ann" }.joined(separator: " and ")
        let long = formatAuthorsString(makeEntry(type: "COLLECTION", fields: ["EDITOR": many, "TITLE": "T", "DATE": "2018"]))
        XCTAssertTrue(long.hasSuffix("Fam19, A., . . . Fam21, A. (Eds.)."), long)
    }

    func testANameWithoutInitialsGetsNoPeriodBeforeTheEditorLabel() {
        // The period belongs to an initial or a suffix. A group name, or a family
        // name alone, has none of its own and gets none here.
        for (editor, expected) in [
            ("{Acme Board}", "Acme Board (Ed.)."),
            ("Plato", "Plato (Ed.)."),
            ("Lee, Ann and {Acme Board}", "Lee, A., & Acme Board (Eds.)."),
            // A group name that ends in a period keeps it: it is part of the name.
            ("{Acme \\& Co.}", "Acme & Co. (Ed.)."),
        ] {
            let entry = makeEntry(type: "COLLECTION", fields: ["EDITOR": editor, "TITLE": "A handbook", "DATE": "2018"])
            XCTAssertEqual(formatAuthorsString(entry), expected, editor)
        }
    }

    func testEveryEntryTypeOpensWithTheSameEditors() {
        for type in ["BOOK", "COLLECTION", "PROCEEDINGS", "REFERENCE", "MVCOLLECTION", "MVBOOK", "REPORT", "MISC"] {
            let entry = makeEntry(type: type, fields: ["EDITOR": "Lee, Ann and Kim, Bo", "TITLE": "A handbook", "DATE": "2018"])
            XCTAssertEqual(formatAuthorsString(entry), "Lee, A., & Kim, B. (Eds.).", type)
        }
        let entry = makeEntry(type: "COLLECTION", fields: ["EDITOR": "Lee, Ann and Kim, Bo", "TITLE": "A handbook", "DATE": "2018"])
        guard case .book(let book) = APAStyler.style(entry) else { return XCTFail("Expected book") }
        XCTAssertEqual(book.authors, "Lee, A., & Kim, B. (Eds.).")
    }

    func testAuthorsStillEndInExactlyOnePeriod() {
        // With an author the editors do not open the reference and no label is printed.
        let many = (1...21).map { "Fam\($0), Ann" }.joined(separator: " and ")
        for (author, expected) in [
            ("Lee, Ann", "Lee, A."),
            ("Lee, Ann and Kim, Bo", "Lee, A., & Kim, B."),
            ("Lee, Ann and Kim, Bo and Park, Cy", "Lee, A., Kim, B., & Park, C."),
            ("Lee, Ann and Kim, Jr., Bo", "Lee, A., & Kim, B., Jr."),
            ("{Acme Board}", "Acme Board."),
            ("{Acme \\& Co.}", "Acme & Co."),
            ("Plato", "Plato."),
        ] {
            let entry = makeEntry(type: "BOOK", fields: ["AUTHOR": author, "EDITOR": "Park, Cy", "TITLE": "T", "DATE": "2018"])
            XCTAssertEqual(formatAuthorsString(entry), expected, author)
        }
        let long = formatAuthorsString(makeEntry(type: "BOOK", fields: ["AUTHOR": many, "TITLE": "T", "DATE": "2018"]))
        XCTAssertTrue(long.hasSuffix("Fam19, A., . . . Fam21, A."), long)
        XCTAssertFalse(long.hasSuffix(".."), long)
        XCTAssertEqual(formatAuthorsString(makeEntry(type: "BOOK", fields: ["TITLE": "T", "DATE": "2018"])), "")
        XCTAssertEqual(formatAuthorsString(makeEntry(type: "BOOK", fields: ["EDITOR": "", "TITLE": "T", "DATE": "2018"])), "")
    }
}
