import AppKit
import Combine
import CoreGraphics
import Foundation
import SwiftUI

struct IslandBanner: Identifiable, Equatable {
    let id: UUID
    var title: String
    var message: String
    var symbol: String
    var tintHex: String?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        message: String,
        symbol: String = "sparkles",
        tintHex: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.symbol = symbol
        self.tintHex = tintHex
        self.createdAt = createdAt
    }
}

@MainActor
final class IslandEventCenter: ObservableObject {
    @Published private(set) var banner: IslandBanner?
    @Published private(set) var recentHistory: [IslandBanner] = []
    private var dismissTask: Task<Void, Never>?

    func post(
        title: String,
        message: String,
        symbol: String = "sparkles",
        tintHex: String? = nil,
        duration: TimeInterval = 3.8
    ) {
        let item = IslandBanner(title: title, message: message, symbol: symbol, tintHex: tintHex)
        banner = item
        recentHistory.insert(item, at: 0)
        if recentHistory.count > 12 {
            recentHistory = Array(recentHistory.prefix(12))
        }
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1.2, duration)))
            guard !Task.isCancelled else { return }
            if self?.banner?.id == item.id { self?.banner = nil }
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        banner = nil
    }
}

enum IslandLevel: Int, Codable, CaseIterable, Identifiable, Comparable {
    case micro = 1
    case expanded = 2
    case commandCentre = 3
    case immersive = 4

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .micro: return "Micro Island"
        case .expanded: return "Expanded"
        case .commandCentre: return "Command Centre"
        case .immersive: return "Immersive"
        }
    }

    static func < (lhs: IslandLevel, rhs: IslandLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

enum IslandCompactSizePreset: String, Codable, CaseIterable, Identifiable {
    case minimal
    case balanced
    case wide

    var id: String { rawValue }

    var label: String {
        switch self {
        case .minimal: return "Minimal"
        case .balanced: return "Balanced"
        case .wide: return "Wide"
        }
    }

    var extraEarWidth: CGFloat {
        switch self {
        case .minimal: return -24
        case .balanced: return 0
        case .wide: return 40
        }
    }
}

enum IslandExpansionBehavior: String, Codable, CaseIterable, Identifiable {
    case hoverAndClick
    case hoverExpands
    case clickOnly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hoverAndClick: return "Hover to Expand, Click for Command Centre"
        case .hoverExpands: return "Hover Opens Expanded Island"
        case .clickOnly: return "Click Only (No Hover Auto-Expand)"
        }
    }

    var allowsHoverExpand: Bool { self != .clickOnly }
}

enum IslandAnimationIntensity: String, Codable, CaseIterable, Identifiable {
    case cinematic
    case snappy
    case subtle

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cinematic: return "Cinematic"
        case .snappy: return "Snappy"
        case .subtle: return "Subtle"
        }
    }

    var springResponse: Double {
        switch self {
        case .cinematic: return 0.42
        case .snappy: return 0.28
        case .subtle: return 0.22
        }
    }

    var springDamping: Double {
        switch self {
        case .cinematic: return 0.80
        case .snappy: return 0.86
        case .subtle: return 0.94
        }
    }

    var staggerStep: Double {
        switch self {
        case .cinematic: return 0.045
        case .snappy: return 0.025
        case .subtle: return 0.0
        }
    }
}

enum IslandWidgetModule: String, Codable, CaseIterable, Identifiable {
    case music
    case weather
    case calendar
    case system
    case controls
    case activity
    case ai

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: return "Music & Media"
        case .weather: return "Weather"
        case .calendar: return "Calendar"
        case .system: return "System Monitor"
        case .controls: return "Quick Controls"
        case .activity: return "Activity Centre"
        case .ai: return "MacPilot AI"
        }
    }

    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .weather: return "cloud.sun.fill"
        case .calendar: return "calendar"
        case .system: return "cpu"
        case .controls: return "slider.horizontal.3"
        case .activity: return "bolt.horizontal.circle.fill"
        case .ai: return "sparkles"
        }
    }

    static let defaultOrder: [IslandWidgetModule] = [
        .music, .weather, .calendar, .system, .controls, .activity, .ai
    ]
}

