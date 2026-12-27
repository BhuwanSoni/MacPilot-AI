import ApplicationServices
import CoreGraphics
import Foundation

enum PWAApplicationKind: Equatable, Hashable {
    case youtubeMusic
    case youtube
    case firefox
    case generic
}

enum PWAControlAction {
    case playPause
    case next
    case previous
    case mute
    case fullscreen
}

struct AccessibilityMediaTrack: Equatable {
    var title: String
    var artist: String
    var position: TimeInterval?
    var duration: TimeInterval?
    var isPlaying: Bool?
    var canPlayPause: Bool
    var canSkip: Bool
    var canSeek: Bool = false
    var sourceURL: URL?
    var artworkURL: URL?
    var contentKind: MediaContentKind = .unknown
    var isLive: Bool = false
}

enum AccessibilityMediaReader {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func track(pid: Int32, kind: PWAApplicationKind) -> AccessibilityMediaTrack? {
        let maxNodes = kind == .firefox ? 7500 : 4500
        guard let nodes = snapshot(pid: pid, maxNodes: maxNodes, requestFirefoxWebAccessibility: kind == .firefox) else { return nil }
        switch kind {
        case .youtubeMusic:
            return youtubeMusicTrack(nodes: nodes)
        case .youtube:
            return youtubeTrack(nodes: nodes)
        case .firefox:
            return firefoxTrack(nodes: nodes)
        case .generic:
            return genericTrack(nodes: nodes)
        }
    }

    static func perform(_ action: PWAControlAction, pid: Int32, kind: PWAApplicationKind) -> Bool {
        guard let nodes = snapshot(
            pid: pid,
            maxNodes: 4500,
            requestFirefoxWebAccessibility: kind == .firefox
        ) else { return false }
        let searchNodes: [AXNode]
        if kind == .youtube || kind == .firefox {
            // Browser media controls can sit deeper in the web player tree than
            // the native player-bar subtree used by Music and desktop players.
            // Keep commands near the seek slider so page-level Play buttons
            // (recommendations, overlays, and navigation) are never selected.
            let playerNodes = playerControls(in: nodes).nodes
            searchNodes = playerNodes.isEmpty ? nodes : playerNodes
        } else if let playerBar = findPlayerBar(in: nodes) {
            searchNodes = subtree(root: playerBar.element, maxDepth: 10, maxNodes: 300)
        } else {
            searchNodes = nodes
        }

        func press(_ button: AXNode, action: String) -> Bool {
            let result = AXUIElementPerformAction(button.element, "AXPress" as CFString)
            AppLog.shared.info("Accessibility media press pid=\(pid) action=\(action) labels=\(button.labels.joined(separator: "|")) axError=\(result.rawValue)")
            return result == .success
        }

        switch action {
        case .playPause:
            if let button = searchNodes.first(where: { $0.role == "AXButton" && $0.labels.contains(where: isPauseLabel) })
                ?? searchNodes.first(where: { $0.role == "AXButton" && $0.labels.contains(where: isPlayLabel) }) {
                if press(button, action: "playPause") { return true }
            }
        case .next:
            if let button = searchNodes.first(where: { $0.role == "AXButton" && $0.labels.contains(where: isNextLabel) }) {
                if press(button, action: "next") { return true }
            }
        case .previous:
            if let button = searchNodes.first(where: { $0.role == "AXButton" && $0.labels.contains(where: isPreviousLabel) }) {
                if press(button, action: "previous") { return true }
            }
        case .mute:
            if let button = searchNodes.first(where: { $0.role == "AXButton" && $0.labels.contains(where: isMuteLabel) }) {
                if press(button, action: "mute") { return true }
            }
        case .fullscreen:
            if let button = searchNodes.first(where: { $0.role == "AXButton" && $0.labels.contains(where: isFullscreenLabel) }) {
                if press(button, action: "fullscreen") { return true }
            }
        }
        let candidates = searchNodes.filter { $0.role.localizedCaseInsensitiveContains("button") }
            .prefix(30)
            .map { "\($0.role):\($0.labels.joined(separator: "|"))" }
            .joined(separator: "; ")
        AppLog.shared.info("Accessibility media button not found pid=\(pid) action=\(String(describing: action)) candidates=[\(candidates)]")
        if kind == .youtube || kind == .firefox {
            switch action {
            case .playPause:
                if kind == .firefox {
                    // Space works across JioHotstar, Kick, Twitch, Netflix, and YouTube;
                    // fallback stays safe on focused media tabs.
                    let posted = postKey(pid: pid, keyCode: CGKeyCode(0x31), char: 32)
                    AppLog.shared.info("Firefox keyboard play/pause fallback pid=\(pid) posted=\(posted)")
                    return posted
                }
                let posted = postKey(pid: pid, keyCode: CGKeyCode(0x28), char: 107) // K
                AppLog.shared.info("YouTube keyboard playback fallback pid=\(pid) posted=\(posted)")
                return posted
            case .mute:
                return postKey(pid: pid, keyCode: CGKeyCode(0x2E), char: 109) // M
            case .fullscreen:
                return postKey(pid: pid, keyCode: CGKeyCode(0x03), char: 102) // F
            case .next, .previous:
                break
            }
        }
        return false
    }

