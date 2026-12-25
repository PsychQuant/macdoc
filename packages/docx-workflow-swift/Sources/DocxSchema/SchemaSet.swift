import CLibXML2
import Foundation

/// The WordprocessingML schemas of ECMA-376 5th edition, Part 4 (Transitional),
/// read from a directory the caller has.
///
/// They are not part of this package: the standard states no terms for passing
/// its files on.
public final class SchemaSet {
    static let wordprocessing = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    private static let xml = "http://www.w3.org/XML/1998/namespace"

    let schema: xmlSchemaPtr
    /// Every namespace the schemas define: what a document may use without
    /// declaring it ignorable.
    let namespaces: Set<String>

    public init(directory: URL) throws {
        xmlInitParser()
        let files = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "xsd" }.sorted { $0.path < $1.path }
        var locations: [String: URL] = [:]
        for file in files {
            guard let namespace = Self.targetNamespace(of: file), namespace != Self.xml else { continue }
            guard locations.updateValue(file, forKey: namespace) == nil else { throw DocxSchemaError.wrongEdition(namespace: namespace) }
        }
        guard locations[Self.wordprocessing] != nil else { throw DocxSchemaError.schemasNotFound(directory.path) }
        namespaces = Set(locations.keys)

        // The standard's files refer to attributes like xml:space without saying
        // where they are defined, and `wml.xsd` alone does not reach the picture
        // and chart schemas, so one more schema imports them all.
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("docx-schema-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let attributes = scratch.appendingPathComponent("xml.xsd")
        try Data(Self.xmlAttributes.utf8).write(to: attributes)
        var imports = [(Self.xml, attributes)]
        imports += locations.sorted { $0.key < $1.key }.compactMap { namespace, file in
            // VML is an older vocabulary than its schema: Word's own does not follow it.
            namespace.hasPrefix("urn:schemas-microsoft-com:") || ["/spreadsheetml/", "/presentationml/"].contains { namespace.contains($0) }
                ? nil : (namespace, file)
        }
        let driver = scratch.appendingPathComponent("driver.xsd")
        try Data(("<xsd:schema xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\">" + imports.map { namespace, file in
            "<xsd:import namespace=\"\(Self.escaped(namespace))\" schemaLocation=\"\(Self.escaped(file.absoluteString))\"/>"
        }.joined() + "</xsd:schema>").utf8).write(to: driver)

        let messages = MessageLog()
        let parser = xmlSchemaNewParserCtxt(driver.path)
        defer { xmlSchemaFreeParserCtxt(parser) }
        xmlSchemaSetParserStructuredErrors(parser, { log, error in
            guard let log, let error, error.pointee.level.rawValue >= XML_ERR_ERROR.rawValue else { return }
            Unmanaged<MessageLog>.fromOpaque(log).takeUnretainedValue().add(error.pointee.message)
        }, Unmanaged.passUnretained(messages).toOpaque())
        guard let parser, let schema = xmlSchemaParse(parser), messages.messages.isEmpty else {
            throw DocxSchemaError.unusableSchemas(messages.messages.first ?? directory.path)
        }
        self.schema = schema
    }

    deinit { xmlSchemaFree(schema) }

    private final class MessageLog {
        var messages: [String] = []

        func add(_ message: UnsafeMutablePointer<CChar>?) {
            messages.append(message.map { String(cString: $0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? "")
        }
    }

    private static func targetNamespace(of file: URL) -> String? {
        guard let document = xmlReadFile(file.path, nil, Int32(XML_PARSE_NONET.rawValue | XML_PARSE_NOERROR.rawValue | XML_PARSE_NOWARNING.rawValue)) else { return nil }
        defer { xmlFreeDoc(document) }
        guard let root = xmlDocGetRootElement(document), let value = xmlGetProp(root, "targetNamespace") else { return nil }
        defer { xmlFree(value) }
        return String(cString: value)
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
    }

    private static let xmlAttributes = """
        <xsd:schema xmlns:xsd="http://www.w3.org/2001/XMLSchema" targetNamespace="\(xml)">
          <xsd:attribute name="lang" type="xsd:string"/>
          <xsd:attribute name="space"><xsd:simpleType><xsd:restriction base="xsd:NCName">
            <xsd:enumeration value="default"/><xsd:enumeration value="preserve"/>
          </xsd:restriction></xsd:simpleType></xsd:attribute>
        </xsd:schema>
        """
}
