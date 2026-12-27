import Foundation

/// Prompt-free, owner-only (0600) credential store inside MacPilot's private
/// Application Support directory (0700, excluded from Time Machine/iCloud backups).
///
/// Using this store instead of the legacy macOS login Keychain prevents macOS
/// from displaying a keychain unlock/password dialog on every launch or local
/// ad-hoc rebuild of the open-source app.
enum KeychainStore {
    private static let lock = NSLock()
    private static let defaultStoreURL: URL = {
        AppPaths.supportDirectory.appendingPathComponent(".credentials.json")
    }()

    static func set(_ value: String, account: String, storeURL: URL? = nil) throws {
        let targetURL = storeURL ?? defaultStoreURL
        lock.lock()
        defer { lock.unlock() }
        var map = loadMapLocked(from: targetURL)
        map[account] = value
        try saveMapLocked(map, to: targetURL)
    }

    static func value(account: String, storeURL: URL? = nil) -> String? {
        let targetURL = storeURL ?? defaultStoreURL
        lock.lock()
        defer { lock.unlock() }
        return loadMapLocked(from: targetURL)[account]
    }

    static func delete(account: String, storeURL: URL? = nil) {
        let targetURL = storeURL ?? defaultStoreURL
        lock.lock()
        defer { lock.unlock() }
        var map = loadMapLocked(from: targetURL)
        guard map.removeValue(forKey: account) != nil else { return }
        try? saveMapLocked(map, to: targetURL)
    }

    private static func loadMapLocked(from url: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private static func saveMapLocked(_ map: [String: String], to targetURL: URL) throws {
        let data = try JSONEncoder().encode(map)
        try SecureFileIO.writeAtomic(data, to: targetURL, forceDirectoryPermissions: true)
        var url = targetURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}

enum KeychainError: LocalizedError {
    case status(OSStatus)

    var errorDescription: String? {
        switch self {
        case .status(let status):
            return SecCopyErrorMessageString(status, nil) as String? ?? "Credential store error \(status)"
        }
    }
}
