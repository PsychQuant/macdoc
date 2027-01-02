/// Something the converter dropped or could not show. A warning never fails a
/// conversion. The six cases are a closed list.
public enum ConversionWarning: Equatable, Sendable {
    /// An image with an http or https destination. It is not fetched.
    case networkImageNotFetched(url: String)
    /// An image whose file does not exist; `path` is the resolved path.
    case imageNotFound(path: String)
    /// An image whose file exists but cannot be decoded; `path` is the resolved path.
    /// Also an image written into its destination (`data:`) whose data cannot be decoded as
    /// an image; `path` is then the start of the destination, which names the kind of
    /// image, without the data.
    case imageUnreadable(path: String)
    /// An image outside the directory `ImageScope.sourceDirectory` allows, whether the file
    /// exists or not; `path` is the resolved path.
    case imageOutsideDirectory(path: String)
    /// A link whose destination has a scheme other than http, https and mailto, or is no
    /// URL; `url` is the destination as written, or its first 200 Unicode scalars and an
    /// ellipsis when it is longer. Its text is shown like the text around it.
    case linkNotWritten(url: String)
    /// A page on which a line does not fit the content height. Pages count from 0.
    case pageOverflow(page: Int)
}
