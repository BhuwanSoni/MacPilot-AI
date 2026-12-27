import AppKit
import Combine
import Foundation

enum VideoPlatform: String, Codable, Equatable {
    case youtube = "YouTube"
    case netflix = "Netflix"
    case primeVideo = "Prime Video"
    case disneyPlus = "Disney+"
    case jioHotstar = "JioHotstar"
    case kick = "Kick"
    case twitch = "Twitch"
    case vimeo = "Vimeo"
    case quickTime = "QuickTime"
    case vlc = "VLC"
    case safari = "Safari"
    case chrome = "Chrome"
    case firefox = "Firefox"
    case other = "Video"

    var label: String { rawValue }

    var symbol: String {
        switch self {
        case .youtube: return "play.rectangle.fill"
        case .netflix, .primeVideo, .disneyPlus, .jioHotstar: return "tv.fill"
        case .kick, .twitch: return "dot.radiowaves.left.and.right"
        case .vimeo: return "video.fill"
        case .quickTime, .vlc: return "film.fill"
        case .safari, .chrome, .firefox: return "play.tv.fill"
        case .other: return "video.fill"
        }
    }

    var accentHex: String {
        switch self {
        case .youtube: return "#FF3B30"
        case .netflix: return "#E50914"
        case .primeVideo: return "#00A8E1"
        case .disneyPlus: return "#2B6EFF"
        case .jioHotstar: return "#0A84FF"
        case .kick: return "#53FC18"
        case .twitch: return "#9146FF"
        case .vimeo: return "#1AB7EA"
        case .quickTime, .vlc: return "#5E8BFF"
        case .safari, .chrome, .firefox, .other: return "#5E8BFF"
        }
    }

    static func detect(from playback: MediaPlayback) -> VideoPlatform {
        let host = playback.sourceURL?.host?.lowercased() ?? ""
        let path = playback.sourceURL?.path.lowercased() ?? ""

        if playback.source == .netflix || host.contains("netflix.com") { return .netflix }
        if playback.source == .primeVideo || host.contains("primevideo.com") || (host.contains("amazon.") && (path.contains("video") || path.contains("gp/video"))) {
            return .primeVideo
        }
        if playback.source == .disneyPlus || host.contains("disneyplus.com") { return .disneyPlus }
        if playback.source == .jioHotstar || host.contains("jiohotstar.com") || host.contains("hotstar.com") { return .jioHotstar }
        if playback.source == .kick || host == "kick.com" || host.hasSuffix(".kick.com") { return .kick }
        if playback.source == .twitch || host == "twitch.tv" || host.hasSuffix(".twitch.tv") { return .twitch }
        if host == "vimeo.com" || host.hasSuffix(".vimeo.com") { return .vimeo }
        if playback.source == .youtubeChrome || host.contains("youtube.com") || host.contains("youtu.be") {
            return .youtube
        }
        if playback.source == .quickTime { return .quickTime }
        if playback.source == .vlc { return .vlc }
        if playback.source == .firefox { return .firefox }
        if playback.source == .safari { return .safari }
        if playback.source == .chrome { return .chrome }
        return .other
    }

    static func isVideoPlayback(_ playback: MediaPlayback) -> Bool {
        if playback.source == .spotify || playback.source == .appleMusic || playback.source == .youtubeMusicChrome {
            return false
        }
        if playback.contentKind == .video { return true }
        switch playback.source {
        case .quickTime, .vlc, .netflix, .primeVideo, .disneyPlus, .jioHotstar, .kick, .twitch, .youtubeChrome:
            return true
        default:
            break
        }
        let host = playback.sourceURL?.host?.lowercased() ?? ""
        return host.contains("netflix.com")
            || host.contains("primevideo.com")
            || host.contains("disneyplus.com")
            || host.contains("jiohotstar.com")
            || host.contains("hotstar.com")
            || host == "kick.com" || host.hasSuffix(".kick.com")
            || host == "twitch.tv" || host.hasSuffix(".twitch.tv")
            || host == "vimeo.com" || host.hasSuffix(".vimeo.com")
    }
}

