import CLibXML2
import Foundation

/// Finds every violation in one part.
struct PartValidator {
    struct Finding {
        let violation: SchemaViolation
        /// What makes two findings the same one in two versions of a part.
        let identity: String
        /// A hash of the XML around it, to tell which of several same ones is the old one.
        let context: Int
        /// A hash of the element itself when what it holds is not checked, because it
        /// does not belong where it is.
        var unchecked: Int?
        /// Whether something was taken out of the element before it was found to
        /// lack a child, which may be the one it lacks.
        var mayFollowFromRemoval = false
    }

    struct Result {
        var findings: [Finding] = []
        /// Whether the search was given up before the end.
        var isIncomplete = false
        var hasSkippedChoice = false
    }

    /// Rounds of taking out what does not belong; see `findings(in:part:)`.
    static let maximumRounds = 200

    let schemas: SchemaSet

    /// libxml2 stops checking an element's children at the first one that does not
    /// belong, so an old mistake would hide every new one after it. Each round takes
    /// those children out, and the next one checks what was behind them.
    func findings(in document: PartDocument, part: String) -> Result {
        document.notePositions()
        document.resolveCompatibility(known: schemas.namespaces)
        var result = Result(hasSkippedChoice: document.hasSkippedChoice)
        var takenOut: [Node: Set<String>] = [:]
        for round in 1... {
            guard let found = validate(document) else {
                result.isIncomplete = true
                return result
            }
            let errors = Self.withoutRepeats(found)
            // The tree stays as it is within a round, and many findings can share a parent.
            var contexts: [Node: Int] = [:]
            func finding(_ error: RawError) -> Finding {
                self.finding(error, part: part, takenOut: takenOut[error.node] ?? [], contexts: &contexts)
            }
            let misplaced = errors.filter { $0.kind == .unexpectedElement && $0.node != document.root }.flatMap(Self.withRepeats)
            result.findings += misplaced.map(finding)
            if misplaced.isEmpty || round == Self.maximumRounds {
                result.isIncomplete = !misplaced.isEmpty
                result.findings += errors.filter { $0.kind != .unexpectedElement || $0.node == document.root }.map { error in
                    var found = finding(error)
                    found.mayFollowFromRemoval = error.kind == .missingElement && takenOut[error.node] != nil
                    return found
                }
                return result
            }
            for error in misplaced {
                if let parent = error.node.pointee.parent { takenOut[parent, default: []].insert(error.node.expandedName) }
                document.remove(error.node)
            }
        }
        return result
    }

    /// The same error for the elements of the same name right after it: they come
    /// up where nothing has changed about what may follow.
    private static func withRepeats(_ error: RawError) -> [RawError] {
        var errors = [error]
        var next = xmlNextElementSibling(error.node)
        while let node = next, node.localName == error.node.localName, node.namespace == error.node.namespace {
            errors.append(RawError(node: node, kind: error.kind, code: error.code, message: error.message))
            next = xmlNextElementSibling(node)
        }
        return errors
    }

    private struct RawError {
        let node: Node
        let kind: SchemaViolation.Kind
        let code: UInt32
        let message: String
    }

    private final class ErrorLog {
        var errors: [RawError] = []
        let root: Node

        init(root: Node) { self.root = root }
    }

    /// Nil when libxml2 could not check the document.
    private func validate(_ document: PartDocument) -> [RawError]? {
        let log = ErrorLog(root: document.root)
        let context = xmlSchemaNewValidCtxt(schemas.schema)
        defer { xmlSchemaFreeValidCtxt(context) }
        xmlSchemaSetValidStructuredErrors(context, { pointer, error in
            guard let pointer, let error = error?.pointee else { return }
            let log = Unmanaged<ErrorLog>.fromOpaque(pointer).takeUnretainedValue()
            var node = error.node?.assumingMemoryBound(to: xmlNode.self) ?? log.root
            if node.pointee.type == XML_ATTRIBUTE_NODE, let owner = node.pointee.parent { node = owner }
            let message = error.message.map { String(cString: $0) } ?? "", code = UInt32(bitPattern: error.code)
            log.errors.append(RawError(node: node, kind: PartValidator.kind(code, message), code: code, message: message))
        }, Unmanaged.passUnretained(log).toOpaque())
        return xmlSchemaValidateDoc(context, document.document) < 0 ? nil : log.errors
    }

