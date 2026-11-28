import CoreGraphics
import Foundation
import ImageIO

/// Resolves image destinations and loads local images. Nothing here touches the
/// network: a destination with an http or https scheme is reported, never fetched.
enum ImageLoader {
    enum Destination: Equatable {
        /// An http or https destination, as written in the source.
        case network(String)
        /// A local file, as a standardized file URL.
        case file(URL)
    }

    /// Resolves a destination as written in the Markdown source. A relative path is
    /// resolved against `baseDirectory`, or against the current directory when it is
    /// nil. Absolute paths and file URLs are accepted; a tilde is not expanded.
    static func resolve(_ destination: String, baseDirectory: URL?) -> Destination {
        let lowercased = destination.lowercased()
        if lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://") {
            return .network(destination)
        }
        if lowercased.hasPrefix("file://"), let url = URL(string: destination), url.isFileURL {
            return .file(url.standardizedFileURL)
        }
        let path = destination.removingPercentEncoding ?? destination
        if path.hasPrefix("/") {
            return .file(URL(fileURLWithPath: path).standardizedFileURL)
        }
        let base = baseDirectory
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        return .file(base.appendingPathComponent(path).standardizedFileURL)
    }

    /// Whether a path leads, through any symbolic links, to a regular file. A directory,
    /// a device or a named pipe is not opened: opening a pipe without a writer never
    /// returns, and a device such as /dev/zero never ends.
    static func isRegularFile(_ url: URL) -> Bool {
        let resolved = url.resolvingSymlinksInPath()
        return (try? resolved.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    }

    /// The first image of a file and its size in points: the pixel size times 72 divided
    /// by the resolution the file states, 72 when it states none. Nil when the file
    /// cannot be decoded as an image.
    static func load(_ url: URL) -> (image: CGImage, size: CGSize)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width > 0, image.height > 0 else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        func resolution(_ key: CFString) -> CGFloat {
            guard let value = (properties?[key] as? NSNumber)?.doubleValue, value > 0 else { return 72 }
            return CGFloat(value)
        }
        return (image, CGSize(
            width: CGFloat(image.width) * 72 / resolution(kCGImagePropertyDPIWidth),
            height: CGFloat(image.height) * 72 / resolution(kCGImagePropertyDPIHeight)
        ))
    }
}