    private static func postKey(pid: Int32, keyCode: CGKeyCode, char: UniChar) -> Bool {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else { return false }
        let character: [UniChar] = [char]
        character.withUnsafeBufferPointer { buffer in
            down.keyboardSetUnicodeString(stringLength: 1, unicodeString: buffer.baseAddress)
            up.keyboardSetUnicodeString(stringLength: 1, unicodeString: buffer.baseAddress)
        }
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }

    static func seek(pid: Int32, kind: PWAApplicationKind, fraction: Double) -> Bool {
        guard let nodes = snapshot(
            pid: pid,
            maxNodes: 4500,
            requestFirefoxWebAccessibility: kind == .firefox
        ) else { return false }
        let slider = nodes.first { node in
            guard node.role == "AXSlider" || node.role == "AXProgressIndicator" else { return false }
            let labels = node.labels.map(normalized).joined(separator: " ")
            return labels.contains("seek") || labels.contains("progress")
        }
        guard let slider else { return false }
        var minimum = slider.minNumber ?? 0
        var maximum = slider.maxNumber ?? 1
        if maximum <= minimum { minimum = 0; maximum = 1 }
        let value = minimum + (maximum - minimum) * min(1, max(0, fraction))
        let result = AXUIElementSetAttributeValue(slider.element, "AXValue" as CFString, value as CFNumber)
        AppLog.shared.info("Accessibility media seek pid=\(pid) kind=\(kind) fraction=\(fraction) slider=\(slider.labels.joined(separator: "|")) value=\(value) axError=\(result.rawValue)")
        return result == .success
    }

    static func seek(to targetPosition: TimeInterval, pid: Int32, kind: PWAApplicationKind) -> Bool {
        guard (kind == .youtube || kind == .firefox),
              let playback = track(pid: pid, kind: kind),
              let position = playback.position,
              let duration = playback.duration,
              duration > 0,
              let sourceURL = playback.sourceURL,
              sourceURL.host?.contains("youtube.com") == true || sourceURL.host?.contains("youtu.be") == true else {
            return false
        }

        let target = min(duration, max(0, targetPosition))
        let offset = target - position
        let distance = abs(offset)
        guard distance >= 2.5 else { return true }

        // AXValue writes to Firefox's YouTube seek slider return success but
        // the page often restores the old position. Use the same player
        // shortcuts as the 10-second buttons, with a 5-second arrow step for
        // the remainder so timeline scrubbing lands within a couple seconds.
        let backwards = offset < 0
        var tenSecondSteps = Int(distance / 10)
        let remainder = distance - Double(tenSecondSteps * 10)
        let useFiveSecondStep: Bool
        if remainder >= 7.5 {
            tenSecondSteps += 1
            useFiveSecondStep = false
        } else {
            useFiveSecondStep = remainder >= 2.5
        }

        guard tenSecondSteps <= 1_080 else { return false }
        guard postYouTubeSeek(pid: pid, backwards: backwards, count: tenSecondSteps, paced: true) else { return false }
        if useFiveSecondStep {
            guard postYouTubeArrowSeek(pid: pid, backwards: backwards) else { return false }
        }
        AppLog.shared.info("YouTube timeline seek pid=\(pid) from=\(position) to=\(target) delta=\(offset) steps10=\(tenSecondSteps) step5=\(useFiveSecondStep)")
        return true
    }

    static func seek(by offset: TimeInterval, pid: Int32, kind: PWAApplicationKind) -> Bool {
        guard (kind == .youtube || kind == .firefox), offset.isFinite, offset != 0 else { return false }

        // YouTube's J/L shortcuts seek by exactly ten seconds, including in
        // Firefox's page player. Updating the exposed AX progress value can
        // report success without moving the underlying video, so use the
        // player's native shortcut for the Island's relative seek buttons.
        let backwards = offset < 0
        let count = max(1, min(6, Int((abs(offset) / 10).rounded())))
        return postYouTubeSeek(pid: pid, backwards: backwards, count: count, paced: false)
    }

