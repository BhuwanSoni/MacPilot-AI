import AppKit
import Foundation

private struct MediaApplication: Hashable {
    enum Kind: Hashable {
        case spotify
        case appleMusic
        case quickTime
        case vlc
        case chromium
        case safari
        case pwa(PWAApplicationKind)
        case generic
    }

    let bundleIdentifier: String
    let name: String
    let kind: Kind
    let pid: Int32?

    var isBrowser: Bool { kind == .chromium || kind == .safari }

    var pwaKind: PWAApplicationKind? {
        if case .pwa(let kind) = kind { return kind }
        return nil
    }
}

private struct DetectionOutcome {
    var playback: MediaPlayback?
    var candidates: [MediaPlayback] = []
    var warning: String?
}

@MainActor
final class MediaService: ObservableObject {
    @Published private(set) var nowPlaying: MediaPlayback?
    @Published private(set) var activeCandidates: [MediaPlayback] = []
    @Published private(set) var history: [MediaHistoryItem] = []
    @Published private(set) var isEnabled = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastChecked: Date?
    @Published private(set) var accessibilityTrusted = AccessibilityMediaReader.isTrusted

    private let database: SQLiteDatabase?
    private let settingsStore: SettingsStore
    private var pollingTask: Task<Void, Never>?
    private var lastQueryError: String?

    init(database: SQLiteDatabase?, settingsStore: SettingsStore) {
        self.database = database
        self.settingsStore = settingsStore
        loadHistory()
    }

    func enable(interval: TimeInterval? = nil) {
        if settingsStore.settings.mediaDetectionEnabled != true {
            settingsStore.settings.mediaDetectionEnabled = true
        }
        isEnabled = true
        errorMessage = nil
        startPolling(interval: interval ?? TimeInterval(max(2, settingsStore.settings.mediaRefreshSeconds)))
    }

    func disable() {
        settingsStore.settings.mediaDetectionEnabled = false
        isEnabled = false
        pollingTask?.cancel()
        pollingTask = nil
        nowPlaying = nil
        activeCandidates = []
        errorMessage = nil
        lastQueryError = nil
    }

