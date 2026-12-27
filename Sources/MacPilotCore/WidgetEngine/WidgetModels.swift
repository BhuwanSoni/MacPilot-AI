import CoreGraphics
import Foundation

// MARK: - Modular Widget Taxonomy (7 Categories)

enum WidgetCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case timeProductivity = "Time & Productivity"
    case mediaEntertainment = "Media & Entertainment"
    case systemIntelligence = "System Intelligence"
    case financeMarkets = "Finance & Markets"
    case weatherEnvironment = "Weather & Environment"
    case desktopUtilities = "Desktop Utilities"
    case personalCreative = "Personal & Creative"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .timeProductivity: return "clock.badge.checkmark"
        case .mediaEntertainment: return "music.note.tv"
        case .systemIntelligence: return "cpu"
        case .financeMarkets: return "chart.line.uptrend.xyaxis"
        case .weatherEnvironment: return "cloud.sun.fill"
        case .desktopUtilities: return "wrench.and.screwdriver.fill"
        case .personalCreative: return "photo.on.rectangle.angled"
        }
    }

    var accentHex: String {
        switch self {
        case .timeProductivity: return "#5E8BFF"
        case .mediaEntertainment: return "#A855F7"
        case .systemIntelligence: return "#38BDF8"
        case .financeMarkets: return "#10B981"
        case .weatherEnvironment: return "#F59E0B"
        case .desktopUtilities: return "#6366F1"
        case .personalCreative: return "#EC4899"
        }
    }

    var subtitle: String {
        switch self {
        case .timeProductivity: return "Clocks, calendars, Pomodoro, habits, planners & countdowns"
        case .mediaEntertainment: return "Now Playing, spectrum visualizers, ambient audio & video"
        case .systemIntelligence: return "Live Mach CPU, RAM, storage, battery health & processes"
        case .financeMarkets: return "Equities, crypto pairs, FX rates & market headlines"
        case .weatherEnvironment: return "Open-Meteo forecasts, air quality, UV index & solar arcs"
        case .desktopUtilities: return "App launcher, clipboard, QR codes, converters & quick tools"
        case .personalCreative: return "Memories photo frame, daily quotes, notes & inspiration"
        }
    }
}

// MARK: - Widget Size Presets

enum WidgetSizePreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case small = "small"
    case medium = "medium"
    case large = "large"
    case extraLarge = "extra_large"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        case .extraLarge: return "Extra Large"
        }
    }

    var shortLabel: String {
        switch self {
        case .small: return "S"
        case .medium: return "M"
        case .large: return "L"
        case .extraLarge: return "XL"
        }
    }

    func size(for kind: WidgetKind) -> CGSize {
        let base = kind.defaultSize
        let minS = kind.minimumSize
        let factor: (CGFloat, CGFloat)
        switch self {
        case .small: factor = (0.85, 0.85)
        case .medium: factor = (1.0, 1.0)
        case .large: factor = (1.25, 1.20)
        case .extraLarge: factor = (1.50, 1.38)
        }
        let w = min(840, max(minS.width, (base.width * factor.0).rounded()))
        let h = min(720, max(minS.height, (base.height * factor.1).rounded()))
        return CGSize(width: w, height: h)
    }
}

// MARK: - Desktop Layout Presets

