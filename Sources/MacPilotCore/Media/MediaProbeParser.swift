import Foundation

enum MediaProbeParser {
    static func parse(
        output: String,
        applicationName: String,
        bundleIdentifier: String
    ) -> MediaPlayback? {
        parseAll(output: output, applicationName: applicationName, bundleIdentifier: bundleIdentifier).first
    }

    static func parseAll(
        output: String,
        applicationName: String,
        bundleIdentifier: String
    ) -> [MediaPlayback] {
        guard !output.isEmpty else { return [] }
        return output
            .components(separatedBy: "\u{1E}")
            .compactMap { parseSingleRow($0, applicationName: applicationName, bundleIdentifier: bundleIdentifier) }
    }

    private static func parseSingleRow(
        _ row: String,
        applicationName: String,
        bundleIdentifier: String
    ) -> MediaPlayback? {
        guard !row.isEmpty else { return nil }
        let fields = row.components(separatedBy: "\u{1F}")
        guard fields.count >= 10,
              let windowIndex = Int(fields[0]),
              let tabIndex = Int(fields[1]),
              let url = URL(string: fields[2]) else { return nil }

        var title = fields[3].trimmingCharacters(in: .whitespacesAndNewlines)
        var artist = fields[4].trimmingCharacters(in: .whitespacesAndNewlines)
        let album = fields[5].trimmingCharacters(in: .whitespacesAndNewlines)
        let host = url.host?.lowercased() ?? ""
        let path = url.path.lowercased()
        let isYouTubeMusic = host.contains("music.youtube.com")
        let isYouTube = !isYouTubeMusic && (host.contains("youtube.com") || host.contains("youtu.be"))
        let isNetflix = host.contains("netflix.com")
        let isPrimeVideo = host.contains("primevideo.com") || (host.contains("amazon.") && (path.contains("video") || path.contains("gp/video")))
        let isDisneyPlus = host.contains("disneyplus.com")
        let isJioHotstar = host.contains("jiohotstar.com") || host.contains("hotstar.com")
        let isKick = host == "kick.com" || host.hasSuffix(".kick.com")
        let isTwitch = host == "twitch.tv" || host.hasSuffix(".twitch.tv")

        if isYouTube || isYouTubeMusic {
            title = title
                .replacingOccurrences(of: " - YouTube Music", with: "")
                .replacingOccurrences(of: " - YouTube", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let invalidArtist = artist.isEmpty
                || artist.caseInsensitiveCompare("YouTube") == .orderedSame
                || artist.caseInsensitiveCompare("YouTube Music") == .orderedSame
            if invalidArtist, let separator = title.range(of: " - ") {
                let candidateTitle = String(title[..<separator.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let candidateArtist = String(title[separator.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidateTitle.isEmpty, !candidateArtist.isEmpty {
                    title = candidateTitle
                    artist = candidateArtist
                }
            }
        } else if isNetflix {
            title = title
                .replacingOccurrences(of: " | Netflix", with: "")
                .replacingOccurrences(of: " - Netflix", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { title = "Netflix Video" }
            if artist.isEmpty || artist.caseInsensitiveCompare(host) == .orderedSame { artist = "Netflix" }
        } else if isPrimeVideo {
            title = title
                .replacingOccurrences(of: " - Prime Video", with: "")
                .replacingOccurrences(of: " | Prime Video", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { title = "Prime Video" }
            if artist.isEmpty || artist.caseInsensitiveCompare(host) == .orderedSame { artist = "Prime Video" }
        } else if isDisneyPlus {
            title = title
                .replacingOccurrences(of: " | Disney+", with: "")
                .replacingOccurrences(of: " - Disney+", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { title = "Disney+ Video" }
            if artist.isEmpty || artist.caseInsensitiveCompare(host) == .orderedSame { artist = "Disney+" }
        } else if isJioHotstar {
            title = cleanJioHotstarTitle(title)
            if title.isEmpty { title = "JioHotstar" }
            if artist.isEmpty || artist.caseInsensitiveCompare(host) == .orderedSame { artist = "JioHotstar" }
        } else if isKick {
            title = cleanKickTitle(title)
            if title.isEmpty { title = "Kick Stream" }
            if artist.isEmpty || artist.caseInsensitiveCompare(host) == .orderedSame { artist = "Kick" }
        } else if isTwitch {
            title = title
                .replacingOccurrences(of: " - Twitch", with: "")
                .replacingOccurrences(of: " | Twitch", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { title = "Twitch Stream" }
            if artist.isEmpty || artist.caseInsensitiveCompare(host) == .orderedSame { artist = "Twitch" }
        }

        guard !title.isEmpty else { return nil }
        if artist.isEmpty { artist = host.isEmpty ? applicationName : host }

        let artworkURL = URL(string: fields[6]).flatMap { $0.scheme == nil ? nil : $0 }
            ?? ((isYouTube || isYouTubeMusic) ? youtubeThumbnail(from: url) : nil)
        let position = Double(fields[7]).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let rawDuration = fields[8].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parsedDuration = Double(fields[8]).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let isInfiniteDuration = rawDuration == "infinity" || rawDuration == "inf" || rawDuration == "+infinity"

        let source: MediaSource
        if isYouTubeMusic {
            source = .youtubeMusicChrome
        } else if isYouTube {
            source = .youtubeChrome
        } else if isNetflix {
            source = .netflix
        } else if isPrimeVideo {
            source = .primeVideo
        } else if isDisneyPlus {
            source = .disneyPlus
        } else if isJioHotstar {
            source = .jioHotstar
        } else if isKick {
            source = .kick
        } else if isTwitch {
            source = .twitch
        } else if bundleIdentifier.hasPrefix("com.apple.Safari") {
            source = .safari
        } else {
            source = .chrome
        }

        let contentKind: MediaContentKind
        if fields.count > 10, let parsedKind = MediaContentKind(rawValue: fields[10]), parsedKind != .unknown {
            contentKind = parsedKind
        } else if isNetflix || isPrimeVideo || isDisneyPlus || isJioHotstar || isKick || isTwitch || isYouTube {
            contentKind = .video
        } else {
            contentKind = .unknown
        }

        let rate = fields.count > 11 ? Double(fields[11]).flatMap { $0.isFinite && $0 > 0 ? $0 : nil } : nil
        let isMuted = fields.count > 12 ? (fields[12] == "1") : false
        let isFullscreen = fields.count > 13 ? (fields[13] == "1") : false
        let isLiveField: Bool
        let isActiveTab: Bool
        if fields.count > 15 {
            isLiveField = fields[14] == "1"
            isActiveTab = fields[15] == "1"
        } else {
            isLiveField = false
            isActiveTab = fields.count > 14 ? (fields[14] == "1") : false
        }
        let isLive = isLiveField || isInfiniteDuration
        let duration = isLive ? nil : parsedDuration
        let isVideo = contentKind == .video || isYouTube || isNetflix || isPrimeVideo || isDisneyPlus || isJioHotstar || isKick || isTwitch

        return MediaPlayback(
            title: title,
            artist: artist,
            album: album.isEmpty ? nil : album,
            source: source,
            artworkURL: artworkURL,
            sourceURL: url,
            position: position,
            duration: duration,
            isPlaying: fields[9] != "0",
            canPlayPause: true,
            canSkip: isYouTube || isYouTubeMusic,
            canSeek: !isLive && duration != nil,
            updatedAt: Date(),
            browserTarget: BrowserPlaybackTarget(
                applicationName: applicationName,
                bundleIdentifier: bundleIdentifier,
                windowIndex: windowIndex,
                tabIndex: tabIndex
            ),
            sourceApplicationName: applicationName,
            sourceBundleIdentifier: bundleIdentifier,
            contentKind: contentKind,
            playbackRate: isLive ? nil : rate,
            canAdjustSpeed: isVideo && !isLive,
            isMuted: isMuted,
            canMute: true,
            canFullscreen: isVideo,
            isFullscreen: isFullscreen,
            isActiveBrowserTab: isActiveTab,
            isLive: isLive
        )
    }

    static func parseTab(
        url: URL,
        tabTitle: String,
        windowIndex: Int,
        tabIndex: Int,
        isPlaying: Bool,
        applicationName: String,
        bundleIdentifier: String,
        isActiveTab: Bool = false
    ) -> MediaPlayback? {
        let host = url.host?.lowercased() ?? ""
        let path = url.path.lowercased()
        let isYouTubeMusic = host.contains("music.youtube.com")
        let isYouTube = !isYouTubeMusic && (host.contains("youtube.com") || host.contains("youtu.be"))
        let isNetflix = host.contains("netflix.com")
        let isPrimeVideo = host.contains("primevideo.com") || (host.contains("amazon.") && (path.contains("video") || path.contains("gp/video")))
        let isDisneyPlus = host.contains("disneyplus.com")
        let isJioHotstar = host.contains("jiohotstar.com") || host.contains("hotstar.com")
        let isKick = host == "kick.com" || host.hasSuffix(".kick.com")
        let isTwitch = host == "twitch.tv" || host.hasSuffix(".twitch.tv")
        var title = tabTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var artist = ""

        if isYouTubeMusic {
            title = title
                .replacingOccurrences(of: " - YouTube Music", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let separator = title.range(of: " - ") {
                let candidateTitle = String(title[..<separator.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let candidateArtist = String(title[separator.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidateTitle.isEmpty, !candidateArtist.isEmpty {
                    title = candidateTitle
                    artist = candidateArtist
                }
            }
            if artist.isEmpty { artist = "YouTube Music" }
        } else if isYouTube {
            title = title
                .replacingOccurrences(of: " - YouTube", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            artist = "YouTube"
        } else if isNetflix {
            title = title
                .replacingOccurrences(of: " | Netflix", with: "")
                .replacingOccurrences(of: " - Netflix", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { title = "Netflix" }
            artist = "Netflix"
        } else if isPrimeVideo {
            title = title
                .replacingOccurrences(of: " - Prime Video", with: "")
                .replacingOccurrences(of: " | Prime Video", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { title = "Prime Video" }
            artist = "Prime Video"
        } else if isDisneyPlus {
            title = title
                .replacingOccurrences(of: " | Disney+", with: "")
                .replacingOccurrences(of: " - Disney+", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { title = "Disney+" }
            artist = "Disney+"
        } else if isJioHotstar {
            title = cleanJioHotstarTitle(title)
            if title.isEmpty { title = "JioHotstar" }
            artist = "JioHotstar"
        } else if isKick {
            title = cleanKickTitle(title)
            if title.isEmpty { title = "Kick Stream" }
            artist = "Kick"
        } else if isTwitch {
            title = title
                .replacingOccurrences(of: " - Twitch", with: "")
                .replacingOccurrences(of: " | Twitch", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { title = "Twitch Stream" }
            artist = "Twitch"
        } else if title.isEmpty {
            title = host
            artist = applicationName
        } else {
            artist = host
        }

        guard !title.isEmpty else { return nil }
        let source: MediaSource
        if isYouTubeMusic {
            source = .youtubeMusicChrome
        } else if isYouTube {
            source = .youtubeChrome
        } else if isNetflix {
            source = .netflix
        } else if isPrimeVideo {
            source = .primeVideo
        } else if isDisneyPlus {
            source = .disneyPlus
        } else if isJioHotstar {
            source = .jioHotstar
        } else if isKick {
            source = .kick
        } else if isTwitch {
            source = .twitch
        } else if bundleIdentifier.hasPrefix("com.apple.Safari") {
            source = .safari
        } else {
            source = .chrome
        }

        let isVideoSite = isYouTube || isNetflix || isPrimeVideo || isDisneyPlus || isJioHotstar || isKick || isTwitch
        let inferredLive = (isKick || isTwitch || isJioHotstar) && tabTitle.range(of: #"\blive\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        return MediaPlayback(
            title: title,
            artist: artist,
            album: nil,
            source: source,
            artworkURL: (isYouTube || isYouTubeMusic) ? youtubeThumbnail(from: url) : nil,
            sourceURL: url,
            position: nil,
            duration: nil,
            isPlaying: isPlaying,
            canPlayPause: false,
            canSkip: false,
            canSeek: false,
            updatedAt: Date(),
            browserTarget: BrowserPlaybackTarget(
                applicationName: applicationName,
                bundleIdentifier: bundleIdentifier,
                windowIndex: windowIndex,
                tabIndex: tabIndex
            ),
            sourceApplicationName: applicationName,
            sourceBundleIdentifier: bundleIdentifier,
            contentKind: isVideoSite ? .video : .unknown,
            isActiveBrowserTab: isActiveTab,
            isLive: inferredLive
        )
    }

    private static func cleanJioHotstarTitle(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [
            " - Watch Live on JioHotstar", " | Watch Live on JioHotstar",
            " - Watch Online on JioHotstar", " - Watch on JioHotstar",
            " - Watch Online on Hotstar", " - Watch on Hotstar",
            " - JioHotstar", " | JioHotstar",
            " - Disney+ Hotstar", " | Disney+ Hotstar",
            " - Hotstar", " | Hotstar"
        ] {
            cleaned = cleaned.replacingOccurrences(of: suffix, with: "", options: .caseInsensitive)
        }
        if cleaned.lowercased().hasPrefix("watch ") {
            cleaned = String(cleaned.dropFirst(6))
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanKickTitle(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" Live | Kick", " Live - Kick", " | Kick", " - Kick"] {
            cleaned = cleaned.replacingOccurrences(of: suffix, with: "", options: .caseInsensitive)
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func youtubeThumbnail(from url: URL) -> URL? {
        let identifier: String?
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let value = components.queryItems?.first(where: { $0.name == "v" })?.value {
            identifier = value
        } else if url.host?.contains("youtu.be") == true {
            identifier = url.lastPathComponent
        } else {
            identifier = nil
        }
        guard let identifier, !identifier.isEmpty else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(identifier)/hqdefault.jpg")
    }
}