enum IslandPresentation: Equatable {
    case idle
    case playing
    case paused
    case volume
    case bluetooth
    case download
    case timer
    case call
    case incomingCall
    case activeCall
    case callNotice
    case banner
}

enum IslandExpandedTab: String, Equatable {
    case media
    case devices
}

struct IslandNotchMetrics: Equatable {
    let hasNotch: Bool
    let width: CGFloat
    let height: CGFloat

    static let none = IslandNotchMetrics(hasNotch: false, width: 0, height: 0)
}

enum IslandLayout {
    static let topMargin: CGFloat = 6
    static let idleCompact = CGSize(width: 196, height: 34)
    static let playingCompact = CGSize(width: 344, height: 40)
    static let pausedCompact = CGSize(width: 276, height: 38)
    static let volumeCompact = CGSize(width: 238, height: 36)
    static let bluetoothCompact = CGSize(width: 326, height: 40)
    static let downloadCompact = CGSize(width: 312, height: 38)
    static let timerCompact = CGSize(width: 264, height: 36)
    static let callCompact = CGSize(width: 278, height: 36)
    static let incomingCallCompact = CGSize(width: 346, height: 42)
    static let activeCallCompact = CGSize(width: 298, height: 38)
    static let callNoticeCompact = CGSize(width: 286, height: 36)
    static let bannerCompact = CGSize(width: 372, height: 58)

    static let expandedCall = CGSize(width: 492, height: 192)
    static let expandedMusic = CGSize(width: 516, height: 266)
    static let expandedHub = CGSize(width: 486, height: 222)
    static let commandCentreSize = CGSize(width: 720, height: 420)
    static let immersiveSize = CGSize(width: 920, height: 452)

    static func tabBarAllowance(_ height: CGFloat) -> CGFloat { height }

    static func compactSize(
        for presentation: IslandPresentation,
        notch: IslandNotchMetrics = .none,
        tuckUnderCamera: Bool = false,
        preset: IslandCompactSizePreset = .balanced
    ) -> CGSize {
        let widthDelta = preset.extraEarWidth
        if tuckUnderCamera, notch.hasNotch {
            let earHeight = max(34, notch.height)
            switch presentation {
            case .idle:
                return CGSize(width: max(notch.width + 64, 286 + widthDelta), height: earHeight)
            case .playing:
                return CGSize(width: max(notch.width + 148, 428 + widthDelta), height: max(40, earHeight + 4))
            case .paused:
                return CGSize(width: max(notch.width + 124, 388 + widthDelta), height: max(38, earHeight + 2))
            case .volume:
                return CGSize(width: max(notch.width + 116, 354 + widthDelta), height: earHeight)
            case .bluetooth:
                return CGSize(width: max(notch.width + 148, 416 + widthDelta), height: max(40, earHeight + 4))
            case .download:
                return CGSize(width: max(notch.width + 140, 404 + widthDelta), height: max(38, earHeight + 2))
            case .timer:
                return CGSize(width: max(notch.width + 116, 368 + widthDelta), height: earHeight)
            case .call:
                return CGSize(width: max(notch.width + 126, 382 + widthDelta), height: earHeight)
            case .incomingCall:
                return CGSize(width: max(notch.width + 168, 444 + widthDelta), height: max(42, earHeight + 6))
            case .activeCall:
                return CGSize(width: max(notch.width + 140, 404 + widthDelta), height: max(38, earHeight + 2))
            case .callNotice:
                return CGSize(width: max(notch.width + 132, 392 + widthDelta), height: earHeight)
            case .banner:
                return CGSize(width: max(notch.width + 168, 396 + widthDelta), height: earHeight + 54)
            }
        }
        let base: CGSize
        switch presentation {
        case .idle: base = idleCompact
        case .playing: base = playingCompact
        case .paused: base = pausedCompact
        case .volume: base = volumeCompact
        case .bluetooth: base = bluetoothCompact
        case .download: base = downloadCompact
        case .timer: base = timerCompact
        case .call: base = callCompact
        case .incomingCall: base = incomingCallCompact
        case .activeCall: base = activeCallCompact
        case .callNotice: base = callNoticeCompact
        case .banner: base = bannerCompact
        }
        return CGSize(width: max(154, base.width + widthDelta * 0.75), height: base.height)
    }

