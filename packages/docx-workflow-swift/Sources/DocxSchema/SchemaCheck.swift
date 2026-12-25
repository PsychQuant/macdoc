import Foundation
import ZIPFoundation

/// Checks a .docx against the WordprocessingML schema.
///
/// Following the schema is not the same as opening in Word: Word refuses some
/// documents that follow it and opens some that do not.
public struct SchemaCheck {
    public struct Report: Equatable, Sendable {
        /// What does not follow the schema; with an original, only what is new.
        public internal(set) var violations: [SchemaViolation] = []
        /// How many the original has as well.
        public internal(set) var knownViolations = 0
        public internal(set) var checkedParts: [String] = []
        /// XML parts in another vocabulary, or in Strict WordprocessingML, which
        /// these schemas do not describe.
        public internal(set) var uncheckedParts: [String] = []
        /// Parts where something changed out of reach: inside an element that was
        /// already misplaced in the original, or after so many misplaced ones that
        /// the search was given up.
        public internal(set) var incompleteParts: [String] = []
    }

    private let validator: PartValidator

    public init(schemas: SchemaSet) {
        validator = PartValidator(schemas: schemas)
    }

    /// With `original`, checks only the parts that differ from it, and reports only
    /// what it does not have.
    ///
    /// Two versions are compared by element and kind of violation, not by position,
    /// which moves when text is added. So a violation that goes away in one place and
    /// comes up the same in another counts as the old one.
    public func check(_ url: URL, original: URL? = nil) throws -> Report {
        let parts = try Self.xmlParts(of: url), before = try original.map(Self.xmlParts) ?? [:]
        var report = Report()
        for (name, data) in parts.sorted(by: { $0.key < $1.key }) where before[name] != data {
            guard let result = check(data, part: name) else {
                report.uncheckedParts.append(name)
                continue
            }
            report.checkedParts.append(name)
            let old = before[name].flatMap { check($0, part: name) }
            let (new, known) = Self.compare(result.findings, with: old?.findings ?? [])
            report.violations += new.map(\.violation)
            report.knownViolations += known.count
            let unchanged = Set((old?.findings ?? []).compactMap(\.unchecked))
            if result.isIncomplete || old?.isIncomplete == true || !known.allSatisfy({ $0.unchecked.map(unchanged.contains) ?? true }) {
                report.incompleteParts.append(name)
            }
        }
        return report
    }

    /// Nil for a part these schemas do not describe.
    private func check(_ data: Data, part: String) -> PartValidator.Result? {
        do {
            let document = try PartDocument(data)
            guard document.root.namespace == SchemaSet.wordprocessing else { return nil }
            return validator.findings(in: document, part: part)
        } catch {
            let message = (error as? PartDocument.Malformed)?.message ?? "\(error)"
            let violation = SchemaViolation(part: part, path: "/", kind: .malformedXML, message: message)
            return .init(findings: [.init(violation: violation, identity: message, context: "", unchecked: nil)])
        }
    }

    private typealias Finding = PartValidator.Finding

    private static func compare(_ findings: [Finding], with old: [Finding]) -> (new: [Finding], known: [Finding]) {
        var exact: [String: Int] = [:], left: [String: Int] = [:]
        for finding in old {
            exact[finding.identity + "\0" + finding.context, default: 0] += 1
            left[finding.identity, default: 0] += 1
        }
        // The ones nothing has changed around are the old ones; then any other.
        var new: [Finding] = [], known: [Finding] = []
        let rest = findings.filter { finding in
            let key = finding.identity + "\0" + finding.context
            guard let count = exact[key], count > 0 else { return true }
            exact[key] = count - 1
            left[finding.identity]! -= 1
            known.append(finding)
            return false
        }
        for finding in rest {
            if let count = left[finding.identity], count > 0 {
                left[finding.identity] = count - 1
                known.append(finding)
            } else {
                new.append(finding)
            }
        }
        return (new, known)
    }

    // MARK: Package

    /// Far beyond any real document; a stop for files built to exhaust memory.
    private static let maximumBytes = 1024 * 1024 * 1024

    private static func xmlParts(of url: URL) throws -> [String: Data] {
        struct TooLarge: Error {}
        do {
            let archive = try Archive(url: url, accessMode: .read)
            var parts: [String: Data] = [:], total = 0
            for entry in archive where entry.type == .file && (entry.path as NSString).pathExtension.lowercased() == "xml" && entry.path != "[Content_Types].xml" {
                var data = Data()
                _ = try archive.extract(entry) { chunk in
                    data.append(chunk)
                    total += chunk.count
                    guard total <= maximumBytes else { throw TooLarge() }
                }
                // Two parts of one name would leave one unchecked.
                guard parts.updateValue(data, forKey: entry.path) == nil else { throw DocxSchemaError.unreadablePackage(url.path) }
            }
            return parts
        } catch {
            throw DocxSchemaError.unreadablePackage(url.path)
        }
    }
}
