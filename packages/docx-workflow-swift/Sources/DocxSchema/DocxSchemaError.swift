/// Why a check could not be made. What a check finds is a `SchemaViolation`, not an error.
public enum DocxSchemaError: Error, Equatable {
    /// The directory holds no `wml.xsd` for Transitional WordprocessingML.
    case schemasNotFound(String)
    /// Two files define one namespace, as in the first edition of ECMA-376,
    /// whose schemas refuse what current versions of Word write.
    case wrongEdition(namespace: String)
    case unusableSchemas(String)
    /// The files this package adds to the schemas could not be written there.
    case scratchNotWritable(String)
    case unreadablePackage(String)
    /// The XML parts take up more than `megabytes`.
    case packageTooLarge(String, megabytes: Int)
}
