import Foundation

enum CallPhase: String, Codable, Equatable, Sendable {
    case incoming
    case connecting
    case active
    case ended
    case missed
    case error

    var label: String {
        switch self {
        case .incoming: return "Incoming Call"
        case .connecting: return "Connecting…"
        case .active: return "Active Call"
        case .ended: return "Call Ended"
        case .missed: return "Missed Call"
        case .error: return "Connection Issue"
        }
    }

    var isLive: Bool {
        self == .incoming || self == .connecting || self == .active
    }
}

enum CallMediaKind: String, Codable, Equatable, Sendable {
    case voice
    case video
    case unknown

    var label: String {
        switch self {
        case .voice: return "Voice Call"
        case .video: return "Video Call"
        case .unknown: return "Call"
        }
    }

    var symbol: String {
        switch self {
        case .voice: return "phone.fill"
        case .video: return "video.fill"
        case .unknown: return "phone.fill"
        }
    }
}

struct CallActivity: Identifiable, Equatable, Sendable {
    let id: String
    var provider: CommunicationAppKind
    var appName: String
    var bundleIdentifier: String
    var callerName: String
    var callerDetail: String?
    var phase: CallPhase
    var mediaKind: CallMediaKind
    var isMuted: Bool
    var startedAt: Date
    var endedAt: Date?
    var capabilities: CallCapability
    var statusMessage: String?
    var requiresAccessibilityForControls: Bool

    var canDirectAnswer: Bool {
        capabilities.contains(.canAnswer) && !requiresAccessibilityForControls
    }

    var canDirectDecline: Bool {
        capabilities.contains(.canDecline) && !requiresAccessibilityForControls
    }

    var canDirectEnd: Bool {
        capabilities.contains(.canEnd) && !requiresAccessibilityForControls
    }

    var canDirectMute: Bool {
        capabilities.contains(.canToggleMute) && !requiresAccessibilityForControls
    }

    var callerInitials: String {
        let parts = callerName
            .split(whereSeparator: { $0.isWhitespace })
            .prefix(2)
            .compactMap { $0.first.map(String.init) }
        let joined = parts.joined().uppercased()
        return joined.isEmpty ? String(appName.prefix(1)).uppercased() : joined
    }

    func formattedDuration(at now: Date = Date()) -> String {
        guard phase == .active || phase == .ended else {
            return phase.label
        }
        let reference = endedAt ?? now
        let elapsed = max(0, Int(reference.timeIntervalSince(startedAt)))
        let hours = elapsed / 3600
        let minutes = (elapsed % 3600) / 60
        let seconds = elapsed % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

struct CallControlOutcome: Equatable, Sendable {
    let succeeded: Bool
    let usedFallbackFocus: Bool
    let message: String
}
