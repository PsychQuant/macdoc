import Foundation
import ArgumentParser
import BibAPAToHTML

// MARK: - File Validation

/// Validate that a file exists and return its URL.
func validatedInputURL(_ path: String) throws -> URL {
    let url = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw ValidationError("找不到輸入檔案: \(path)")
    }
    return url
}

// MARK: - String Output

/// Write a string to a file or stdout.
/// Status message is written to stderr when writing to a file.
func writeStringOutput(_ content: String, to outputPath: String?) throws {
    if let outputPath = outputPath {
        let outputURL = URL(fileURLWithPath: outputPath)
        try content.write(to: outputURL, atomically: true, encoding: .utf8)
        FileHandle.standardError.write(
            Data("已寫入: \(outputURL.path)\n".utf8)
        )
    } else {
        print(content)
    }
}

// MARK: - Bib Helpers

/// Check the complete input before filtering keys, printing or updating a file.
func checkedBibFile(at path: String) throws -> BibFile {
    try checkedBibInput(at: path).file
}

func checkedBibInput(at path: String) throws -> BibParseResult {
    let parsed = try BibParser.parseWithRanges(filePath: path)
    let unread = parsed.unreadEntryLines
    if !unread.isEmpty {
        let lines = unread.prefix(5).map { "第 \($0) 行" }.joined(separator: "、")
        throw ValidationError("\(lines)的 entry 讀不出來（共 \(unread.count) 筆），請檢查引號與大括號是否成對、@ 類型後面是否有「{」和 key、每個欄位是否都有名稱、「=」和值。沒有大括號的值裡有「%」或「=」時，請加上大括號；條目外的文字像欄位或條目時（例如「Version = 3」、「@todo (check)」），請在行首加上 %")
    }
    return parsed
}

/// Load and optionally filter bib entries from a .bib file.
func loadBibEntries(from path: String, filterKeys: [String] = []) throws -> [BibEntry] {
    let inputURL = try validatedInputURL(path)
    let bibFile = try checkedBibFile(at: inputURL.path)
    var entries = bibFile.entries

    if !filterKeys.isEmpty {
        let keySet = Set(filterKeys)
        entries = entries.filter { keySet.contains($0.key) }
        if entries.isEmpty {
            throw ValidationError("找不到指定的 entry keys: \(filterKeys.joined(separator: ", "))")
        }
    }

    return entries
}

/// Build a full APA 7 HTML document with DOCTYPE, head, CSS, and body.
func buildAPAFullHTML(entries: [BibEntry], css: CSSStyle) -> String {
    let cssString = css == .minimal ? APACSS.minimal : APACSS.web
    let body = BibToAPAHTMLFormatter.formatReferenceList(entries)
    return """
    <!DOCTYPE html>
    <html lang="en">
    <head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>APA 7 References</title>
    <style>
    \(cssString)
    </style>
    </head>
    <body>
    <div class="apa-reference-list">
    \(body)
    </div>
    </body>
    </html>
    """
}

// MARK: - CSS Style Enum

/// Unified CSS style for all HTML-outputting converters.
/// - bib: `minimal` (academic) or `web` (modern)
/// - srt: `dark` (dark theme) or `light` (print-friendly)
enum CSSStyle: String, ExpressibleByArgument, CaseIterable {
    case minimal
    case web
    case dark
    case light
}
