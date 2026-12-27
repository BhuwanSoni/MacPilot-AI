import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum WallpaperFitMode: String, Codable, CaseIterable, Identifiable {
    case fill
    case fit

    var id: String { rawValue }
    var label: String { self == .fill ? "Fill frame" : "Fit whole photo" }
}

enum WallpaperPlaybackOrder: String, Codable, CaseIterable, Identifiable {
    case sequential
    case shuffle

    var id: String { rawValue }
    var label: String { self == .sequential ? "Sequential" : "Shuffle" }
}

enum WallpaperTransitionStyle: String, Codable, CaseIterable, Identifiable {
    case crossfade
    case zoom
    case slide

    var id: String { rawValue }
    var label: String {
        switch self {
        case .crossfade: return "Crossfade"
        case .zoom: return "Gentle zoom"
        case .slide: return "Slide"
        }
    }
}

enum WallpaperIntervalPreset: Int, CaseIterable, Identifiable {
    case oneMinute = 60
    case twoMinutes = 120
    case fiveMinutes = 300
    case tenMinutes = 600
    case fifteenMinutes = 900
    case thirtyMinutes = 1800
    case oneHour = 3600
    case custom = 0

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .oneMinute: return "1 minute"
        case .twoMinutes: return "2 minutes"
        case .fiveMinutes: return "5 minutes"
        case .tenMinutes: return "10 minutes"
        case .fifteenMinutes: return "15 minutes"
        case .thirtyMinutes: return "30 minutes"
        case .oneHour: return "1 hour"
        case .custom: return "Custom interval"
        }
    }

    static func matching(seconds: TimeInterval) -> WallpaperIntervalPreset {
        let rounded = Int(seconds.rounded())
        return allCases.first(where: { $0 != .custom && $0.rawValue == rounded }) ?? .custom
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let minutes = total / 60
        let remainingSeconds = total % 60
        if minutes == 0 { return "\(remainingSeconds) sec" }
        if remainingSeconds == 0 { return minutes == 1 ? "1 min" : "\(minutes) min" }
        return "\(minutes) min \(remainingSeconds) sec"
    }
}

struct WallpaperImage: Codable, Identifiable, Equatable {
    var id: UUID
    var path: String
    var bookmarkData: Data?
    var displayName: String
    var addedAt: Date
    var isFavorite: Bool

    init(
        id: UUID = UUID(),
        path: String,
        bookmarkData: Data? = nil,
        displayName: String,
        addedAt: Date = Date(),
        isFavorite: Bool = false
    ) {
        self.id = id
        self.path = path
        self.bookmarkData = bookmarkData
        self.displayName = displayName
        self.addedAt = addedAt
        self.isFavorite = isFavorite
    }

    private enum CodingKeys: String, CodingKey {
        case id, path, bookmarkData, displayName, addedAt, isFavorite
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedPath = try container.decode(String.self, forKey: .path)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        path = decodedPath
        bookmarkData = try container.decodeIfPresent(Data.self, forKey: .bookmarkData)
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
            ?? URL(fileURLWithPath: decodedPath).deletingPathExtension().lastPathComponent
        addedAt = try container.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
    }
}

struct WallpaperLibraryDocument: Codable, Equatable {
    var images: [WallpaperImage]
    var currentImageID: UUID?
    var intervalSeconds: TimeInterval
    var autoPlay: Bool
    var isPaused: Bool
    var order: WallpaperPlaybackOrder
    var fitMode: WallpaperFitMode
    var transition: WallpaperTransitionStyle

    init(
        images: [WallpaperImage] = [],
        currentImageID: UUID? = nil,
        intervalSeconds: TimeInterval = 300,
        autoPlay: Bool = true,
        isPaused: Bool = false,
        order: WallpaperPlaybackOrder = .sequential,
        fitMode: WallpaperFitMode = .fill,
        transition: WallpaperTransitionStyle = .crossfade
    ) {
        self.images = images
        self.currentImageID = currentImageID
        self.intervalSeconds = intervalSeconds
        self.autoPlay = autoPlay
        self.isPaused = isPaused
        self.order = order
        self.fitMode = fitMode
        self.transition = transition
    }