struct BrowserExtensionMediaSession: Codable, Equatable, Sendable {
    var id: String
    var tabId: Int?
    var title: String
    var artist: String?
    var platform: String?
    var url: String
    var artworkURL: String?
    var position: Double?
    var duration: Double?
    var isPlaying: Bool
    var isMuted: Bool?
    var playbackRate: Double?
    var browserName: String?
    var bundleIdentifier: String?
    var isActiveTab: Bool?
    var isFullscreen: Bool?
    var contentKind: String?
    var isLive: Bool?
    var updatedAt: Date?

    func toMediaPlayback(receivedAt: Date = Date()) -> MediaPlayback? {
        guard let sourceURL = URL(string: url),
              let scheme = sourceURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }
        let host = sourceURL.host?.lowercased() ?? ""
        let path = sourceURL.path.lowercased()
        let lowerPlatform = platform?.lowercased() ?? ""
        let browser = browserName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? browserName!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "Browser"
        let source: MediaSource
        if host.contains("music.youtube.com") || lowerPlatform.contains("youtube music") {
            source = .youtubeMusicChrome
        } else if host.contains("open.spotify.com") || lowerPlatform == "spotify" {
            source = .spotify
        } else if host.contains("youtube.com") || host.contains("youtu.be") || lowerPlatform == "youtube" {
            source = .youtubeChrome
        } else if host.contains("netflix.com") || lowerPlatform == "netflix" {
            source = .netflix
        } else if host.contains("primevideo.com") || (host.contains("amazon.") && (path.contains("video") || path.contains("gp/video"))) || lowerPlatform.contains("prime") {
            source = .primeVideo
        } else if host.contains("disneyplus.com") || lowerPlatform.contains("disney") {
            source = .disneyPlus
        } else if host.contains("jiohotstar.com") || host.contains("hotstar.com") || lowerPlatform.contains("hotstar") {
            source = .jioHotstar
        } else if host == "kick.com" || host.hasSuffix(".kick.com") || lowerPlatform == "kick" {
            source = .kick
        } else if host == "twitch.tv" || host.hasSuffix(".twitch.tv") || lowerPlatform == "twitch" {
            source = .twitch
        } else if browser.localizedCaseInsensitiveContains("firefox") {
            source = .firefox
        } else if browser.localizedCaseInsensitiveContains("safari") {
            source = .safari
        } else {
            source = .chrome
        }

        let cleanArtwork = artworkURL
            .flatMap { URL(string: $0) }
            .flatMap { url in
                let s = url.scheme?.lowercased()
                return (s == "http" || s == "https") ? url : nil
            }
        let kind: MediaContentKind
        if let rawKind = contentKind, let parsed = MediaContentKind(rawValue: rawKind.lowercased()), parsed != .unknown {
            kind = parsed
        } else if source == .spotify || source == .youtubeMusicChrome {
            kind = .audio
        } else {
            kind = .video
        }
        let safePos = position.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let isInfinite = duration.map { $0.isInfinite || $0.isNaN } ?? false
        let live = (isLive ?? false) || isInfinite
        let safeDur = live ? nil : duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let safeRate = playbackRate.flatMap { $0.isFinite && $0 >= 0.25 && $0 <= 4.0 ? $0 : nil }
        let artistLabel = artist?.trimmingCharacters(in: .whitespacesAndNewlines)
        let bundle = bundleIdentifier ?? Self.inferredBundleIdentifier(for: browser)
        let isVideo = kind == .video

