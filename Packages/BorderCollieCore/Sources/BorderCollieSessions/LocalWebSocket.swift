import CryptoKit
import Darwin
import Foundation

/// A short-lived RFC 6455 client for the local Codex Unix socket only.
final class LocalWebSocket {
    enum Failure: Error { case unavailable, invalidResponse, timeout, tooLarge }
    private let fd: Int32
    private let deadline: ContinuousClock.Instant
    private var buffer = Data()
    private var bytesLeft = 4 * 1_024 * 1_024

    init(path: String, timeout: Duration) throws {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        address.sun_len = UInt8(length)
        let pathBytes = Array(path.utf8) + [UInt8(0)]
        guard pathBytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw Failure.unavailable }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: pathBytes) }

        let socketFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard socketFD >= 0 else { throw Failure.unavailable }
        var yes: Int32 = 1
        func connectLocal() -> Bool {
            withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(socketFD, $0, length) == 0
                }
            }
        }
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard fcntl(socketFD, F_SETFD, FD_CLOEXEC) == 0,
              fcntl(socketFD, F_SETFL, O_NONBLOCK) == 0,
              setsockopt(socketFD, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout.size(ofValue: yes))) == 0,
              connectLocal(), getpeereid(socketFD, &uid, &gid) == 0, uid == getuid() else {
            close(socketFD)
            throw Failure.unavailable
        }
        fd = socketFD
        deadline = .now + timeout
    }

    deinit { close(fd) }

    func upgrade() async throws {
        let key = Data((0..<16).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
        let request = [
            "GET / HTTP/1.1", "Host: localhost", "Upgrade: websocket", "Connection: Upgrade",
            "Sec-WebSocket-Version: 13", "Sec-WebSocket-Key: \(key)", "", ""
        ].joined(separator: "\r\n")
        try await write(Data(request.utf8))
        let delimiter = Data("\r\n\r\n".utf8)
        while buffer.range(of: delimiter) == nil {
            guard buffer.count < 8192 else { throw Failure.invalidResponse }
            try await fill()
        }
        guard let end = buffer.range(of: delimiter) else { throw Failure.invalidResponse }
        let headers = String(decoding: buffer[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        func value(_ name: String) -> String? {
            headers.first { $0.lowercased().hasPrefix(name + ":") }
                .map { String($0.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespaces) }
        }
        buffer.removeSubrange(..<end.upperBound)
        let challenge = Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8)
        let expected = Data(Insecure.SHA1.hash(data: challenge)).base64EncodedString()
        guard headers.first?.hasPrefix("HTTP/1.1 101 ") == true,
              value("upgrade")?.lowercased() == "websocket",
              value("connection")?.lowercased() == "upgrade",
              value("sec-websocket-accept") == expected
        else { throw Failure.invalidResponse }
    }

    func send(_ payload: Data, opcode: UInt8 = 1) async throws {
        guard payload.count <= 65535 else { throw Failure.tooLarge }
        var frame = Data([0x80 | opcode])
        if payload.count < 126 {
            frame.append(0x80 | UInt8(payload.count))
        } else {
            frame.append(contentsOf: [0xfe, UInt8(payload.count >> 8), UInt8(payload.count & 255)])
        }
        let mask = (0..<4).map { _ in UInt8.random(in: 0...255) }
        frame.append(contentsOf: mask)
        for (i, byte) in payload.enumerated() { frame.append(byte ^ mask[i % 4]) }
        try await write(frame)
    }

    func receive() async throws -> Data {
        var message = Data()
        var nextOpcode: UInt8 = 1
        while true {
            let header = Array(try await take(2))
            let final = header[0] & 128 != 0
            let opcode = header[0] & 15
            guard header[0] & 112 == 0, header[1] < 128 else { throw Failure.invalidResponse }
            var length = UInt64(header[1])
            if length >= 126 {
                length = try await take(length == 126 ? 2 : 8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            }
            guard length <= 1_048_576 else { throw Failure.tooLarge }
            let payload = try await take(Int(length))
            if opcode == 9 || opcode == 10 {
                guard final, length <= 125 else { throw Failure.invalidResponse }
                if opcode == 9 { try await send(payload, opcode: 10) }
                continue
            }
            guard opcode == nextOpcode else { throw Failure.invalidResponse }
            message.append(payload)
            if final { return message }
            nextOpcode = 0
        }
    }

    private func take(_ count: Int) async throws -> Data {
        try checkDeadline()
        while buffer.count < count { try await fill() }
        let data = buffer.prefix(count)
        buffer.removeFirst(count)
        return data
    }

    private func fill() async throws {
        var bytes = [UInt8](repeating: 0, count: 16_384)
        while true {
            try checkDeadline()
            let count = Darwin.read(fd, &bytes, bytes.count)
            if count > 0 {
                bytesLeft -= count
                guard bytesLeft >= 0 else { throw Failure.tooLarge }
                buffer.append(contentsOf: bytes.prefix(count))
                return
            }
            guard count < 0, errno == EAGAIN || errno == EINTR else { throw Failure.unavailable }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func write(_ data: Data) async throws {
        var sent = 0
        while sent < data.count {
            try checkDeadline()
            let count = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!.advanced(by: sent), data.count - sent) }
            if count > 0 {
                sent += count
            } else {
                guard count < 0, errno == EAGAIN || errno == EINTR else { throw Failure.unavailable }
                try await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    private func checkDeadline() throws {
        try Task.checkCancellation()
        guard ContinuousClock.now < deadline else { throw Failure.timeout }
    }
}
