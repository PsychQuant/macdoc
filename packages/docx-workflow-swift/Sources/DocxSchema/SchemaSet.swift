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
    let models: ContentModels

    public convenience init(directory: URL) throws {
        try self.init(directory: directory, scratch: FileManager.default.temporaryDirectory)
    }

    /// `scratch` is where a directory for the files written here is made.
    init(directory: URL, scratch: URL) throws {
        xmlInitParser()
        let files = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "xsd" }.sorted { $0.path < $1.path }
        var locations: [String: URL] = [:], documents: [String: xmlDocPtr] = [:]
        // Whatever is still here at the end has not been handed on.
        defer { documents.values.forEach(xmlFreeDoc) }
        for file in files {
            guard let (namespace, document) = Self.schema(in: file) else { continue }
            guard documents[namespace] == nil else {
                xmlFreeDoc(document)
                throw DocxSchemaError.wrongEdition(namespace: namespace)
            }
            documents[namespace] = document
            locations[namespace] = file
        }
        guard locations[Self.wordprocessing] != nil else { throw DocxSchemaError.schemasNotFound(directory.path) }
        namespaces = Set(locations.keys)

        // The standard's files refer to attributes like xml:space without saying
        // where they are defined, and `wml.xsd` alone does not reach the picture
        // and chart schemas, so one more schema imports them all.
        let scratch = scratch.appendingPathComponent("docx-schema-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let attributes = scratch.appendingPathComponent("xml.xsd")
        var imports = [(Self.xml, attributes)]
        imports += locations.sorted { $0.key < $1.key }.compactMap { namespace, file in
            // VML is an older vocabulary than its schema: Word's own does not follow it.
            namespace.hasPrefix("urn:schemas-microsoft-com:") || ["/spreadsheetml/", "/presentationml/"].contains { namespace.contains($0) }
                ? nil : (namespace, file)
        }
        let driver = scratch.appendingPathComponent("driver.xsd")
        let importing = "<xsd:schema xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\">" + imports.map { namespace, file in
            "<xsd:import namespace=\"\(Self.escaped(namespace))\" schemaLocation=\"\(Self.escaped(file.absoluteString))\"/>"
        }.joined() + "</xsd:schema>"
        do {
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            try Data(Self.xmlAttributes.utf8).write(to: attributes)
            try Data(importing.utf8).write(to: driver)
        } catch {
            throw DocxSchemaError.scratchNotWritable(scratch.path)
        }

        // Only the files in the directory count. The parser for schemas has no option
        // of its own for this; the setting is for the whole process, so it is put back.
        let loader = xmlGetExternalEntityLoader()
        xmlSetExternalEntityLoader(xmlNoNetExternalEntityLoader)
        defer { xmlSetExternalEntityLoader(loader) }
        let messages = MessageLog()
        let parser = xmlSchemaNewParserCtxt(driver.path)
        defer { xmlSchemaFreeParserCtxt(parser) }
        xmlSchemaSetParserStructuredErrors(parser, { log, error in
            guard let log, let error, error.pointee.level.rawValue >= XML_ERR_ERROR.rawValue else { return }
            Unmanaged<MessageLog>.fromOpaque(log).takeUnretainedValue().add(error.pointee.message)
        }, Unmanaged.passUnretained(messages).toOpaque())
        let schema = parser.flatMap { xmlSchemaParse($0) }
        guard let schema, messages.messages.isEmpty else {
            xmlSchemaFree(schema)
            throw DocxSchemaError.unusableSchemas(messages.messages.first ?? directory.path)
        }
        self.schema = schema
        models = ContentModels(imports.compactMap { documents.removeValue(forKey: $0.0) })
    }

    deinit { xmlSchemaFree(schema) }

    private final class MessageLog {
        var messages: [String] = []

        func add(_ message: UnsafeMutablePointer<CChar>?) {
            messages.append(message.map { String(cString: $0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? "")
        }
    }

    /// The namespace a file defines, and the file itself, which the caller frees.
    private static func schema(in file: URL) -> (namespace: String, document: xmlDocPtr)? {
        guard let document = xmlReadFile(file.path, nil, Int32(XML_PARSE_NONET.rawValue | XML_PARSE_NOERROR.rawValue | XML_PARSE_NOWARNING.rawValue)) else { return nil }
        guard let namespace = xmlDocGetRootElement(document)?.attribute("targetNamespace", namespace: nil), namespace != xml else {
            xmlFreeDoc(document)
            return nil
        }
        return (namespace, document)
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
