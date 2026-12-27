import Darwin
import Foundation

enum SecureFileIO {
    static func prepareDirectory(_ directory: URL, forcePermissions: Bool = false) throws {
        let fileManager = FileManager.default
        let standardized = directory.standardizedFileURL
        let existed = fileManager.fileExists(atPath: standardized.path)
        var createdDirectories: [URL] = []

        if !existed {
            var cursor = standardized
            while cursor.path != "/" && !fileManager.fileExists(atPath: cursor.path) {
                createdDirectories.append(cursor)
                cursor = cursor.deletingLastPathComponent()
            }
        }

        try fileManager.createDirectory(
            at: standardized,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        let supportPath = AppPaths.supportDirectory.standardizedFileURL.path
        let isWithinSupport = standardized.path == supportPath || standardized.path.hasPrefix(supportPath + "/")
        if forcePermissions || isWithinSupport {
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: standardized.path)
        }
        for created in createdDirectories {
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: created.path)
        }
    }

    static func writeAtomic(_ data: Data, to url: URL, forceDirectoryPermissions: Bool = false) throws {
        let directory = url.deletingLastPathComponent()
        try prepareDirectory(directory, forcePermissions: forceDirectoryPermissions)

        let temporaryURL = directory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let descriptor = temporaryURL.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        }
        guard descriptor >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        var shouldRemoveTemporaryFile = true
        defer {
            if shouldRemoveTemporaryFile {
                temporaryURL.withUnsafeFileSystemRepresentation { path in
                    if let path { _ = unlink(path) }
                }
            }
        }

        var writeError: Int32 = 0
        data.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            while offset < rawBuffer.count {
                let written = Darwin.write(descriptor, baseAddress.advanced(by: offset), rawBuffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    writeError = errno
                    break
                }
                if written == 0 {
                    writeError = EIO
                    break
                }
                offset += written
            }
        }
        if writeError == 0, fchmod(descriptor, 0o600) != 0 {
            writeError = errno
        }
        if close(descriptor) != 0, writeError == 0 {
            writeError = errno
        }
        guard writeError == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: writeError) ?? .EIO)
        }

        let renameResult = temporaryURL.withUnsafeFileSystemRepresentation { sourcePath -> Int32 in
            url.withUnsafeFileSystemRepresentation { destinationPath -> Int32 in
                guard let sourcePath, let destinationPath else { return -1 }
                return Darwin.rename(sourcePath, destinationPath)
            }
        }
        guard renameResult == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        shouldRemoveTemporaryFile = false
    }
}
