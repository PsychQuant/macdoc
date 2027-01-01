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
        /// Unchecked parts without which the document cannot be said to follow the
        /// schema: the main one, one in Strict WordprocessingML, one that could be
        /// checked in the original, and one beyond libxml2's limits: more than 256
        /// levels or, in some versions, a text over 10 MB.
        public internal(set) var missedParts: [String] = []
        /// Parts with an `mc:Choice` for a newer version of Word that these schemas do
        /// not describe; what older versions show instead was checked.
        public internal(set) var partsWithSkippedChoices: [String] = []
    }

    private let validator: PartValidator
    private let maximumBytes: Int

    public init(schemas: SchemaSet) {
        // libxml2's tree of many small elements takes about 20 times the bytes it is
        // read from, and both files are in memory.
        self.init(schemas: schemas, maximumBytes: 256 * 1024 * 1024)
    }

    init(schemas: SchemaSet, maximumBytes: Int) {
        validator = PartValidator(schemas: schemas)
        self.maximumBytes = maximumBytes
    }

    /// With `original`, checks only the parts that differ from it, and reports only
    /// what it does not have.
    ///
    /// Two versions are compared by element and kind of violation, not by position,
    /// which moves when text is added. So a violation that goes away in one place and
    /// comes up the same in another counts as the old one.
    public func check(_ url: URL, original: URL? = nil) throws -> Report {
        let (parts, main) = try xmlParts(of: url), before = try original.map { try xmlParts(of: $0).parts } ?? [:]
        var report = Report()
        if parts[main] == nil { report.missedParts.append(main) }
        for (name, data) in parts.sorted(by: { $0.key < $1.key }) where before[name] != data {
            let old = before[name].flatMap { check($0, part: name) }
            guard let result = check(data, part: name) else {
                report.uncheckedParts.append(name)
                if name == main || old != nil || Self.isWordprocessing(data) { report.missedParts.append(name) }
                continue
            }
            report.checkedParts.append(name)
            if result.hasSkippedChoice { report.partsWithSkippedChoices.append(name) }
            let (new, known) = Self.compare(result.findings, with: old?.findings ?? [])
            // A child is not missing as well when it has just been put in the wrong place.
            let emptied = Set(new.filter { $0.violation.kind == .unexpectedElement }.map { Self.parent(of: $0.violation.path) })
            report.violations += new.filter { !($0.mayFollowFromRemoval && emptied.contains($0.violation.path)) }.map(\.violation)
            report.knownViolations += known.filter { !$0.mayFollowFromRemoval }.count
            let unchanged = Set((old?.findings ?? []).compactMap(\.unchecked))
            if result.isIncomplete || old?.isIncomplete == true || !known.allSatisfy({ $0.unchecked.map(unchanged.contains) ?? true }) {
                report.incompleteParts.append(name)
            }
        }
        return report
    }

    private static func parent(of path: String) -> String {
        String(path[..<(path.lastIndex(of: "/") ?? path.startIndex)])
    }

    private static func isWordprocessing(_ data: Data) -> Bool {
        [SchemaSet.wordprocessing, "http://purl.oclc.org/ooxml/wordprocessingml/main"].contains(PartDocument.rootNamespace(of: data))
    }

    /// Nil for a part these schemas do not describe, or one that is beyond libxml2's limits.
    private func check(_ data: Data, part: String) -> PartValidator.Result? {
        do {
            let document = try PartDocument(data)
            guard document.root.namespace == SchemaSet.wordprocessing else { return nil }
            return validator.findings(in: document, part: part)
        } catch is PartDocument.BeyondLimits {
            return nil
        } catch {
            let message = (error as? PartDocument.Malformed)?.message ?? "\(error)"
            let violation = SchemaViolation(part: part, path: "/", kind: .malformedXML, message: message)
            // `Data.hashValue` covers only the beginning.
            var hasher = Hasher()
            data.withUnsafeBytes { hasher.combine(bytes: $0) }
            return .init(findings: [.init(violation: violation, identity: message, context: 0, unchecked: hasher.finalize())])
        }
    }

    private typealias Finding = PartValidator.Finding

    private static func compare(_ findings: [Finding], with old: [Finding]) -> (new: [Finding], known: [Finding]) {
        struct Exact: Hashable { let identity: String, context: Int }
        var exact: [Exact: Int] = [:], left: [String: Int] = [:]
        for finding in old {
            exact[Exact(identity: finding.identity, context: finding.context), default: 0] += 1
            left[finding.identity, default: 0] += 1
        }
        // The ones nothing has changed around are the old ones; then any other.
        var new: [Finding] = [], known: [Finding] = []
        let rest = findings.filter { finding in
            let key = Exact(identity: finding.identity, context: finding.context)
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

    /// The parts whose names end in `.xml`, and the name of the main one.
    private func xmlParts(of url: URL) throws -> (parts: [String: Data], main: String) {
        do {
            let archive = try Archive(url: url, accessMode: .read)
            var parts: [String: Data] = [:], total = 0
            func isWanted(_ path: String) -> Bool {
                path == Self.packageRelationships || ((path as NSString).pathExtension.lowercased() == "xml" && path != "[Content_Types].xml")
            }
            for entry in archive where entry.type == .file && isWanted(entry.path) {
                var data = Data()
                _ = try archive.extract(entry) { chunk in
                    data.append(chunk)
                    total += chunk.count
                    guard total <= maximumBytes else { throw DocxSchemaError.packageTooLarge(url.path, megabytes: maximumBytes / 1_048_576) }
                }
                // Two parts of one name would leave one unchecked.
                guard parts.updateValue(data, forKey: entry.path) == nil else { throw DocxSchemaError.unreadablePackage(url.path) }
            }
            let relationships = parts.removeValue(forKey: Self.packageRelationships)
            return (parts, relationships.flatMap(Self.mainPart) ?? "word/document.xml")
        } catch let error as DocxSchemaError {
            throw error
        } catch {
            throw DocxSchemaError.unreadablePackage(url.path)
        }
    }

    private static let packageRelationships = "_rels/.rels"

    private static func mainPart(in relationships: Data) -> String? {
        guard let document = try? PartDocument(relationships) else { return nil }
        defer { withExtendedLifetime(document) {} }
        guard let main = document.root.childElements.first(where: { $0.attribute("Type", namespace: nil)?.hasSuffix("/officeDocument") == true }),
              let target = main.attribute("Target", namespace: nil) else { return nil }
        // Relative to the package's root, where `./` and `../` lead nowhere else.
        var steps: [Substring] = []
        for step in target.split(separator: "/") where step != "." {
            if step == ".." { _ = steps.popLast() } else { steps.append(step) }
        }
        return steps.joined(separator: "/")
    }
}
