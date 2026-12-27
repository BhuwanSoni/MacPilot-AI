import Foundation

enum MediaSource: String, Codable, CaseIterable, Identifiable {
    case spotify = "Spotify"
    case appleMusic = "Music"
    case quickTime = "QuickTime Player"
    case vlc = "VLC"
    case youtubeChrome = "YouTube · Chrome"
    case youtubeMusicChrome = "YouTube Music · Chrome"
    case netflix = "Netflix"
    case primeVideo = "Prime Video"
    case disneyPlus = "Disney+"
    case jioHotstar = "JioHotstar"
    case kick = "Kick"
    case twitch = "Twitch"
    case firefox = "Firefox"
    case chrome = "Chrome"
    case safari = "Safari"
    case systemAudio = "System Audio"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .spotify: return "music.note"
        case .appleMusic: return "music.note.list"
        case .quickTime, .vlc: return "film.fill"
        case .youtubeChrome, .youtubeMusicChrome: return "play.rectangle.fill"
        case .netflix, .primeVideo, .disneyPlus, .jioHotstar: return "tv.fill"
        case .kick, .twitch: return "dot.radiowaves.left.and.right"
        case .firefox: return "play.rectangle.fill"
        case .chrome, .safari: return "globe"
        case .systemAudio: return "speaker.wave.2.fill"
        }
    }
}

enum MediaContentKind: String, Codable {
    case audio
    case video
    case unknown
}

struct BrowserPlaybackTarget: Equatable {
    var applicationName: String
    var bundleIdentifier: String
    var windowIndex: Int
    var tabIndex: Int
}

struct PWAPlaybackTarget: Equatable {
    var pid: Int32
    var kind: PWAApplicationKind
}

enum PWAClassifier {
    static func kind(shortcutURL raw: String) -> PWAApplicationKind {
        guard let url = URL(string: raw), let host = url.host?.lowercased() else { return .generic }
        if host == "music.youtube.com" || host.hasSuffix(".music.youtube.com") { return .youtubeMusic }
        if host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be" { return .youtube }
        return .generic
    }
}

struct MediaPlayback: Equatable {
    var title: String
    var artist: String
    var album: String?
    var source: MediaSource
    var artworkURL: URL?
    var sourceURL: URL?
    var position: TimeInterval?
    var duration: TimeInterval?
    var isPlaying: Bool
    var canPlayPause: Bool
    var canSkip: Bool
    var canSeek: Bool
    var updatedAt: Date
    var browserTarget: BrowserPlaybackTarget? = nil
    var pwaTarget: PWAPlaybackTarget? = nil
    var sourceApplicationName: String? = nil
    var sourceBundleIdentifier: String? = nil
    var contentKind: MediaContentKind = .unknown
    var playbackRate: Double? = nil
    var canAdjustSpeed: Bool = false
    var isMuted: Bool = false
    var canMute: Bool = false
    var canFullscreen: Bool = false
    var isFullscreen: Bool = false
    var isActiveBrowserTab: Bool = false
    var isLive: Bool = false

    static let speedPresets: [Double] = [0.5, 1.0, 1.25, 1.5, 2.0]

    static func formatSpeed(_ rate: Double) -> String {
        let rounded = (rate * 100).rounded() / 100
        if abs(rounded - rounded.rounded()) < 0.001 {
            return "\(Int(rounded.rounded()))x"
        }
        if abs(rounded * 10 - (rounded * 10).rounded()) < 0.001 {
            return String(format: "%.1fx", rounded)
        }
        return String(format: "%.2fx", rounded)
    }

    var sourceLabel: String {
        switch source {
        case .youtubeChrome:
            if let name = sourceApplicationName,
               name != "Google Chrome",
               !name.localizedCaseInsensitiveContains("YouTube") {
                return "YouTube · \(name)"
            }
            return "YouTube"
        case .youtubeMusicChrome:
            if let name = sourceApplicationName,
               name != "Google Chrome",
               !name.localizedCaseInsensitiveContains("YouTube Music") {
                return "YouTube Music · \(name)"
            }
            return "YouTube Music"
        case .netflix, .primeVideo, .disneyPlus, .jioHotstar, .kick, .twitch:
            if let name = sourceApplicationName, name != "Google Chrome" {
                return "\(source.rawValue) · \(name)"
            }
            return source.rawValue
        default:
            return sourceApplicationName ?? source.rawValue
        }
    }

    var progress: Double? {
        guard let position, let duration, duration > 0 else { return nil }
        return min(1, max(0, position / duration))
    }
}

struct MediaHistoryItem: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var artist: String
    var source: String
    var artworkURL: URL?
    var sourceURL: URL?
    var playedAt: Date
}

enum MediaError: LocalizedError {
    case scriptFailed(String)

    var errorDescription: String? {
        switch self {
        case .scriptFailed(let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.localizedCaseInsensitiveContains("not authorized") || trimmed.localizedCaseInsensitiveContains("not allowed") {
                return "Automation permission is required. Allow MacPilot to control the media app in System Settings > Privacy & Security > Automation."
            }
            return trimmed.isEmpty ? "The media application could not be queried." : trimmed
        }
    }
}
