/// Something the converter dropped or could not show. A warning never fails a
/// conversion. The four cases are a closed list.
public enum ConversionWarning: Equatable, Sendable {
    /// An image with an http or https destination. It is not fetched.
    case networkImageNotFetched(url: String)
    /// An image whose file does not exist; `path` is the resolved path.
    case imageNotFound(path: String)
    /// An image whose file exists but cannot be decoded; `path` is the resolved path.
    /// Also an image written into its destination (`data:`); `path` is the start of it.
    case imageUnreadable(path: String)
    /// A page on which a line does not fit the content height. Pages count from 0.
    case pageOverflow(page: Int)
}
