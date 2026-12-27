import Foundation
import SwiftUI

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum ClockStyle: String, Codable, CaseIterable, Identifiable {
    case digital, minimal, analog
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum WeatherUnit: String, Codable, CaseIterable, Identifiable {
    case celsius, fahrenheit
    var id: String { rawValue }
    var label: String { self == .celsius ? "Celsius (°C)" : "Fahrenheit (°F)" }
    var symbol: String { self == .celsius ? "°C" : "°F" }
}

enum WidgetPlacementMode: String, Codable, CaseIterable, Identifiable {
    case desktop, floating
    var id: String { rawValue }
    var label: String { self == .desktop ? "Desktop" : "Floating" }
}

enum AIProviderKind: String, Codable, CaseIterable, Identifiable {
    case openAI = "OpenAI"
    case deepSeek = "DeepSeek"
    case ollama = "Ollama"

    var id: String { rawValue }
    var requiresAPIKey: Bool { self != .ollama }
    var defaultBaseURL: String {
        switch self {
        case .openAI: return "https://api.openai.com/v1"
        case .deepSeek: return "https://api.deepseek.com/v1"
        case .ollama: return "http://127.0.0.1:11434"
        }
    }
    var defaultModel: String {
        switch self {
        case .openAI: return "gpt-4.1-mini"
        case .deepSeek: return "deepseek-chat"
        case .ollama: return "llama3.2"
        }
    }
}

struct AppSettings: Codable, Equatable {
    var appearance: AppearanceMode = .system
    var accentHex: String = "#5E8BFF"
    var glassOpacity: Double = 0.72
    var panelBlur: Double = 0.7
    var animationsEnabled: Bool = true
    var launchWidgetsAtStartup: Bool = false
    var widgetPlacementMode: WidgetPlacementMode = .floating

    var clockUse24Hour: Bool = true
    var clockShowSeconds: Bool = true
    var clockShowDate: Bool = true
    var clockStyle: ClockStyle = .digital
    var clockTimeZone: String = TimeZone.autoupdatingCurrent.identifier

    var weatherLocationName: String = "Cupertino, CA"
    var weatherLatitude: Double = 37.3230
    var weatherLongitude: Double = -122.0322
    var weatherUnit: WeatherUnit = .celsius
    var weatherUseCurrentLocation: Bool = false
    var weatherRefreshMinutes: Int = 20

    var stockSymbols: [String] = ["AAPL", "MSFT", "NVDA", "^SPX"]
    var stockRefreshMinutes: Int = 5
    var newsRefreshMinutes: Int = 30

    var calendarDaysToShow: Int = 14
    var focusWorkMinutes: Int = 25
    var focusBreakMinutes: Int = 5
    var focusSoundEnabled: Bool = true
    var focusNotificationsEnabled: Bool = true

    var aiProvider: AIProviderKind?
    var aiModel: String = "gpt-4.1-mini"
    var aiBaseURL: String = "https://api.openai.com/v1"
    var aiSystemPrompt: String = "You are MacPilot, a concise and capable macOS desktop assistant. Use Markdown for structure and fenced code blocks for code."
    var agentServerEnabled: Bool?
    var agentServerPort: Int?
    var agentSearchProvider: WebSearchProviderKind?
    var mediaRefreshSeconds: Int = 5
    var mediaHistoryEnabled: Bool = true
    var mediaDetectionEnabled: Bool?

    var dynamicIslandEnabled: Bool?
    var dynamicIslandHideWhenIdle: Bool?
    var dynamicIslandFullScreen: Bool?
    var dynamicIslandShowVolumeHUD: Bool?
    var dynamicIslandTuckUnderCamera: Bool?
    var dynamicIslandCompactSize: IslandCompactSizePreset?
    var dynamicIslandExpansionBehavior: IslandExpansionBehavior?
    var dynamicIslandAnimationIntensity: IslandAnimationIntensity?
    var dynamicIslandEnabledModules: [IslandWidgetModule]?
    var dynamicIslandModuleOrder: [IslandWidgetModule]?
    var dynamicIslandAutoCollapseDelay: Double?
    var dynamicIslandCursorSensitivity: Double?
    var dynamicIslandImmersiveEnabled: Bool?

    var reduceMotion: Bool = false

    var activeAIProvider: AIProviderKind { aiProvider ?? .openAI }
    var isAgentServerEnabled: Bool { agentServerEnabled ?? true }
    var activeAgentServerPort: Int { max(1024, min(65535, agentServerPort ?? 42877)) }
    var activeAgentSearchProvider: WebSearchProviderKind { agentSearchProvider ?? .duckDuckGo }
    var isMediaDetectionEnabled: Bool { mediaDetectionEnabled ?? true }
    var isDynamicIslandEnabled: Bool {
        get { dynamicIslandEnabled ?? true }
        set { dynamicIslandEnabled = newValue }
    }
    var isDynamicIslandHideWhenIdle: Bool {
        get { dynamicIslandHideWhenIdle ?? false }
        set { dynamicIslandHideWhenIdle = newValue }
    }
    var isDynamicIslandFullScreen: Bool {
        get { dynamicIslandFullScreen ?? false }
        set { dynamicIslandFullScreen = newValue }
    }
    var isDynamicIslandShowVolumeHUD: Bool {
        get { dynamicIslandShowVolumeHUD ?? true }
        set { dynamicIslandShowVolumeHUD = newValue }
    }
    var isDynamicIslandTuckUnderCamera: Bool {
        get { dynamicIslandTuckUnderCamera ?? true }
        set { dynamicIslandTuckUnderCamera = newValue }
    }
    var activeDynamicIslandCompactSize: IslandCompactSizePreset {
        get { dynamicIslandCompactSize ?? .balanced }
        set { dynamicIslandCompactSize = newValue }
    }
    var activeDynamicIslandExpansionBehavior: IslandExpansionBehavior {
        get { dynamicIslandExpansionBehavior ?? .hoverAndClick }
        set { dynamicIslandExpansionBehavior = newValue }
    }
    var activeDynamicIslandAnimationIntensity: IslandAnimationIntensity {
        get { dynamicIslandAnimationIntensity ?? .cinematic }
        set { dynamicIslandAnimationIntensity = newValue }
    }
    var activeDynamicIslandEnabledModules: [IslandWidgetModule] {
        get {
            let stored = dynamicIslandEnabledModules ?? IslandWidgetModule.defaultOrder
            return stored.isEmpty ? [.music] : stored
        }
        set { dynamicIslandEnabledModules = newValue }
    }
    var activeDynamicIslandModuleOrder: [IslandWidgetModule] {
        get {
            let base = dynamicIslandModuleOrder ?? IslandWidgetModule.defaultOrder
            let missing = IslandWidgetModule.defaultOrder.filter { !base.contains($0) }
            return base + missing
        }
        set { dynamicIslandModuleOrder = newValue }
    }
    var activeDynamicIslandAutoCollapseDelay: Double {
        get { min(3.5, max(0.3, dynamicIslandAutoCollapseDelay ?? 0.8)) }
        set { dynamicIslandAutoCollapseDelay = min(3.5, max(0.3, newValue)) }
    }
    var activeDynamicIslandCursorSensitivity: Double {
        get { min(2.0, max(0.5, dynamicIslandCursorSensitivity ?? 1.0)) }
        set { dynamicIslandCursorSensitivity = min(2.0, max(0.5, newValue)) }
    }
    var isDynamicIslandImmersiveEnabled: Bool {
        get { dynamicIslandImmersiveEnabled ?? true }
        set { dynamicIslandImmersiveEnabled = newValue }
    }

    var orderedEnabledIslandModules: [IslandWidgetModule] {
        let enabled = Set(activeDynamicIslandEnabledModules)
        return activeDynamicIslandModuleOrder.filter { enabled.contains($0) }
    }

    func isIslandModuleEnabled(_ module: IslandWidgetModule) -> Bool {
        activeDynamicIslandEnabledModules.contains(module)
    }

    mutating func setIslandModule(_ module: IslandWidgetModule, enabled: Bool) {
        var current = activeDynamicIslandEnabledModules
        if enabled {
            if !current.contains(module) { current.append(module) }
        } else if current.count > 1 {
            current.removeAll { $0 == module }
        }
        dynamicIslandEnabledModules = current
    }

    mutating func moveIslandModule(_ module: IslandWidgetModule, offset: Int) {
        var order = activeDynamicIslandModuleOrder
        guard let idx = order.firstIndex(of: module) else { return }
        let dest = max(0, min(order.count - 1, idx + offset))
        guard dest != idx else { return }
        order.remove(at: idx)
        order.insert(module, at: dest)
        dynamicIslandModuleOrder = order
    }

    // MARK: - MacPilot Aurora & Desktop Environment 3.0 Settings

    var auroraThemeKind: AuroraThemeKind?
    var auroraAutoAdaptAppearance: Bool?
    var auroraCustomTheme: AuroraCustomThemeConfig?
    var savedAuroraCustomThemes: [SavedCustomAuroraTheme]?
    var auroraShowAmbientLighting: Bool?
    var auroraAnimationIntensity: Double?
    var smartDesktopEnabled: Bool?
    var smartDesktopAutoThemeSchedule: Bool?
    var smartDesktopAutoLayoutByTime: Bool?
    var smartDesktopFadeWhenBusy: Bool?
    var smartDesktopFocusModeActive: Bool?
    var smartDesktopForegroundFadeOpacity: Double?
    var widgetSnapToGrid: Bool?
    var widgetGridSize: Double?
    var widgetMagneticAlignment: Bool?
    var widgetGlobalOpacity: Double?

    var activeAuroraThemeKind: AuroraThemeKind {
        get { auroraThemeKind ?? .aurora }
        set { auroraThemeKind = newValue }
    }

    var isAuroraAutoAdaptAppearance: Bool {
        get { auroraAutoAdaptAppearance ?? true }
        set { auroraAutoAdaptAppearance = newValue }
    }

    var activeAuroraCustomTheme: AuroraCustomThemeConfig {
        get { auroraCustomTheme ?? AuroraCustomThemeConfig() }
        set { auroraCustomTheme = newValue }
    }

    var isAuroraAmbientLightingEnabled: Bool {
        get { auroraShowAmbientLighting ?? true }
        set { auroraShowAmbientLighting = newValue }
    }

    var activeAuroraAnimationIntensity: Double {
        get { min(1.5, max(0.0, auroraAnimationIntensity ?? 1.0)) }
        set { auroraAnimationIntensity = min(1.5, max(0.0, newValue)) }
    }

    var isSmartDesktopEnabled: Bool {
        get { smartDesktopEnabled ?? false }
        set { smartDesktopEnabled = newValue }
    }

    var isSmartDesktopAutoThemeSchedule: Bool {
        get { smartDesktopAutoThemeSchedule ?? false }
        set { smartDesktopAutoThemeSchedule = newValue }
    }

    var isSmartDesktopAutoLayoutByTime: Bool {
        get { smartDesktopAutoLayoutByTime ?? false }
        set { smartDesktopAutoLayoutByTime = newValue }
    }

    var isSmartDesktopFadeWhenBusy: Bool {
        get { smartDesktopFadeWhenBusy ?? false }
        set { smartDesktopFadeWhenBusy = newValue }
    }

    var isSmartDesktopFocusModeActive: Bool {
        get { smartDesktopFocusModeActive ?? false }
        set { smartDesktopFocusModeActive = newValue }
    }

    var activeSmartDesktopForegroundFadeOpacity: Double {
        get { min(1.0, max(0.15, smartDesktopForegroundFadeOpacity ?? 0.45)) }
        set { smartDesktopForegroundFadeOpacity = min(1.0, max(0.15, newValue)) }
    }

    var isWidgetSnapToGridEnabled: Bool {
        get { widgetSnapToGrid ?? true }
        set { widgetSnapToGrid = newValue }
    }

    var activeWidgetGridSize: Double {
        get { min(48, max(8, widgetGridSize ?? 16)) }
        set { widgetGridSize = min(48, max(8, newValue)) }
    }

    var isWidgetMagneticAlignmentEnabled: Bool {
        get { widgetMagneticAlignment ?? true }
        set { widgetMagneticAlignment = newValue }
    }

    var activeWidgetGlobalOpacity: Double {
        get { min(1.0, max(0.25, widgetGlobalOpacity ?? 1.0)) }
        set { widgetGlobalOpacity = min(1.0, max(0.25, newValue)) }
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet { scheduleSave() }
    }

    private let store = JSONFileStore<AppSettings>(url: AppPaths.settingsURL)
    private var saveTask: Task<Void, Never>?

    init() {
        settings = store.load(fallback: AppSettings())
    }

    func reset() {
        settings = AppSettings()
    }

    func clearCachedData() {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: AppPaths.weatherCacheURL)
        try? fileManager.removeItem(at: AppPaths.stocksCacheURL)
        AppLog.shared.info("Cleared transient caches")
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let value = settings
        saveTask = Task { [store] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            store.save(value)
        }
    }
}
