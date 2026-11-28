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

    /// Resolves a destination as written in the Markdown source; nil for an empty one,
    /// which names no file.
    ///
    /// - The scheme decides: http and https are network destinations, file is a file
    ///   URL (with or without the two slashes), whatever the letter case.
    /// - Anything else is a path, relative to `baseDirectory`, or to the current
    ///   directory when that is nil, unless it starts with a slash. A tilde is not
    ///   expanded.
    /// - A path is tried as written first. Only when no file has that name is it
    ///   percent-decoded, so `a%20b.png` finds a file of exactly that name and, failing
    ///   that, `a b.png`.
    static func resolve(_ destination: String, baseDirectory: URL?) -> Destination? {
        guard !destination.isEmpty else { return nil }
        let scheme = destination.firstIndex(of: ":").map { destination[..<$0].lowercased() }
        if scheme == "http" || scheme == "https" {
            return .network(destination)
        }
        if scheme == "file" {
            let rest = String(destination[destination.index(after: destination.firstIndex(of: ":")!)...])
            if let url = URL(string: "file:" + rest), url.isFileURL, !url.path.isEmpty {
                return .file(url.standardizedFileURL)
            }
            let path = rest.hasPrefix("//") ? String(rest.dropFirst(2)) : rest
            return .file(URL(fileURLWithPath: path.removingPercentEncoding ?? path).standardizedFileURL)
        }
        let base = baseDirectory
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        func fileURL(_ path: String) -> URL {
            path.hasPrefix("/")
                ? URL(fileURLWithPath: path).standardizedFileURL
                : base.appendingPathComponent(path).standardizedFileURL
        }
        let literal = fileURL(destination)
        if FileManager.default.fileExists(atPath: literal.path) {
            return .file(literal)
        }
        return .file(fileURL(destination.removingPercentEncoding ?? destination))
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
