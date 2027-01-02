import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Resolves image destinations and loads local images and the images a destination
/// holds itself. Nothing here touches the network: a destination with an http or https
/// scheme is reported, never fetched.
enum ImageLoader {
    enum Destination: Equatable {
        /// An http or https destination, as written in the source.
        case network(String)
        /// A destination that holds the image itself (`data:image/png;base64,…`): its start,
        /// which says what kind of image it is, without the data. The start is the name of
        /// the destination wherever one is needed; `load(dataDestination:maximumPixels:)`
        /// reads the image from the whole destination.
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
    /// file that does not exist is where the links and the existing part of its path lead.
    static func isInside(_ file: URL, directory: URL) -> Bool {
        guard directory.path.hasPrefix("/"), file.path.hasPrefix("/"),
              let container = realComponents(of: directory.path),
              let components = realComponents(of: file.path) else { return false }
        // Component by component: /a/doc2 is not in /a/doc.
        return components.count > container.count && components.starts(with: container)
    }

    /// The components of an absolute path without symbolic links; nil when its links lead
    /// in a circle. `realpath` gives nothing for a path that does not exist, so a link to a
    /// missing file is followed here.
    private static func realComponents(of path: String, followedLinks: Int = 0) -> [String]? {
        var existing = path.split(separator: "/").map(String.init)
        var missing: [String] = []
        while true {
            let current = "/" + existing.joined(separator: "/")
            if let real = realpath(current, nil) {
                defer { free(real) }
                var result = String(cString: real).split(separator: "/").map(String.init)
                for component in missing.reversed() where component != "." {
                    if component == ".." { _ = result.popLast() } else { result.append(component) }
                }
                return result
            }
            guard let last = existing.popLast() else { return missing.reversed() }
            if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: current) {
                guard followedLinks < 32 else { return nil }
                let start = target.hasPrefix("/") ? [target] : existing + [target]
                return realComponents(
                    of: "/" + (start + missing.reversed()).joined(separator: "/"), followedLinks: followedLinks + 1
                )
            }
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
        /// more pixels than `maximumPixels`. For a data destination: no comma before the
        /// data, or data that says it is base64 and is not.
        case unreadable
    }

    /// What a path leads to, whatever its name: two links to one file, and two spellings of
    /// a name on a disk that ignores the letter case, have the same identity. Nil when there
    /// is no such file.
    struct FileIdentity: Hashable {
        private let device: UInt64
        private let number: UInt64

        init?(of file: URL) {
            var status = stat()
            guard stat(file.path, &status) == 0 else { return nil }
            device = UInt64(truncatingIfNeeded: status.st_dev)
            number = UInt64(truncatingIfNeeded: status.st_ino)
        }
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
        return decode(data, hint: hint, maximumPixels: maximumPixels)
    }

    /// The first image of the data a data destination holds (RFC 2397:
    /// `data:[<media type>][;base64],<data>`). It goes the way of the bytes of a file from
    /// here on, so the limit of the pixels, the stated resolution and the orientation
    /// count as they do for a file.
    static func load(dataDestination destination: String, maximumPixels: Int) -> Result<LoadedImage, LoadFailure> {
        guard let held = contents(ofDataDestination: destination), !held.data.isEmpty else {
            return .failure(.unreadable)
        }
        // The media type is to the decoder what the extension of a file name is: a hint.
        let stated = held.mediaType.isEmpty ? nil : UTType(mimeType: held.mediaType)
        let hint = stated.map { [kCGImageSourceTypeIdentifierHint: $0.identifier] as CFDictionary }
        return decode(held.data, hint: hint, maximumPixels: maximumPixels)
    }

    /// The media type a data destination states, empty when it states none, and the bytes
    /// of its data. Nil when it has no comma, or when it says base64 and its data is not.
    ///
    /// The data is percent-decoded first, base64 or not, as a browser reads such a
    /// destination. Base64 is then read strictly: the alphabet of RFC 4648 with its
    /// padding, and nothing else.
    static func contents(ofDataDestination destination: String) -> (mediaType: String, data: Data)? {
        guard let colon = destination.firstIndex(of: ":"),
              let comma = destination[colon...].firstIndex(of: ",") else { return nil }
        let parameters = destination[destination.index(after: colon)..<comma]
            .split(separator: ";", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let isBase64 = parameters.count > 1 && parameters[parameters.count - 1].lowercased() == "base64"
        let bytes = percentDecoded(Array(destination[destination.index(after: comma)...].utf8))
        if isBase64 {
            guard let data = Data(base64Encoded: Data(bytes)) else { return nil }
            return (parameters[0], data)
        }
        return (parameters[0], Data(bytes))
    }

    /// Bytes with every percent sign that two hexadecimal digits follow, and those digits,
    /// replaced by the byte they name. Any other percent sign stands for itself.
    private static func percentDecoded(_ bytes: [UInt8]) -> [UInt8] {
        let percent = UInt8(ascii: "%")
        guard bytes.contains(percent) else { return bytes }
        func value(ofDigit byte: UInt8) -> UInt8? {
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): return byte - UInt8(ascii: "0")
            case UInt8(ascii: "a")...UInt8(ascii: "f"): return byte - UInt8(ascii: "a") + 10
            case UInt8(ascii: "A")...UInt8(ascii: "F"): return byte - UInt8(ascii: "A") + 10
            default: return nil
            }
        }
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            if bytes[index] == percent, index + 2 < bytes.count,
               let high = value(ofDigit: bytes[index + 1]), let low = value(ofDigit: bytes[index + 2]) {
                result.append(high << 4 | low)
                index += 3
            } else {
                result.append(bytes[index])
                index += 1
            }
        }
        return result
    }

    /// The first image of the bytes of a file or of a data destination.
    private static func decode(_ data: Data, hint: CFDictionary?, maximumPixels: Int) -> Result<LoadedImage, LoadFailure> {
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

    /// The quality an image without transparency is encoded with after scaling it down.
    private static let jpegQuality = 0.85

    /// The image scaled to a number of pixels: a JPEG when every pixel is opaque, which a
    /// PDF stores as it is, and otherwise a bitmap, which a PDF stores without loss. Nil
    /// when it cannot be made.
    static func scaled(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        // In the color space of the image when a bitmap can have it, and in sRGB otherwise
        // (gray, CMYK, extended range).
        let spaces = [image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }, CGColorSpace(name: CGColorSpace.sRGB)]
        let contexts = spaces.lazy.compactMap { $0 }.compactMap { space in
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }
        guard let context = contexts.first, let space = context.colorSpace else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let result = context.makeImage() else { return nil }
        // The pixels decide, not the file: a screenshot has an alpha channel and is opaque.
        guard isOpaque(context), let provider = result.dataProvider,
              let opaque = CGImage(
                  width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                  bytesPerRow: result.bytesPerRow, space: space,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else { return result }
        return jpeg(of: opaque) ?? result
    }

    /// Whether the alpha of every pixel of a context of four bytes per pixel, alpha last,
    /// is full.
    private static func isOpaque(_ context: CGContext) -> Bool {
        guard let data = context.data else { return false }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        for row in 0..<context.height {
            let start = row * context.bytesPerRow
            for column in 0..<context.width where bytes[start + column * 4 + 3] != 255 {
                return false
            }
        }
        return true
    }

    private static func jpeg(of image: CGImage) -> CGImage? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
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
