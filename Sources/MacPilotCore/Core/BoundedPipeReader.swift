import Foundation

enum BoundedPipeReader {
    static let defaultMaximumBytes = 262_144

    static func read(from handle: FileHandle, maximumBytes: Int = defaultMaximumBytes) -> Data {
        let limit = max(0, maximumBytes)
        var retained = Data()
        retained.reserveCapacity(min(limit, 65_536))

        while true {
            let chunk: Data
            do {
                guard let read = try handle.read(upToCount: 16_384), !read.isEmpty else { break }
                chunk = read
            } catch {
                break
            }
            if retained.count < limit {
                let remaining = limit - retained.count
                retained.append(chunk.prefix(remaining))
            }
        }
        return retained
    }
}
