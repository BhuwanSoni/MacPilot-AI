import AppKit
import Foundation

enum DayPeriod: String, CaseIterable, Identifiable, Sendable {
    case morning = "Morning"
    case workday = "Work Session"
    case evening = "Evening"
    case night = "Night"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .morning: return "sunrise.fill"
        case .workday: return "desktopcomputer"
        case .evening: return "sunset.fill"
        case .night: return "moon.stars.fill"
        }
    }

    static func current(for date: Date = Date(), calendar: Calendar = .current) -> DayPeriod {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 5..<12: return .morning
        case 12..<18: return .workday
        case 18..<22: return .evening
        default: return .night
        }
    }

    var recommendedWidgets: [WidgetKind] {
        switch self {
        case .morning: return [.clock, .weather, .calendar, .dailyQuote]
        case .workday: return [.tasks, .focus, .calendar, .system]
        case .evening: return [.media, .wallpaper, .weather, .habits]
        case .night: return [.clock, .ambientSound, .yearProgress]
        }
    }

    var recommendedTheme: AuroraThemeKind {
        switch self {
        case .morning: return .arcticBlue
        case .workday: return .aurora
        case .evening: return .sunset
        case .night: return .midnight
        }
    }
}

struct SmartDesktopSuggestion: Identifiable, Equatable {
    var id: String { kind.rawValue }
    let kind: WidgetKind
    let reason: String
}

@MainActor
final class SmartDesktopService: ObservableObject {
    @Published private(set) var currentPeriod: DayPeriod = .current()
    @Published private(set) var isFocusModeActive: Bool = false
    @Published private(set) var isForegroundAppFaded: Bool = false
    @Published private(set) var lastAppliedScheduleDescription: String?

    private let settingsStore: SettingsStore
    private let widgetEngine: WidgetEngine
    private let auroraTheme: AuroraThemeManager
    private let media: MediaService
    private let system: SystemMonitor
    private let focus: FocusTimer

    private var scheduleTimer: Timer?
    private var appActivationObserver: NSObjectProtocol?
    private var savedBeforeFocusSnapshot: [WidgetInstance]?
    private var lastAutoAppliedPeriod: DayPeriod?

    init(
        settingsStore: SettingsStore,
        widgetEngine: WidgetEngine,
        auroraTheme: AuroraThemeManager,
        media: MediaService,
        system: SystemMonitor,
        focus: FocusTimer
    ) {
        self.settingsStore = settingsStore
        self.widgetEngine = widgetEngine
        self.auroraTheme = auroraTheme
        self.media = media
        self.system = system
        self.focus = focus
        self.isFocusModeActive = settingsStore.settings.isSmartDesktopFocusModeActive

        startObservers()
        evaluateSchedule(force: false)
    }

    deinit {
        scheduleTimer?.invalidate()
        if let appActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivationObserver)
        }
    }

    func evaluateSchedule(force: Bool = false) {
        let period = DayPeriod.current()
        currentPeriod = period
        let settings = settingsStore.settings
        guard settings.isSmartDesktopEnabled || force else { return }

        if settings.isSmartDesktopAutoThemeSchedule && (force || lastAutoAppliedPeriod != period) {
            auroraTheme.selectTheme(period.recommendedTheme)
        }

        if settings.isSmartDesktopAutoLayoutByTime && !isFocusModeActive && (force || lastAutoAppliedPeriod != period) {
            let recommended = Set(period.recommendedWidgets)
            for idx in widgetEngine.instances.indices {
                let kind = widgetEngine.instances[idx].kind
                widgetEngine.setEnabled(id: widgetEngine.instances[idx].id, enabled: recommended.contains(kind))
            }
            for kind in period.recommendedWidgets {
                if !widgetEngine.presentKinds.contains(kind) {
                    _ = widgetEngine.addConfigured(kind: kind)
                }
            }
            if !widgetEngine.isVisible {
                widgetEngine.showAll()
            }
            lastAppliedScheduleDescription = "\(period.rawValue) routine applied at \(Date().formatted(date: .omitted, time: .shortened))"
        }

        if force || settings.isSmartDesktopAutoThemeSchedule || settings.isSmartDesktopAutoLayoutByTime {
            lastAutoAppliedPeriod = period
        }
        updateForegroundFade(frontmostBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    func setFocusMode(_ enabled: Bool) {
        guard enabled != isFocusModeActive else { return }
        isFocusModeActive = enabled
        settingsStore.settings.isSmartDesktopFocusModeActive = enabled

        if enabled {
            savedBeforeFocusSnapshot = widgetEngine.instances
            let focusSet: Set<WidgetKind> = [.focus, .tasks, .calendar, .ambientSound]
            for inst in widgetEngine.instances {
                widgetEngine.setEnabled(id: inst.id, enabled: focusSet.contains(inst.kind))
            }
            for kind in [WidgetKind.focus, .tasks, .calendar] where !widgetEngine.presentKinds.contains(kind) {
                _ = widgetEngine.addConfigured(kind: kind)
            }
            if !widgetEngine.isVisible { widgetEngine.showAll() }
            lastAppliedScheduleDescription = "Focus Mode active"
        } else {
            if let snapshot = savedBeforeFocusSnapshot {
                let enabledIDs = Set(snapshot.filter(\.isEnabled).map(\.id))
                for inst in widgetEngine.instances {
                    widgetEngine.setEnabled(id: inst.id, enabled: enabledIDs.contains(inst.id))
                }
                savedBeforeFocusSnapshot = nil
            }
            lastAppliedScheduleDescription = "Focus Mode ended · Layout restored"
        }
    }

    func contextualSuggestions() -> [SmartDesktopSuggestion] {
        var suggestions: [SmartDesktopSuggestion] = []
        if media.nowPlaying?.isPlaying == true {
            suggestions.append(SmartDesktopSuggestion(kind: .audioVisualizer, reason: "Audio playback is live right now"))
        }
        if focus.isRunning {
            suggestions.append(SmartDesktopSuggestion(kind: .ambientSound, reason: "Focus session active — pair with soundscapes"))
        }
        if system.metrics.cpuPercent >= 55 {
            suggestions.append(SmartDesktopSuggestion(kind: .processMonitor, reason: "CPU load at \(Int(system.metrics.cpuPercent))%"))
        }
        for kind in currentPeriod.recommendedWidgets where !suggestions.contains(where: { $0.kind == kind }) {
            suggestions.append(SmartDesktopSuggestion(kind: kind, reason: "Recommended for \(currentPeriod.rawValue)"))
        }
        return Array(suggestions.prefix(4))
    }

    private func startObservers() {
        scheduleTimer?.invalidate()
        scheduleTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateSchedule(force: false)
            }
        }
        if let scheduleTimer { RunLoop.main.add(scheduleTimer, forMode: .common) }

        appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            Task { @MainActor in
                self?.updateForegroundFade(frontmostBundleID: bundleID)
            }
        }
    }

    private func updateForegroundFade(frontmostBundleID: String?) {
        let settings = settingsStore.settings
        guard settings.isSmartDesktopEnabled && settings.isSmartDesktopFadeWhenBusy else {
            isForegroundAppFaded = false
            widgetEngine.foregroundFadeAlpha = 1.0
            return
        }
        let ownID = Bundle.main.bundleIdentifier
        let isExternalAppFrontmost = frontmostBundleID != nil && frontmostBundleID != ownID && frontmostBundleID != "com.apple.finder"
        isForegroundAppFaded = isExternalAppFrontmost
        widgetEngine.foregroundFadeAlpha = isExternalAppFrontmost ? settings.activeSmartDesktopForegroundFadeOpacity : 1.0
    }
}
