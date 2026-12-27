import AppKit
import Foundation

struct LauncherItem: Codable, Identifiable, Equatable {
    var id: UUID
    var path: String
    var name: String
    var group: String
}

@MainActor
final class LauncherStore: ObservableObject {
    @Published private(set) var items: [LauncherItem] = []
    @Published private(set) var appLibrary: [LauncherItem] = []
    @Published private(set) var isScanningApplications = false
    @Published private(set) var errorMessage: String?

    private let store = JSONFileStore<[LauncherItem]>(url: AppPaths.launcherURL)
    private var libraryScanTask: Task<Void, Never>?

    init() {
        let loaded = store.load(fallback: [])
        if loaded.isEmpty {
            items = Self.defaultApplications()
            store.save(items)
        } else {
            items = loaded.filter { FileManager.default.fileExists(atPath: $0.path) }
        }
    }

    deinit {
        libraryScanTask?.cancel()
    }

    var groups: [String] {
        Array(Set(items.map(\.group))).sorted()
    }

    func items(in group: String) -> [LauncherItem] {
        items.filter { $0.group == group }
    }

    func addApplication(url: URL) {
        guard url.pathExtension.lowercased() == "app" else {
            errorMessage = "Choose a macOS application (.app)."
            return
        }
        let standardized = url.standardizedFileURL
        if let existing = items.firstIndex(where: { $0.path == standardized.path }) {
            items.remove(at: existing)
        }
        let name = FileManager.default.displayName(atPath: standardized.path).replacingOccurrences(of: ".app", with: "")
        items.append(LauncherItem(id: UUID(), path: standardized.path, name: name, group: "Favorites"))
        persist()
    }

    func chooseApplications() {
        let panel = NSOpenPanel()
        panel.title = "Add Applications"
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { addApplication(url: url) }
    }

    func remove(id: UUID) {
        items.removeAll { $0.id == id }
        persist()
    }

    func rename(id: UUID, name: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        items[index].name = cleaned
        persist()
    }

    func setGroup(id: UUID, group: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].group = group.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Favorites" : group
        persist()
    }

    func launch(_ item: LauncherItem) {
        let url = URL(fileURLWithPath: item.path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            errorMessage = "\(item.name) is no longer installed at this location."
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] _, error in
            if let error {
                Task { @MainActor in self?.errorMessage = error.localizedDescription }
            }
        }
    }

    func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier("public.file-url") {
            handled = true
            provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) { [weak self] value, _ in
                var url: URL?
                if let data = value as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                if let value = value as? URL { url = value }
                if let url {
                    Task { @MainActor in self?.addApplication(url: url) }
                }
            }
        }
        return handled
    }

    func clear() {
        items = []
        persist()
    }

    func refreshApplicationLibrary() {
        guard !isScanningApplications else { return }
        isScanningApplications = true
        libraryScanTask?.cancel()
        libraryScanTask = Task { [weak self] in
            let applications = await Task.detached(priority: .utility) {
                Self.scanApplications()
            }.value
            guard !Task.isCancelled, let self else { return }
            self.appLibrary = applications
            self.isScanningApplications = false
        }
    }

    private func persist() {
        if !store.save(items) { errorMessage = "Could not save launcher changes." }
    }

    private static func defaultApplications() -> [LauncherItem] {
        let candidates = [
            ("/Applications/Safari.app", "Safari"),
            ("/System/Applications/Calendar.app", "Calendar"),
            ("/System/Applications/Notes.app", "Notes"),
            ("/System/Applications/Music.app", "Music"),
            ("/System/Applications/Utilities/Terminal.app", "Terminal"),
            ("/System/Applications/System Settings.app", "System Settings")
        ]
        return candidates.compactMap { path, name in
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return LauncherItem(id: UUID(), path: path, name: name, group: "Favorites")
        }
    }

    nonisolated static func scanApplications() -> [LauncherItem] {
        let homeApplications = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        let roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            homeApplications
        ]
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .localizedNameKey]
        var seen = Set<String>()
        var result: [LauncherItem] = []

        for root in roots where FileManager.default.fileExists(atPath: root.path) {
            guard let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let url as URL in enumerator where url.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
                let standardized = url.standardizedFileURL
                guard seen.insert(standardized.path).inserted else { continue }
                let rawName = (try? standardized.resourceValues(forKeys: Set(keys)).localizedName)
                    ?? FileManager.default.displayName(atPath: standardized.path)
                let name = rawName.hasSuffix(".app") ? String(rawName.dropLast(4)) : rawName
                let group = standardized.path.hasPrefix("/System/") ? "System" : "Applications"
                result.append(LauncherItem(id: UUID(), path: standardized.path, name: name, group: group))
            }
        }

        return result.sorted { lhs, rhs in
            lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}
