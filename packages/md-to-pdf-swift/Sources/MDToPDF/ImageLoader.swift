import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Resolves image destinations and loads local images. Nothing here touches the
/// network: a destination with an http or https scheme is reported, never fetched.
enum ImageLoader {
    enum Destination: Equatable {
        /// An http or https destination, as written in the source.
        case network(String)
        /// A destination that holds the image itself (`data:image/png;base64,…`): its start,
        /// which says what kind of image it is, without the data.
        case data(String)
        /// A local file, as a standardized file URL.
        case file(URL)
    }

    /// Resolves a destination as written in the Markdown source; nil for an empty one,
    /// which names no file.
    ///
    /// - The scheme decides: http and https are network destinations, file is a file
    ///   URL (with or without the two slashes), whatever the letter case. A file URL is
    ///   percent-decoded; one that names nothing after the scheme names no file.
    ///   A data destination is not a file name, and can be as long as an image.
    /// - Anything else is a path. A path, that of a file URL included, is relative to
    ///   `baseDirectory`, or to the current directory when that is nil, unless it starts
    ///   with a slash. A tilde is not expanded.
    /// - A path is tried as written first. Only when no file has that name is it
    ///   percent-decoded, so `a%20b.png` finds a file of exactly that name and, failing
    ///   that, `a b.png`.
    static func resolve(_ destination: String, baseDirectory: URL?) -> Destination? {
        guard !destination.isEmpty else { return nil }
        let scheme = destination.firstIndex(of: ":").map { destination[..<$0].lowercased() }
        if scheme == "http" || scheme == "https" {
            return .network(destination)
        }
        if scheme == "data" {
            return .data(String(destination.prefix { $0 != ";" && $0 != "," }.prefix(64)))
        }
        let base = baseDirectory ?? currentDirectory
        func fileURL(_ path: String) -> URL {
            path.hasPrefix("/")
                ? URL(fileURLWithPath: path).standardizedFileURL
                : base.appendingPathComponent(path).standardizedFileURL
        }
        if scheme == "file" {
            let rest = String(destination[destination.index(after: destination.firstIndex(of: ":")!)...])
            if rest.hasPrefix("/"), let url = URL(string: "file:" + rest), url.isFileURL, !url.path.isEmpty {
                return .file(url.standardizedFileURL)
            }
            let path = rest.hasPrefix("//") ? String(rest.dropFirst(2)) : rest
            guard !path.isEmpty else { return nil }
            return .file(fileURL(path.removingPercentEncoding ?? path))
        }
        let literal = fileURL(destination)
        if FileManager.default.fileExists(atPath: literal.path) {
            return .file(literal)
        }
        return .file(fileURL(destination.removingPercentEncoding ?? destination))
    }

    static var currentDirectory: URL {
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    }

    /// Whether a file is in a directory or below it, once symbolic links are followed. A
    /// file that does not exist is where the part of its path that exists leads.
    static func isInside(_ file: URL, directory: URL) -> Bool {
        let container = realComponents(of: directory)
        let components = realComponents(of: file)
        // Component by component: /a/doc2 is not in /a/doc.
        return components.count > container.count && components.starts(with: container)
    }

    private static func realComponents(of url: URL) -> [String] {
        var existing = url.path.split(separator: "/").map(String.init)
        var missing: [String] = []
        while true {
            if let real = realpath("/" + existing.joined(separator: "/"), nil) {
                defer { free(real) }
                return String(cString: real).split(separator: "/").map(String.init) + missing.reversed()
            }
            guard let last = existing.popLast() else { return missing.reversed() }
            missing.append(last)
        }
    }

    /// An image as the file stores it, the way it has to be turned to be upright, and the
    /// size of the upright image in points: the pixel size times 72 divided by the
    /// resolution the file states, 72 when it states none.
    struct LoadedImage {
        let image: CGImage
        let size: CGSize
        let orientation: CGImagePropertyOrientation
    }

    enum LoadFailure: Error {
        case notFound
        /// Not a regular file, not readable, not decodable as an image, or an image of
        /// more pixels than `maximumPixels`.
        case unreadable
    }

    /// The first image of a file.
    static func load(_ url: URL, maximumPixels: Int) -> Result<LoadedImage, LoadFailure> {
        guard FileManager.default.fileExists(atPath: url.path) else { return .failure(.notFound) }
        guard let data = contents(ofRegularFile: url.path) else { return .failure(.unreadable) }
        // The decoder no longer sees the name of the file; its extension is a hint for
        // the few formats that cannot be told from their first bytes.
        let hint = UTType(filenameExtension: url.pathExtension).map {
            [kCGImageSourceTypeIdentifierHint: $0.identifier] as CFDictionary
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, hint),
              CGImageSourceGetCount(source) > 0 else { return .failure(.unreadable) }
        // The size is known from the header, before any pixel is decoded.
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        guard let width = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, width > 0,
              let height = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, height > 0,
              case let (pixels, overflow) = width.multipliedReportingOverflow(by: height),
              !overflow, pixels <= maximumPixels,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width > 0, image.height > 0 else { return .failure(.unreadable) }
        func resolution(_ key: CFString) -> CGFloat {
            guard let value = (properties?[key] as? NSNumber)?.doubleValue, value > 0 else { return 72 }
            return CGFloat(value)
        }
        let stored = CGSize(
            width: CGFloat(image.width) * 72 / resolution(kCGImagePropertyDPIWidth),
            height: CGFloat(image.height) * 72 / resolution(kCGImagePropertyDPIHeight)
        )
        let orientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)
            .flatMap { CGImagePropertyOrientation(rawValue: $0.uint32Value) } ?? .up
        return .success(LoadedImage(
            image: image,
            size: orientation.swapsSides ? CGSize(width: stored.height, height: stored.width) : stored,
            orientation: orientation
        ))
    }

    /// The bytes of a path that leads, through any symbolic links, to a regular file; nil
    /// for anything else.
    ///
    /// Reading a named pipe without a writer never returns, and a device such as
    /// /dev/zero never ends, so neither is opened. What the path leads to can change after
    /// that check. The file is therefore opened without waiting, checked again through the
    /// open descriptor, and read through the same descriptor.
    private static func contents(ofRegularFile path: String) -> Data? {
        func isRegular(_ status: stat) -> Bool { status.st_mode & S_IFMT == S_IFREG }
        var status = stat()
        guard stat(path, &status) == 0, isRegular(status) else { return nil }
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        guard fstat(descriptor, &status) == 0, isRegular(status) else { return nil }
        return try? file.readToEnd()
    }
}

extension CGImagePropertyOrientation {
    /// Whether the upright image is as wide as the stored one is high.
    var swapsSides: Bool {
        switch self {
        case .leftMirrored, .right, .rightMirrored, .left: return true
        default: return false
        }
    }
}