enum DesktopLayoutPresetKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case productivity = "productivity"
    case developer = "developer"
    case gaming = "gaming"
    case minimal = "minimal"
    case creative = "creative"
    case finance = "finance"
    case custom = "custom"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .productivity: return "Productivity"
        case .developer: return "Developer"
        case .gaming: return "Gaming"
        case .minimal: return "Minimal"
        case .creative: return "Creative"
        case .finance: return "Finance"
        case .custom: return "Custom"
        }
    }

    var symbol: String {
        switch self {
        case .productivity: return "checklist"
        case .developer: return "chevron.left.forwardslash.chevron.right"
        case .gaming: return "gamecontroller.fill"
        case .minimal: return "circle.dashed"
        case .creative: return "paintpalette.fill"
        case .finance: return "chart.xyaxis.line"
        case .custom: return "slider.horizontal.3"
        }
    }

    var subtitle: String {
        switch self {
        case .productivity: return "Clock, Calendar, Tasks, Focus Timer & Quick Notes"
        case .developer: return "System Monitor, MacPilot AI, App Launcher & Tasks"
        case .gaming: return "System Monitor, Now Playing & Clock"
        case .minimal: return "Clock & Weather in a clean corner"
        case .creative: return "Memories Frame, Now Playing, Sun & Notes"
        case .finance: return "Markets, Clock, Calculator & Weather"
        case .custom: return "Saved user-arranged desktop layout"
        }
    }

    var recommendedTheme: AuroraThemeKind {
        switch self {
        case .productivity: return .aurora
        case .developer: return .obsidian
        case .gaming: return .cyberpunk
        case .minimal: return .minimalGlass
        case .creative: return .sunset
        case .finance: return .midnight
        case .custom: return .aurora
        }
    }

    var widgetKinds: [WidgetKind] {
        switch self {
        case .productivity: return [.clock, .calendar, .tasks, .focus, .countdown, .habits]
        case .developer: return [.system, .networkSpeed, .processMonitor, .clipboardHistory, .ai]
        case .gaming: return [.system, .batteryHealth, .audioVisualizer, .clock]
        case .minimal: return [.clock, .analogClock, .weather]
        case .creative: return [.wallpaper, .ambientSound, .dailyQuote, .media]
        case .finance: return [.stocks, .cryptoWatch, .currencyConverter, .clock]
        case .custom: return [.clock, .weather, .system, .media]
        }
    }
}

// MARK: - Widget Registry Kind

