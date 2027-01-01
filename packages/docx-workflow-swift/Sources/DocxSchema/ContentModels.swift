import CLibXML2

/// What the schemas say about the children of an element: their order, and which of
/// them have to be there.
///
/// libxml2 reports the first missing child only, and names at most ten of those that
/// could come next. So which ones are missing is read from the schema files.
final class ContentModels {
    struct Child {
        let expandedName: String
        /// Whether every element of this kind has it, whatever else it holds. False for
        /// the members of a choice, even when one of them has to be there.
        let isRequired: Bool
        fileprivate let declaration: Node
    }

    /// Owned; the nodes below are in them.
    private let documents: [xmlDocPtr]
    /// Top-level definitions, as `element {namespace}name`.
    private var definitions: [String: Node] = [:]
    private var models: [Node: [Child]] = [:]

    /// Takes over the documents, one for each namespace.
    init(_ schemas: [xmlDocPtr]) {
        documents = schemas
        for schema in schemas {
            guard let root = xmlDocGetRootElement(schema) else { continue }
            for definition in root.childElements {
                guard let name = definition.attribute("name", namespace: nil) else { continue }
                definitions["\(Self.kind(definition)) {\(Self.targetNamespace(definition))}\(name)"] = definition
            }
        }
    }

    deinit { documents.forEach(xmlFreeDoc) }

    /// In the schema's order; empty for an element the schemas do not define.
    func children(of element: Node) -> [Child] {
        guard let declaration = declaration(of: element) else { return [] }
        if let model = models[declaration] { return model }
        let model = type(of: declaration).map(children(ofType:)) ?? []
        models[declaration] = model
        return model
    }

    private func declaration(of element: Node) -> Node? {
        let name = element.expandedName
        if let parent = element.pointee.parent, parent.pointee.type == XML_ELEMENT_NODE,
           let child = children(of: parent).first(where: { $0.expandedName == name }) { return child.declaration }
        // The root, or what an `xsd:any` lets in.
        return definitions["element \(name)"]
    }

    private func type(of declaration: Node) -> Node? {
        reference("type", kind: "type", on: declaration) ?? declaration.childElements.first { $0.localName == "complexType" }
    }

    private func children(ofType type: Node) -> [Child] {
        var children: [Child] = []
        for part in type.childElements {
            if part.localName == "complexContent" {
                for derivation in part.childElements {
                    if derivation.localName == "extension", let base = reference("base", kind: "type", on: derivation) {
                        children += self.children(ofType: base)
                    }
                    children += self.children(ofType: derivation)
                }
            } else {
                collect(part, isRequired: true, into: &children)
            }
        }
        return children
    }

    private func collect(_ particle: Node, isRequired: Bool, into children: inout [Child]) {
        let isRequired = isRequired && particle.attribute("minOccurs", namespace: nil) != "0"
        switch particle.localName {
        case "element":
            if let target = reference("ref", kind: "element", on: particle) {
                children.append(Child(expandedName: Self.expandedName(target), isRequired: isRequired, declaration: target))
            } else {
                children.append(Child(expandedName: Self.expandedName(particle), isRequired: isRequired, declaration: particle))
            }
        case "sequence", "all":
            for part in particle.childElements { collect(part, isRequired: isRequired, into: &children) }
        case "choice":
            for part in particle.childElements { collect(part, isRequired: false, into: &children) }
        case "group":
            for part in reference("ref", kind: "group", on: particle)?.childElements ?? [] {
                collect(part, isRequired: isRequired, into: &children)
            }
        default: break
        }
    }

    /// What an attribute such as `type="w:CT_P"` names.
    private func reference(_ attribute: String, kind: String, on node: Node) -> Node? {
        guard let value = node.attribute(attribute, namespace: nil) else { return nil }
        let parts = value.split(separator: ":", maxSplits: 1)
        let prefix = parts.count == 2 ? String(parts[0]) : nil
        let namespace = xmlSearchNs(node.pointee.doc, node, prefix)?.pointee.href.map { String(cString: $0) } ?? ""
        return definitions["\(kind) {\(namespace)}\(parts.last ?? "")"]
    }

    private static func kind(_ definition: Node) -> String {
        definition.localName == "complexType" ? "type" : definition.localName
    }

    private static func targetNamespace(_ node: Node) -> String {
        xmlDocGetRootElement(node.pointee.doc)?.attribute("targetNamespace", namespace: nil) ?? ""
    }

    /// Of the elements an `xsd:element` with a name declares.
    private static func expandedName(_ declaration: Node) -> String {
        let root = xmlDocGetRootElement(declaration.pointee.doc)
        let form = declaration.pointee.parent == root ? "qualified"
            : declaration.attribute("form", namespace: nil) ?? root?.attribute("elementFormDefault", namespace: nil)
        return "{\(form == "qualified" ? targetNamespace(declaration) : "")}\(declaration.attribute("name", namespace: nil) ?? "")"
    }
}