    private static func postYouTubeSeek(pid: Int32, backwards: Bool, count: Int, paced: Bool) -> Bool {
        let keyCode = CGKeyCode(backwards ? 0x26 : 0x25) // ANSI J / L
        let character: UniChar = backwards ? 106 : 108
        for _ in 0..<count {
            guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else { return false }
            var unicode = character
            withUnsafePointer(to: &unicode) { pointer in
                down.keyboardSetUnicodeString(stringLength: 1, unicodeString: pointer)
                up.keyboardSetUnicodeString(stringLength: 1, unicodeString: pointer)
            }
            down.postToPid(pid)
            up.postToPid(pid)
            if paced, count > 1 { Thread.sleep(forTimeInterval: 0.012) }
        }
        if count > 0 {
            AppLog.shared.info("YouTube keyboard seek fallback pid=\(pid) direction=\(backwards ? "backward" : "forward") seconds=\(count * 10) posted=true")
        }
        return true
    }

    private static func postYouTubeArrowSeek(pid: Int32, backwards: Bool) -> Bool {
        let keyCode = CGKeyCode(backwards ? 0x7B : 0x7C) // Left / Right arrow: YouTube seeks 5 seconds.
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else { return false }
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }

    private static func youtubeMusicTrack(nodes: [AXNode]) -> AccessibilityMediaTrack? {
        guard let playerBar = findPlayerBar(in: nodes) else { return nil }
        let playerNodes = subtree(root: playerBar.element, maxDepth: 4, maxNodes: 90)
        let texts = orderedTexts(in: playerNodes)
        guard let title = texts.first else { return nil }
        let artist = texts.dropFirst().first(where: { $0.caseInsensitiveCompare(title) != .orderedSame }) ?? "YouTube Music"
        let buttons = playerNodes.filter { $0.role == "AXButton" }.flatMap(\.labels)
        let playState = playbackState(from: buttons)
        let progress = progress(in: playerNodes)
        let webURL = nodes.compactMap(\.url).first(where: { $0.host?.contains("youtube.com") == true })
        var artwork = artworkURL(for: webURL)
        if artwork == nil {
            artwork = artworkFromMatchingLink(title: title, nodes: nodes)
        }
        let canPlayPause = buttons.contains(where: { isPlayLabel($0) || isPauseLabel($0) })
        let canSkip = buttons.contains(where: isNextLabel)
        return AccessibilityMediaTrack(
            title: title,
            artist: artist,
            position: progress?.position,
            duration: progress?.duration,
            isPlaying: playState,
            canPlayPause: canPlayPause,
            canSkip: canSkip,
            canSeek: progress != nil,
            sourceURL: webURL,
            artworkURL: artwork,
            contentKind: .audio
        )
    }