enum WidgetKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case clock
    case analogClock
    case worldClock
    case countdown
    case habits
    case yearProgress
    case stopwatch
    case weather
    case airQuality
    case launcher
    case allApps
    case sunrise
    case calculator
    case calendar
    case notes
    case tasks
    case focus
    case system
    case batteryHealth
    case networkSpeed
    case storageBreakdown
    case processMonitor
    case media
    case audioVisualizer
    case ambientSound
    case videoPlayer
    case recentlyPlayed
    case ai
    case stocks
    case cryptoWatch
    case currencyConverter
    case clipboardHistory
    case qrGenerator
    case unitConverter
    case fileDropZone
    case wallpaper
    case dailyQuote

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clock: return "Clock"
        case .analogClock: return "Analog Clock"
        case .worldClock: return "World Clock"
        case .countdown: return "Countdown"
        case .habits: return "Habit Tracker"
        case .yearProgress: return "Year Progress"
        case .stopwatch: return "Stopwatch & Timer"
        case .weather: return "Weather"
        case .airQuality: return "Air Quality & UV"
        case .launcher: return "App Launcher"
        case .allApps: return "All Apps"
        case .sunrise: return "Sun & Daylight"
        case .calculator: return "Calculator"
        case .calendar: return "Calendar"
        case .notes: return "Quick Notes"
        case .tasks: return "Tasks"
        case .focus: return "Focus Timer"
        case .system: return "System Monitor"
        case .batteryHealth: return "Battery Health"
        case .networkSpeed: return "Network Telemetry"
        case .storageBreakdown: return "Storage Breakdown"
        case .processMonitor: return "Running Apps"
        case .media: return "Now Playing"
        case .audioVisualizer: return "Audio Spectrum"
        case .ambientSound: return "Ambient Sound"
        case .videoPlayer: return "Video Activity"
        case .recentlyPlayed: return "Media History"
        case .ai: return "MacPilot AI"
        case .stocks: return "Markets"
        case .cryptoWatch: return "Crypto Watchlist"
        case .currencyConverter: return "Currency Converter"
        case .clipboardHistory: return "Clipboard History"
        case .qrGenerator: return "QR Generator"
        case .unitConverter: return "Unit Converter"
        case .fileDropZone: return "File Drop Zone"
        case .wallpaper: return "Memories"
        case .dailyQuote: return "Daily Quote & Goals"
        }
    }

    var symbol: String {
        switch self {
        case .clock: return "clock.fill"
        case .analogClock: return "deskclock.fill"
        case .worldClock: return "globe.asia.australia.fill"
        case .countdown: return "hourglass"
        case .habits: return "flame.fill"
        case .yearProgress: return "calendar.circle.fill"
        case .stopwatch: return "stopwatch.fill"
        case .weather: return "cloud.sun.fill"
        case .airQuality: return "aqi.medium"
        case .launcher: return "square.grid.2x2.fill"
        case .allApps: return "square.grid.3x3.fill"
        case .sunrise: return "sunrise.fill"
        case .calculator: return "function"
        case .calendar: return "calendar"
        case .notes: return "note.text"
        case .tasks: return "checklist"
        case .focus: return "timer"
        case .system: return "waveform.path.ecg"
        case .batteryHealth: return "battery.100.bolt"
        case .networkSpeed: return "network"
        case .storageBreakdown: return "internaldrive.fill"
        case .processMonitor: return "cpu.fill"
        case .media: return "play.circle.fill"
        case .audioVisualizer: return "waveform"
        case .ambientSound: return "speaker.wave.2.fill"
        case .videoPlayer: return "tv.fill"
        case .recentlyPlayed: return "clock.arrow.circlepath"
        case .ai: return "sparkles"
        case .stocks: return "chart.line.uptrend.xyaxis"
        case .cryptoWatch: return "bitcoinsign.circle.fill"
        case .currencyConverter: return "dollarsign.arrow.circlepath"
        case .clipboardHistory: return "doc.on.clipboard.fill"
        case .qrGenerator: return "qrcode"
        case .unitConverter: return "ruler.fill"
        case .fileDropZone: return "tray.and.arrow.down.fill"
        case .wallpaper: return "photo.on.rectangle.angled"
        case .dailyQuote: return "quote.opening"
        }
    }

    var category: WidgetCategory {
        switch self {
        case .clock, .analogClock, .worldClock, .calendar, .notes, .tasks, .focus, .countdown, .habits, .yearProgress, .stopwatch:
            return .timeProductivity
        case .media, .audioVisualizer, .ambientSound, .videoPlayer, .recentlyPlayed:
            return .mediaEntertainment
        case .system, .batteryHealth, .networkSpeed, .storageBreakdown, .processMonitor:
            return .systemIntelligence
        case .stocks, .cryptoWatch, .currencyConverter:
            return .financeMarkets
        case .weather, .sunrise, .airQuality:
            return .weatherEnvironment
        case .launcher, .allApps, .calculator, .ai, .clipboardHistory, .qrGenerator, .unitConverter, .fileDropZone:
            return .desktopUtilities
        case .wallpaper, .dailyQuote:
            return .personalCreative
        }
    }

    var shortDescription: String {
        switch self {
        case .clock: return "Aurora digital chronometer with 60-second sweep bar, inline 12/24h toggles & solar status."
        case .analogClock: return "Multi-dial precision timepiece (Chronograph, Bauhaus, Orbital HUD) with sweep movement & date window."
        case .worldClock: return "Multi-city international time tracker with day/night indicators & local hour deltas."
        case .countdown: return "Customizable event countdowns with live day/hour/min/sec progress rings."
        case .habits: return "Persistent daily habit streaks with 7-day completion matrix and one-click checkoffs."
        case .yearProgress: return "Live percentage of year, month, week and day completed with remaining days."
        case .stopwatch: return "Lap-capable precision stopwatch paired with preset desktop countdown alarms."
        case .weather: return "Open-Meteo live conditions, hourly temperature curve, precipitation & 7-day range."
        case .airQuality: return "Open-Meteo US AQI, PM2.5, PM10, UV index and real astronomical Moon phase."
        case .launcher: return "Instant dock for pinned macOS applications and workspace launch."
        case .allApps: return "Searchable application library scanned live from macOS app bundles."
        case .sunrise: return "Real-time astronomical solar arc, horizon progress, azimuth & daylight span."
        case .calculator: return "Scientific and everyday math evaluator with keyboard entry and history."
        case .calendar: return "EventKit-backed agenda showing today's meetings and upcoming schedule."
        case .notes: return "SQLite-persisted scratchpad notes synced seamlessly with your Productivity hub."
        case .tasks: return "Actionable interactive task checklist with priority completion tracking."
        case .focus: return "Configurable Pomodoro work and break timer with live session totals."
        case .system: return "Mach kernel CPU load, memory pressure rings, disk space & uptime telemetry."
        case .batteryHealth: return "IOKit AppleSmartBattery charge level, cycle count, health % and wattage."
        case .networkSpeed: return "Real-time download/upload throughput graph and active primary IPv4 address."
        case .storageBreakdown: return "APFS volume free capacity and proportional breakdown of Documents, Downloads & Media."
        case .processMonitor: return "Hardware chip profile, macOS thermal state and top running apps by memory."
        case .media: return "Live Now Playing controller supporting Apple Music, Spotify & browser sessions."
        case .audioVisualizer: return "Reactive playback equalizer synced with CoreAudio clients and media controls."
        case .ambientSound: return "Real-time AVAudioEngine procedural soundscapes: Rain, Ocean, Deep Calm & Focus."
        case .videoPlayer: return "Live browser video monitor with thumbnail, speed controls (0.5x–2x) and mute."
        case .recentlyPlayed: return "SQLite-recorded playback history across Apple Music, Spotify and browsers."
        case .ai: return "Interactive MacPilot assistant with voice dictation and real desktop automation."
        case .stocks: return "Real Stooq & Yahoo market quotes, daily deltas and financial news headlines."
        case .cryptoWatch: return "Live Bitcoin, Ethereum, Solana & XRP market prices with trend sparklines."
        case .currencyConverter: return "Live European Central Bank exchange rates with instant conversion calculator."
        case .clipboardHistory: return "Local NSPasteboard history with privacy pause control and one-click re-copy."
        case .qrGenerator: return "Offline CoreImage QR code generator with instant PNG copy and save."
        case .unitConverter: return "Precision converter for length, weight, temperature, digital storage, speed & time."
        case .fileDropZone: return "Drag-and-drop desktop staging shelf with one-click Finder reveal and file open."
        case .wallpaper: return "Cinematic portrait photo frame with Ken Burns transitions and drag-and-drop."
        case .dailyQuote: return "Rotating design & engineering inspiration paired with persistent daily goals."
        }
    }

    var tags: [String] {
        switch self {
        case .clock: return ["time", "analog", "digital", "timezone", "date"]
        case .analogClock: return ["analog", "watch", "chronograph", "orbital", "dial", "time"]
        case .worldClock: return ["cities", "utc", "timezone", "travel"]
        case .countdown: return ["exam", "launch", "deadline", "days", "timer"]
        case .habits: return ["streaks", "daily", "goals", "routine"]
        case .yearProgress: return ["year", "progress", "calendar", "percent"]
        case .stopwatch: return ["stopwatch", "laps", "timer", "alarm"]
        case .weather: return ["forecast", "temperature", "hourly", "rain", "open-meteo"]
        case .airQuality: return ["aqi", "pm2.5", "uv", "moon", "pollution"]
        case .launcher: return ["apps", "shortcuts", "pinned", "dock"]
        case .allApps: return ["apps", "spotlight", "library", "search"]
        case .sunrise: return ["solar", "daylight", "sunset", "sun", "astronomy"]
        case .calculator: return ["math", "scientific", "calc", "utility"]
        case .calendar: return ["events", "meetings", "schedule", "agenda"]
        case .notes: return ["memo", "scratchpad", "writing", "notes"]
        case .tasks: return ["todo", "checklist", "productivity", "reminders"]
        case .focus: return ["pomodoro", "timer", "deep work", "session"]
        case .system: return ["cpu", "ram", "memory", "disk", "activity monitor"]
        case .batteryHealth: return ["battery", "cycles", "health", "power", "watts"]
        case .networkSpeed: return ["network", "wifi", "bandwidth", "ip", "download"]
        case .storageBreakdown: return ["disk", "storage", "folders", "apfs", "gb"]
        case .processMonitor: return ["processes", "apps", "thermal", "chip", "hardware"]
        case .media: return ["music", "spotify", "apple music", "youtube", "audio"]
        case .audioVisualizer: return ["spectrum", "equalizer", "visualizer", "audio"]
        case .ambientSound: return ["white noise", "rain", "ocean", "focus sound"]
        case .videoPlayer: return ["youtube", "netflix", "video", "speed"]
        case .recentlyPlayed: return ["history", "songs", "recent", "media"]
        case .ai: return ["assistant", "voice", "commands", "copilot", "llm"]
        case .stocks: return ["finance", "watchlist", "ticker", "news", "equities"]
        case .cryptoWatch: return ["crypto", "btc", "eth", "sol", "bitcoin"]
        case .currencyConverter: return ["fx", "currency", "usd", "inr", "eur"]
        case .clipboardHistory: return ["clipboard", "paste", "snippets", "copy"]
        case .qrGenerator: return ["qr", "barcode", "share", "url"]
        case .unitConverter: return ["convert", "units", "metric", "imperial"]
        case .fileDropZone: return ["drop", "files", "shelf", "downloads"]
        case .wallpaper: return ["photos", "slideshow", "frame", "memories", "pictures"]
        case .dailyQuote: return ["quotes", "inspiration", "goals", "focus"]
        }
    }

    var supportedSizes: [WidgetSizePreset] {
        switch self {
        case .calculator: return [.medium, .large]
        case .wallpaper: return [.small, .medium, .large]
        default: return WidgetSizePreset.allCases
        }
    }

    var badgeText: String? {
        switch self {
        case .system, .media, .weather, .stocks, .networkSpeed, .batteryHealth, .cryptoWatch, .airQuality, .videoPlayer:
            return "LIVE DATA"
        case .ai: return "AI AGENT"
        case .ambientSound: return "SYNTH"
        case .analogClock: return "CHRONO"
        case .wallpaper: return "FRAME"
        default: return nil
        }
    }

    var defaultSize: CGSize {
        switch self {
        case .clock: return CGSize(width: 350, height: 235)
        case .analogClock: return CGSize(width: 300, height: 325)
        case .worldClock: return CGSize(width: 360, height: 340)
        case .countdown: return CGSize(width: 360, height: 320)
        case .habits: return CGSize(width: 360, height: 340)
        case .yearProgress: return CGSize(width: 350, height: 270)
        case .stopwatch: return CGSize(width: 330, height: 330)
        case .weather: return CGSize(width: 390, height: 440)
        case .airQuality: return CGSize(width: 360, height: 290)
        case .launcher: return CGSize(width: 380, height: 320)
        case .allApps: return CGSize(width: 480, height: 420)
        case .sunrise: return CGSize(width: 360, height: 300)
        case .calculator: return CGSize(width: 330, height: 500)
        case .calendar: return CGSize(width: 390, height: 410)
        case .notes: return CGSize(width: 400, height: 360)
        case .tasks: return CGSize(width: 390, height: 380)
        case .focus: return CGSize(width: 340, height: 360)
        case .system: return CGSize(width: 400, height: 360)
        case .batteryHealth: return CGSize(width: 360, height: 250)
        case .networkSpeed: return CGSize(width: 370, height: 290)
        case .storageBreakdown: return CGSize(width: 370, height: 310)
        case .processMonitor: return CGSize(width: 390, height: 360)
        case .media: return CGSize(width: 420, height: 330)
        case .audioVisualizer: return CGSize(width: 380, height: 260)
        case .ambientSound: return CGSize(width: 370, height: 290)
        case .videoPlayer: return CGSize(width: 400, height: 290)
        case .recentlyPlayed: return CGSize(width: 370, height: 320)
        case .ai: return CGSize(width: 470, height: 560)
        case .stocks: return CGSize(width: 440, height: 400)
        case .cryptoWatch: return CGSize(width: 370, height: 320)
        case .currencyConverter: return CGSize(width: 370, height: 260)
        case .clipboardHistory: return CGSize(width: 360, height: 340)
        case .qrGenerator: return CGSize(width: 320, height: 330)
        case .unitConverter: return CGSize(width: 360, height: 250)
        case .fileDropZone: return CGSize(width: 360, height: 310)
        case .wallpaper: return CGSize(width: 300, height: 450)
        case .dailyQuote: return CGSize(width: 370, height: 330)
        }
    }

    var minimumSize: CGSize {
        switch self {
        case .calculator: return CGSize(width: 300, height: 420)
        case .weather: return CGSize(width: 320, height: 300)
        case .sunrise: return CGSize(width: 280, height: 210)
        case .system, .media, .allApps: return CGSize(width: 330, height: 270)
        case .wallpaper: return CGSize(width: 216, height: 324)
        case .analogClock: return CGSize(width: 230, height: 250)
        default: return CGSize(width: 260, height: 210)
        }
    }
}

