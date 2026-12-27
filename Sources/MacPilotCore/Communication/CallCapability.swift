import Foundation

struct CallCapability: OptionSet, Sendable, Equatable {
    let rawValue: Int

    static let detectIncoming = CallCapability(rawValue: 1 << 0)
    static let detectActive = CallCapability(rawValue: 1 << 1)
    static let detectVideoState = CallCapability(rawValue: 1 << 2)
    static let detectMuteState = CallCapability(rawValue: 1 << 3)
    static let canAnswer = CallCapability(rawValue: 1 << 4)
    static let canDecline = CallCapability(rawValue: 1 << 5)
    static let canEnd = CallCapability(rawValue: 1 << 6)
    static let canToggleMute = CallCapability(rawValue: 1 << 7)
    static let canFocusApp = CallCapability(rawValue: 1 << 8)
}

enum CommunicationAppKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case whatsapp = "WhatsApp"
    case faceTime = "FaceTime"
    case teams = "Microsoft Teams"
    case zoom = "Zoom"
    case discord = "Discord"
    case telegram = "Telegram"
    case other = "Call"

    var id: String { rawValue }
    var displayName: String { rawValue }

    var bundleIdentifiers: [String] {
        switch self {
        case .whatsapp: return ["net.whatsapp.WhatsApp", "net.whatsapp.WhatsApp.Desktop", "com.whatsapp.WhatsApp"]
        case .faceTime: return ["com.apple.FaceTime"]
        case .teams: return ["com.microsoft.teams2", "com.microsoft.teams"]
        case .zoom: return ["us.zoom.xos"]
        case .discord: return ["com.hnc.Discord"]
        case .telegram: return ["ru.keepcoder.Telegram", "org.telegram.desktop"]
        case .other: return []
        }
    }

    var symbol: String {
        switch self {
        case .whatsapp: return "phone.bubble.left.fill"
        case .faceTime: return "video.fill"
        case .teams: return "person.2.wave.2.fill"
        case .zoom: return "video.badge.checkmark"
        case .discord: return "headphones"
        case .telegram: return "paperplane.circle.fill"
        case .other: return "phone.fill"
        }
    }

    var accentHex: String {
        switch self {
        case .whatsapp: return "#25D366"
        case .faceTime: return "#34C759"
        case .teams: return "#6264A7"
        case .zoom: return "#2D8CFF"
        case .discord: return "#5865F2"
        case .telegram: return "#229ED9"
        case .other: return "#34C759"
        }
    }

    var declaredCapabilities: CallCapability {
        switch self {
        case .whatsapp:
            return [.detectIncoming, .detectActive, .detectVideoState, .detectMuteState, .canAnswer, .canDecline, .canEnd, .canToggleMute, .canFocusApp]
        case .faceTime:
            return [.detectIncoming, .detectActive, .detectVideoState, .detectMuteState, .canAnswer, .canDecline, .canEnd, .canToggleMute, .canFocusApp]
        case .zoom, .teams:
            return [.detectActive, .detectVideoState, .detectMuteState, .canEnd, .canToggleMute, .canFocusApp]
        case .discord:
            return [.detectActive, .detectMuteState, .canToggleMute, .canEnd, .canFocusApp]
        case .telegram:
            return [.detectIncoming, .detectActive, .canFocusApp, .canEnd]
        case .other:
            return [.detectActive, .canFocusApp]
        }
    }

    var limitationNote: String {
        switch self {
        case .whatsapp:
            return "Uses authorized macOS Accessibility UI inspection for incoming/active call controls. Falls back to bringing WhatsApp to front if permission is denied or a control is unavailable."
        case .faceTime:
            return "Reads FaceTime windows/banners via authorized Accessibility APIs. Direct answering requires Accessibility permission."
        case .teams, .zoom:
            return "Detects active meetings via CoreAudio mic activity and Accessibility window titles. Direct Mute/Leave requires Accessibility permission."
        case .discord:
            return "Detects active voice channels via CoreAudio mic activity and Accessibility window controls."
        case .telegram:
            return "Detects active/incoming calls where exposed via macOS Accessibility and brings Telegram forward for direct interaction."
        case .other:
            return "Basic microphone-activity indicator only."
        }
    }
}