    private static func kind(_ code: UInt32, _ message: String) -> SchemaViolation.Kind {
        switch code {
        case XML_SCHEMAV_ELEMENT_CONTENT.rawValue: return message.contains("Missing child element") ? .missingElement : .unexpectedElement
        case XML_SCHEMAV_CVC_ELT_1.rawValue: return .unexpectedElement
        case XML_SCHEMAV_CVC_COMPLEX_TYPE_3_2_1.rawValue, XML_SCHEMAV_CVC_COMPLEX_TYPE_3_2_2.rawValue: return .unexpectedAttribute
        case XML_SCHEMAV_CVC_COMPLEX_TYPE_4.rawValue: return .missingAttribute
        case XML_SCHEMAV_CVC_DATATYPE_VALID_1_2_1.rawValue...XML_SCHEMAV_CVC_ENUMERATION_VALID.rawValue: return .invalidValue
        default: return .other
        }
    }

    /// A wrong value is reported twice, once with the rule it breaks and once with
    /// its type; keeps the first.
    private static func withoutRepeats(_ errors: [RawError]) -> [RawError] {
        errors.enumerated().filter { index, error in
            guard error.code == XML_SCHEMAV_CVC_DATATYPE_VALID_1_2_1.rawValue, index > 0 else { return true }
            let previous = errors[index - 1]
            return !(previous.kind == .invalidValue && previous.code != error.code && previous.node == error.node
                && Self.subject(previous.message) == Self.subject(error.message))
        }.map(\.element)
    }

    /// `Element '…', attribute '…'`, which libxml2 puts before the message proper.
    private static func subject(_ message: String) -> String {
        message.components(separatedBy: "': ").first ?? message
    }

    /// The elements an element lacks where they belong but has elsewhere. When such
    /// a one goes away for good, that is a new mistake.
    private static func misplacedOnes(_ error: RawError, takenOut: Set<String>) -> String {
        let present = takenOut.union(error.node.childElements.map(\.expandedName))
        return present.filter { name in
            ["\(name) ", "\(name),"].contains { error.message.contains($0) }
        }.sorted().joined(separator: " ")
    }

    private static let prefixes = [
        SchemaSet.wordprocessing: "w",
        "http://schemas.openxmlformats.org/drawingml/2006/main": "a",
        "http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing": "wp",
        "http://schemas.openxmlformats.org/drawingml/2006/picture": "pic",
        "http://schemas.openxmlformats.org/officeDocument/2006/math": "m",
        "http://schemas.openxmlformats.org/officeDocument/2006/relationships": "r",
        "http://www.w3.org/XML/1998/namespace": "xml",
    ]

    private func finding(_ error: RawError, part: String, takenOut: Set<String>, contexts: inout [Node: Int]) -> Finding {
        var message = error.message.trimmingCharacters(in: .whitespacesAndNewlines)
        for (namespace, prefix) in Self.prefixes { message = message.replacingOccurrences(of: "{\(namespace)}", with: "\(prefix):") }
        let detail: String
        switch error.kind {
        // What could have come instead depends on the elements before it.
        case .unexpectedElement: detail = ""
        case .missingElement: detail = Self.misplacedOnes(error, takenOut: takenOut)
        default: detail = message
        }
        let around = error.node.pointee.parent.flatMap { $0.pointee.type == XML_ELEMENT_NODE ? $0 : nil } ?? error.node
        let context = contexts[around] ?? around.serialized.hashValue
        contexts[around] = context
        return Finding(violation: SchemaViolation(part: part, path: error.node.path, kind: error.kind, message: message),
                       identity: "\(error.kind) \(error.node.pathWithoutPositions) \(detail)", context: context,
                       unchecked: [.unexpectedElement, .other].contains(error.kind) ? error.node.serialized.hashValue : nil)
    }
}