// MARK: - Instance & Layout Persistence Models

struct WidgetInstance: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var kind: WidgetKind
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var isEnabled: Bool
    var customName: String?
    var accentHex: String?
    var sizePreset: WidgetSizePreset?
    var opacity: Double?
    var backgroundStyle: WidgetBackgroundStyle?
    var borderOpacity: Double?
    var shadowIntensity: Double?
    var isLocked: Bool?
    var isPinnedOnTop: Bool?
    var groupName: String?
    var configPayload: [String: String]?

    init(
        id: UUID,
        kind: WidgetKind,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        isEnabled: Bool,
        customName: String? = nil,
        accentHex: String? = nil,
        sizePreset: WidgetSizePreset? = nil,
        opacity: Double? = nil,
        backgroundStyle: WidgetBackgroundStyle? = nil,
        borderOpacity: Double? = nil,
        shadowIntensity: Double? = nil,
        isLocked: Bool? = nil,
        isPinnedOnTop: Bool? = nil,
        groupName: String? = nil,
        configPayload: [String: String]? = nil
    ) {
        self.id = id
        self.kind = kind
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.isEnabled = isEnabled
        self.customName = customName
        self.accentHex = accentHex
        self.sizePreset = sizePreset
        self.opacity = opacity
        self.backgroundStyle = backgroundStyle
        self.borderOpacity = borderOpacity
        self.shadowIntensity = shadowIntensity
        self.isLocked = isLocked
        self.isPinnedOnTop = isPinnedOnTop
        self.groupName = groupName
        self.configPayload = configPayload
    }

    var frame: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set { x = newValue.origin.x; y = newValue.origin.y; width = newValue.size.width; height = newValue.size.height }
    }

    var displayName: String {
        if let customName, !customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return customName
        }
        return kind.title
    }

    var resolvedSizePreset: WidgetSizePreset { sizePreset ?? .medium }
    var resolvedOpacity: Double { min(1.0, max(0.25, opacity ?? 1.0)) }
    var resolvedBackgroundStyle: WidgetBackgroundStyle { backgroundStyle ?? .auroraGlass }
    var resolvedBorderOpacity: Double { min(2.0, max(0.0, borderOpacity ?? 1.0)) }
    var resolvedShadowIntensity: Double { min(1.5, max(0.0, shadowIntensity ?? 1.0)) }
    var resolvedLocked: Bool { isLocked ?? false }
    var resolvedPinnedOnTop: Bool { isPinnedOnTop ?? false }
    var resolvedGroupName: String? {
        guard let groupName else { return nil }
        let trimmed = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
    var resolvedConfig: [String: String] { configPayload ?? [:] }
}

struct SavedWidgetLayout: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var instances: [WidgetInstance]
    var savedAt: Date
    var presetKind: DesktopLayoutPresetKind?
    var themeKind: AuroraThemeKind?

    init(
        id: UUID = UUID(),
        name: String,
        instances: [WidgetInstance],
        savedAt: Date = Date(),
        presetKind: DesktopLayoutPresetKind? = nil,
        themeKind: AuroraThemeKind? = nil
    ) {
        self.id = id
        self.name = name
        self.instances = instances
        self.savedAt = savedAt
        self.presetKind = presetKind
        self.themeKind = themeKind
    }
}

struct WidgetLayoutDocument: Codable {
    var instances: [WidgetInstance]
    var layouts: [SavedWidgetLayout]
    var mode: WidgetPlacementMode
    var lastVisible: Bool
    var wallpaperSeeded: Bool? = nil
    var favoriteKinds: [WidgetKind]? = nil
    var recentKinds: [WidgetKind]? = nil
    var activePresetKind: DesktopLayoutPresetKind? = nil
}