        return MediaPlayback(
            title: String(cleanTitle.prefix(240)),
            artist: String((artistLabel?.isEmpty == false ? artistLabel! : source.rawValue).prefix(160)),
            album: nil,
            source: source,
            artworkURL: cleanArtwork,
            sourceURL: sourceURL,
            position: safePos,
            duration: safeDur,
            isPlaying: isPlaying,
            canPlayPause: tabId != nil,
            canSkip: false,
            canSeek: tabId != nil && !live && safeDur != nil,
            updatedAt: receivedAt,
            browserTarget: nil,
            pwaTarget: nil,
            sourceApplicationName: browser,
            sourceBundleIdentifier: bundle,
            contentKind: kind,
            playbackRate: live ? nil : safeRate,
            canAdjustSpeed: tabId != nil && isVideo && !live,
            isMuted: isMuted ?? false,
            canMute: tabId != nil,
            canFullscreen: tabId != nil && isVideo,
            isFullscreen: isFullscreen ?? false,
            isActiveBrowserTab: isActiveTab ?? false,
            isLive: live
        )
    }

    static func inferredBundleIdentifier(for browserName: String) -> String? {
        let lower = browserName.lowercased()
        if lower.contains("firefox") { return "org.mozilla.firefox" }
        if lower.contains("brave") { return "com.brave.Browser" }
        if lower.contains("edge") { return "com.microsoft.edgemac" }
        if lower.contains("arc") { return "company.thebrowser.Browser" }
        if lower.contains("safari") { return "com.apple.Safari" }
        if lower.contains("chrome") { return "com.google.Chrome" }
        return nil
    }
}

struct BrowserMediaCommand: Codable, Equatable, Sendable {
    var id: String
    var tabId: Int
    var action: String
    var value: Double?
}

struct VideoActivity: Identifiable, Equatable {
    let id: String
    var playback: MediaPlayback
    var platform: VideoPlatform
    var browserOrAppName: String
    var lastActiveAt: Date

    var title: String { playback.title }
    var subtitle: String { playback.artist }
    var thumbnailURL: URL? { playback.artworkURL }
    var bundleIdentifier: String? { playback.sourceBundleIdentifier }
    var position: TimeInterval? { playback.position }
    var duration: TimeInterval? { playback.duration }
    var progress: Double? { playback.progress }
    var isPlaying: Bool { playback.isPlaying }
    var isMuted: Bool { playback.isMuted }
    var canMute: Bool { playback.canMute }
    var canFullscreen: Bool { playback.canFullscreen }
    var isFullscreen: Bool { playback.isFullscreen }
    var canPlayPause: Bool { playback.canPlayPause }
    var canSeek: Bool { playback.canSeek }
    var canAdjustSpeed: Bool { playback.canAdjustSpeed }
    var playbackRate: Double? { playback.playbackRate }
    var isActiveTab: Bool { playback.isActiveBrowserTab }
    var isLive: Bool { playback.isLive }

    var sourceDisplayName: String {
        if browserOrAppName.caseInsensitiveCompare(platform.label) == .orderedSame {
            return platform.label
        }
        return "\(platform.label) · \(browserOrAppName)"
    }

    static func identifier(for playback: MediaPlayback) -> String {
        if let target = playback.browserTarget {
            return "tab:\(target.bundleIdentifier):\(target.windowIndex):\(target.tabIndex)"
        }
        if let pwa = playback.pwaTarget {
            return "pwa:\(pwa.pid)"
        }
        return "app:\(playback.sourceBundleIdentifier ?? playback.source.rawValue)"
    }
}

enum IslandMediaFocusMode: String, Equatable {
    case auto
    case video
    case music
}

@MainActor
final class VideoActivityManager: ObservableObject {
    @Published private(set) var videoSessions: [VideoActivity] = []
    @Published private(set) var primaryVideo: VideoActivity?
    @Published private(set) var primaryMusic: MediaPlayback?
    @Published private(set) var frontmostBundleIdentifier: String?
    @Published var focusMode: IslandMediaFocusMode = .auto
    @Published var selectedVideoID: String?

    private weak var media: MediaService?
    private var cancellables = Set<AnyCancellable>()
    private var workspaceObserver: NSObjectProtocol?
    private var extensionExpiryTask: Task<Void, Never>?
    private var lastNativeCandidates: [MediaPlayback] = []
    private var lastFallbackNowPlaying: MediaPlayback?
    private var extensionSessions: [String: (session: BrowserExtensionMediaSession, playback: MediaPlayback, receivedAt: Date)] = [:]
    private var videoIDToExtensionTab: [String: (tabId: Int, bundleIdentifier: String?)] = [:]
    private var lastVideoActiveAt: Date = .distantPast
    private var lastMusicActiveAt: Date = .distantPast
    private var lastVideoID: String?
    private var lastMusicKey: String?