    private enum CodingKeys: String, CodingKey {
        case images, currentImageID, intervalSeconds, autoPlay, isPaused, order, fitMode, transition
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        images = try container.decodeIfPresent([WallpaperImage].self, forKey: .images) ?? []
        currentImageID = try container.decodeIfPresent(UUID.self, forKey: .currentImageID)
        let interval = try container.decodeIfPresent(TimeInterval.self, forKey: .intervalSeconds) ?? 300
        intervalSeconds = WallpaperStore.clampedInterval(interval)
        autoPlay = try container.decodeIfPresent(Bool.self, forKey: .autoPlay) ?? true
        isPaused = try container.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
        order = try container.decodeIfPresent(WallpaperPlaybackOrder.self, forKey: .order) ?? .sequential
        fitMode = try container.decodeIfPresent(WallpaperFitMode.self, forKey: .fitMode) ?? .fill
        transition = try container.decodeIfPresent(WallpaperTransitionStyle.self, forKey: .transition) ?? .crossfade
    }
}

@MainActor
final class WallpaperStore: ObservableObject {
    static let minimumInterval: TimeInterval = 5
    static let maximumInterval: TimeInterval = 86_400
    private static let supportedExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "tif", "tiff", "bmp", "gif"
    ]

    @Published private(set) var images: [WallpaperImage]
    @Published private(set) var currentImageID: UUID?
    @Published private(set) var lastMotionDirection = 1
    @Published private(set) var errorMessage: String?
    @Published var intervalSeconds: TimeInterval {
        didSet {
            let clamped = Self.clampedInterval(intervalSeconds)
            if clamped != intervalSeconds {
                intervalSeconds = clamped
                return
            }
            configurationChanged()
        }
    }
    @Published var autoPlay: Bool {
        didSet { configurationChanged() }
    }
    @Published var isPaused: Bool {
        didSet { configurationChanged() }
    }
    @Published var order: WallpaperPlaybackOrder {
        didSet { configurationChanged() }
    }
    @Published var fitMode: WallpaperFitMode {
        didSet { configurationChanged() }
    }
    @Published var transition: WallpaperTransitionStyle {
        didSet { configurationChanged() }
    }

    private let store: JSONFileStore<WallpaperLibraryDocument>
    private let imageCache = NSCache<NSString, NSImage>()
    private let thumbnailCache = NSCache<NSString, NSImage>()
    private var slideshowTask: Task<Void, Never>?
    private var hasStarted = false
    private var isApplyingBulkChange = false

    init(storeURL: URL = AppPaths.wallpaperLibraryURL, autoStart: Bool = true) {
        let fileStore = JSONFileStore<WallpaperLibraryDocument>(url: storeURL)
        store = fileStore
        let document = fileStore.load(fallback: WallpaperLibraryDocument())
        images = document.images
        intervalSeconds = Self.clampedInterval(document.intervalSeconds)
        autoPlay = document.autoPlay
        isPaused = document.isPaused
        order = document.order
        fitMode = document.fitMode
        transition = document.transition

        if let current = document.currentImageID, document.images.contains(where: { $0.id == current }) {
            currentImageID = current
        } else {
            currentImageID = document.images.first?.id
        }

        imageCache.countLimit = 8
        thumbnailCache.countLimit = 96

        if autoStart {
            start()
        }
    }

    deinit {
        slideshowTask?.cancel()
    }

    nonisolated static func clampedInterval(_ value: TimeInterval) -> TimeInterval {
        guard value.isFinite else { return 300 }
        return min(86_400, max(5, value.rounded()))
    }

    var currentImage: WallpaperImage? {
        if let currentImageID, let image = images.first(where: { $0.id == currentImageID }) {
            return image
        }
        return images.first
    }

    var currentImageIndex: Int? {
        guard let current = currentImage else { return nil }
        return images.firstIndex(where: { $0.id == current.id })
    }

    var missingImageCount: Int {
        images.filter { isMissing($0) }.count
    }

    var isSlideshowActive: Bool {
        hasStarted && autoPlay && !isPaused && images.count > 1
    }

    var intervalPreset: WallpaperIntervalPreset {
        WallpaperIntervalPreset.matching(seconds: intervalSeconds)
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        scheduleTimer()
    }

    func stop() {
        hasStarted = false
        slideshowTask?.cancel()
        slideshowTask = nil
    }

    @discardableResult
    func addImages(from urls: [URL]) -> Int {
        let existingPaths = Set(images.map { URL(fileURLWithPath: $0.path).standardizedFileURL.path })
        var knownPaths = existingPaths
        var added: [WallpaperImage] = []

        for url in urls {
            let standardized = url.standardizedFileURL
            guard Self.isSupportedImage(standardized) else { continue }
            let resolvedPath = (resolvedURLString(forPath: standardized.path, bookmarkData: nil) ?? standardized.path)
            let canonicalPath = URL(fileURLWithPath: resolvedPath).standardizedFileURL.path
            guard !knownPaths.contains(canonicalPath) else { continue }
            knownPaths.insert(canonicalPath)
            let bookmark = try? standardized.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            let displayName = standardized.deletingPathExtension().lastPathComponent
            added.append(
                WallpaperImage(
                    path: standardized.path,
                    bookmarkData: bookmark,
                    displayName: displayName.isEmpty ? standardized.lastPathComponent : displayName
                )
            )
        }

        guard !added.isEmpty else {
            if !urls.isEmpty { errorMessage = "No new supported image files were found." }
            return 0
        }

        images.append(contentsOf: added)
        if currentImageID == nil || !images.contains(where: { $0.id == currentImageID }) {
            currentImageID = added.first?.id
        }
        errorMessage = nil
        persist()
        scheduleTimer()
        return added.count
    }

    func chooseImages() {
        let panel = NSOpenPanel()
        panel.title = "Add Photos to Memories"
        panel.prompt = "Add Photos"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        if let pictures { panel.directoryURL = pictures }
        guard panel.runModal() == .OK else { return }
        _ = addImages(from: panel.urls)
    }

    func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            handled = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] value, _ in
                var url: URL?
                if let data = value as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                if let value = value as? URL { url = value }
                guard let url else { return }
                Task { @MainActor in self?.addImages(from: [url]) }
            }
        }
        return handled
    }

    func remove(id: UUID) {
        guard let index = images.firstIndex(where: { $0.id == id }) else { return }
        let removedCurrent = currentImageID == id
        images.remove(at: index)
        imageCache.removeObject(forKey: id.uuidString as NSString)
        thumbnailCache.removeObject(forKey: id.uuidString as NSString)

        if images.isEmpty {
            currentImageID = nil
        } else if removedCurrent {
            let replacementIndex = min(index, images.count - 1)
            currentImageID = images[replacementIndex].id
        }
        errorMessage = nil
        persist()
        scheduleTimer()
    }

    func removeMissing() {
        let missingIDs = Set(images.filter { isMissing($0) }.map(\.id))
        guard !missingIDs.isEmpty else { return }
        let previousIndex = currentImageIndex ?? 0
        images.removeAll { missingIDs.contains($0.id) }
        for id in missingIDs {
            imageCache.removeObject(forKey: id.uuidString as NSString)
            thumbnailCache.removeObject(forKey: id.uuidString as NSString)
        }
        if images.isEmpty {
            currentImageID = nil
        } else if currentImageID == nil || !images.contains(where: { $0.id == currentImageID }) {
            currentImageID = images[min(previousIndex, images.count - 1)].id
        }
        persist()
        scheduleTimer()
    }

    func removeAll() {
        images.removeAll()
        currentImageID = nil
        imageCache.removeAllObjects()
        thumbnailCache.removeAllObjects()
        persist()
        scheduleTimer()
    }

    func move(id: UUID, direction: Int) {
        guard let index = images.firstIndex(where: { $0.id == id }) else { return }
        let destination = max(0, min(images.count - 1, index + direction))
        guard destination != index else { return }
        let item = images.remove(at: index)
        images.insert(item, at: destination)
        persist()
    }

    func toggleFavorite(id: UUID) {
        guard let index = images.firstIndex(where: { $0.id == id }) else { return }
        images[index].isFavorite.toggle()
        persist()
    }

    func select(id: UUID) {
        guard images.contains(where: { $0.id == id }) else { return }
        currentImageID = id
        lastMotionDirection = 1
        persist()
        scheduleTimer()
    }

    @discardableResult
    func relocate(id: UUID, to url: URL) -> Bool {
        let standardized = url.standardizedFileURL
        guard Self.isSupportedImage(standardized) else {
            errorMessage = "Choose a supported image file (JPG, PNG, HEIC, or WebP)."
            return false
        }
        guard let index = images.firstIndex(where: { $0.id == id }) else { return false }
        images[index].path = standardized.path
        images[index].bookmarkData = try? standardized.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        let name = standardized.deletingPathExtension().lastPathComponent
        images[index].displayName = name.isEmpty ? standardized.lastPathComponent : name
        imageCache.removeObject(forKey: id.uuidString as NSString)
        thumbnailCache.removeObject(forKey: id.uuidString as NSString)
        errorMessage = nil
        persist()
        return true
    }

    func chooseReplacement(for id: UUID) {
        let panel = NSOpenPanel()
        panel.title = "Locate Photo"
        panel.prompt = "Use Photo"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = relocate(id: id, to: url)
    }

    func next() {
        advance(by: 1, restartTimer: true)
    }

    func previous() {
        advance(by: -1, restartTimer: true)
    }

    func advance(by step: Int, restartTimer: Bool = true) {
        let count = images.count
        guard count > 1 else { return }
        let currentIndex = currentImageIndex ?? (step >= 0 ? -1 : 0)
        lastMotionDirection = step >= 0 ? 1 : -1
        guard let destination = chooseDestination(from: currentIndex, step: step) else { return }
        let nextID = images[destination].id
        guard nextID != currentImageID else { return }
        currentImageID = nextID
        persist()
        if restartTimer { scheduleTimer() }
    }

    func togglePause() {
        isPaused.toggle()
    }

    func resetSettings() {
        isApplyingBulkChange = true
        intervalSeconds = 300
        autoPlay = true
        isPaused = false
        order = .sequential
        fitMode = .fill
        transition = .crossfade
        isApplyingBulkChange = false
        persist()
        scheduleTimer()
    }

    func clearError() {
        errorMessage = nil
    }

    func resolvedURL(for image: WallpaperImage) -> URL? {
        if let path = resolvedURLString(forPath: image.path, bookmarkData: image.bookmarkData) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    func isMissing(_ image: WallpaperImage) -> Bool {
        resolvedURL(for: image) == nil
    }

    func loadImage(for image: WallpaperImage) -> NSImage? {
        let key = image.id.uuidString as NSString
        if let cached = imageCache.object(forKey: key) { return cached }
        guard let url = resolvedURL(for: image) else { return nil }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        guard let loaded = NSImage(contentsOf: url) else { return nil }
        imageCache.setObject(loaded, forKey: key)
        return loaded
    }

    func thumbnail(for image: WallpaperImage, maxPixelSize: CGFloat = 420) -> NSImage? {
        let key = "\(image.id.uuidString)-\(Int(maxPixelSize))" as NSString
        if let cached = thumbnailCache.object(forKey: key) { return cached }
        guard let url = resolvedURL(for: image) else { return nil }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return loadImage(for: image)
        }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return loadImage(for: image)
        }
        let thumbnail = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        thumbnailCache.setObject(thumbnail, forKey: key)
        return thumbnail
    }

    private func chooseDestination(from currentIndex: Int, step: Int) -> Int? {
        let count = images.count
        guard count > 1 else { return nil }
        if order == .shuffle {
            let accessible = images.indices.filter { !isMissing(images[$0]) }
            let pool = accessible.isEmpty ? Array(images.indices) : accessible
            let candidates = pool.filter { $0 != currentIndex }
            return candidates.randomElement() ?? pool.randomElement()
        }

        let hasAccessible = images.contains { !isMissing($0) }
        let direction = step >= 0 ? 1 : -1
        var fallback: Int?
        for offset in 1..<count {
            let candidate = ((currentIndex + direction * offset) % count + count) % count
            guard candidate != currentIndex else { continue }
            if fallback == nil { fallback = candidate }
            if !hasAccessible || !isMissing(images[candidate]) { return candidate }
        }
        if let fallback { return fallback }
        return count > 1 ? (currentIndex + direction + count) % count : nil
    }

    private func configurationChanged() {
        guard !isApplyingBulkChange else { return }
        persist()
        scheduleTimer()
    }

    private func scheduleTimer() {
        slideshowTask?.cancel()
        slideshowTask = nil
        guard hasStarted, autoPlay, !isPaused, images.count > 1 else { return }
        let delay = intervalSeconds
        slideshowTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(delay))
                } catch {
                    return
                }
                guard !Task.isCancelled, let self else { return }
                guard self.autoPlay, !self.isPaused, self.images.count > 1 else { return }
                self.advance(by: 1, restartTimer: false)
            }
        }
    }

    private func persist() {
        store.save(document)
    }

    private var document: WallpaperLibraryDocument {
        WallpaperLibraryDocument(
            images: images,
            currentImageID: currentImage?.id,
            intervalSeconds: intervalSeconds,
            autoPlay: autoPlay,
            isPaused: isPaused,
            order: order,
            fitMode: fitMode,
            transition: transition
        )
    }

    private func resolvedURLString(forPath path: String, bookmarkData: Data?) -> String? {
        if let bookmarkData {
            var isStale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ), FileManager.default.fileExists(atPath: url.path) {
                return url.standardizedFileURL.path
            }
        }
        let direct = URL(fileURLWithPath: path)
        return FileManager.default.fileExists(atPath: direct.path) ? direct.standardizedFileURL.path : nil
    }

    private static func isSupportedImage(_ url: URL) -> Bool {
        let standardized = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: standardized.path) else { return false }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return false
        }
        guard supportedExtensions.contains(standardized.pathExtension.lowercased()) else { return false }
        let didAccess = standardized.startAccessingSecurityScopedResource()
        defer { if didAccess { standardized.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(standardized as CFURL, nil) else { return false }
        return CGImageSourceGetCount(source) > 0
    }
}