    private static func youtubeTrack(nodes: [AXNode]) -> AccessibilityMediaTrack? {
        guard let webURL = nodes.compactMap(\.url).first(where: { $0.host?.contains("youtube.com") == true }),
              let components = URLComponents(url: webURL, resolvingAgainstBaseURL: false) else { return nil }
        let path = components.path
        let isWatchPage = path == "/watch" || path.hasPrefix("/shorts/") || path.hasPrefix("/live/")
        guard isWatchPage else { return nil }

        let resolvedHeadingIndex = nodes.firstIndex { node in
            guard node.role == "AXHeading", node.valueNumber == 1 else { return false }
            return !(firstText(in: node.element, maxDepth: 3) ?? "").isEmpty
        }
        let title: String
        let headingIndex: Int
        if let resolvedHeadingIndex, let headingText = firstText(in: nodes[resolvedHeadingIndex].element, maxDepth: 3) {
            title = headingText
            headingIndex = resolvedHeadingIndex
        } else if let windowTitle = nodes.first(where: { $0.role == "AXWindow" || $0.role == "AXWebArea" })?.title?
            .replacingOccurrences(of: " - YouTube", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !windowTitle.isEmpty {
            title = windowTitle
            headingIndex = 0
        } else {
            return nil
        }

        let channel = nodes.dropFirst(headingIndex + 1).first { node in
            guard node.role == "AXLink", let url = node.url, url.host?.contains("youtube.com") == true else { return false }
            let path = url.path
            return path.hasPrefix("/@") || path.hasPrefix("/c/") || path.hasPrefix("/user/") || path.contains("/channel/")
        }?.label

        let controls = playerControls(in: nodes)
        let progress = progress(in: controls.nodes.isEmpty ? nodes : controls.nodes)
        let artwork = artworkURL(for: webURL)
        return AccessibilityMediaTrack(
            title: title,
            artist: channel?.isEmpty == false ? channel! : "YouTube",
            position: progress?.position,
            duration: progress?.duration,
            isPlaying: controls.isPlaying,
            canPlayPause: controls.hasPlayPause || progress != nil,
            canSkip: controls.hasNext,
            canSeek: progress != nil,
            sourceURL: webURL,
            artworkURL: artwork,
            contentKind: .video
        )
    }

    private static func genericTrack(nodes: [AXNode]) -> AccessibilityMediaTrack? {
        guard let playerBar = findPlayerBar(in: nodes) else { return nil }
        let playerNodes = subtree(root: playerBar.element, maxDepth: 4, maxNodes: 90)
        let texts = orderedTexts(in: playerNodes)
        guard let title = texts.first else { return nil }
        let artist = texts.dropFirst().first(where: { $0.caseInsensitiveCompare(title) != .orderedSame }) ?? ""
        let buttons = playerNodes.filter { $0.role == "AXButton" }.flatMap(\.labels)
        let progress = progress(in: playerNodes)
        return AccessibilityMediaTrack(
            title: title,
            artist: artist,
            position: progress?.position,
            duration: progress?.duration,
            isPlaying: playbackState(from: buttons),
            canPlayPause: buttons.contains(where: { isPlayLabel($0) || isPauseLabel($0) }),
            canSkip: buttons.contains(where: isNextLabel),
            canSeek: progress != nil,
            sourceURL: nil,
            artworkURL: nil,
            contentKind: .unknown
        )
    }

    private static func firefoxTrack(nodes: [AXNode]) -> AccessibilityMediaTrack? {
        let pageURL = nodes.compactMap(\.url).first(where: { $0.scheme == "https" || $0.scheme == "http" })
            ?? nodes.compactMap { node -> URL? in
                guard node.role == "AXTextField" || node.role == "AXComboBox",
                      let text = node.valueText else { return nil }
                return normalizedWebURL(from: text)
            }.first

        if let youtube = youtubeTrack(nodes: nodes) { return youtube }

        let pageHost = pageURL?.host?.lowercased() ?? ""
        let rawPageTitle = nodes.first(where: { $0.role == "AXWindow" })?.title
            .map(cleanFirefoxWindowTitle)
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? nodes.first(where: { $0.role == "AXWebArea" })?.title
                .map(cleanFirefoxWindowTitle)
                .flatMap { $0.isEmpty ? nil : $0 }

        let isYouTubePage = pageHost.contains("youtube.com") || pageHost.contains("youtu.be")
            || (rawPageTitle?.localizedCaseInsensitiveContains(" - YouTube") == true)
        let isJioHotstarPage = pageHost.contains("jiohotstar.com") || pageHost.contains("hotstar.com")
            || (rawPageTitle?.localizedCaseInsensitiveContains("JioHotstar") == true)
            || (rawPageTitle?.localizedCaseInsensitiveContains("Hotstar") == true)
        let isKickPage = pageHost == "kick.com" || pageHost.hasSuffix(".kick.com")
            || (rawPageTitle?.localizedCaseInsensitiveContains(" - Kick") == true)
            || (rawPageTitle?.localizedCaseInsensitiveContains(" | Kick") == true)
        let isTwitchPage = pageHost == "twitch.tv" || pageHost.hasSuffix(".twitch.tv")
        let isStreamingVideo = isYouTubePage
            || isJioHotstarPage
            || isKickPage
            || isTwitchPage
            || pageHost.contains("netflix.com")
            || pageHost.contains("primevideo.com")
            || pageHost.contains("disneyplus.com")
            || pageHost.contains("vimeo.com")

        if let player = genericTrack(nodes: nodes) {
            return AccessibilityMediaTrack(
                title: player.title,
                artist: player.artist.isEmpty ? (isYouTubePage ? "YouTube" : "Firefox") : player.artist,
                position: player.position,
                duration: player.duration,
                isPlaying: player.isPlaying,
                canPlayPause: player.canPlayPause,
                canSkip: player.canSkip,
                canSeek: player.position != nil && player.duration != nil,
                sourceURL: pageURL,
                artworkURL: artworkURL(for: pageURL),
                contentKind: isStreamingVideo ? .video : .unknown
            )
        }

        let buttons = nodes.filter { $0.role == "AXButton" }
        let labels = buttons.flatMap(\.labels)
        let canPlayPause = labels.contains(where: { isPlayLabel($0) || isPauseLabel($0) })
        let isPlaying = playbackState(from: labels)
        let cleanedPageTitle = rawPageTitle.map { stripStreamingSuffix($0) }
        let heading = nodes.first(where: { $0.role == "AXHeading" })?.label
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let host = pageURL?.host?.replacingOccurrences(of: "www.", with: "")
        guard canPlayPause || isPlaying == true || cleanedPageTitle != nil || heading?.isEmpty == false else { return nil }
        let title = heading.flatMap { $0.isEmpty ? nil : $0 } ?? cleanedPageTitle ?? host ?? "Video in Firefox"
        let hasVideoControls = labels.contains { label in
            let value = normalized(label)
            return value.contains("fullscreen") || value.contains("full screen") || value.contains("captions") || value.contains("picture in picture") || value.contains("mute")
        }
        let progress = progress(in: nodes)
        let isVideo = hasVideoControls || isStreamingVideo
        guard canPlayPause || isPlaying == true || isVideo || progress != nil else { return nil }
        let artist: String
        if isYouTubePage {
            artist = "YouTube"
        } else if pageHost.contains("netflix.com") {
            artist = "Netflix"
        } else if pageHost.contains("primevideo.com") {
            artist = "Prime Video"
        } else if pageHost.contains("disneyplus.com") {
            artist = "Disney+"
        } else if isJioHotstarPage {
            artist = "JioHotstar"
        } else if isKickPage {
            artist = "Kick"
        } else if isTwitchPage {
            artist = "Twitch"
        } else {
            artist = host ?? "Firefox"
        }
        let isLive = progress == nil && (isKickPage || isTwitchPage || isJioHotstarPage) && (
            rawPageTitle?.range(of: #"\blive\b"#, options: [.regularExpression, .caseInsensitive]) != nil
            || nodes.contains(where: { $0.role == "AXStaticText" && normalized($0.label) == "live" })
        )
        return AccessibilityMediaTrack(
            title: title,
            artist: artist,
            position: progress?.position,
            duration: isLive ? nil : progress?.duration,
            isPlaying: isPlaying,
            canPlayPause: canPlayPause || isYouTubePage || isJioHotstarPage || isKickPage || (hasVideoControls && progress != nil),
            canSkip: isYouTubePage,
            canSeek: !isLive && (progress != nil || isYouTubePage),
            sourceURL: pageURL,
            artworkURL: artworkURL(for: pageURL),
            contentKind: isVideo ? .video : .unknown,
            isLive: isLive
        )
    }

    private static func stripStreamingSuffix(_ raw: String) -> String {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [
            " - YouTube Music", " - YouTube", " | Netflix", " - Netflix",
            " - Prime Video", " | Prime Video", " | Disney+", " - Disney+",
            " - Watch Live on JioHotstar", " | Watch Live on JioHotstar",
            " - Watch on JioHotstar", " - JioHotstar", " | JioHotstar",
            " - Disney+ Hotstar", " - Hotstar", " | Hotstar",
            " Live | Kick", " Live - Kick", " | Kick", " - Kick",
            " - Twitch", " | Twitch"
        ] {
            title = title.replacingOccurrences(of: suffix, with: "", options: .caseInsensitive)
        }
        if title.lowercased().hasPrefix("watch ") {
            title = String(title.dropFirst(6))
        }
        return title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizedWebURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        let candidate = (trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"))
            ? trimmed
            : "https://\(trimmed)"
        guard let url = URL(string: candidate),
              let host = url.host?.lowercased(),
              host.contains(".") else { return nil }
        return url
    }

    private static func cleanFirefoxWindowTitle(_ raw: String) -> String {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" — Mozilla Firefox", " - Mozilla Firefox", " — Firefox", " - Firefox"] {
            title = title.replacingOccurrences(of: suffix, with: "", options: .caseInsensitive)
        }
        return title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func findPlayerBar(in nodes: [AXNode]) -> AXNode? {
        nodes.first { node in
            let descriptor = normalized((node.description ?? "").isEmpty ? (node.title ?? "") : (node.description ?? ""))
            return descriptor == "player bar"
                || (node.identifier?.lowercased().contains("player-bar") == true)
                || (node.role == "AXToolbar" && descriptor.contains("player"))
        }
    }

    private static func orderedTexts(in nodes: [AXNode]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for node in nodes {
            guard node.role == "AXHeading" || node.role == "AXStaticText" else { continue }
            let value = node.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value != "•", value != "-", seen.insert(value).inserted else { continue }
            result.append(value)
        }
        return result
    }

    private static func playbackState(from buttons: [String]) -> Bool? {
        if buttons.contains(where: isPauseLabel) { return true }
        if buttons.contains(where: isPlayLabel) { return false }
        return nil
    }

    private static func isPlayLabel(_ raw: String) -> Bool {
        let value = normalized(raw)
        return value == "play" || value.hasPrefix("play ") || value.hasPrefix("play(")
    }

    private static func isPauseLabel(_ raw: String) -> Bool {
        let value = normalized(raw)
        return value == "pause" || value.hasPrefix("pause ") || value.hasPrefix("pause(")
    }

    private static func isNextLabel(_ raw: String) -> Bool {
        let value = normalized(raw)
        return value == "next" || value.hasPrefix("next ") || value.hasPrefix("next(")
    }

    private static func isPreviousLabel(_ raw: String) -> Bool {
        let value = normalized(raw)
        return value == "previous" || value == "prev" || value.hasPrefix("previous ") || value.hasPrefix("prev ")
    }

    private static func isMuteLabel(_ raw: String) -> Bool {
        let value = normalized(raw)
        return value == "mute" || value == "unmute" || value.hasPrefix("mute ") || value.hasPrefix("unmute ")
    }

    private static func isFullscreenLabel(_ raw: String) -> Bool {
        let value = normalized(raw)
        return value == "full screen" || value == "fullscreen" || value.hasPrefix("full screen") || value.hasPrefix("exit full screen")
    }

    private struct PlayerControls {
        var nodes: [AXNode] = []
        var isPlaying: Bool?
        var hasPlayPause = false
        var hasNext = false
    }

    private static func playerControls(in nodes: [AXNode]) -> PlayerControls {
        var result = PlayerControls()
        let seekNode = nodes.first { node in
            guard node.role == "AXSlider" || node.role == "AXProgressIndicator" else { return false }
            return node.labels.contains(where: { normalized($0).contains("seek") })
        }
        if let seekNode, let index = nodes.firstIndex(where: { $0.element == seekNode.element }) {
            let lower = max(0, index - 12)
            let upper = min(nodes.count, index + 12)
            result.nodes = Array(nodes[lower..<upper])
        }
        let buttons = nodes.filter { $0.role == "AXButton" }.flatMap(\.labels)
        result.isPlaying = playbackState(from: buttons)
        result.hasPlayPause = buttons.contains(where: { isPlayLabel($0) || isPauseLabel($0) })
        result.hasNext = buttons.contains(where: isNextLabel)
        return result
    }

    private static func progress(in nodes: [AXNode]) -> (position: TimeInterval, duration: TimeInterval)? {
        let candidate = nodes.first { node in
            guard node.role == "AXSlider" || node.role == "AXProgressIndicator" else { return false }
            let descriptor = node.labels.map(normalized).joined(separator: " ")
            return descriptor.contains("seek") || descriptor.contains("progress")
        } ?? nodes.first { $0.role == "AXSlider" || $0.role == "AXProgressIndicator" }
        guard let candidate else { return nil }

        if let text = candidate.valueDescription ?? candidate.valueText,
           let parsed = parseProgressText(text) {
            return parsed
        }
        guard let value = candidate.valueNumber,
              let maximum = candidate.maxNumber,
              maximum > 1,
              value >= 0,
              value <= maximum,
              maximum >= 30 else { return nil }
        return (value, maximum)
    }

    static func parseProgressText(_ raw: String) -> (position: TimeInterval, duration: TimeInterval)? {
        let text = raw.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        let separators = [" of ", " / "]
        for separator in separators {
            guard let range = text.range(of: separator, options: .caseInsensitive) else { continue }
            let left = String(text[..<range.lowerBound])
            let right = String(text[range.upperBound...])
            if let position = parseTimeInterval(left),
               let duration = parseTimeInterval(right),
               duration > 0 {
                return (min(max(0, position), duration), duration)
            }
        }
        return nil
    }

    private static func parseTimeInterval(_ raw: String) -> TimeInterval? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.range(of: #"^[0-9]+(:[0-9]{2}){1,2}$"#, options: .regularExpression) != nil {
            let parts = text.split(separator: ":").compactMap { Double($0) }
            if parts.count == 2 { return parts[0] * 60 + parts[1] }
            if parts.count == 3 { return parts[0] * 3_600 + parts[1] * 60 + parts[2] }
        }
        guard let regex = try? NSRegularExpression(
            pattern: #"([0-9]+)\s*(hours?|hrs?|minutes?|mins?|seconds?|secs?)"#,
            options: .caseInsensitive
        ) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var total: TimeInterval = 0
        var found = false
        for match in regex.matches(in: text, range: range) {
            guard let numberRange = Range(match.range(at: 1), in: text),
                  let unitRange = Range(match.range(at: 2), in: text),
                  let value = Double(text[numberRange]) else { continue }
            let unit = text[unitRange].lowercased()
            if unit.hasPrefix("h") { total += value * 3_600 }
            else if unit.hasPrefix("m") { total += value * 60 }
            else { total += value }
            found = true
        }
        return found ? total : nil
    }

    private static func artworkURL(for url: URL?) -> URL? {
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var identifier = components.queryItems?.first(where: { $0.name == "v" })?.value
        if identifier == nil, url.host?.contains("youtu.be") == true {
            identifier = url.lastPathComponent
        }
        if identifier == nil {
            let parts = components.path.split(separator: "/").map(String.init)
            if let index = parts.firstIndex(where: { $0 == "shorts" || $0 == "live" }), parts.indices.contains(index + 1) {
                identifier = parts[index + 1]
            }
        }
        guard let identifier, !identifier.isEmpty else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(identifier)/hqdefault.jpg")
    }

    private static func artworkFromMatchingLink(title: String, nodes: [AXNode]) -> URL? {
        let target = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return nil }
        for node in nodes where node.role == "AXLink" {
            guard node.label.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(target) == .orderedSame else { continue }
            if let url = artworkURL(for: node.url) { return url }
        }
        return nil
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private struct AXNode {
        let element: AXUIElement
        let role: String
        var title: String?
        var description: String?
        var help: String?
        var valueText: String?
        var valueDescription: String?
        var valueNumber: Double?
        var minNumber: Double?
        var maxNumber: Double?
        var identifier: String?
        var url: URL?

        var labels: [String] {
            [description, title, help, valueText, identifier]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        var label: String {
            labels.first ?? ""
        }
    }

    private static func snapshot(
        pid: Int32,
        maxNodes: Int = 4500,
        requestFirefoxWebAccessibility: Bool = false
    ) -> [AXNode]? {
        // AXIsProcessTrusted has returned false on macOS 27.2 while the app's
        // Device Control and Data Access switch is enabled. Treat it as a hint,
        // not a gate: the actual AX request below is the authoritative check.
        let application = AXUIElementCreateApplication(pid)
        if requestFirefoxWebAccessibility {
            // Firefox can defer constructing its page-level accessibility tree
            // until an AX client asks for the application's role. Request it
            // before AXWindows so background YouTube players are readable on
            // the first media scan, without requiring another accessibility app
            // to activate Firefox first.
            _ = stringAttribute(application, "AXRole")
        }
        let (rawWindows, windowsError) = copyAttribute(application, "AXWindows")
        let windows = elements(rawWindows)
        let (rawChildren, childrenError) = windows.isEmpty
            ? copyAttribute(application, "AXChildren")
            : (nil, .success)
        let roots = windows.isEmpty ? elements(rawChildren) : windows
        guard !roots.isEmpty else {
            AppLog.shared.info("Accessibility tree unavailable pid=\(pid) trustedCheck=\(isTrusted) windowsError=\(windowsError.rawValue) childrenError=\(childrenError.rawValue)")
            return nil
        }
        if !isTrusted {
            AppLog.shared.info("Accessibility tree query succeeded despite false trust check pid=\(pid)")
        }

        var nodes: [AXNode] = []
        var queue: [(element: AXUIElement, depth: Int)] = roots.map { ($0, 0) }
        var index = 0
        while index < queue.count, nodes.count < maxNodes {
            let item = queue[index]
            index += 1
            let node = makeNode(item.element)
            nodes.append(node)
            guard item.depth < 18, nodes.count < maxNodes else { continue }
            for child in elements(attribute(item.element, "AXChildren")) where queue.count < maxNodes * 2 {
                queue.append((child, item.depth + 1))
            }
        }
        return nodes
    }

    private static func subtree(root: AXUIElement, maxDepth: Int, maxNodes: Int) -> [AXNode] {
        var nodes: [AXNode] = []
        var queue: [(element: AXUIElement, depth: Int)] = [(root, 0)]
        var index = 0
        while index < queue.count, nodes.count < maxNodes {
            let item = queue[index]
            index += 1
            nodes.append(makeNode(item.element))
            guard item.depth < maxDepth else { continue }
            for child in elements(attribute(item.element, "AXChildren")) {
                queue.append((child, item.depth + 1))
            }
        }
        return nodes
    }

    private static func makeNode(_ element: AXUIElement) -> AXNode {
        let role = stringAttribute(element, "AXRole") ?? ""
        var node = AXNode(element: element, role: role)
        switch role {
        case "AXWindow":
            node.title = stringAttribute(element, "AXTitle")
        case "AXWebArea":
            node.title = stringAttribute(element, "AXTitle")
            node.url = urlAttribute(element)
        case "AXHeading":
            node.title = stringAttribute(element, "AXTitle") ?? stringAttribute(element, "AXDescription")
            node.valueText = stringAttribute(element, "AXValue")
            node.valueNumber = numberAttribute(element, "AXValue")
            node.url = urlAttribute(element)
        case "AXStaticText":
            node.valueText = stringAttribute(element, "AXValue") ?? stringAttribute(element, "AXTitle") ?? stringAttribute(element, "AXDescription")
        case "AXTextField", "AXComboBox":
            node.valueText = stringAttribute(element, "AXValue")
            node.title = stringAttribute(element, "AXTitle") ?? stringAttribute(element, "AXDescription")
        case "AXButton":
            node.title = stringAttribute(element, "AXTitle") ?? stringAttribute(element, "AXDescription") ?? stringAttribute(element, "AXValue")
            node.description = stringAttribute(element, "AXDescription")
            node.help = stringAttribute(element, "AXHelp")
            node.identifier = stringAttribute(element, "AXIdentifier")
        case "AXLink":
            node.title = stringAttribute(element, "AXTitle") ?? stringAttribute(element, "AXDescription")
            node.description = stringAttribute(element, "AXDescription")
            node.url = urlAttribute(element)
        case "AXToolbar", "AXGroup", "AXSlider", "AXProgressIndicator":
            node.title = stringAttribute(element, "AXTitle")
            node.description = stringAttribute(element, "AXDescription")
            node.identifier = stringAttribute(element, "AXIdentifier")
            node.valueText = stringAttribute(element, "AXValue")
            node.valueDescription = stringAttribute(element, "AXValueDescription")
            node.valueNumber = numberAttribute(element, "AXValue")
            node.minNumber = numberAttribute(element, "AXMinValue")
            node.maxNumber = numberAttribute(element, "AXMaxValue")
        default:
            break
        }
        return node
    }

    private static func firstText(in element: AXUIElement, maxDepth: Int) -> String? {
        let role = stringAttribute(element, "AXRole") ?? ""
        if role == "AXHeading" || role == "AXStaticText" || role == "AXLink" {
            if let text = stringAttribute(element, "AXTitle")
                ?? stringAttribute(element, "AXValue")
                ?? stringAttribute(element, "AXDescription"),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        guard maxDepth > 0 else { return nil }
        for child in elements(attribute(element, "AXChildren")).prefix(12) {
            if let text = firstText(in: child, maxDepth: maxDepth - 1) { return text }
        }
        return nil
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        copyAttribute(element, name).value
    }

    private static func copyAttribute(_ element: AXUIElement, _ name: String) -> (value: CFTypeRef?, error: AXError) {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return (error == .success ? value : nil, error)
    }

    private static func elements(_ raw: CFTypeRef?) -> [AXUIElement] {
        guard let raw else { return [] }
        if let array = raw as? [AXUIElement] { return array }
        return []
    }

    private static func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
        guard let raw = attribute(element, name) else { return nil }
        if let string = raw as? String { return string }
        if let number = raw as? NSNumber { return number.stringValue }
        return nil
    }

    private static func numberAttribute(_ element: AXUIElement, _ name: String) -> Double? {
        guard let raw = attribute(element, name) else { return nil }
        if let number = raw as? NSNumber { return number.doubleValue }
        if let string = raw as? String { return Double(string) }
        return nil
    }

    private static func urlAttribute(_ element: AXUIElement) -> URL? {
        guard let raw = attribute(element, "AXURL") else { return nil }
        if let url = raw as? URL { return url }
        if let string = raw as? String { return URL(string: string) }
        return nil
    }
}
