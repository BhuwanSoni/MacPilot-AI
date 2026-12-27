import Foundation

struct JSONFileStore<Value: Codable> {
    let url: URL

    func loadOptional() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Value.self, from: data)
        } catch {
            AppLog.shared.warning("Could not decode \(url.lastPathComponent): \(error.localizedDescription)")
            return nil
        }
    }

    func load(fallback: Value) -> Value { loadOptional() ?? fallback }

    @discardableResult
    func save(_ value: Value) -> Bool {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(value)
            try SecureFileIO.writeAtomic(data, to: url)
            return true
        } catch {
            AppLog.shared.error("Could not save \(url.lastPathComponent): \(error.localizedDescription)")
            return false
        }
    }
}
