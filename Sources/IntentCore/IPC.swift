import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

// The daemon listens on a Unix domain socket (Paths.socket). Each connection carries one
// request line of JSON and gets one response line back. The daemon learns the caller's
// user ID from the kernel (getpeereid), so admin-only commands require `sudo`.

public struct IPCRequest: Codable {
    public var cmd: String
    public var door: String?
    public var text: String?
    public var place: String?
    public var id: String?
    public var user: String?
    public var password: String?
    public var pid: Int32?

    public init(_ cmd: String, door: String? = nil, text: String? = nil, place: String? = nil, id: String? = nil,
                user: String? = nil, password: String? = nil, pid: Int32? = nil) {
        self.cmd = cmd; self.door = door; self.text = text; self.place = place; self.id = id
        self.user = user; self.password = password; self.pid = pid
    }
}

public struct IPCResponse: Codable {
    public var ok: Bool
    /// What went wrong, or a confirmation. In plain English, shown as it is.
    public var message: String?
    public var status: Status?
    public var page: MyPage?
    public var week: Week?

    public init(ok: Bool = true, message: String? = nil, status: Status? = nil, page: MyPage? = nil, week: Week? = nil) {
        self.ok = ok; self.message = message; self.status = status; self.page = page; self.week = week
    }
    public static func fail(_ m: String) -> IPCResponse { IPCResponse(ok: false, message: m) }
    public static func done(_ m: String? = nil) -> IPCResponse { IPCResponse(message: m) }
}

public struct SocketError: Error, CustomStringConvertible {
    public let description: String
    public init(_ d: String) { description = d }
}

public enum UnixSocket {
    #if os(Linux)
    static let streamType = Int32(SOCK_STREAM.rawValue)
    #else
    static let streamType = SOCK_STREAM
    #endif

    public static func makeAddress(_ path: String) throws -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard bytes.count < capacity else { throw SocketError("socket path too long") }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            for (i, b) in bytes.enumerated() { raw[i] = b }
            raw[bytes.count] = 0
        }
        #if !os(Linux)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif
        return addr
    }

    public static func setTimeouts(_ fd: Int32, seconds: Int) {
        var tv = timeval(tv_sec: seconds, tv_usec: 0)
        let size = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, size)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, size)
    }

    public static func connectTo(path: String, timeoutSeconds: Int) throws -> Int32 {
        let fd = socket(AF_UNIX, streamType, 0)
        guard fd >= 0 else { throw SocketError("socket() failed: \(errno)") }
        #if !os(Linux)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        setTimeouts(fd, seconds: timeoutSeconds)
        var addr = try makeAddress(path)
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard r == 0 else {
            close(fd)
            throw SocketError("Intent Mode isn't answering yet (\(String(cString: strerror(errno)))).")
        }
        return fd
    }

    public static func writeAll(_ fd: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            var off = 0
            while off < raw.count {
                let n = write(fd, base + off, raw.count - off)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw SocketError("write failed: \(errno)")
                }
                off += n
            }
        }
    }

    /// Reads up to the first newline (excluded). Throws on timeout, EOF before newline, or oversize.
    public static func readLine(_ fd: Int32, maxBytes: Int = 1 << 20) throws -> Data {
        var out = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = read(fd, &buf, buf.count)
            if n < 0 {
                if errno == EINTR { continue }
                throw SocketError("read failed or timed out (\(errno))")
            }
            if n == 0 {
                if out.isEmpty { throw SocketError("connection closed") }
                return out
            }
            if let nl = buf[0..<n].firstIndex(of: 0x0A) {
                out.append(contentsOf: buf[0..<nl])
                return out
            }
            out.append(contentsOf: buf[0..<n])
            if out.count > maxBytes { throw SocketError("message too large") }
        }
    }
}

public enum IPCClient {
    public static func send(_ req: IPCRequest, timeoutSeconds: Int = 15, socketPath: String = Paths.socket) throws -> IPCResponse {
        let fd = try UnixSocket.connectTo(path: socketPath, timeoutSeconds: timeoutSeconds)
        defer { close(fd) }
        var data = try JSONEncoder().encode(req)
        data.append(0x0A)
        try UnixSocket.writeAll(fd, data)
        let line = try UnixSocket.readLine(fd)
        return try JSONDecoder().decode(IPCResponse.self, from: line)
    }
}
