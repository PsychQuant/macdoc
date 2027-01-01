import CLibXML2
import Foundation

typealias Node = UnsafeMutablePointer<xmlNode>

/// One XML part, as libxml2's tree.
///
/// A node is either in the tree or in `removed`, and is freed with it once. Nodes
/// taken out are kept until the end, because ones left in the tree may use a
/// namespace declared on them.
final class PartDocument {
    let document: xmlDocPtr
    let root: Node
    private var removed: [Node] = []
    /// Whether `resolveCompatibility` passed over an `mc:Choice`, such as the text
    /// box that current versions of Word show.
    private(set) var hasSkippedChoice = false

    static let compatibility = "http://schemas.openxmlformats.org/markup-compatibility/2006"

    struct Malformed: Error { let message: String }
    /// libxml2 stops at more than 256 levels, and some versions at a text over 10 MB.
    /// XML allows both.
    struct BeyondLimits: Error {}

    init(_ data: Data) throws {
        xmlInitParser()
        let parser = xmlNewParserCtxt()
        defer { xmlFreeParserCtxt(parser) }
        let options = XML_PARSE_NONET.rawValue | XML_PARSE_NOERROR.rawValue | XML_PARSE_NOWARNING.rawValue
        let read = data.withUnsafeBytes { bytes in
            xmlCtxtReadMemory(parser, bytes.bindMemory(to: CChar.self).baseAddress, Int32(clamping: bytes.count), nil, nil, Int32(options))
        }
        guard let read else {
            let message = xmlCtxtGetLastError(parser)?.pointee.message.map { String(cString: $0) } ?? ""
            if message.contains("XML_PARSE_HUGE") || message.contains("huge text node") { throw BeyondLimits() }
            throw Malformed(message: message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        // A package's parts may not have a document type.
        guard read.pointee.intSubset == nil, let root = xmlDocGetRootElement(read) else {
            xmlFreeDoc(read)
            throw Malformed(message: "document type declaration")
        }
        document = read
        self.root = root
    }

    deinit {
        removed.forEach(xmlFreeNode)
        xmlFreeDoc(document)
    }

    /// Takes over the node, which must be in the tree.
    func remove(_ node: Node) {
        xmlUnlinkNode(node)
        removed.append(node)
    }

    /// Puts an empty element where one is missing, so that what comes after it can be
    /// checked. Nil when memory runs out.
    func insertPlaceholder(_ expandedName: String, before sibling: Node) -> Node? {
        let parts = expandedName.dropFirst().split(separator: "}", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let node = xmlNewDocNode(document, nil, String(parts[1]), nil) else { return nil }
        if !parts[0].isEmpty {
            let namespace = String(parts[0])
            xmlSetNs(node, xmlSearchNsByHref(document, sibling, namespace) ?? xmlNewNs(node, namespace, "placeholder"))
        }
        xmlAddPrevSibling(sibling, node)
        return node
    }

    /// Reads no further than the root element, so it works for any size.
    static func rootNamespace(of data: Data) -> String? {
        data.withUnsafeBytes { bytes in
            let options = XML_PARSE_NONET.rawValue | XML_PARSE_NOERROR.rawValue | XML_PARSE_NOWARNING.rawValue
            guard let reader = xmlReaderForMemory(bytes.bindMemory(to: CChar.self).baseAddress, Int32(clamping: bytes.count), nil, nil, Int32(options)) else { return nil }
            defer { xmlFreeTextReader(reader) }
            while xmlTextReaderRead(reader) == 1 {
                if xmlTextReaderNodeType(reader) == Int32(XML_READER_TYPE_ELEMENT.rawValue) {
                    return xmlTextReaderConstNamespaceUri(reader).map { String(cString: $0) } ?? ""
                }
            }
            return nil
        }
    }

    // MARK: Positions

    /// Notes each element's place among its siblings of the same name, so that a
    /// path stays right after elements are taken out.
    func notePositions() { Self.notePositions(in: root) }

    private static func notePositions(in element: Node) {
        var counts: [String: Int] = [:]
        for child in element.childElements { counts[child.qualifiedName, default: 0] += 1 }
        var seen: [String: Int] = [:]
        for child in element.childElements {
            let name = child.qualifiedName
            seen[name, default: 0] += 1
            child.pointee._private = counts[name]! > 1 ? UnsafeMutableRawPointer(bitPattern: seen[name]!) : nil
            notePositions(in: child)
        }
    }

    // MARK: Markup compatibility

    /// Leaves what a reader that knows only `known` namespaces sees (ECMA-376
    /// Part 3): drops ignorable content and picks one branch of each
    /// `mc:AlternateContent`.
    func resolveCompatibility(known: Set<String>) {
        resolve(root, Compatibility(known: known))
    }

    private struct Compatibility {
        let known: Set<String>
        var ignorable: Set<String> = []
        /// `namespace name` or `namespace *`: ignorable elements whose content stays.
        var kept: Set<String> = []

        /// Word knows its own extensions (`w14` and the like) whether or not the
        /// document says that others may ignore them.
        func ignores(_ namespace: String) -> Bool {
            ignorable.contains(namespace) || namespace.hasPrefix("http://schemas.microsoft.com/office/")
        }
        func keepsContent(of node: Node) -> Bool {
            kept.contains("\(node.namespace) \(node.localName)") || kept.contains("\(node.namespace) *")
        }
    }

    private func resolve(_ element: Node, _ inherited: Compatibility) {
        var state = inherited
        func words(_ name: String) -> [Substring] {
            (element.attribute(name, namespace: Self.compatibility) ?? "").split(whereSeparator: \.isWhitespace)
        }
        func namespace(_ prefix: Substring) -> String? {
            xmlSearchNs(document, element, String(prefix))?.pointee.href.map { String(cString: $0) }
        }
        state.ignorable.formUnion(words("Ignorable").compactMap(namespace).filter { !state.known.contains($0) })
        for word in words("ProcessContent") {
            let parts = word.split(separator: ":")
            if parts.count == 2, let namespace = namespace(parts[0]) { state.kept.insert("\(namespace) \(parts[1])") }
        }
        var attribute = element.pointee.properties
        while let current = attribute {
            attribute = current.pointee.next
            let namespace = current.pointee.ns?.pointee.href.map { String(cString: $0) } ?? ""
            if namespace == Self.compatibility || state.ignores(namespace) { xmlRemoveProp(current) }
        }
        for child in element.childElements {
            resolve(child, state)
            if child.namespace == Self.compatibility, child.localName == "AlternateContent" {
                let branch = child.childElements.first { option in
                    option.localName == "Fallback" || (option.localName == "Choice" && requirements(of: option).allSatisfy(state.known.contains))
                }
                if child.childElements.contains(where: { $0.localName == "Choice" && $0 != branch }) { hasSkippedChoice = true }
                replace(child, withContentOf: branch)
            } else if state.ignores(child.namespace) {
                replace(child, withContentOf: state.keepsContent(of: child) ? child : nil)
            }
        }
    }

    private func requirements(of choice: Node) -> [String] {
        (choice.attribute("Requires", namespace: nil) ?? "").split(whereSeparator: \.isWhitespace).map { prefix in
            xmlSearchNs(document, choice, String(prefix))?.pointee.href.map { String(cString: $0) } ?? ""
        }
    }

    private func replace(_ element: Node, withContentOf source: Node?) {
        for child in source?.childElements ?? [] {
            xmlUnlinkNode(child)
            xmlAddPrevSibling(element, child)
        }
        remove(element)
    }
}

extension Node {
    var childElements: [Node] {
        var children: [Node] = []
        var child = pointee.children
        while let current = child {
            if current.pointee.type == XML_ELEMENT_NODE { children.append(current) }
            child = current.pointee.next
        }
        return children
    }

    var localName: String { pointee.name.map { String(cString: $0) } ?? "" }
    var namespace: String { pointee.ns?.pointee.href.map { String(cString: $0) } ?? "" }

    /// `{namespace}name`, as libxml2 writes it in messages.
    var expandedName: String { "{\(namespace)}\(localName)" }

    var qualifiedName: String {
        guard let prefix = pointee.ns?.pointee.prefix else { return localName }
        return "\(String(cString: prefix)):\(localName)"
    }

    func attribute(_ name: String, namespace: String?) -> String? {
        guard let value = namespace.map({ xmlGetNsProp(self, name, $0) }) ?? xmlGetNoNsProp(self, name) else { return nil }
        defer { xmlFree(value) }
        return String(cString: value)
    }

    /// The element's place in the part, as `PartDocument.notePositions` found it.
    var path: String { steps(indexed: true) }
    /// The same without positions.
    var pathWithoutPositions: String { steps(indexed: false) }

    private func steps(indexed: Bool) -> String {
        var steps: [String] = []
        var node: Node? = self
        while let current = node, current.pointee.type == XML_ELEMENT_NODE {
            let position = indexed ? Int(bitPattern: current.pointee._private) : 0
            steps.append(current.qualifiedName + (position > 0 ? "[\(position)]" : ""))
            node = current.pointee.parent
        }
        return "/" + steps.reversed().joined(separator: "/")
    }

    var serialized: String {
        guard let buffer = xmlBufferCreate() else { return "" }
        defer { xmlBufferFree(buffer) }
        xmlNodeDump(buffer, pointee.doc, self, 0, 0)
        return xmlBufferContent(buffer).map { String(cString: $0) } ?? ""
    }
}
