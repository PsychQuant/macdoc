/// One place where a part does not follow the schema.
public struct SchemaViolation: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The part is not well-formed XML; nothing else about it is known.
        case malformedXML
        /// An element that is not allowed there, or not in that order.
        case unexpectedElement
        /// An element ends before one it must hold.
        case missingElement
        case unexpectedAttribute
        case missingAttribute
        case invalidValue
        case other
    }

    /// The part's name in the package, such as `word/document.xml`.
    public let part: String
    /// The element, such as `/w:document/w:body/w:p[3]/w:pPr/w:jc`. A position
    /// counts siblings of the same name.
    public let path: String
    public let kind: Kind
    /// libxml2's own words, in English, with the usual prefixes for namespaces. For a
    /// missing child, its name instead of everything that could have come next.
    public let message: String
}
