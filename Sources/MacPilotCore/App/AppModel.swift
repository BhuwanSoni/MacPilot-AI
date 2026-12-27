import AppKit
import Combine
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case ai = "MacPilot AI"
    case productivity = "Productivity"
    case media = "Media"
    case markets = "Markets"
    case widgets = "Widgets"
    case settings = "Settings"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .dashboard: return "rectangle.3.group.fill"
        case .ai: return "sparkles"
        case .productivity: return "checklist"
        case .media: return "play.rectangle.fill"
        case .markets: return "chart.line.uptrend.xyaxis"
        case .widgets: return "square.grid.2x2.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let database: SQLiteDatabase?
    let settings: SettingsStore
    let notifications: NotificationService
    let weather: WeatherService
    let location: LocationService
    let stocks: StocksService
    let calendar: CalendarService
    let productivity: ProductivityStore
    let focus: FocusTimer
    let launcher: LauncherStore
    let system: SystemMonitor
    let media: MediaService
    let videoActivity: VideoActivityManager
    let agent: LocalAgentService
    let chat: AIChatStore
    let speech: SpeechRecognizer
    let calculator: CalculatorEngine
    let widgetEngine: WidgetEngine
    let islandVolume: SystemVolumeController
    let islandEvents: IslandEventCenter
    let bluetooth: BluetoothMonitor
    let islandEnvironment: IslandLiveEnvironment
    let communication: CommunicationManager
    let auroraTheme: AuroraThemeManager
    let desktopWidgets: DesktopWidgetsStore
    let smartDesktop: SmartDesktopService
    let aiCommandRouter: AIWidgetCommandRouter
    let dynamicIsland: DynamicIslandController
    let wallpaper: WallpaperStore

    @Published var selectedSection: AppSection = .dashboard
    @Published var globalMessage: String?
    @Published private(set) var locationWeatherError: String?

    private var startupTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init() {
        let database = SQLiteDatabase.openDefault()
        self.database = database
        let settings = SettingsStore()
        self.settings = settings
        notifications = NotificationService()
        weather = WeatherService()
        location = LocationService()
        stocks = StocksService()
        calendar = CalendarService()
        productivity = ProductivityStore(database: database)
        focus = FocusTimer(database: database, notifications: notifications)
        launcher = LauncherStore()
        system = SystemMonitor()
        media = MediaService(database: database, settingsStore: settings)
        videoActivity = VideoActivityManager(media: media)
        agent = LocalAgentService(database: database, settingsStore: settings)
        chat = AIChatStore(database: database, settingsStore: settings, agentService: agent)
        speech = SpeechRecognizer()
        calculator = CalculatorEngine()
        widgetEngine = WidgetEngine()
        let islandVolume = SystemVolumeController()
        self.islandVolume = islandVolume
        let islandEvents = IslandEventCenter()
        self.islandEvents = islandEvents
        let bluetooth = BluetoothMonitor()
        self.bluetooth = bluetooth
        let islandEnvironment = IslandLiveEnvironment()
        self.islandEnvironment = islandEnvironment
        let communication = CommunicationManager(environment: islandEnvironment)
        self.communication = communication
        communication.isMediaCurrentlyPlayingProvider = { [weak videoActivity] in
            videoActivity?.effectivePlayback?.isPlaying == true
        }
        agent.onBrowserMediaSessions = { [weak videoActivity] sessions in
            videoActivity?.ingestBrowserExtensionSessions(sessions)
        }
        videoActivity.onQueueBrowserCommand = { [weak agent] command in
            agent?.queueBrowserMediaCommand(command)
        }
        self.auroraTheme = AuroraThemeManager(settingsStore: settings)
        let desktopWidgets = DesktopWidgetsStore()
        self.desktopWidgets = desktopWidgets
        self.aiCommandRouter = AIWidgetCommandRouter()
        self.smartDesktop = SmartDesktopService(
            settingsStore: settings,
            widgetEngine: widgetEngine,
            auroraTheme: auroraTheme,
            media: media,
            system: system,
            focus: focus
        )
        self.wallpaper = WallpaperStore(autoStart: false)
        dynamicIsland = DynamicIslandController(
            media: media,
            videoActivity: videoActivity,
            communication: communication,
            volume: islandVolume,
            events: islandEvents,
            bluetooth: bluetooth,
            environment: islandEnvironment,
            weather: weather,
            calendar: calendar,
            system: system,
            focus: focus,
            chat: chat,
            agent: agent,
            settingsStore: settings
        )
        widgetEngine.setMode(settings.settings.widgetPlacementMode)
        widgetEngine.applySnapAndMagneticSettings(
            snapToGrid: settings.settings.isWidgetSnapToGridEnabled,
            gridSize: settings.settings.activeWidgetGridSize,
            magneticAlignment: settings.settings.isWidgetMagneticAlignmentEnabled
        )
        widgetEngine.contentFactory = { [weak self] instance in
            guard let self else {
                return NSHostingController(rootView: Text("MacPilot unavailable"))
            }
            return NSHostingController(
                rootView: WidgetPanelView(instanceID: instance.id)
                    .macPilotEnvironment(self)
            )
        }
        widgetEngine.$instances
            .map { instances in instances.contains { $0.kind == .clipboardHistory } }
            .removeDuplicates()
            .sink { [weak self] isPresent in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if isPresent {
                        self.desktopWidgets.startClipboardMonitoring()
                    } else {
                        self.desktopWidgets.stopClipboardMonitoring()
                    }
                }
            }
            .store(in: &cancellables)
        dynamicIsland.onOpenMedia = { [weak self] in self?.selectedSection = .media }
        dynamicIsland.onOpenSettings = { [weak self] in self?.selectedSection = .settings }
        dynamicIsland.onOpenAI = { [weak self] in self?.selectedSection = .ai }
        dynamicIsland.onOpenWeather = { [weak self] in self?.selectedSection = .dashboard }
        dynamicIsland.onOpenProductivity = { [weak self] in self?.selectedSection = .productivity }
        dynamicIsland.onToggleWidgets = { [weak self] in self?.toggleWidgets() }
        notifications.onDeliverSoon = { [weak islandEvents] title, body in
            islandEvents?.post(title: title, message: body, symbol: "bell.badge.fill", tintHex: "#F59E0B")
        }
        chat.onAssistantActivity = { [weak islandEvents] title, message in
            islandEvents?.post(title: title, message: message, symbol: "sparkles", tintHex: "#8B5CF6")
        }
        startupTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            await self?.startupRefresh()
        }
        AppLog.shared.info("MacPilot Desktop started")
    }

    var accentColor: Color { Color(hex: settings.settings.accentHex) }

    func startupRefresh() async {
        startDesktopServices()
        if settings.settings.launchWidgetsAtStartup {
            widgetEngine.showAll()
        }
        if settings.settings.isMediaDetectionEnabled {
            media.enable()
        }
        await refreshWeatherIfNeeded()
        await refreshStocksIfNeeded()
        if calendar.hasAccess { await calendar.refresh(daysAhead: settings.settings.calendarDaysToShow) }
    }

    func startDesktopServices() {
        dynamicIsland.start()
        communication.start()
        wallpaper.start()
    }

    func stopDesktopServices() {
        communication.stop()
        dynamicIsland.stop()
        wallpaper.stop()
    }

    func refreshWeatherIfNeeded() async {
        let interval = TimeInterval(max(5, settings.settings.weatherRefreshMinutes) * 60)
        if let snapshot = weather.snapshot,
           Date().timeIntervalSince(snapshot.fetchedAt) < interval,
           !weather.usingCachedData { return }
        await refreshWeather()
    }

    func refreshWeather() async {
        await weather.refresh(
            locationName: settings.settings.weatherLocationName,
            latitude: settings.settings.weatherLatitude,
            longitude: settings.settings.weatherLongitude
        )
    }

    func refreshStocksIfNeeded() async {
        let interval = TimeInterval(max(1, settings.settings.stockRefreshMinutes) * 60)
        if let last = stocks.lastUpdated, Date().timeIntervalSince(last) < interval, !stocks.usingCachedData { return }
        await stocks.refresh(symbols: settings.settings.stockSymbols)
    }

    func useCurrentLocationForWeather() async {
        locationWeatherError = nil
        location.requestCurrentLocation()
        for _ in 0..<30 {
            if let coordinate = location.coordinate {
                settings.settings.weatherLatitude = coordinate.latitude
                settings.settings.weatherLongitude = coordinate.longitude
                settings.settings.weatherLocationName = location.locationName ?? "Current Location"
                settings.settings.weatherUseCurrentLocation = true
                await refreshWeather()
                return
            }
            if let message = location.errorMessage {
                locationWeatherError = message
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        locationWeatherError = "Location lookup timed out. Choose a city manually or try again."
    }

    func setWidgetMode(_ mode: WidgetPlacementMode) {
        settings.settings.widgetPlacementMode = mode
        widgetEngine.setMode(mode)
    }

    @discardableResult
    func executeNaturalCommand(_ text: String) async -> AIWidgetCommandResult? {
        await aiCommandRouter.executeIfLocalCommand(
            text,
            widgetEngine: widgetEngine,
            auroraTheme: auroraTheme,
            desktopWidgets: desktopWidgets,
            focus: focus,
            settingsStore: settings,
            weather: weather,
            launcher: launcher,
            smartDesktop: smartDesktop
        )
    }

    func showWidgets() { widgetEngine.showAll() }
    func hideWidgets() { widgetEngine.hideAll() }
    func toggleWidgets() { widgetEngine.toggleVisibility() }

    func requestNotificationPermission() async {
        let granted = await notifications.requestAuthorization()
        globalMessage = granted ? "Notifications enabled." : "Notification permission was not granted."
    }

    func clearCachedData() {
        settings.clearCachedData()
        media.clearHistory()
        globalMessage = "Weather, market cache, and media history cleared."
    }

    func resetLocalContent() {
        do {
            try database?.executeScript("""
            BEGIN IMMEDIATE;
            DELETE FROM agent_activity;
            DELETE FROM messages;
            DELETE FROM conversations;
            DELETE FROM notes;
            DELETE FROM tasks;
            DELETE FROM focus_sessions;
            DELETE FROM media_history;
            COMMIT;
            """)
            agent.clearActivities()
            productivity.reload()
            chat.newConversation()
            media.clearHistory()
            wallpaper.removeAll()
            globalMessage = "Local chats, notes, tasks, focus history, agent activity, and media history were cleared."
        } catch {
            try? database?.execute("ROLLBACK;")
            globalMessage = error.localizedDescription
        }
    }

    func openAISettings() {
        selectedSection = .settings
    }
}

extension View {
    func macPilotEnvironment(_ model: AppModel) -> some View {
        self
            .environmentObject(model)
            .environmentObject(model.settings)
            .environmentObject(model.weather)
            .environmentObject(model.location)
            .environmentObject(model.stocks)
            .environmentObject(model.calendar)
            .environmentObject(model.productivity)
            .environmentObject(model.focus)
            .environmentObject(model.launcher)
            .environmentObject(model.system)
            .environmentObject(model.media)
            .environmentObject(model.videoActivity)
            .environmentObject(model.agent)
            .environmentObject(model.chat)
            .environmentObject(model.speech)
            .environmentObject(model.calculator)
            .environmentObject(model.widgetEngine)
            .environmentObject(model.wallpaper)
            .environmentObject(model.bluetooth)
            .environmentObject(model.islandEnvironment)
            .environmentObject(model.communication)
            .environmentObject(model.notifications)
            .environmentObject(model.auroraTheme)
            .environmentObject(model.desktopWidgets)
            .environmentObject(model.smartDesktop)
            .environment(\.auroraPalette, model.auroraTheme.currentPalette)
    }
}