    func startPolling(interval: TimeInterval) {
        pollingTask?.cancel()
        isEnabled = true
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshNow()
                try? await Task.sleep(for: .seconds(max(2, interval)))
            }
        }
    }

    func refreshNow() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false; lastChecked = Date() }
        accessibilityTrusted = AccessibilityMediaReader.isTrusted
        do {
            let outcome = try await detectPlayback()
            let previousKey = nowPlaying.map { "\($0.title)|\($0.artist)|\($0.sourceLabel)" }
            nowPlaying = outcome.playback
            activeCandidates = outcome.candidates
            errorMessage = outcome.warning
            lastQueryError = outcome.warning
            if let playback = outcome.playback,
               playback.source != .systemAudio,
               previousKey != "\(playback.title)|\(playback.artist)|\(playback.sourceLabel)" {
                recordHistory(playback)
            }
            if let playback = outcome.playback {
                AppLog.shared.info("Media detection active source=\(playback.sourceLabel) playing=\(playback.isPlaying) metadata=\(playback.source == .systemAudio ? "application-fallback" : "detailed")")
            }
        } catch {
            lastQueryError = error.localizedDescription
            if nowPlaying == nil { errorMessage = error.localizedDescription }
        }
    }

    func togglePlayPause() async {
        guard let nowPlaying else { return }
        await togglePlayPause(for: nowPlaying)
    }

    func togglePlayPause(for playback: MediaPlayback) async {
        if let target = playback.pwaTarget {
            await performPWAControl(.playPause, target: target)
            return
        }
        if let target = playback.browserTarget {
            do {
                _ = try await browserControl(target, javascript: Self.browserPlayPauseJavaScript)
                await refreshNow()
            } catch {
                errorMessage = browserAutomationMessage(error)
            }
            return
        }
        let script: String
        switch playback.source {
        case .spotify:
            script = "tell application \"Spotify\" to playpause"
        case .appleMusic:
            script = "tell application \"Music\" to playpause"
        case .quickTime:
            script = """
            tell application "QuickTime Player"
                if (count of documents) > 0 then
                    if playing of front document then
                        pause front document
                    else
                        play front document
                    end if
                end if
            end tell
            """
        case .vlc:
            script = "tell application \"VLC\" to play"
        default:
            return
        }
        do {
            _ = try await AppleScriptRunner.run(script)
            await refreshNow()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func next() async { await skip(forward: true) }
    func previous() async { await skip(forward: false) }

    func seek(toFraction fraction: Double) async {
        guard let nowPlaying else { return }
        await seek(toFraction: fraction, for: nowPlaying)
    }

    func seek(toFraction fraction: Double, for playback: MediaPlayback) async {
        guard let duration = playback.duration, duration > 0, playback.canSeek else { return }
        let clamped = min(1, max(0, fraction))
        let seconds = duration * clamped
        if let target = playback.browserTarget {
            let javascript = Self.browserSeekJavaScript.replacingOccurrences(of: "__FRACTION__", with: String(format: "%.5f", clamped))
            do {
                _ = try await browserControl(target, javascript: javascript)
                try? await Task.sleep(for: .milliseconds(250))
                await refreshNow()
            } catch {
                errorMessage = browserAutomationMessage(error)
            }
            return
        }
        if let target = playback.pwaTarget {
            if target.kind == .youtube || target.kind == .firefox {
                let performed = await Task.detached(priority: .userInitiated) {
                    AccessibilityMediaReader.seek(to: seconds, pid: target.pid, kind: target.kind)
                }.value
                if performed {
                    try? await Task.sleep(for: .milliseconds(500))
                    await refreshNow()
                } else {
                    errorMessage = "This video player did not accept the timeline seek."
                }
                return
            }
            let performed = await Task.detached(priority: .userInitiated) {
                AccessibilityMediaReader.seek(pid: target.pid, kind: target.kind, fraction: clamped)
            }.value
            if performed {
                try? await Task.sleep(for: .milliseconds(250))
                await refreshNow()
            } else {
                errorMessage = "This player does not expose a seek control to macOS."
            }
            return
        }
        let script: String
        switch playback.source {
        case .spotify:
            script = "tell application \"Spotify\" to set player position to \(seconds)"
        case .appleMusic:
            script = "tell application \"Music\" to set player position to \(seconds)"
        case .quickTime:
            script = """
            tell application "QuickTime Player"
                if (count of documents) > 0 then set current time of front document to \(seconds)
            end tell
            """
        case .vlc:
            script = "tell application \"VLC\" to set current time to \(Int(seconds.rounded()))"
        default:
            return
        }
        do {
            _ = try await AppleScriptRunner.run(script)
            await refreshNow()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func seek(by offset: TimeInterval) async {
        guard let nowPlaying else { return }
        await seek(by: offset, for: nowPlaying)
    }

    func seek(by offset: TimeInterval, for playback: MediaPlayback) async {
        guard let position = playback.position,
              let duration = playback.duration,
              duration > 0,
              playback.canSeek else { return }
        let target = min(duration, max(0, position + offset))
        if let pwaTarget = playback.pwaTarget,
           pwaTarget.kind == .youtube || pwaTarget.kind == .firefox {
            let performed = await Task.detached(priority: .userInitiated) {
                AccessibilityMediaReader.seek(by: offset, pid: pwaTarget.pid, kind: pwaTarget.kind)
            }.value
            if performed {
                try? await Task.sleep(for: .milliseconds(500))
                await refreshNow()
            } else {
                errorMessage = "This video player did not accept the seek command."
            }
            return
        }
        await seek(toFraction: target / duration, for: playback)
    }

    func setPlaybackSpeed(_ rate: Double) async {
        guard let nowPlaying else { return }
        await setPlaybackSpeed(rate, for: nowPlaying)
    }

    func setPlaybackSpeed(_ rate: Double, for playback: MediaPlayback) async {
        let clamped = min(4.0, max(0.25, rate))
        guard playback.canAdjustSpeed else { return }
        if let target = playback.browserTarget {
            let rateText = String(format: "%.2f", clamped)
            let javascript = Self.browserSetSpeedJavaScript.replacingOccurrences(of: "__RATE__", with: rateText)
            do {
                let result = try await browserControl(target, javascript: javascript)
                if !result.isEmpty {
                    let applied = Double(result) ?? clamped
                    if nowPlaying?.browserTarget == target {
                        var updated = nowPlaying
                        updated?.playbackRate = applied
                        nowPlaying = updated
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                    await refreshNow()
                } else {
                    errorMessage = "This player did not accept the speed change."
                }
            } catch {
                errorMessage = browserAutomationMessage(error)
            }
            return
        }
        if playback.source == .quickTime {
            let rateText = String(format: "%.2f", clamped)
            let script = """
            tell application "QuickTime Player"
                if (count of documents) > 0 then set rate of front document to \(rateText)
            end tell
            """
            do {
                _ = try await AppleScriptRunner.run(script)
                await refreshNow()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func toggleMute(for playback: MediaPlayback) async {
        guard playback.canMute else { return }
        if let pwa = playback.pwaTarget {
            await performPWAControl(.mute, target: pwa)
            return
        }
        if let target = playback.browserTarget {
            do {
                _ = try await browserControl(target, javascript: Self.browserToggleMuteJavaScript)
                try? await Task.sleep(for: .milliseconds(150))
                await refreshNow()
            } catch {
                errorMessage = browserAutomationMessage(error)
            }
            return
        }
        if playback.source == .quickTime {
            let script = """
            tell application "QuickTime Player"
                if (count of documents) > 0 then set muted of front document to (not (muted of front document))
            end tell
            """
            do {
                _ = try await AppleScriptRunner.run(script)
                await refreshNow()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func toggleFullscreen(for playback: MediaPlayback) async {
        guard playback.canFullscreen else { return }
        if let pwa = playback.pwaTarget {
            await performPWAControl(.fullscreen, target: pwa)
            return
        }
        if let target = playback.browserTarget {
            do {
                _ = try await focusBrowserTarget(target)
                let result = try await browserControl(target, javascript: Self.browserToggleFullscreenJavaScript)
                if result.isEmpty {
                    errorMessage = "Fullscreen toggle is not exposed by this browser tab."
                } else {
                    try? await Task.sleep(for: .milliseconds(200))
                    await refreshNow()
                }
            } catch {
                errorMessage = browserAutomationMessage(error)
            }
            return
        }
        if playback.source == .quickTime {
            let script = """
            tell application "QuickTime Player"
                if (count of documents) > 0 then
                    set presenting of front document to (not (presenting of front document))
                end if
                activate
            end tell
            """
            do {
                _ = try await AppleScriptRunner.run(script)
                await refreshNow()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func focusSourceWindow(for playback: MediaPlayback) async {
        if let target = playback.browserTarget {
            do {
                _ = try await focusBrowserTarget(target)
                return
            } catch {
                AppLog.shared.warning("Could not focus browser tab: \(error.localizedDescription)")
            }
        }
        if let pwa = playback.pwaTarget,
           let app = NSRunningApplication(processIdentifier: pwa.pid) {
            app.activate(options: [.activateAllWindows])
            return
        }
        if let bundleIdentifier = playback.sourceBundleIdentifier,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first {
            app.activate(options: [.activateAllWindows])
            return
        }
        if let url = playback.sourceURL {
            NSWorkspace.shared.open(url)
        }
    }

    private func skip(forward: Bool) async {
        guard let nowPlaying else { return }
        if let target = nowPlaying.pwaTarget {
            guard nowPlaying.canSkip else { return }
            await performPWAControl(forward ? .next : .previous, target: target)
            return
        }
        if let target = nowPlaying.browserTarget {
            guard nowPlaying.canSkip else { return }
            do {
                let script = forward ? Self.browserNextJavaScript : Self.browserPreviousJavaScript
                _ = try await browserControl(target, javascript: script)
                try? await Task.sleep(for: .milliseconds(450))
                await refreshNow()
            } catch {
                errorMessage = browserAutomationMessage(error)
            }
            return
        }
        let script: String
        switch nowPlaying.source {
        case .spotify:
            script = "tell application \"Spotify\" to \(forward ? "next track" : "previous track")"
        case .appleMusic:
            script = "tell application \"Music\" to \(forward ? "next track" : "previous track")"
        case .quickTime, .vlc, .youtubeChrome, .youtubeMusicChrome, .netflix, .primeVideo, .disneyPlus, .jioHotstar, .kick, .twitch, .firefox, .chrome, .safari, .systemAudio:
            return
        }
        do {
            _ = try await AppleScriptRunner.run(script)
            await refreshNow()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func performPWAControl(_ action: PWAControlAction, target: PWAPlaybackTarget) async {
        let performed = await Task.detached(priority: .userInitiated) {
            AccessibilityMediaReader.perform(action, pid: target.pid, kind: target.kind)
        }.value
        if performed {
            try? await Task.sleep(for: .milliseconds(450))
            await refreshNow()
        } else {
            accessibilityTrusted = AccessibilityMediaReader.isTrusted
            errorMessage = accessibilityTrusted
                ? "That playback control could not be activated in \(nowPlaying?.sourceLabel ?? "the player")."
                : "Device Control and Data Access permission is required to read or control browser media. If MacPilot is already enabled there, turn its switch off and on once, then reopen MacPilot."
        }
    }

    func requestAccessibilityPermission() {
        _ = AgentPermissions.accessibilityGranted(prompt: true)
    }

    func openAccessibilitySettings() {
        AgentPermissions.openAccessibilitySettings()
    }

    func openCurrentSource() {
        if let url = nowPlaying?.sourceURL {
            NSWorkspace.shared.open(url)
            return
        }
        if let bundleIdentifier = nowPlaying?.sourceBundleIdentifier,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first {
            app.activate(options: [.activateAllWindows])
        }
    }

    func openHistory(_ item: MediaHistoryItem) {
        if let url = item.sourceURL { NSWorkspace.shared.open(url) }
    }

    func clearHistory() {
        history = []
        do {
            try database?.execute("DELETE FROM media_history")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func detectPlayback() async throws -> DetectionOutcome {
        let running = NSWorkspace.shared.runningApplications
        let audioClients = await Task.detached(priority: .utility) {
            SystemAudioMonitor.activeOutputClients()
        }.value
        accessibilityTrusted = AccessibilityMediaReader.isTrusted

        if let audioClients {
            var activeApps = mediaApplications(from: audioClients, running: running)
            let chromeAudioActive = audioClients.contains { client in
                let bundle = client.bundleIdentifier ?? ""
                return bundle.hasPrefix("com.google.Chrome") || bundle.hasPrefix("com.apple.WebKit")
            }
            if chromeAudioActive, let pwaPlaying = await activePWAPlayback(running: running) {
                AppLog.shared.debug("System audio clients=\(audioClients.count) activePWA=\(pwaPlaying.playback?.sourceLabel ?? "unknown") axTrusted=\(accessibilityTrusted)")
                return pwaPlaying
            }
            let hasResolvedBrowser = activeApps.contains { $0.isBrowser || $0.pwaKind != nil }
            if chromeAudioActive, !hasResolvedBrowser {
                let runningPWAs = running
                    .filter { app in
                        app.activationPolicy == .regular
                            && app.bundleIdentifier?.hasPrefix("com.google.Chrome.app.") == true
                    }
                    .sorted { $0.isActive && !$1.isActive }
                    .compactMap { app in
                        app.bundleIdentifier.flatMap { bundleIdentifier in
                            makeMediaApplication(
                                bundleIdentifier: bundleIdentifier,
                                fallbackName: app.localizedName,
                                running: running
                            )
                        }
                    }
                for pwa in runningPWAs where !activeApps.contains(where: { $0.bundleIdentifier == pwa.bundleIdentifier }) {
                    activeApps.append(pwa)
                }
            }
            if !activeApps.isEmpty {
                AppLog.shared.debug("System audio clients=\(audioClients.count) resolvedApps=\(activeApps.map(\.name).joined(separator: ", ")) axTrusted=\(accessibilityTrusted)")
                var appsToQuery = activeApps
                for prev in activeCandidates {
                    if let bundle = prev.sourceBundleIdentifier,
                       !appsToQuery.contains(where: { $0.bundleIdentifier == bundle }),
                       let extraApp = mediaApplication(forBundleIdentifier: bundle, running: running) {
                        appsToQuery.append(extraApp)
                    }
                }
                let outcome = await detectPlayback(in: appsToQuery, coreAudioReportsOutput: true, activeAudioBundles: Set(activeApps.map(\.bundleIdentifier)))
                if outcome.playback != nil {
                    return outcome
                }
                if let firefoxPlayback = await firefoxPagePlayback(running: running) {
                    return firefoxPlayback
                }
                return outcome
            }

            if let current = nowPlaying,
               let bundleIdentifier = current.sourceBundleIdentifier,
               let app = mediaApplication(forBundleIdentifier: bundleIdentifier, running: running) {
                return await queryPlayback(for: app, coreAudioReportsOutput: false)
            }
            if let firefoxPlayback = await firefoxPagePlayback(running: running) {
                return firefoxPlayback
            }
            return DetectionOutcome(playback: nil, warning: nil)
        }

        let knownApps = knownMediaApplications(running: running)
        AppLog.shared.debug("System audio process list unavailable; checking \(knownApps.count) supported running apps")
        return await detectPlayback(in: knownApps, coreAudioReportsOutput: false, activeAudioBundles: [])
    }

    private func firefoxPagePlayback(running: [NSRunningApplication]) async -> DetectionOutcome? {
        guard let firefox = running.first(where: {
            $0.bundleIdentifier == "org.mozilla.firefox" && $0.activationPolicy == .regular
        }), let app = makeMediaApplication(
            bundleIdentifier: "org.mozilla.firefox",
            fallbackName: firefox.localizedName,
            running: running
        ) else { return nil }

        let outcome = await pwaOutcome(for: app, pwaKind: .firefox, coreAudioReportsOutput: false)
        guard let playback = outcome.playback,
              playback.canPlayPause || playback.canSeek || playback.contentKind == .video else { return nil }
        return outcome
    }

    private func activePWAPlayback(running: [NSRunningApplication]) async -> DetectionOutcome? {
        guard AccessibilityMediaReader.isTrusted else { return nil }
        let pwas = running.compactMap { app -> MediaApplication? in
            guard app.activationPolicy == .regular,
                  let bundleIdentifier = app.bundleIdentifier,
                  bundleIdentifier.hasPrefix("com.google.Chrome.app.") else { return nil }
            return makeMediaApplication(bundleIdentifier: bundleIdentifier, fallbackName: app.localizedName, running: running)
        }
        for app in pwas {
            guard let pwaKind = app.pwaKind else { continue }
            let outcome = await pwaOutcome(for: app, pwaKind: pwaKind, coreAudioReportsOutput: true)
            if let playback = outcome.playback, playback.isPlaying, playback.source != .systemAudio {
                return outcome
            }
        }
        return nil
    }

    private func detectPlayback(
        in apps: [MediaApplication],
        coreAudioReportsOutput: Bool,
        activeAudioBundles: Set<String>
    ) async -> DetectionOutcome {
        var outcomes: [DetectionOutcome] = []
        var allCandidates: [MediaPlayback] = []
        var firstWarning: String?
        for app in apps {
            let appHasAudio = coreAudioReportsOutput && (activeAudioBundles.isEmpty || activeAudioBundles.contains(app.bundleIdentifier))
            let outcome = await queryPlayback(for: app, coreAudioReportsOutput: appHasAudio)
            if outcome.playback != nil {
                outcomes.append(outcome)
                if outcome.candidates.isEmpty, let pb = outcome.playback {
                    allCandidates.append(pb)
                } else {
                    allCandidates.append(contentsOf: outcome.candidates)
                }
            } else if firstWarning == nil {
                firstWarning = outcome.warning
            }
        }
        if let detailedPlaying = outcomes.first(where: { $0.playback?.isPlaying == true && $0.playback?.source != .systemAudio }) {
            var chosen = detailedPlaying
            chosen.candidates = allCandidates
            return chosen
        }
        if let playing = outcomes.first(where: { $0.playback?.isPlaying == true }) {
            var chosen = playing
            chosen.candidates = allCandidates
            return chosen
        }
        if var first = outcomes.first {
            first.candidates = allCandidates
            return first
        }
        return DetectionOutcome(playback: nil, candidates: [], warning: firstWarning)
    }

    private func queryPlayback(for app: MediaApplication, coreAudioReportsOutput: Bool) async -> DetectionOutcome {
        if app.kind == .generic {
            let fallback = genericFallback(for: app)
            return DetectionOutcome(
                playback: fallback,
                candidates: [fallback],
                warning: nil
            )
        }
        if let pwaKind = app.pwaKind {
            return await pwaOutcome(for: app, pwaKind: pwaKind, coreAudioReportsOutput: coreAudioReportsOutput)
        }
        if app.isBrowser {
            return await browserOutcome(for: app, coreAudioReportsOutput: coreAudioReportsOutput)
        }

        do {
            let playback: MediaPlayback?
            switch app.kind {
            case .spotify:
                playback = try await spotifyPlayback()
            case .appleMusic:
                playback = try await musicPlayback()
            case .quickTime:
                playback = try await quickTimePlayback()
            case .vlc:
                playback = try await vlcPlayback()
            case .chromium, .safari, .pwa:
                playback = nil
            case .generic:
                playback = genericFallback(for: app)
            }

            if let playback {
                return DetectionOutcome(playback: playback, candidates: [playback], warning: nil)
            }
            if coreAudioReportsOutput {
                let warning = "\(app.name) is producing audio, but its current track could not be read."
                let fallback = genericFallback(for: app)
                return DetectionOutcome(
                    playback: fallback,
                    candidates: [fallback],
                    warning: warning
                )
            }
            return DetectionOutcome(playback: nil, candidates: [], warning: nil)
        } catch {
            let message = error.localizedDescription
            AppLog.shared.warning("Media metadata query failed source=\(app.name) error=\(message)")
            guard coreAudioReportsOutput else {
                return DetectionOutcome(playback: nil, candidates: [], warning: message)
            }
            let fallback = genericFallback(for: app)
            return DetectionOutcome(
                playback: fallback,
                candidates: [fallback],
                warning: "\(app.name): \(message)"
            )
        }
    }

    private func pwaOutcome(
        for app: MediaApplication,
        pwaKind: PWAApplicationKind,
        coreAudioReportsOutput: Bool
    ) async -> DetectionOutcome {
        guard let pid = app.pid else {
            return DetectionOutcome(playback: coreAudioReportsOutput ? genericFallback(for: app) : nil, warning: nil)
        }
        let track = await Task.detached(priority: .utility) {
            AccessibilityMediaReader.track(pid: pid, kind: pwaKind)
        }.value

        if let track {
            accessibilityTrusted = true
            let hasReadableVideoTimeline = track.contentKind == .video && (track.duration ?? 0) > 0
            let directURL = Self.directMediaURL(from: track, pwaKind: pwaKind)
            let resolvedURL = directURL ?? track.sourceURL
            let resolvedHost = resolvedURL?.host?.lowercased() ?? ""
            let source: MediaSource
            switch pwaKind {
            case .youtubeMusic:
                source = .youtubeMusicChrome
            case .youtube:
                source = .youtubeChrome
            case .firefox:
                if resolvedHost.contains("music.youtube.com") { source = .youtubeMusicChrome }
                else if resolvedHost.contains("youtube.com") || resolvedHost.contains("youtu.be") { source = .youtubeChrome }
                else if resolvedHost.contains("netflix.com") { source = .netflix }
                else if resolvedHost.contains("primevideo.com") { source = .primeVideo }
                else if resolvedHost.contains("disneyplus.com") { source = .disneyPlus }
                else if resolvedHost.contains("jiohotstar.com") || resolvedHost.contains("hotstar.com") { source = .jioHotstar }
                else if resolvedHost == "kick.com" || resolvedHost.hasSuffix(".kick.com") { source = .kick }
                else if resolvedHost == "twitch.tv" || resolvedHost.hasSuffix(".twitch.tv") { source = .twitch }
                else { source = .firefox }
            case .generic:
                source = .systemAudio
            }
            let isVideo = track.contentKind == .video || source == .youtubeChrome || source == .netflix || source == .primeVideo || source == .disneyPlus || source == .jioHotstar || source == .kick || source == .twitch
            let isYouTubeHost = resolvedHost.contains("youtube.com") || resolvedHost.contains("youtu.be")
            let playback = MediaPlayback(
                title: track.title,
                artist: track.artist.isEmpty ? app.name : track.artist,
                album: nil,
                source: source,
                artworkURL: track.artworkURL,
                sourceURL: resolvedURL,
                position: track.position,
                duration: track.isLive ? nil : track.duration,
                isPlaying: track.isPlaying ?? coreAudioReportsOutput,
                canPlayPause: track.canPlayPause || hasReadableVideoTimeline,
                canSkip: track.canSkip,
                canSeek: !track.isLive && track.canSeek,
                updatedAt: Date(),
                pwaTarget: PWAPlaybackTarget(pid: pid, kind: pwaKind),
                sourceApplicationName: app.name,
                sourceBundleIdentifier: app.bundleIdentifier,
                contentKind: isVideo ? .video : track.contentKind,
                canAdjustSpeed: isVideo && !track.isLive && isYouTubeHost,
                canMute: isVideo && (pwaKind == .firefox || isYouTubeHost),
                canFullscreen: isVideo && (pwaKind == .firefox || isYouTubeHost),
                isLive: track.isLive
            )
            return DetectionOutcome(playback: playback, candidates: [playback], warning: nil)
        }

        guard coreAudioReportsOutput else { return DetectionOutcome(playback: nil, warning: nil) }
        let warning: String
        let trusted = AccessibilityMediaReader.isTrusted
        if !trusted {
            warning = app.pwaKind == .firefox
                ? "Firefox media is active, but macOS has not granted MacPilot access to read the video title and player controls. If MacPilot is already enabled in Device Control and Data Access, turn its switch off and on once, then reopen MacPilot."
                : "\(app.name) is playing media, but macOS has not granted MacPilot access to read the track, artwork, and controls. If MacPilot is already enabled in Device Control and Data Access, turn its switch off and on once, then reopen MacPilot."
            AppLog.shared.info("PWA metadata needs Accessibility permission app=\(app.name)")
        } else {
            warning = "\(app.name) is playing audio, but no readable player was found. Open a song or video and keep its window open."
        }
        return DetectionOutcome(playback: genericFallback(for: app), warning: warning)
    }

    private static func directMediaURL(from track: AccessibilityMediaTrack, pwaKind: PWAApplicationKind) -> URL? {
        guard let artwork = track.artworkURL,
              let components = URLComponents(url: artwork, resolvingAgainstBaseURL: false) else { return nil }
        let parts = components.path.split(separator: "/").map(String.init)
        guard let index = parts.firstIndex(of: "vi"), parts.indices.contains(index + 1) else { return nil }
        let identifier = parts[index + 1]
        guard identifier.count >= 6 else { return nil }
        switch pwaKind {
        case .youtubeMusic:
            return URL(string: "https://music.youtube.com/watch?v=\(identifier)")
        case .youtube:
            return URL(string: "https://www.youtube.com/watch?v=\(identifier)")
        case .firefox:
            return nil
        case .generic:
            return nil
        }
    }

    private func genericFallback(for app: MediaApplication) -> MediaPlayback {
        let artistHint: String
        if app.pwaKind == .firefox {
            artistHint = AccessibilityMediaReader.isTrusted
                ? "Firefox media details unavailable"
                : "Enable Device Control for video details and controls"
        } else if app.pwaKind != nil {
            artistHint = AccessibilityMediaReader.isTrusted
                ? "Track details unavailable"
                : "Enable Device Control for track details"
        } else {
            artistHint = app.isBrowser ? "Enable tab metadata access for full details" : "Track details unavailable"
        }
        return MediaPlayback(
            title: app.pwaKind == .firefox ? "Media in \(app.name)" : "Audio playing in \(app.name)",
            artist: artistHint,
            album: nil,
            source: .systemAudio,
            artworkURL: nil,
            sourceURL: nil,
            position: nil,
            duration: nil,
            isPlaying: true,
            canPlayPause: false,
            canSkip: false,
            canSeek: false,
            updatedAt: Date(),
            sourceApplicationName: app.name,
            sourceBundleIdentifier: app.bundleIdentifier
        )
    }

    private func mediaApplications(from clients: [SystemAudioClient], running: [NSRunningApplication]) -> [MediaApplication] {
        var seen = Set<String>()
        var result: [MediaApplication] = []
        for client in clients {
            guard let app = resolve(client: client, running: running) else { continue }
            guard seen.insert(app.bundleIdentifier).inserted else { continue }
            result.append(app)
        }
        return result
    }

    private func resolve(client: SystemAudioClient, running: [NSRunningApplication]) -> MediaApplication? {
        if client.pid > 0,
           let app = NSRunningApplication(processIdentifier: client.pid),
           app.activationPolicy == .regular,
           let bundleIdentifier = app.bundleIdentifier {
            return makeMediaApplication(
                bundleIdentifier: bundleIdentifier,
                fallbackName: app.localizedName,
                running: running
            )
        }

        if let bundleIdentifier = client.bundleIdentifier {
            if bundleIdentifier.hasPrefix("com.apple.WebKit"),
               let safari = running.first(where: { $0.bundleIdentifier?.hasPrefix("com.apple.Safari") == true }) {
                return makeMediaApplication(
                    bundleIdentifier: safari.bundleIdentifier ?? "com.apple.Safari",
                    fallbackName: safari.localizedName ?? "Safari",
                    running: running
                )
            }
            if let parent = running.first(where: { candidate in
                guard candidate.activationPolicy == .regular,
                      let candidateBundle = candidate.bundleIdentifier,
                      candidateBundle != AppPaths.bundleIdentifier else { return false }
                return bundleIdentifier.hasPrefix(candidateBundle)
            }), let parentBundle = parent.bundleIdentifier {
                return makeMediaApplication(
                    bundleIdentifier: parentBundle,
                    fallbackName: parent.localizedName,
                    running: running
                )
            }
            return makeMediaApplication(
                bundleIdentifier: bundleIdentifier,
                fallbackName: nil,
                running: running
            )
        }
        return nil
    }

    private func mediaApplication(forBundleIdentifier bundleIdentifier: String, running: [NSRunningApplication]) -> MediaApplication? {
        guard let app = running.first(where: { $0.bundleIdentifier == bundleIdentifier && $0.activationPolicy == .regular }) else {
            return nil
        }
        return makeMediaApplication(
            bundleIdentifier: bundleIdentifier,
            fallbackName: app.localizedName,
            running: running
        )
    }

    private func knownMediaApplications(running: [NSRunningApplication]) -> [MediaApplication] {
        let knownBundles = [
            "com.spotify.client",
            "com.apple.Music",
            "com.apple.QuickTimePlayerX",
            "org.videolan.vlc",
            "com.google.Chrome",
            "com.google.Chrome.canary",
            "com.apple.Safari",
            "com.apple.SafariTechnologyPreview",
            "company.thebrowser.Browser",
            "com.brave.Browser",
            "com.microsoft.edgemac",
            "org.chromium.Chromium",
            "com.operasoftware.Opera",
            "org.mozilla.firefox"
        ]
        var result = running.compactMap { app -> MediaApplication? in
            guard app.activationPolicy == .regular,
                  let bundleIdentifier = app.bundleIdentifier,
                  knownBundles.contains(bundleIdentifier) else { return nil }
            return makeMediaApplication(
                bundleIdentifier: bundleIdentifier,
                fallbackName: app.localizedName,
                running: running
            )
        }
        for app in running where app.activationPolicy == .regular {
            guard let bundleIdentifier = app.bundleIdentifier,
                  bundleIdentifier.hasPrefix("com.google.Chrome.app."),
                  !result.contains(where: { $0.bundleIdentifier == bundleIdentifier }),
                  let pwa = makeMediaApplication(
                      bundleIdentifier: bundleIdentifier,
                      fallbackName: app.localizedName,
                      running: running
                  ) else { continue }
            result.append(pwa)
        }
        return result
    }

    private static let nonMediaBundleIdentifiers: Set<String> = [
        "net.whatsapp.WhatsApp",
        "com.apple.MobileSMS",
        "com.apple.FaceTime",
        "com.apple.systempreferences"
    ]

    private func makeMediaApplication(
        bundleIdentifier: String,
        fallbackName: String?,
        running: [NSRunningApplication]
    ) -> MediaApplication? {
        guard bundleIdentifier != AppPaths.bundleIdentifier,
              !bundleIdentifier.hasPrefix("com.apple.audio"),
              !Self.nonMediaBundleIdentifiers.contains(bundleIdentifier) else { return nil }
        let runningApp = running.first(where: { $0.bundleIdentifier == bundleIdentifier })
            ?? NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first
        var name = runningApp?.localizedName ?? fallbackName ?? bundleIdentifier
        let kind: MediaApplication.Kind
        if bundleIdentifier == "org.mozilla.firefox" {
            kind = .pwa(.firefox)
            name = "Firefox"
        } else if bundleIdentifier.hasPrefix("com.google.Chrome.app.") {
            let info = Self.pwaInfo(for: runningApp)
            kind = .pwa(info.kind)
            if let pwaName = info.name, !pwaName.isEmpty { name = pwaName }
        } else {
            switch bundleIdentifier {
            case "com.spotify.client":
                kind = .spotify
            case "com.apple.Music":
                kind = .appleMusic
            case "com.apple.QuickTimePlayerX":
                kind = .quickTime
            case "org.videolan.vlc":
                kind = .vlc
            case "com.apple.Safari", "com.apple.SafariTechnologyPreview":
                kind = .safari
            case "com.google.Chrome", "com.google.Chrome.canary", "company.thebrowser.Browser",
                 "com.brave.Browser", "com.microsoft.edgemac", "org.chromium.Chromium", "com.operasoftware.Opera":
                kind = .chromium
            default:
                kind = .generic
            }
        }
        guard kind != .generic || runningApp?.activationPolicy == .regular else { return nil }
        return MediaApplication(
            bundleIdentifier: bundleIdentifier,
            name: name,
            kind: kind,
            pid: runningApp?.processIdentifier
        )
    }

    private static func pwaInfo(for app: NSRunningApplication?) -> (kind: PWAApplicationKind, name: String?) {
        guard let bundleURL = app?.bundleURL else {
            return (.generic, app?.localizedName)
        }
        let plistURL = bundleURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return (.generic, app?.localizedName)
        }
        let name = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? app?.localizedName
        let shortcut = (plist["CrAppModeShortcutURL"] as? String) ?? ""
        return (PWAClassifier.kind(shortcutURL: shortcut), name)
    }

    private func spotifyPlayback() async throws -> MediaPlayback? {
        let script = """
        tell application id "com.spotify.client"
            if player state is stopped then return ""
            set t to current track
            return (name of t) & "\u{1F}" & (artist of t) & "\u{1F}" & (album of t) & "\u{1F}" & (player position as text) & "\u{1F}" & ((duration of t) / 1000 as text) & "\u{1F}" & (player state as text) & "\u{1F}" & (artwork url of t)
        end tell
        """
        let output = try await AppleScriptRunner.run(script)
        guard !output.isEmpty else { return nil }
        let fields = output.components(separatedBy: "\u{1F}")
        guard fields.count >= 7 else { return nil }
        return MediaPlayback(
            title: fields[0],
            artist: fields[1],
            album: fields[2].isEmpty ? nil : fields[2],
            source: .spotify,
            artworkURL: URL(string: fields[6]),
            sourceURL: URL(string: "spotify:"),
            position: Double(fields[3]),
            duration: Double(fields[4]),
            isPlaying: fields[5].lowercased().contains("playing"),
            canPlayPause: true,
            canSkip: true,
            canSeek: true,
            updatedAt: Date(),
            sourceApplicationName: "Spotify",
            sourceBundleIdentifier: "com.spotify.client"
        )
    }

    private func musicPlayback() async throws -> MediaPlayback? {
        let script = """
        tell application id "com.apple.Music"
            if player state is stopped then return ""
            set t to current track
            return (name of t) & "\u{1F}" & (artist of t) & "\u{1F}" & (album of t) & "\u{1F}" & (player position as text) & "\u{1F}" & (duration of t as text) & "\u{1F}" & (player state as text)
        end tell
        """
        let output = try await AppleScriptRunner.run(script)
        guard !output.isEmpty else { return nil }
        let fields = output.components(separatedBy: "\u{1F}")
        guard fields.count >= 6 else { return nil }
        return MediaPlayback(
            title: fields[0],
            artist: fields[1],
            album: fields[2].isEmpty ? nil : fields[2],
            source: .appleMusic,
            artworkURL: nil,
            sourceURL: URL(string: "music://"),
            position: Double(fields[3]),
            duration: Double(fields[4]),
            isPlaying: fields[5].lowercased().contains("playing"),
            canPlayPause: true,
            canSkip: true,
            canSeek: true,
            updatedAt: Date(),
            sourceApplicationName: "Music",
            sourceBundleIdentifier: "com.apple.Music"
        )
    }

    private func quickTimePlayback() async throws -> MediaPlayback? {
        let script = """
        tell application id "com.apple.QuickTimePlayerX"
            if (count of documents) = 0 then return ""
            set movie to front document
            try
                return (name of movie) & "\u{1F}" & (current time of movie as text) & "\u{1F}" & (duration of movie as text) & "\u{1F}" & (playing of movie as text) & "\u{1F}" & (rate of movie as text) & "\u{1F}" & (muted of movie as text) & "\u{1F}" & (presenting of movie as text)
            on error
                return ""
            end try
        end tell
        """
        let output = try await AppleScriptRunner.run(script)
        guard !output.isEmpty else { return nil }
        let fields = output.components(separatedBy: "\u{1F}")
        guard fields.count >= 4, !fields[0].isEmpty else { return nil }
        let position = Double(fields[1]).flatMap { $0.isFinite ? $0 : nil }
        let duration = Double(fields[2]).flatMap { $0.isFinite ? $0 : nil }
        let rate = fields.count >= 5 ? Double(fields[4]).flatMap { $0.isFinite && $0 > 0 ? $0 : nil } : nil
        let muted = fields.count >= 6 ? fields[5].lowercased().contains("true") : false
        let presenting = fields.count >= 7 ? fields[6].lowercased().contains("true") : false
        return MediaPlayback(
            title: fields[0],
            artist: "QuickTime Player",
            album: nil,
            source: .quickTime,
            artworkURL: nil,
            sourceURL: nil,
            position: position,
            duration: duration,
            isPlaying: fields[3].lowercased().contains("true"),
            canPlayPause: true,
            canSkip: false,
            canSeek: true,
            updatedAt: Date(),
            sourceApplicationName: "QuickTime Player",
            sourceBundleIdentifier: "com.apple.QuickTimePlayerX",
            contentKind: .video,
            playbackRate: rate,
            canAdjustSpeed: true,
            isMuted: muted,
            canMute: true,
            canFullscreen: true,
            isFullscreen: presenting
        )
    }

    private func vlcPlayback() async throws -> MediaPlayback? {
        let script = """
        tell application id "org.videolan.vlc"
            if (count of documents) = 0 and not playing then return ""
            try
                return (name of current item) & "\u{1F}" & (current time as text) & "\u{1F}" & (duration of current item as text) & "\u{1F}" & (playing as text)
            on error
                return ""
            end try
        end tell
        """
        let output = try await AppleScriptRunner.run(script)
        guard !output.isEmpty else { return nil }
        let fields = output.components(separatedBy: "\u{1F}")
        guard fields.count >= 4, !fields[0].isEmpty else { return nil }
        let position = Double(fields[1]).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let duration = Double(fields[2]).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        return MediaPlayback(
            title: fields[0],
            artist: "VLC",
            album: nil,
            source: .vlc,
            artworkURL: nil,
            sourceURL: nil,
            position: position,
            duration: duration,
            isPlaying: fields[3].lowercased().contains("true"),
            canPlayPause: true,
            canSkip: false,
            canSeek: duration != nil,
            updatedAt: Date(),
            sourceApplicationName: "VLC",
            sourceBundleIdentifier: "org.videolan.vlc",
            contentKind: .video
        )
    }

    private func browserOutcome(for app: MediaApplication, coreAudioReportsOutput: Bool) async -> DetectionOutcome {
        var probeError: Error?
        do {
            let candidates = try await browserPlaybackAll(applicationName: app.name, bundleIdentifier: app.bundleIdentifier)
            if let primary = candidates.first(where: { $0.isPlaying && $0.isActiveBrowserTab })
                ?? candidates.first(where: { $0.isPlaying })
                ?? candidates.first {
                return DetectionOutcome(playback: primary, candidates: candidates, warning: nil)
            }
        } catch {
            probeError = error
            AppLog.shared.warning("Browser JavaScript metadata unavailable source=\(app.name) error=\(error.localizedDescription)")
        }

        if probeError != nil || coreAudioReportsOutput,
           let fallback = try? await browserTabFallback(
               applicationName: app.name,
               bundleIdentifier: app.bundleIdentifier,
               isPlaying: coreAudioReportsOutput
           ) {
            let warning = probeError.map {
                browserAutomationMessage($0) + " Showing tab title and artwork without playback controls."
            }
            return DetectionOutcome(playback: fallback, candidates: [fallback], warning: warning)
        }

        if let probeError {
            let message = browserAutomationMessage(probeError)
            if coreAudioReportsOutput {
                let fallback = genericFallback(for: app)
                return DetectionOutcome(
                    playback: fallback,
                    candidates: [fallback],
                    warning: "\(app.name): \(message)"
                )
            }
            return DetectionOutcome(playback: nil, candidates: [], warning: message)
        }

        if coreAudioReportsOutput {
            let fallback = genericFallback(for: app)
            return DetectionOutcome(
                playback: fallback,
                candidates: [fallback],
                warning: "\(app.name) is producing audio, but no readable media tab was found. \(Self.browserPermissionHint)"
            )
        }
        return DetectionOutcome(playback: nil, candidates: [], warning: nil)
    }

    private func browserPlaybackAll(applicationName: String, bundleIdentifier: String) async throws -> [MediaPlayback] {
        guard let safeBundleIdentifier = Self.safeAppleScriptBundleID(bundleIdentifier) else {
            throw MediaError.scriptFailed("Invalid browser bundle identifier.")
        }
        let base64 = Data(Self.browserProbeJavaScript.utf8).base64EncodedString()
        let invocation = "(function(){var source=atob('\(base64)');return eval(source);})()"
        let escaped = Self.escapeAppleScriptString(invocation)
        let isSafari = safeBundleIdentifier.hasPrefix("com.apple.Safari")
        let execute = isSafari
            ? "do JavaScript jsSource in currentTab"
            : "execute currentTab javascript jsSource"
        let activeTabScript = isSafari
            ? "set isActiveTab to ((current tab of currentWindow) is currentTab)"
            : "set isActiveTab to ((active tab index of currentWindow) is tabIndex)"
        let script = """
        tell application id "\(safeBundleIdentifier)"
            if (count of windows) = 0 then return ""
            set jsSource to "\(escaped)"
            set outputRows to ""
            set rowSep to ASCII character 30
            set fieldSep to ASCII character 31
            set firstError to ""
            repeat with windowIndex from 1 to count of windows
                set currentWindow to window windowIndex
                repeat with tabIndex from 1 to count of tabs of currentWindow
                    set currentTab to tab tabIndex of currentWindow
                    try
                        set mediaProbe to \(execute)
                        if mediaProbe is not "" then
                            \(activeTabScript)
                            if isActiveTab then
                                set activeFlag to "1"
                            else
                                set activeFlag to "0"
                            end if
                            set rowLine to ((windowIndex as text) & fieldSep & (tabIndex as text) & fieldSep & mediaProbe & fieldSep & activeFlag)
                            if outputRows is not "" then set outputRows to outputRows & rowSep
                            set outputRows to outputRows & rowLine
                        end if
                    on error errMsg
                        if firstError is "" then set firstError to errMsg
                    end try
                end repeat
            end repeat
            if outputRows is not "" then return outputRows
            if firstError is not "" then error firstError
        end tell
        return ""
        """

        let output = try await AppleScriptRunner.run(script, timeout: 15)
        return MediaProbeParser.parseAll(
            output: output,
            applicationName: applicationName,
            bundleIdentifier: bundleIdentifier
        )
    }

    private func browserTabFallback(
        applicationName: String,
        bundleIdentifier: String,
        isPlaying: Bool
    ) async throws -> MediaPlayback? {
        guard let safeBundleIdentifier = Self.safeAppleScriptBundleID(bundleIdentifier) else {
            throw MediaError.scriptFailed("Invalid browser bundle identifier.")
        }
        let isSafari = safeBundleIdentifier.hasPrefix("com.apple.Safari")
        let activeCheck = isSafari
            ? "if (current tab of currentWindow) is currentTab then"
            : "if (active tab index of currentWindow) is tabIndex then"
        let script = """
        tell application id "\(safeBundleIdentifier)"
            if (count of windows) = 0 then return ""
            set output to ""
            set rowSep to ASCII character 30
            set fieldSep to ASCII character 31
            repeat with windowIndex from 1 to count of windows
                set currentWindow to window windowIndex
                repeat with tabIndex from 1 to count of tabs of currentWindow
                    set currentTab to tab tabIndex of currentWindow
                    try
                        set tabURL to (URL of currentTab) as text
                        set tabTitle to (title of currentTab) as text
                        \(activeCheck)
                            set activeFlag to "1"
                        else
                            set activeFlag to "0"
                        end if
                        if output is not "" then set output to output & rowSep
                        set output to output & (windowIndex as text) & fieldSep & (tabIndex as text) & fieldSep & activeFlag & fieldSep & tabURL & fieldSep & tabTitle
                    end try
                end repeat
            end repeat
            return output
        end tell
        """
        let output = try await AppleScriptRunner.run(script, timeout: 10)
        guard !output.isEmpty else { return nil }

        struct Candidate {
            let url: URL
            let title: String
            let windowIndex: Int
            let tabIndex: Int
            let isActive: Bool
            let score: Int
        }

        let candidates: [Candidate] = output.components(separatedBy: "\u{1E}").compactMap { row in
            let fields = row.components(separatedBy: "\u{1F}")
            guard fields.count >= 5,
                  let windowIndex = Int(fields[0]),
                  let tabIndex = Int(fields[1]),
                  let url = URL(string: fields[3]) else { return nil }
            let score = Self.mediaTabPriority(for: url)
            guard score > 0, !fields[4].isEmpty else { return nil }
            return Candidate(
                url: url,
                title: fields[4],
                windowIndex: windowIndex,
                tabIndex: tabIndex,
                isActive: fields[2] == "1",
                score: score
            )
        }
        let sorted = candidates.sorted { lhs, rhs in
            if lhs.isActive != rhs.isActive { return lhs.isActive && !rhs.isActive }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.windowIndex != rhs.windowIndex { return lhs.windowIndex < rhs.windowIndex }
            return lhs.tabIndex < rhs.tabIndex
        }
        guard let best = sorted.first else { return nil }
        return MediaProbeParser.parseTab(
            url: best.url,
            tabTitle: best.title,
            windowIndex: best.windowIndex,
            tabIndex: best.tabIndex,
            isPlaying: isPlaying,
            applicationName: applicationName,
            bundleIdentifier: bundleIdentifier,
            isActiveTab: best.isActive
        )
    }

    private static func mediaTabPriority(for url: URL) -> Int {
        let host = url.host?.lowercased() ?? ""
        let path = url.path.lowercased()
        if host.contains("music.youtube.com") { return 40 }
        if host.contains("youtube.com") || host.contains("youtu.be") { return 38 }
        if host.contains("netflix.com") { return 36 }
        if host.contains("primevideo.com") || (host.contains("amazon.") && (path.contains("video") || path.contains("gp/video"))) { return 35 }
        if host.contains("disneyplus.com") { return 34 }
        if host.contains("jiohotstar.com") || host.contains("hotstar.com") { return 33 }
        if host == "kick.com" || host.hasSuffix(".kick.com") { return 32 }
        if host == "twitch.tv" || host.hasSuffix(".twitch.tv") { return 31 }
        let mediaHosts = [
            "soundcloud.com", "spotify.com", "pandora.com", "vimeo.com",
            "jiosaavn.com", "gaana.com"
        ]
        if mediaHosts.contains(where: { host.contains($0) }) { return 24 }
        return 0
    }

    private static func safeAppleScriptBundleID(_ raw: String) -> String? {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-_")
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 200,
              trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return nil
        }
        return trimmed
    }

    private static func escapeAppleScriptString(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private func focusBrowserTarget(_ target: BrowserPlaybackTarget) async throws {
        guard let safeBundleIdentifier = Self.safeAppleScriptBundleID(target.bundleIdentifier),
              target.windowIndex >= 1, target.tabIndex >= 1 else {
            throw MediaError.scriptFailed("Invalid browser target identifier.")
        }
        let isSafari = safeBundleIdentifier.hasPrefix("com.apple.Safari")
        let selectTab = isSafari
            ? "set current tab of targetWindow to tab \(target.tabIndex) of targetWindow"
            : "set active tab index of targetWindow to \(target.tabIndex)"
        let script = """
        tell application id "\(safeBundleIdentifier)"
            if (count of windows) >= \(target.windowIndex) then
                set targetWindow to window \(target.windowIndex)
                \(selectTab)
                set index of targetWindow to 1
            end if
            activate
        end tell
        """
        _ = try await AppleScriptRunner.run(script, timeout: 8)
    }

    private func browserControl(_ target: BrowserPlaybackTarget, javascript: String) async throws -> String {
        guard let safeBundleIdentifier = Self.safeAppleScriptBundleID(target.bundleIdentifier),
              target.windowIndex >= 1, target.tabIndex >= 1 else {
            throw MediaError.scriptFailed("Invalid browser target identifier.")
        }
        let base64 = Data(javascript.utf8).base64EncodedString()
        let invocation = "(function(){var source=atob('\(base64)');return eval(source);})()"
        let escaped = Self.escapeAppleScriptString(invocation)
        let execute = safeBundleIdentifier.hasPrefix("com.apple.Safari")
            ? "return do JavaScript jsSource in targetTab"
            : "return execute targetTab javascript jsSource"
        let script = """
        tell application id "\(safeBundleIdentifier)"
            set jsSource to "\(escaped)"
            set targetWindow to window \(target.windowIndex)
            set targetTab to tab \(target.tabIndex) of targetWindow
            \(execute)
        end tell
        """
        return try await AppleScriptRunner.run(script, timeout: 10)
    }

    private static let browserPermissionHint = "Enable JavaScript from Apple Events in Chrome (View > Developer) or Safari (Develop), and allow MacPilot in System Settings > Privacy & Security > Automation."

    private func browserAutomationMessage(_ error: Error) -> String {
        let message = error.localizedDescription
        let lower = message.lowercased()
        if lower.contains("javascript") || lower.contains("automation") {
            return "Browser media metadata needs \(Self.browserPermissionHint)"
        }
        return message
    }

    private static let browserProbeJavaScript = """
    (function(){
      try {
        function collectMedia(root, out){
          if(!root){return;}
          var items=root.querySelectorAll('video,audio');
          for(var i=0;i<items.length;i++){
            var item=items[i];
            if(item.readyState>0&&!item.ended){out.push(item);}
          }
          var all=root.querySelectorAll('*');
          for(var j=0;j<all.length;j++){
            if(all[j].shadowRoot){collectMedia(all[j].shadowRoot,out);}
          }
        }
        function areaOf(el){
          try{var r=el.getBoundingClientRect();return Math.max(0,r.width)*Math.max(0,r.height);}catch(e){return 0;}
        }
        function scoreMedia(el){
          var s=0;
          if(!el.paused){s+=1000000;}
          if(!el.muted&&el.volume>0){s+=500000;}
          if(el.tagName==='VIDEO'){s+=100000;}
          s+=Math.min(99999,Math.round(areaOf(el)/100));
          if((el.videoWidth||0)>200&&(el.videoHeight||0)>120){s+=50000;}
          if(el.currentTime>0){s+=5000;}
          return s;
        }
        var media=[];
        collectMedia(document,media);
        if(media.length===0){return '';}
        media.sort(function(a,b){return scoreMedia(b)-scoreMedia(a);});
        var active=media[0];
        var ms=null;
        try{ms=navigator.mediaSession&&navigator.mediaSession.metadata;}catch(ignored){}
        function meta(selector){var node=document.querySelector(selector);return node&&(node.content||node.getAttribute('href')||'');}
        function textOf(selector){var node=document.querySelector(selector);return node&&node.textContent?node.textContent.trim():'';}
        var host=(location.hostname||'').toLowerCase();
        var isKick=host==='kick.com'||host.endsWith('.kick.com');
        var isHotstar=host.indexOf('jiohotstar.com')>=0||host.indexOf('hotstar.')>=0;
        var title=(ms&&ms.title)
          ||textOf('[data-uia="video-title"]')
          ||textOf('.atvwebplayersdk-title-text')
          ||textOf('[data-testid="hero-title"]')
          ||textOf('[data-testid="media-title"]')
          ||textOf('[data-testid="player-title"]')
          ||textOf('[data-testid="content-title"]')
          ||textOf('[data-testid="stream-title"]')
          ||(isKick?textOf('main h1'):'')
          ||(isHotstar?textOf('h1'):'')
          ||meta('meta[property="og:title"]')
          ||document.title
          ||location.hostname;
        var artist=(ms&&ms.artist)
          ||(isKick?(textOf('[data-testid="channel-username"]')||textOf('a[href^="/"] span.font-bold')||'Kick'):'')
          ||(isHotstar?'JioHotstar':'')
          ||meta('meta[property="music:musician_description"]')
          ||meta('meta[property="og:site_name"]')
          ||meta('meta[name="author"]')
          ||'';
        var album=(ms&&ms.album)||meta('meta[property="music:album"]')||'';
        var image='';
        try{if(ms&&ms.artwork&&ms.artwork.length){image=ms.artwork[ms.artwork.length-1].src||ms.artwork[0].src||'';}}catch(ignored){}
        if(!image){image=meta('meta[property="og:image"]')||meta('meta[property="twitter:image"]')||'';}
        try{
          var details=window.ytInitialPlayerResponse&&window.ytInitialPlayerResponse.videoDetails;
          if(details){
            if(!ms||!ms.title){title=details.title||title;}
            if(!ms||!ms.artist){artist=details.author||artist;}
            if(!image){var thumbs=details.thumbnail&&details.thumbnail.thumbnails;if(thumbs&&thumbs.length){image=thumbs[thumbs.length-1].url||image;}}
          }
        }catch(ignored){}
        if(!title){try{var titleNode=document.querySelector('ytmusic-player-bar .title')||document.querySelector('yt-formatted-string.title');if(titleNode&&titleNode.textContent){title=titleNode.textContent.trim();}}catch(ignored){}}
        if(!artist){try{var bylineNode=document.querySelector('ytmusic-player-bar .byline');if(bylineNode&&bylineNode.textContent){artist=bylineNode.textContent.trim();}}catch(ignored){}}
        if(!image){try{var artNode=document.querySelector('ytmusic-player-bar img')||document.querySelector('ytmusic-player-page img');if(artNode&&artNode.src){image=artNode.src;}}catch(ignored){}}
        if(!image){try{var params=new URL(location.href).searchParams;var videoId=params.get('v');if(videoId){image='https://i.ytimg.com/vi/'+videoId+'/hqdefault.jpg';}else if(location.hostname==='youtu.be'){image='https://i.ytimg.com/vi/'+location.pathname.slice(1)+'/hqdefault.jpg';}}catch(ignored){}}
        if(image){try{image=new URL(image,location.href).href;}catch(ignored){}}
        var kind=active.tagName==='VIDEO'?'video':(active.tagName==='AUDIO'?'audio':'unknown');
        var rate=1;
        try{
          if(window.movie_player&&typeof window.movie_player.getPlaybackRate==='function'){rate=window.movie_player.getPlaybackRate()||active.playbackRate||1;}
          else{rate=active.playbackRate||1;}
        }catch(ignored){rate=active.playbackRate||1;}
        var rawDur=active.duration;
        var isLive=(rawDur===Infinity)||((isKick||isHotstar)&&!isFinite(rawDur))||!!document.querySelector('[data-testid="live-badge"],[data-a-target="player-badge-live"]');
        var durStr=isLive?'Infinity':String(isFinite(rawDur)&&rawDur>0?rawDur:0);
        var isMuted=active.muted?'1':'0';
        var isFS=document.fullscreenElement?'1':'0';
        return [location.href,title,artist,album,image,String(isFinite(active.currentTime)?active.currentTime:0),durStr,(active.paused?'0':'1'),kind,String(rate),isMuted,isFS,(isLive?'1':'0')].join(String.fromCharCode(31));
      } catch (e) { return ''; }
    })()
    """

    private static let browserPlayPauseJavaScript = """
    (function(){
      function collectMedia(root,out){if(!root)return;var list=root.querySelectorAll('video,audio');for(var i=0;i<list.length;i++){if(list[i].readyState>0&&!list[i].ended)out.push(list[i]);}var all=root.querySelectorAll('*');for(var j=0;j<all.length;j++){if(all[j].shadowRoot)collectMedia(all[j].shadowRoot,out);}}
      function score(el){var r=el.getBoundingClientRect();return (!el.paused?1e6:0)+(!el.muted&&el.volume>0?5e5:0)+(el.tagName==='VIDEO'?1e5:0)+Math.min(99999,Math.round((r.width*r.height)/100));}
      var media=[];collectMedia(document,media);if(media.length===0){return '';}
      media.sort(function(a,b){return score(b)-score(a);});
      var active=media[0];
      if(active.paused){active.play();return '1';}
      active.pause();return '0';
    })()
    """

    private static let browserNextJavaScript = """
    (function(){
      var button=document.querySelector('.ytp-next-button')||document.querySelector('ytmusic-player-bar .next-button')||document.querySelector('#next-button');
      if(button){button.click();return '1';}
      return '';
    })()
    """

    private static let browserPreviousJavaScript = """
    (function(){
      var button=document.querySelector('.ytp-prev-button')||document.querySelector('ytmusic-player-bar .previous-button')||document.querySelector('#previous-button');
      if(button){button.click();return '1';}
      return '';
    })()
    """

    private static let browserSeekJavaScript = """
    (function(){
      function collectMedia(root,out){if(!root)return;var list=root.querySelectorAll('video,audio');for(var i=0;i<list.length;i++){if(list[i].readyState>0&&!list[i].ended)out.push(list[i]);}var all=root.querySelectorAll('*');for(var j=0;j<all.length;j++){if(all[j].shadowRoot)collectMedia(all[j].shadowRoot,out);}}
      function score(el){var r=el.getBoundingClientRect();return (!el.paused?1e6:0)+(!el.muted&&el.volume>0?5e5:0)+(el.tagName==='VIDEO'?1e5:0)+Math.min(99999,Math.round((r.width*r.height)/100));}
      var media=[];collectMedia(document,media);if(media.length===0){return '';}
      media.sort(function(a,b){return score(b)-score(a);});
      var active=media[0];
      if(!active||!isFinite(active.duration)||active.duration<=0){return '';}
      active.currentTime=active.duration*__FRACTION__;
      return '1';
    })()
    """

    private static let browserSetSpeedJavaScript = """
    (function(){
      var rate=__RATE__;
      function collectMedia(root,out){if(!root)return;var list=root.querySelectorAll('video,audio');for(var i=0;i<list.length;i++){if(list[i].readyState>0&&!list[i].ended)out.push(list[i]);}var all=root.querySelectorAll('*');for(var j=0;j<all.length;j++){if(all[j].shadowRoot)collectMedia(all[j].shadowRoot,out);}}
      function score(el){var r=el.getBoundingClientRect();return (!el.paused?1e6:0)+(!el.muted&&el.volume>0?5e5:0)+(el.tagName==='VIDEO'?1e5:0)+Math.min(99999,Math.round((r.width*r.height)/100));}
      var media=[];collectMedia(document,media);if(media.length===0){return '';}
      media.sort(function(a,b){return score(b)-score(a);});
      var active=media[0];
      if(!active){return '';}
      try{
        if(window.movie_player&&typeof window.movie_player.setPlaybackRate==='function'){
          window.movie_player.setPlaybackRate(rate);
        }
      }catch(ignored){}
      active.playbackRate=rate;
      return String(active.playbackRate||rate);
    })()
    """

    private static let browserToggleMuteJavaScript = """
    (function(){
      function collectMedia(root,out){if(!root)return;var list=root.querySelectorAll('video,audio');for(var i=0;i<list.length;i++){if(list[i].readyState>0&&!list[i].ended)out.push(list[i]);}var all=root.querySelectorAll('*');for(var j=0;j<all.length;j++){if(all[j].shadowRoot)collectMedia(all[j].shadowRoot,out);}}
      function score(el){var r=el.getBoundingClientRect();return (!el.paused?1e6:0)+(el.tagName==='VIDEO'?1e5:0)+Math.min(99999,Math.round((r.width*r.height)/100));}
      var media=[];collectMedia(document,media);if(media.length===0){return '';}
      media.sort(function(a,b){return score(b)-score(a);});
      var active=media[0];
      if(!active){return '';}
      active.muted=!active.muted;
      return active.muted?'1':'0';
    })()
    """

    private static let browserToggleFullscreenJavaScript = """
    (function(){
      if(document.fullscreenElement){
        try{document.exitFullscreen();return '0';}catch(e){}
      }
      var fsBtn=document.querySelector('.ytp-fullscreen-button')
        ||document.querySelector('[data-testid*="fullscreen" i]')
        ||document.querySelector('button[aria-label*="fullscreen" i]')
        ||document.querySelector('button[aria-label*="full screen" i]')
        ||document.querySelector('button[title*="fullscreen" i]')
        ||document.querySelector('button[title*="full screen" i]');
      if(fsBtn){fsBtn.click();return '1';}
      function collectMedia(root,out){if(!root)return;var list=root.querySelectorAll('video');for(var i=0;i<list.length;i++){if(list[i].readyState>0&&!list[i].ended)out.push(list[i]);}var all=root.querySelectorAll('*');for(var j=0;j<all.length;j++){if(all[j].shadowRoot)collectMedia(all[j].shadowRoot,out);}}
      function score(el){var r=el.getBoundingClientRect();return (!el.paused?1e6:0)+Math.min(99999,Math.round((r.width*r.height)/100));}
      var media=[];collectMedia(document,media);
      if(media.length===0){return '';}
      media.sort(function(a,b){return score(b)-score(a);});
      var active=media[0];
      if(active&&active.requestFullscreen){
        try{active.requestFullscreen();return '1';}catch(e){return '';}
      }
      return '';
    })()
    """

    private func recordHistory(_ playback: MediaPlayback) {
        guard settingsStore.settings.mediaHistoryEnabled, playback.source != .systemAudio else { return }
        let item = MediaHistoryItem(
            id: UUID(), title: playback.title, artist: playback.artist,
            source: playback.sourceLabel, artworkURL: playback.artworkURL,
            sourceURL: playback.sourceURL, playedAt: Date()
        )
        history.removeAll { $0.title == item.title && $0.source == item.source && Date().timeIntervalSince($0.playedAt) < 90 }
        history.insert(item, at: 0)
        history = Array(history.prefix(50))
        do {
            try database?.execute(
                "INSERT INTO media_history (id, title, artist, source, artwork_url, url, played_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
                bindings: [
                    .text(item.id.uuidString), .text(item.title), .text(item.artist), .text(item.source),
                    item.artworkURL.map { .text($0.absoluteString) } ?? .null,
                    item.sourceURL.map { .text($0.absoluteString) } ?? .null,
                    .real(item.playedAt.timeIntervalSince1970)
                ]
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadHistory() {
        guard let database else { return }
        do {
            history = try database.rows("SELECT id, title, artist, source, artwork_url, url, played_at FROM media_history ORDER BY played_at DESC LIMIT 50")
                .compactMap { row in
                    guard let rawID = row.string("id"), let id = UUID(uuidString: rawID),
                          let played = row.date("played_at") else { return nil }
                    return MediaHistoryItem(
                        id: id,
                        title: row.string("title") ?? "",
                        artist: row.string("artist") ?? "",
                        source: row.string("source") ?? "",
                        artworkURL: row.string("artwork_url").flatMap(URL.init(string:)),
                        sourceURL: row.string("url").flatMap(URL.init(string:)),
                        playedAt: played
                    )
                }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
