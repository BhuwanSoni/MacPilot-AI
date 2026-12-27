import Darwin
import Foundation

final class AppLog: @unchecked Sendable {
    static let shared = AppLog()

    private let queue = DispatchQueue(label: "com.macpilot.log", qos: .utility)
    private let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private init() {}

    func debug(_ message: String) { write("DEBUG", message) }
    func info(_ message: String) { write("INFO", message) }
    func warning(_ message: String) { write("WARN", message) }
    func error(_ message: String) { write("ERROR", message) }

    private func write(_ level: String, _ message: String) {
        let line = "[\(formatter.string(from: Date()))] [\(level)] \(message)\n"
        queue.async { [line] in
            #if DEBUG
            print(line, terminator: "")
            #endif
            guard let data = line.data(using: .utf8) else { return }
            let descriptor = AppPaths.logURL.path.withCString { path in
                open(path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
            }
            guard descriptor >= 0 else { return }
            defer { _ = close(descriptor) }
            _ = fchmod(descriptor, 0o600)
            data.withUnsafeBytes { rawBuffer in
                guard let baseAddress = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
                var offset = 0
                while offset < rawBuffer.count {
                    let written = Darwin.write(descriptor, baseAddress.advanced(by: offset), rawBuffer.count - offset)
                    if written < 0 {
                        if errno == EINTR { continue }
                        break
                    }
                    if written == 0 { break }
                    offset += written
                }
            }
        }
    }
}