    var onQueueBrowserCommand: ((BrowserMediaCommand) -> Void)?
    static let extensionSessionTTL: TimeInterval = 12.0

    var hasActiveVideo: Bool { primaryVideo != nil }
    var hasActiveMusic: Bool { primaryMusic != nil }
    var hasBothMusicAndVideo: Bool { primaryVideo != nil && primaryMusic != nil }

    var isVideoPrioritized: Bool {
        Self.shouldPrioritizeVideo(
            video: primaryVideo,
            music: primaryMusic,
            focusMode: focusMode,
            frontmostBundleIdentifier: frontmostBundleIdentifier,
            lastVideoActiveAt: lastVideoActiveAt,
            lastMusicActiveAt: lastMusicActiveAt
        )
    }

    var effectivePlayback: MediaPlayback? {
        if isVideoPrioritized, let primaryVideo {
            return primaryVideo.playback
        }
        return primaryMusic ?? primaryVideo?.playback ?? media?.nowPlaying
    }

    init(media: MediaService? = nil) {
        self.media = media
        frontmostBundleIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier

        if let media {
            media.$activeCandidates
                .receive(on: RunLoop.main)
                .sink { [weak self, weak media] candidates in
                    self?.ingest(candidates: candidates, fallbackNowPlaying: media?.nowPlaying)
                }
                .store(in: &cancellables)

            media.$nowPlaying
                .receive(on: RunLoop.main)
                .sink { [weak self, weak media] nowPlaying in
                    guard let self, let media else { return }
                    if media.activeCandidates.isEmpty {
                        self.ingest(candidates: nowPlaying.map { [$0] } ?? [], fallbackNowPlaying: nowPlaying)
                    }
                }
                .store(in: &cancellables)
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in
                self?.frontmostBundleIdentifier = app?.bundleIdentifier
            }
        }
    }

    deinit {
        extensionExpiryTask?.cancel()
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
    }

    func ingestBrowserExtensionSessions(_ sessions: [BrowserExtensionMediaSession], now: Date = Date()) {
        let clamped = Array(sessions.prefix(20))
        var next: [String: (session: BrowserExtensionMediaSession, playback: MediaPlayback, receivedAt: Date)] = [:]
        for item in clamped {
            guard let playback = item.toMediaPlayback(receivedAt: now) else { continue }
            next[item.id] = (item, playback, now)
        }
        extensionSessions = next
        scheduleExtensionExpiryCheck()
        recomputeMerged(now: now)
    }

    func pruneExpiredExtensionSessions(now: Date = Date()) {
        let before = extensionSessions.count
        extensionSessions = extensionSessions.filter { now.timeIntervalSince($0.value.receivedAt) <= Self.extensionSessionTTL }
        if extensionSessions.count != before {
            recomputeMerged(now: now)
        }
        if !extensionSessions.isEmpty {
            scheduleExtensionExpiryCheck()
        }
    }

    private func scheduleExtensionExpiryCheck() {
        extensionExpiryTask?.cancel()
        guard !extensionSessions.isEmpty else { return }
        extensionExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.pruneExpiredExtensionSessions()
        }
    }

    func ingest(candidates: [MediaPlayback], fallbackNowPlaying: MediaPlayback?) {
        lastNativeCandidates = candidates
        lastFallbackNowPlaying = fallbackNowPlaying
        recomputeMerged(now: Date())
    }

    private func recomputeMerged(now: Date) {
        let nativePool = lastNativeCandidates.isEmpty ? (lastFallbackNowPlaying.map { [$0] } ?? []) : lastNativeCandidates
        let merged = Self.mergeNativeAndExtension(
            nativeCandidates: nativePool,
            extensionEntries: Array(extensionSessions.values.map { ($0.session, $0.playback) })
        )
        videoIDToExtensionTab = merged.extensionLookup

        let partitioned = Self.partition(
            candidates: merged.candidates,
            frontmostBundleIdentifier: frontmostBundleIdentifier,
            previousVideos: videoSessions,
            selectedVideoID: selectedVideoID,
            now: now
        )

        videoSessions = partitioned.videos
        primaryVideo = partitioned.primaryVideo
        primaryMusic = partitioned.primaryMusic

        if let v = primaryVideo {
            if v.id != lastVideoID || (v.isPlaying && lastVideoActiveAt < now.addingTimeInterval(-10)) {
                if v.isPlaying || lastVideoID != v.id {
                    lastVideoActiveAt = now
                }
            }
            lastVideoID = v.id
        } else {
            lastVideoID = nil
            selectedVideoID = nil
            if focusMode == .video { focusMode = .auto }
        }

        if let m = primaryMusic {
            let key = "\(m.title)|\(m.artist)|\(m.source.rawValue)"
            if key != lastMusicKey || (m.isPlaying && lastMusicActiveAt < now.addingTimeInterval(-10)) {
                if m.isPlaying || lastMusicKey != key {
                    lastMusicActiveAt = now
                }
            }
            lastMusicKey = key
        } else {
            lastMusicKey = nil
            if focusMode == .music { focusMode = .auto }
        }
    }

    nonisolated static func mergeNativeAndExtension(
        nativeCandidates: [MediaPlayback],
        extensionEntries: [(session: BrowserExtensionMediaSession, playback: MediaPlayback)]
    ) -> (candidates: [MediaPlayback], extensionLookup: [String: (tabId: Int, bundleIdentifier: String?)]) {
        var result = nativeCandidates
        var lookup: [String: (tabId: Int, bundleIdentifier: String?)] = [:]

        for (session, extPlayback) in extensionEntries {
            let extKey = normalizedMediaURLKey(extPlayback.sourceURL)
            if let existingIdx = result.firstIndex(where: { candidate in
                guard let key = normalizedMediaURLKey(candidate.sourceURL), let extKey else { return false }
                return key == extKey
            }) {
                var enriched = result[existingIdx]
                if enriched.artworkURL == nil { enriched.artworkURL = extPlayback.artworkURL }
                if enriched.position == nil { enriched.position = extPlayback.position }
                if enriched.duration == nil { enriched.duration = extPlayback.duration }
                if enriched.playbackRate == nil { enriched.playbackRate = extPlayback.playbackRate }
                if !enriched.canPlayPause, extPlayback.canPlayPause { enriched.canPlayPause = true }
                if !enriched.canSeek, extPlayback.canSeek { enriched.canSeek = true }
                if !enriched.canMute, extPlayback.canMute { enriched.canMute = true }
                if !enriched.canFullscreen, extPlayback.canFullscreen { enriched.canFullscreen = true }
                if !enriched.canAdjustSpeed, extPlayback.canAdjustSpeed { enriched.canAdjustSpeed = true }
                enriched.isPlaying = extPlayback.isPlaying
                enriched.isMuted = extPlayback.isMuted
                enriched.isFullscreen = extPlayback.isFullscreen
                if extPlayback.isLive {
                    enriched.isLive = true
                    enriched.duration = nil
                    enriched.canSeek = false
                    enriched.canAdjustSpeed = false
                }
                if extPlayback.isActiveBrowserTab { enriched.isActiveBrowserTab = true }
                result[existingIdx] = enriched
                if let tabId = session.tabId {
                    lookup[VideoActivity.identifier(for: enriched)] = (tabId, enriched.sourceBundleIdentifier)
                }
            } else {
                result.append(extPlayback)
                if let tabId = session.tabId {
                    lookup[VideoActivity.identifier(for: extPlayback)] = (tabId, extPlayback.sourceBundleIdentifier)
                }
            }
        }
        return (result, lookup)
    }

    nonisolated static func normalizedMediaURLKey(_ url: URL?) -> String? {
        guard let url, let host = url.host?.lowercased() else { return nil }
        let normalizedHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        var path = url.path.lowercased()
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let videoID = components.queryItems?.first(where: { $0.name == "v" })?.value {
            return "\(normalizedHost)\(path)?v=\(videoID)"
        }
        return "\(normalizedHost)\(path)"
    }

    func selectVideo(id: String) {
        guard videoSessions.contains(where: { $0.id == id }) else { return }
        selectedVideoID = id
        focusMode = .video
        primaryVideo = videoSessions.first(where: { $0.id == id })
    }

    func switchToVideo() {
        guard primaryVideo != nil else { return }
        focusMode = .video
    }

    func switchToMusic() {
        guard primaryMusic != nil else { return }
        focusMode = .music
    }

    func toggleMediaFocus() {
        guard hasBothMusicAndVideo else { return }
        focusMode = isVideoPrioritized ? .music : .video
    }

    func togglePlayPause() async {
        guard let video = primaryVideo else { return }
        if video.playback.browserTarget != nil, let media {
            await media.togglePlayPause(for: video.playback)
        } else if let ext = videoIDToExtensionTab[video.id] {
            onQueueBrowserCommand?(BrowserMediaCommand(id: UUID().uuidString, tabId: ext.tabId, action: "playPause", value: nil))
        } else if let media {
            await media.togglePlayPause(for: video.playback)
        }
    }

    func toggleMute() async {
        guard let video = primaryVideo else { return }
        if video.playback.browserTarget != nil, let media {
            await media.toggleMute(for: video.playback)
        } else if let ext = videoIDToExtensionTab[video.id] {
            onQueueBrowserCommand?(BrowserMediaCommand(id: UUID().uuidString, tabId: ext.tabId, action: "toggleMute", value: nil))
        } else if let media {
            await media.toggleMute(for: video.playback)
        }
    }

    func toggleFullscreen() async {
        guard let video = primaryVideo else { return }
        if video.playback.browserTarget != nil, let media {
            await media.toggleFullscreen(for: video.playback)
        } else if let ext = videoIDToExtensionTab[video.id] {
            onQueueBrowserCommand?(BrowserMediaCommand(id: UUID().uuidString, tabId: ext.tabId, action: "toggleFullscreen", value: nil))
        } else if let media {
            await media.toggleFullscreen(for: video.playback)
        }
    }

    func seek(toFraction fraction: Double) async {
        guard let video = primaryVideo else { return }
        if video.playback.browserTarget != nil, let media {
            await media.seek(toFraction: fraction, for: video.playback)
        } else if let ext = videoIDToExtensionTab[video.id] {
            onQueueBrowserCommand?(BrowserMediaCommand(id: UUID().uuidString, tabId: ext.tabId, action: "seekFraction", value: min(1, max(0, fraction))))
        } else if let media {
            await media.seek(toFraction: fraction, for: video.playback)
        }
    }

    func seek(by offset: TimeInterval) async {
        guard let video = primaryVideo else { return }
        if video.playback.browserTarget != nil, let media {
            await media.seek(by: offset, for: video.playback)
        } else if let ext = videoIDToExtensionTab[video.id] {
            onQueueBrowserCommand?(BrowserMediaCommand(id: UUID().uuidString, tabId: ext.tabId, action: "seekBy", value: offset))
        } else if let media {
            await media.seek(by: offset, for: video.playback)
        }
    }

    func setPlaybackSpeed(_ rate: Double) async {
        guard let video = primaryVideo else { return }
        if video.playback.browserTarget != nil, let media {
            await media.setPlaybackSpeed(rate, for: video.playback)
        } else if let ext = videoIDToExtensionTab[video.id] {
            onQueueBrowserCommand?(BrowserMediaCommand(id: UUID().uuidString, tabId: ext.tabId, action: "setSpeed", value: rate))
        } else if let media {
            await media.setPlaybackSpeed(rate, for: video.playback)
        }
    }

    func focusVideoWindow() async {
        guard let video = primaryVideo else { return }
        if video.playback.browserTarget != nil, let media {
            await media.focusSourceWindow(for: video.playback)
            return
        }
        if let ext = videoIDToExtensionTab[video.id] {
            onQueueBrowserCommand?(BrowserMediaCommand(id: UUID().uuidString, tabId: ext.tabId, action: "focusTab", value: nil))
            if let bundle = ext.bundleIdentifier,
               let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first {
                app.activate()
            }
            return
        }
        if let media {
            await media.focusSourceWindow(for: video.playback)
        }
    }

    static func partition(
        candidates: [MediaPlayback],
        frontmostBundleIdentifier: String?,
        previousVideos: [VideoActivity],
        selectedVideoID: String?,
        now: Date = Date()
    ) -> (videos: [VideoActivity], primaryVideo: VideoActivity?, primaryMusic: MediaPlayback?) {
        var uniqueVideos: [String: VideoActivity] = [:]
        var musicList: [MediaPlayback] = []

        for item in candidates {
            if VideoPlatform.isVideoPlayback(item) {
                let id = VideoActivity.identifier(for: item)
                let prev = previousVideos.first(where: { $0.id == id })
                let platform = VideoPlatform.detect(from: item)
                let appName = item.sourceApplicationName ?? platform.label
                let lastActive = (item.isPlaying || prev == nil) ? now : (prev?.lastActiveAt ?? now)
                let activity = VideoActivity(
                    id: id,
                    playback: item,
                    platform: platform,
                    browserOrAppName: appName,
                    lastActiveAt: lastActive
                )
                if let existing = uniqueVideos[id] {
                    if activity.isPlaying && !existing.isPlaying {
                        uniqueVideos[id] = activity
                    }
                } else {
                    uniqueVideos[id] = activity
                }
            } else {
                musicList.append(item)
            }
        }

        let sortedVideos = uniqueVideos.values.sorted { lhs, rhs in
            if lhs.isPlaying != rhs.isPlaying { return lhs.isPlaying && !rhs.isPlaying }
            let lhsFront = lhs.bundleIdentifier != nil && lhs.bundleIdentifier == frontmostBundleIdentifier
            let rhsFront = rhs.bundleIdentifier != nil && rhs.bundleIdentifier == frontmostBundleIdentifier
            if lhsFront != rhsFront { return lhsFront && !rhsFront }
            if lhs.isActiveTab != rhs.isActiveTab { return lhs.isActiveTab && !rhs.isActiveTab }
            if lhs.lastActiveAt != rhs.lastActiveAt { return lhs.lastActiveAt > rhs.lastActiveAt }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }

        let chosenVideo = selectedVideoID.flatMap { id in sortedVideos.first(where: { $0.id == id }) }
            ?? sortedVideos.first

        let sortedMusic = musicList.sorted { lhs, rhs in
            if lhs.isPlaying != rhs.isPlaying { return lhs.isPlaying && !rhs.isPlaying }
            let lhsFront = lhs.sourceBundleIdentifier != nil && lhs.sourceBundleIdentifier == frontmostBundleIdentifier
            let rhsFront = rhs.sourceBundleIdentifier != nil && rhs.sourceBundleIdentifier == frontmostBundleIdentifier
            if lhsFront != rhsFront { return lhsFront && !rhsFront }
            return lhs.updatedAt > rhs.updatedAt
        }

        return (sortedVideos, chosenVideo, sortedMusic.first)
    }

    static func shouldPrioritizeVideo(
        video: VideoActivity?,
        music: MediaPlayback?,
        focusMode: IslandMediaFocusMode,
        frontmostBundleIdentifier: String?,
        lastVideoActiveAt: Date,
        lastMusicActiveAt: Date
    ) -> Bool {
        guard let video else { return false }
        guard let music else { return true }

        switch focusMode {
        case .video: return true
        case .music: return false
        case .auto: break
        }

        if video.isPlaying != music.isPlaying {
            return video.isPlaying
        }

        let videoFront = video.bundleIdentifier != nil && video.bundleIdentifier == frontmostBundleIdentifier
        let musicFront = music.sourceBundleIdentifier != nil && music.sourceBundleIdentifier == frontmostBundleIdentifier
        if videoFront != musicFront {
            return videoFront
        }

        return lastVideoActiveAt >= lastMusicActiveAt
    }
}