    static func expandedSize(
        hasMedia: Bool,
        isCallFocused: Bool = false,
        notch: IslandNotchMetrics = .none,
        tuckUnderCamera: Bool = false
    ) -> CGSize {
        let base = isCallFocused ? expandedCall : (hasMedia ? expandedMusic : expandedHub)
        guard tuckUnderCamera, notch.hasNotch else { return base }
        return CGSize(width: base.width, height: base.height + max(34, notch.height))
    }

    static func size(
        for level: IslandLevel,
        presentation: IslandPresentation,
        hasMedia: Bool,
        isCallFocused: Bool = false,
        notch: IslandNotchMetrics = .none,
        tuckUnderCamera: Bool = false,
        preset: IslandCompactSizePreset = .balanced,
        screenSize: CGSize? = nil
    ) -> CGSize {
        let notchPad: CGFloat = (tuckUnderCamera && notch.hasNotch) ? max(34, notch.height) : 0
        let raw: CGSize
        switch level {
        case .micro:
            raw = compactSize(for: presentation, notch: notch, tuckUnderCamera: tuckUnderCamera, preset: preset)
        case .expanded:
            raw = expandedSize(hasMedia: hasMedia, isCallFocused: isCallFocused, notch: notch, tuckUnderCamera: tuckUnderCamera)
        case .commandCentre:
            raw = CGSize(width: commandCentreSize.width, height: commandCentreSize.height + notchPad)
        case .immersive:
            raw = CGSize(width: immersiveSize.width, height: immersiveSize.height + notchPad)
        }
        guard let screenSize else { return raw }
        let maxW = max(320, screenSize.width - 32)
        let maxH = max(240, screenSize.height - 64)
        return CGSize(width: min(raw.width, maxW), height: min(raw.height, maxH))
    }

    static func anchoredFrame(
        size: CGSize,
        screenFrame: CGRect,
        visibleFrame: CGRect,
        tuckUnderCamera: Bool = false
    ) -> CGRect {
        let topY = tuckUnderCamera ? screenFrame.maxY : (visibleFrame.maxY - topMargin)
        return CGRect(
            x: round(screenFrame.midX - size.width / 2),
            y: round(topY - size.height),
            width: size.width,
            height: size.height
        )
    }

    static func hasCameraHousing(screen: NSScreen) -> Bool {
        screen.auxiliaryTopLeftArea != nil && screen.auxiliaryTopRightArea != nil
    }

    static func notchMetrics(for screen: NSScreen) -> IslandNotchMetrics {
        guard hasCameraHousing(screen: screen),
              let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea else {
            return .none
        }
        let rawWidth = screen.frame.width - left.width - right.width
        let width = min(240, max(160, rawWidth))
        let safeTop = screen.safeAreaInsets.top
        let menuHeight = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        let height = min(46, max(30, max(safeTop, menuHeight)))
        return IslandNotchMetrics(hasNotch: true, width: round(width), height: round(height))
    }

    static func activationFrame(screen: NSScreen, sensitivity: Double = 1.0) -> CGRect {
        let scale = min(2.0, max(0.5, sensitivity))
        let notch = notchMetrics(for: screen)
        if notch.hasNotch {
            let height = round(max(32, notch.height + 10 * scale))
            let extraX = round(38 * scale)
            return CGRect(
                x: screen.frame.midX - notch.width / 2 - extraX,
                y: screen.frame.maxY - height,
                width: notch.width + extraX * 2,
                height: height + 12
            )
        }
        let height = round(max(30, screen.safeAreaInsets.top + 14 * scale))
        let halfW = round(110 * scale)
        return CGRect(
            x: screen.frame.midX - halfW,
            y: screen.frame.maxY - height,
            width: halfW * 2,
            height: height + 12
        )
    }
}
