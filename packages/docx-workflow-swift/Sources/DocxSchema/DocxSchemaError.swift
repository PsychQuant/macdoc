/// Why a check could not be made. What a check finds is a `SchemaViolation`, not an error.
public enum DocxSchemaError: Error, Equatable {
    /// The directory holds no `wml.xsd` for Transitional WordprocessingML.
    case schemasNotFound(String)
    /// Two files define one namespace, as in the first edition of ECMA-376,
    /// whose schemas refuse what current versions of Word write.
    case wrongEdition(namespace: String)
    case unusableSchemas(String)
    case unreadablePackage(String)
}
