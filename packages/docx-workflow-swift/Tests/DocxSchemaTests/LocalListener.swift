import Foundation

/// A port of this machine that tells whether anything has connected to it.
final class LocalListener {
    struct Failure: Error { let step: String, code: Int32 }

    private let descriptor: Int32
    let port: UInt16

    init() throws {
        #if os(Linux)
        let stream = Int32(SOCK_STREAM.rawValue)
        #else
        let stream = SOCK_STREAM
        #endif
        descriptor = socket(AF_INET, stream, 0)
        guard descriptor >= 0 else { throw Failure(step: "socket", code: errno) }
        var address = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let descriptor = descriptor
        let ready = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, length) == 0 && listen(descriptor, 8) == 0 && getsockname(descriptor, $0, &length) == 0
            }
        }
        port = UInt16(bigEndian: address.sin_port)
        guard ready, fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else {
            let code = errno
            _ = Foundation.close(descriptor)
            throw Failure(step: "listen", code: code)
        }
    }

    var wasContacted: Bool {
        let connection = accept(descriptor, nil, nil)
        guard connection >= 0 else { return false }
        _ = Foundation.close(connection)
        return true
    }

    func close() { _ = Foundation.close(descriptor) }
}
