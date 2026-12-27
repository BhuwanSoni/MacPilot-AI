import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var chat: AIChatStore
    @EnvironmentObject private var notifications: NotificationService
    @EnvironmentObject private var calendar: CalendarService
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var weather: WeatherService
    @EnvironmentObject private var stocks: StocksService
    @EnvironmentObject private var media: MediaService
    @EnvironmentObject private var agent: LocalAgentService
    @EnvironmentObject private var wallpaper: WallpaperStore
    @EnvironmentObject private var auroraTheme: AuroraThemeManager
    @EnvironmentObject private var widgetEngine: WidgetEngine

    private var _apiKeyDraft = State(initialValue: "")
    private var apiKeyDraft: String {
        get { _apiKeyDraft.wrappedValue }
        nonmutating set { _apiKeyDraft.wrappedValue = newValue }
    }
    private var apiKeyDraftBinding: Binding<String> { _apiKeyDraft.projectedValue }
    private var _revealAPIKey = State(initialValue: false)
    private var revealAPIKey: Bool {
        get { _revealAPIKey.wrappedValue }
        nonmutating set { _revealAPIKey.wrappedValue = newValue }
    }
    private var _confirmReset = State(initialValue: false)
    private var confirmReset: Bool {
        get { _confirmReset.wrappedValue }
        nonmutating set { _confirmReset.wrappedValue = newValue }
    }
    private var confirmResetBinding: Binding<Bool> { _confirmReset.projectedValue }
    private var _searchKeyDraft = State(initialValue: "")
    private var searchKeyDraft: String {
        get { _searchKeyDraft.wrappedValue }
        nonmutating set { _searchKeyDraft.wrappedValue = newValue }
    }
    private var searchKeyDraftBinding: Binding<String> { _searchKeyDraft.projectedValue }
    private var _revealSearchKey = State(initialValue: false)
    private var revealSearchKey: Bool {
        get { _revealSearchKey.wrappedValue }
        nonmutating set { _revealSearchKey.wrappedValue = newValue }
    }
    private var _agentPortDraft = State(initialValue: "")
    private var agentPortDraft: String {
        get { _agentPortDraft.wrappedValue }
        nonmutating set { _agentPortDraft.wrappedValue = newValue }
    }
    private var agentPortDraftBinding: Binding<String> { _agentPortDraft.projectedValue }
    private var _agentNotice = State(initialValue: "")
    private var agentNotice: String {
        get { _agentNotice.wrappedValue }
        nonmutating set { _agentNotice.wrappedValue = newValue }
    }
    private var _memoriesModal = State<SettingsMemoriesModal?>(initialValue: nil)
    private var memoriesModal: SettingsMemoriesModal? {
        get { _memoriesModal.wrappedValue }
        nonmutating set { _memoriesModal.wrappedValue = newValue }
    }
    private var memoriesModalBinding: Binding<SettingsMemoriesModal?> { _memoriesModal.projectedValue }

    private let accents = ["#5E8BFF", "#7C5CFC", "#0EA5E9", "#10B981", "#F59E0B", "#F43F5E", "#E879F9"]
    private let weatherPresets: [(String, Double, Double)] = [
        ("Cupertino, CA", 37.3230, -122.0322),
        ("San Francisco, CA", 37.7749, -122.4194),
        ("New York, NY", 40.7128, -74.0060),
        ("London, UK", 51.5072, -0.1276),
        ("Kolkata, India", 22.5726, 88.3639),
        ("Tokyo, Japan", 35.6762, 139.6503),
        ("Sydney, Australia", -33.8688, 151.2093)
    ]
    private let commonTimeZones = ["America/Los_Angeles", "America/New_York", "Europe/London", "Europe/Berlin", "Asia/Kolkata", "Asia/Tokyo", "Australia/Sydney", "UTC"]
    private var aiProviderBinding: Binding<AIProviderKind> {
        Binding(
            get: { settingsStore.settings.activeAIProvider },
            set: { provider in
                settingsStore.settings.aiProvider = provider
                settingsStore.settings.aiBaseURL = provider.defaultBaseURL
                settingsStore.settings.aiModel = provider.defaultModel
                apiKeyDraft = ""
                chat.refreshAPIKeyState()
            }
        )
    }
    private var searchProviderBinding: Binding<WebSearchProviderKind> {
        Binding(
            get: { settingsStore.settings.activeAgentSearchProvider },
            set: { provider in
                settingsStore.settings.agentSearchProvider = provider
                searchKeyDraft = ""
                revealSearchKey = false
                agentNotice = ""
            }
        )
    }
    private var memoriesIntervalBinding: Binding<WallpaperIntervalPreset> {
        Binding(
            get: { wallpaper.intervalPreset },
            set: { preset in
                if preset == .custom {
                    if wallpaper.intervalPreset != .custom { wallpaper.intervalSeconds = 180 }
                } else {
                    wallpaper.intervalSeconds = TimeInterval(preset.rawValue)
                }
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom) {
                    SectionHeading(title: "Settings", subtitle: "Tune MacPilot to your Mac, accounts, and environment.")
                    Spacer()
                    Button("Reset Appearance") {
                        settingsStore.settings = AppSettings()
                    }
                    .buttonStyle(PillButtonStyle())
                }
                appearanceSection
                clockSection
                widgetSection
                islandSection
                memoriesSection
                weatherSection
                focusSection
                aiSection
                agentSection
                stockSection
                mediaSection
                permissionsSection
                dataSection
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(.horizontal, 26)
            .padding(.top, 34)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .sheet(item: memoriesModalBinding) { modal in
            Group {
                switch modal {
                case .library:
                    WallpaperLibraryView()
                case .settings:
                    WallpaperSettingsView()
                }
            }
            .environmentObject(wallpaper)
            .environmentObject(appModel)
        }
        .confirmationDialog("Delete local MacPilot content?", isPresented: confirmResetBinding, titleVisibility: .visible) {
            Button("Delete Chats, Notes & History", role: .destructive) { appModel.resetLocalContent() }
        } message: {
            Text("This removes local AI conversations, notes, tasks, focus history, agent activity, and media history. Your API key remains in MacPilot's local owner-only credential store until you delete it.")
        }
        .onChange(of: chat.hasAPIKey) { _, hasKey in
            if hasKey { apiKeyDraft = "" }
        }
        .onChange(of: settingsStore.settings.activeAIProvider) { _, _ in
            chat.refreshAPIKeyState()
        }
        .onAppear {
            agentPortDraft = String(settingsStore.settings.activeAgentServerPort)
            agent.refreshPermissions()
        }
    }

    private var appearanceSection: some View {
        SettingsCard(title: "Appearance & MacPilot Aurora", symbol: "paintbrush.fill") {
            SettingsLine("Aurora Theme", subtitle: "Coordinates surface depth, ambient lighting, borders and charts.") {
                HStack(spacing: 8) {
                    Picker("Aurora Theme", selection: Binding(
                        get: { settingsStore.settings.activeAuroraThemeKind },
                        set: { auroraTheme.selectTheme($0) }
                    )) {
                        ForEach(AuroraThemeKind.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 170)

                    Button("Theme Studio") { appModel.selectedSection = .widgets }
                        .buttonStyle(PillButtonStyle())
                }
            }
            SettingsLine("Auto adapt light & dark") {
                Toggle("Auto adapt", isOn: Binding(
                    get: { settingsStore.settings.isAuroraAutoAdaptAppearance },
                    set: { auroraTheme.setAutoAdapt($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
            SettingsLine("Ambient lighting orbs") {
                Toggle("Ambient glow", isOn: Binding(
                    get: { settingsStore.settings.isAuroraAmbientLightingEnabled },
                    set: { settingsStore.settings.isAuroraAmbientLightingEnabled = $0 }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
            SettingsLine("Window Mode") {
                Picker("Theme", selection: $settingsStore.settings.appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
            }
            SettingsLine("Accent color") {
                HStack(spacing: 8) {
                    ForEach(accents, id: \.self) { value in
                        Button { settingsStore.settings.accentHex = value } label: {
                            Circle().fill(Color(hex: value)).frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(.white.opacity(settingsStore.settings.accentHex == value ? 0.9 : 0), lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            SettingsLine("Glass opacity", subtitle: "Visual richness only; content remains readable.") {
                Slider(value: $settingsStore.settings.glassOpacity, in: 0.2...1.0).frame(width: 230)
            }
            SettingsLine("Panel blur") {
                Slider(value: $settingsStore.settings.panelBlur, in: 0...1).frame(width: 230)
            }
            SettingsLine("Animations") {
                Toggle("Enable motion", isOn: $settingsStore.settings.animationsEnabled).toggleStyle(.switch)
            }
        }
    }

    private var clockSection: some View {
        SettingsCard(title: "Clock & Date", symbol: "clock.fill") {
            SettingsLine("Style") {
                Picker("Style", selection: $settingsStore.settings.clockStyle) {
                    ForEach(ClockStyle.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 240)
            }
            SettingsLine("24-hour time") { Toggle("24-hour", isOn: $settingsStore.settings.clockUse24Hour).labelsHidden().toggleStyle(.switch) }
            SettingsLine("Show seconds") { Toggle("Seconds", isOn: $settingsStore.settings.clockShowSeconds).labelsHidden().toggleStyle(.switch) }
            SettingsLine("Show date") { Toggle("Date", isOn: $settingsStore.settings.clockShowDate).labelsHidden().toggleStyle(.switch) }
            SettingsLine("Time zone") {
                VStack(alignment: .trailing, spacing: 5) {
                    Picker("Time zone", selection: $settingsStore.settings.clockTimeZone) {
                        ForEach(commonTimeZones, id: \.self) { Text($0).tag($0) }
                        if !commonTimeZones.contains(settingsStore.settings.clockTimeZone) {
                            Text(settingsStore.settings.clockTimeZone).tag(settingsStore.settings.clockTimeZone)
                        }
                    }
                    .labelsHidden().frame(width: 240)
                    TextField("IANA identifier", text: $settingsStore.settings.clockTimeZone)
                        .textFieldStyle(.roundedBorder).font(.system(size: 10, design: .monospaced)).frame(width: 240)
                }
            }
        }
    }

    private var widgetSection: some View {
        SettingsCard(title: "Widget Layer & Alignment", symbol: "rectangle.3.group.fill") {
            SettingsLine("Placement", subtitle: "Desktop panels sit behind app windows. Floating panels stay on top across Spaces.") {
                Picker("Placement", selection: Binding(
                    get: { settingsStore.settings.widgetPlacementMode },
                    set: { appModel.setWidgetMode($0) }
                )) {
                    ForEach(WidgetPlacementMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 240)
            }
            SettingsLine("Snap to grid", subtitle: "Align widget positions automatically to clean \(Int(settingsStore.settings.activeWidgetGridSize))pt coordinates.") {
                Toggle("Snap to grid", isOn: Binding(
                    get: { settingsStore.settings.isWidgetSnapToGridEnabled },
                    set: {
                        settingsStore.settings.isWidgetSnapToGridEnabled = $0
                        widgetEngine.applySnapAndMagneticSettings(
                            snapToGrid: $0,
                            gridSize: settingsStore.settings.activeWidgetGridSize,
                            magneticAlignment: settingsStore.settings.isWidgetMagneticAlignmentEnabled
                        )
                    }
                )).labelsHidden().toggleStyle(.switch)
            }
            SettingsLine("Magnetic edge alignment", subtitle: "Dock widget edges smoothly alongside neighboring panels.") {
                Toggle("Magnetic align", isOn: Binding(
                    get: { settingsStore.settings.isWidgetMagneticAlignmentEnabled },
                    set: {
                        settingsStore.settings.isWidgetMagneticAlignmentEnabled = $0
                        widgetEngine.applySnapAndMagneticSettings(
                            snapToGrid: settingsStore.settings.isWidgetSnapToGridEnabled,
                            gridSize: settingsStore.settings.activeWidgetGridSize,
                            magneticAlignment: $0
                        )
                    }
                )).labelsHidden().toggleStyle(.switch)
            }
            SettingsLine("Desktop widget opacity") {
                Slider(value: Binding(
                    get: { settingsStore.settings.activeWidgetGlobalOpacity },
                    set: { settingsStore.settings.activeWidgetGlobalOpacity = $0 }
                ), in: 0.35...1.0).frame(width: 230)
            }
            SettingsLine("Launch with panel layer visible") {
                Toggle("Launch visible", isOn: $settingsStore.settings.launchWidgetsAtStartup).labelsHidden().toggleStyle(.switch)
            }
            HStack {
                Text("The Widget Marketplace manages all 37 widgets, custom layouts, presets, and Smart Desktop rules.")
                    .font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary)
                Spacer()
                Button("Open Widget Manager") { appModel.selectedSection = .widgets }
                    .buttonStyle(PillButtonStyle())
            }
        }
    }

    private var islandSection: some View {
        SettingsCard(title: "Dynamic Island 2.0", symbol: "capsule.fill") {
            SettingsLine("Show Dynamic Island", subtitle: "Four-level notch interface: Micro, Hover Expanded, Command Centre, and Immersive HUD.") {
                Toggle("Show Dynamic Island", isOn: $settingsStore.settings.isDynamicIslandEnabled)
                    .labelsHidden().toggleStyle(.switch)
            }
            SettingsLine("Compact island size", subtitle: "Controls the horizontal width of the Micro Island wings.") {
                Picker("Compact island size", selection: $settingsStore.settings.activeDynamicIslandCompactSize) {
                    ForEach(IslandCompactSizePreset.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 240)
            }
            SettingsLine("Expansion behaviour", subtitle: "Choose whether hovering expands to Level 2 and clicking opens Command Centre.") {
                Picker("Expansion behaviour", selection: $settingsStore.settings.activeDynamicIslandExpansionBehavior) {
                    ForEach(IslandExpansionBehavior.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().frame(width: 260)
            }
            SettingsLine("Animation intensity", subtitle: "Tune spring physics and staggered card entrance timing.") {
                Picker("Animation intensity", selection: $settingsStore.settings.activeDynamicIslandAnimationIntensity) {
                    ForEach(IslandAnimationIntensity.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 240)
            }
            SettingsLine("Auto-collapse delay", subtitle: String(format: "%.1f seconds after cursor leaves Expanded Island.", settingsStore.settings.activeDynamicIslandAutoCollapseDelay)) {
                Slider(value: $settingsStore.settings.activeDynamicIslandAutoCollapseDelay, in: 0.3...3.5, step: 0.1)
                    .frame(width: 190)
            }
            SettingsLine("Cursor sensitivity", subtitle: String(format: "%.1fx activation zone around the notch.", settingsStore.settings.activeDynamicIslandCursorSensitivity)) {
                Slider(value: $settingsStore.settings.activeDynamicIslandCursorSensitivity, in: 0.5...2.0, step: 0.1)
                    .frame(width: 190)
            }
            SettingsLine("Immersive mode (Level 4)", subtitle: "Allow deliberate expansion into the wide floating control surface.") {
                Toggle("Immersive mode", isOn: $settingsStore.settings.isDynamicIslandImmersiveEnabled)
                    .labelsHidden().toggleStyle(.switch)
            }
            SettingsLine("Volume HUD", subtitle: "Pulse a compact system-output level indicator when volume changes.") {
                Toggle("Volume HUD", isOn: $settingsStore.settings.isDynamicIslandShowVolumeHUD)
                    .labelsHidden().toggleStyle(.switch)
            }
            SettingsLine("Hide while idle", subtitle: "Show the Micro Island only for media, downloads, timers, Bluetooth events, or hover.") {
                Toggle("Hide while idle", isOn: $settingsStore.settings.isDynamicIslandHideWhenIdle)
                    .labelsHidden().toggleStyle(.switch)
            }
            SettingsLine("Notch-aware anchoring", subtitle: "Wrap seamlessly around the physical camera housing when present.") {
                Toggle("Notch-aware anchoring", isOn: $settingsStore.settings.isDynamicIslandTuckUnderCamera)
                    .labelsHidden().toggleStyle(.switch)
            }
            SettingsLine("Full-screen Spaces", subtitle: "Allow the Island to appear alongside full-screen apps.") {
                Toggle("Full-screen Spaces", isOn: $settingsStore.settings.isDynamicIslandFullScreen)
                    .labelsHidden().toggleStyle(.switch)
            }

            Divider().opacity(0.25)

            VStack(alignment: .leading, spacing: 8) {
                Text("Command Centre Modules & Order")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                ForEach(Array(settingsStore.settings.activeDynamicIslandModuleOrder.enumerated()), id: \.element) { index, module in
                    let isEnabled = settingsStore.settings.isIslandModuleEnabled(module)
                    HStack(spacing: 8) {
                        Image(systemName: module.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isEnabled ? appModel.accentColor : .secondary)
                            .frame(width: 20)
                        Text(module.title)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                        Spacer()
                        Button {
                            settingsStore.settings.moveIslandModule(module, offset: -1)
                        } label: {
                            Image(systemName: "chevron.up").font(.system(size: 9, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .disabled(index == 0)

                        Button {
                            settingsStore.settings.moveIslandModule(module, offset: 1)
                        } label: {
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .disabled(index == settingsStore.settings.activeDynamicIslandModuleOrder.count - 1)

                        Toggle(module.title, isOn: Binding(
                            get: { settingsStore.settings.isIslandModuleEnabled(module) },
                            set: { settingsStore.settings.setIslandModule(module, enabled: $0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
            }

            HStack(spacing: 8) {
                Button("Open Command Centre") { appModel.dynamicIsland.openCommandCentre() }
                    .buttonStyle(PillButtonStyle())
                if settingsStore.settings.isDynamicIslandImmersiveEnabled {
                    Button("Preview Immersive HUD") { appModel.dynamicIsland.toggleImmersiveMode() }
                        .buttonStyle(PillButtonStyle())
                }
                Spacer(minLength: 8)
                Button("Open Media Hub") { appModel.selectedSection = .media }
                    .buttonStyle(PillButtonStyle())
            }
        }
    }

    private var memoriesSection: some View {
        SettingsCard(title: "Memories · Smart Wallpaper", symbol: "photo.on.rectangle.angled") {
            SettingsLine("Photo frame", subtitle: memoriesSummary) {
                HStack(spacing: 8) {
                    Button("Manage Photos") { memoriesModal = .library }
                        .buttonStyle(PillButtonStyle())
                    Button("All Settings") { memoriesModal = .settings }
                        .buttonStyle(PillButtonStyle())
                }
            }
            SettingsLine("Rotation interval", subtitle: "Automatic changes apply immediately and persist.") {
                Picker("Rotation interval", selection: memoriesIntervalBinding) {
                    ForEach(WallpaperIntervalPreset.allCases) { preset in
                        Text(preset.label).tag(preset)
                    }
                }
                .labelsHidden().frame(width: 240)
            }
            SettingsLine("Automatic slideshow") {
                Toggle("Automatic slideshow", isOn: $wallpaper.autoPlay)
                    .labelsHidden().toggleStyle(.switch)
            }
            if wallpaper.intervalPreset == .custom {
                SettingsLine("Custom interval") {
                    Stepper(value: Binding(get: { wallpaper.intervalSeconds }, set: { wallpaper.intervalSeconds = $0 }), in: 15...86_400, step: 15) {
                        Text(WallpaperIntervalPreset.formatDuration(wallpaper.intervalSeconds))
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .frame(width: 104, alignment: .leading)
                    }
                    .frame(width: 230)
                }
            }
        }
    }

    private var memoriesSummary: String {
        if wallpaper.images.isEmpty { return "No photos yet. Import images to begin a portrait slideshow." }
        let base = "\(wallpaper.images.count) \(wallpaper.images.count == 1 ? "photo" : "photos")"
        let missing = wallpaper.missingImageCount
        return missing > 0 ? "\(base) · \(missing) missing" : "\(base) · \(wallpaper.fitMode.label.lowercased())"
    }

    private var weatherSection: some View {
        SettingsCard(title: "Weather & Location", symbol: "cloud.sun.fill") {
            SettingsLine("Units") {
                Picker("Units", selection: $settingsStore.settings.weatherUnit) {
                    ForEach(WeatherUnit.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().frame(width: 210)
            }
            SettingsLine("City presets") {
                Menu("Choose Location") {
                    ForEach(weatherPresets, id: \.0) { preset in
                        Button(preset.0) {
                            settingsStore.settings.weatherLocationName = preset.0
                            settingsStore.settings.weatherLatitude = preset.1
                            settingsStore.settings.weatherLongitude = preset.2
                            settingsStore.settings.weatherUseCurrentLocation = false
                            Task { await appModel.refreshWeather() }
                        }
                    }
                }
                .menuStyle(.borderlessButton).frame(width: 210)
            }
            SettingsLine("Current location", subtitle: location.errorMessage ?? "Requires Location Services permission. Manual coordinates work without it.") {
                Button(location.isLocating ? "Locating…" : "Use My Location") {
                    Task { await appModel.useCurrentLocationForWeather() }
                }
                .buttonStyle(PillButtonStyle())
                .disabled(location.isLocating)
            }
            SettingsLine("Display name") {
                TextField("Location name", text: $settingsStore.settings.weatherLocationName)
                    .textFieldStyle(.roundedBorder).frame(width: 240)
            }
            SettingsLine("Coordinates") {
                HStack(spacing: 6) {
                    TextField("Latitude", value: $settingsStore.settings.weatherLatitude, format: .number.precision(.fractionLength(0...6)))
                        .textFieldStyle(.roundedBorder).frame(width: 104)
                    TextField("Longitude", value: $settingsStore.settings.weatherLongitude, format: .number.precision(.fractionLength(0...6)))
                        .textFieldStyle(.roundedBorder).frame(width: 104)
                }
            }
            SettingsLine("Refresh interval") {
                Stepper("\(settingsStore.settings.weatherRefreshMinutes) min", value: $settingsStore.settings.weatherRefreshMinutes, in: 5...120, step: 5)
            }
            SettingsLine("Provider", subtitle: weather.errorMessage ?? "Open-Meteo · no API key required · weather alerts are not supported by this provider.") {
                Button("Refresh Now") { Task { await appModel.refreshWeather() } }.buttonStyle(PillButtonStyle())
            }
        }
    }

    private var focusSection: some View {
        SettingsCard(title: "Focus Timer", symbol: "timer") {
            SettingsLine("Focus duration") { Stepper("\(settingsStore.settings.focusWorkMinutes) min", value: $settingsStore.settings.focusWorkMinutes, in: 5...120) }
            SettingsLine("Break duration") { Stepper("\(settingsStore.settings.focusBreakMinutes) min", value: $settingsStore.settings.focusBreakMinutes, in: 1...60) }
            SettingsLine("Completion sound") { Toggle("Sound", isOn: $settingsStore.settings.focusSoundEnabled).labelsHidden().toggleStyle(.switch) }
            SettingsLine("Completion notifications") { Toggle("Notifications", isOn: $settingsStore.settings.focusNotificationsEnabled).labelsHidden().toggleStyle(.switch) }
        }
    }

    private var aiSection: some View {
        SettingsCard(title: "MacPilot AI", symbol: "sparkles") {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "key.horizontal.fill").foregroundStyle(.orange)
                Text("OpenAI and DeepSeek use their supported APIs with separate billing. A ChatGPT subscription does not include API credits. Ollama runs against your local server. Cloud keys are stored locally in an owner-only (0600) credential file excluded from backups, avoiding login Keychain password prompts on launch.")
                    .font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary)
            }
            .padding(10).background(.orange.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            SettingsLine("Provider") {
                Picker("Provider", selection: aiProviderBinding) {
                    ForEach(AIProviderKind.allCases) { provider in
                        Text(provider.rawValue).tag(provider)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 280)
            }
            SettingsLine("API key", subtitle: !chat.providerRequiresAPIKey ? "Not required for Ollama." : (chat.hasAPIKey ? "A key is saved locally for \(chat.provider.rawValue)." : "No key configured for \(chat.provider.rawValue).")) {
                HStack(spacing: 6) {
                    Group {
                        if revealAPIKey {
                            TextField("sk-…", text: apiKeyDraftBinding)
                        } else {
                            SecureField("sk-…", text: apiKeyDraftBinding)
                        }
                    }
                    .textFieldStyle(.roundedBorder).frame(width: 230)
                    .disabled(!chat.providerRequiresAPIKey)
                    Button(revealAPIKey ? "Hide" : "Show") { revealAPIKey.toggle() }.buttonStyle(.plain).font(.system(size: 10))
                    Button("Save") { _ = chat.saveAPIKey(apiKeyDraft) }.buttonStyle(PillButtonStyle(prominent: true)).disabled(!chat.providerRequiresAPIKey)
                    if chat.hasAPIKey {
                        Button("Delete") { chat.deleteAPIKey() }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.red)
                    }
                }
            }
            SettingsLine("Model") {
                TextField(chat.provider.defaultModel, text: $settingsStore.settings.aiModel)
                    .textFieldStyle(.roundedBorder).font(.system(size: 10, design: .monospaced)).frame(width: 240)
            }
            SettingsLine("Base URL", subtitle: chat.provider == .ollama ? "Local Ollama server; MacPilot calls /api/chat." : "OpenAI-compatible streaming endpoint.") {
                TextField(chat.provider.defaultBaseURL, text: $settingsStore.settings.aiBaseURL)
                    .textFieldStyle(.roundedBorder).font(.system(size: 10, design: .monospaced)).frame(width: 280)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("System prompt").font(.system(size: 10, weight: .medium, design: .rounded))
                TextEditor(text: $settingsStore.settings.aiSystemPrompt)
                    .font(.system(size: 10, design: .rounded))
                    .frame(minHeight: 70)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
            }
            if let error = chat.errorMessage {
                ErrorBanner(message: error)
            }
        }
    }

    private var agentSection: some View {
        SettingsCard(title: "MacPilot Local Agent", symbol: "cpu.fill") {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "lock.shield.fill").foregroundStyle(Color.green)
                Text("The agent backend listens only on 127.0.0.1 with Host/Origin checks and a bearer token stored in MacPilot's owner-only (0600) local credential store. It connects the chat UI to local tools: apps, files, guarded terminal commands, screen understanding, and web search. Sensitive actions ask for confirmation in the chat.")
                    .font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary)
            }
            .padding(10).background(Color.green.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))

            SettingsLine("Localhost server", subtitle: agentStatusText) {
                Toggle("Enabled", isOn: Binding(
                    get: { settingsStore.settings.isAgentServerEnabled },
                    set: { settingsStore.settings.agentServerEnabled = $0; agentNotice = "" }
                ))
                .labelsHidden().toggleStyle(.switch)
            }
            SettingsLine("Port", subtitle: "Bound explicitly to the loopback interface. If occupied, MacPilot selects an available local port.") {
                HStack(spacing: 6) {
                    TextField("42877", text: agentPortDraftBinding)
                        .textFieldStyle(.roundedBorder).font(.system(size: 10, design: .monospaced)).frame(width: 78)
                    Button("Apply") { applyAgentPort() }.buttonStyle(PillButtonStyle())
                    Button("Restart") { agent.startServer() }.buttonStyle(PillButtonStyle())
                }
            }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(agent.isRunning && agent.websocketConnected ? "Agent online · WebSocket connected" : (agent.isRunning ? "Agent online · WebSocket connecting" : (settingsStore.settings.isAgentServerEnabled ? "Agent starting…" : "Agent disabled")))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                    Text("\(agent.serverURLText)  ·  \(agent.websocketURLText)")
                        .font(.system(size: 8, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Spacer()
                Button("Copy URL") { copyToPasteboard(agent.serverURLText) }.buttonStyle(PillButtonStyle()).disabled(!agent.isRunning)
                Button("Copy Token") { agent.copyToken(); agentNotice = "Local agent token copied to the clipboard." }.buttonStyle(PillButtonStyle())
                Button("Test Agent") {
                    agentNotice = "Testing localhost health, auth, and tool execution…"
                    Task { agentNotice = await agent.runConnectionTest() }
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .disabled(!agent.isRunning)
            }
            if let error = agent.serverError {
                ErrorBanner(message: error)
            }

            Divider().opacity(0.25)
            SettingsLine("Web search", subtitle: "Used by the web_search and fetch_webpage tools. DuckDuckGo requires no key; Brave and Tavily require separate API accounts.") {
                Picker("Search provider", selection: searchProviderBinding) {
                    ForEach(WebSearchProviderKind.allCases) { provider in
                        Text(provider.label).tag(provider)
                    }
                }
                .labelsHidden().frame(width: 250)
            }
            if settingsStore.settings.activeAgentSearchProvider.requiresAPIKey {
                let provider = settingsStore.settings.activeAgentSearchProvider
                SettingsLine("Search API key", subtitle: WebSearchKeyStore.hasKey(for: provider) ? "A \(provider.label) key is saved locally." : "No \(provider.label) key is configured yet.") {
                    HStack(spacing: 6) {
                        Group {
                            if revealSearchKey {
                                TextField(provider.keyPlaceholder, text: searchKeyDraftBinding)
                            } else {
                                SecureField(provider.keyPlaceholder, text: searchKeyDraftBinding)
                            }
                        }
                        .textFieldStyle(.roundedBorder).frame(width: 190)
                        Button(revealSearchKey ? "Hide" : "Show") { revealSearchKey.toggle() }
                            .buttonStyle(.plain).font(.system(size: 10))
                        Button("Save") { saveSearchKey() }
                            .buttonStyle(PillButtonStyle(prominent: true))
                        if WebSearchKeyStore.hasKey(for: provider) {
                            Button("Delete") { deleteSearchKey() }
                                .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.red)
                        }
                    }
                }
            }
            if !agentNotice.isEmpty {
                Text(agentNotice)
                    .font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider().opacity(0.25)
            Text("Agent permissions")
                .font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
            SettingsLine("Accessibility control", subtitle: agent.permissions.accessibility ? "Granted. MacPilot can click, type, and send key events when you approve a task." : "Not granted. Required for clicking, typing, and controlling apps. macOS requires manual approval in System Settings.") {
                HStack(spacing: 6) {
                    permissionDot(agent.permissions.accessibility)
                    if !agent.permissions.accessibility {
                        Button("Request") { agent.requestAccessibilityPermission() }.buttonStyle(PillButtonStyle())
                    }
                    Button("System Settings") { agent.openAccessibilitySettings() }.buttonStyle(PillButtonStyle())
                }
            }
            SettingsLine("Screen recording", subtitle: agent.permissions.screenRecording ? "Granted. MacPilot can inspect the current screen and run local OCR when needed." : "Not granted. Required for screen capture and visual understanding. macOS requires manual approval in System Settings.") {
                HStack(spacing: 6) {
                    permissionDot(agent.permissions.screenRecording)
                    if !agent.permissions.screenRecording {
                        Button("Request") { agent.requestScreenRecordingPermission() }.buttonStyle(PillButtonStyle())
                    }
                    Button("System Settings") { agent.openScreenRecordingSettings() }.buttonStyle(PillButtonStyle())
                }
            }
            HStack {
                Text("\(AgentToolCatalog.all.count) tools registered · \(agent.activities.count) recent activity entries")
                    .font(.system(size: 9, design: .rounded)).foregroundStyle(.tertiary)
                Spacer()
                Button("Refresh Status") {
                    agent.refreshPermissions()
                    agentNotice = "Permission status refreshed."
                }.buttonStyle(PillButtonStyle())
                Button("Clear Activity Log") {
                    agent.clearActivities()
                    agentNotice = "Agent activity log cleared."
                }.buttonStyle(PillButtonStyle()).disabled(agent.activities.isEmpty)
            }
        }
    }

    private var agentStatusText: String {
        if !settingsStore.settings.isAgentServerEnabled {
            return "Disabled. Chat can still use the selected AI provider, but local tools and web search are unavailable."
        }
        if let error = agent.serverError { return error }
        if agent.isRunning {
            return "Running on 127.0.0.1:\(agent.port). The agent authenticates every request with a local bearer token."
        }
        return "Starting the local agent server…"
    }

    private func permissionDot(_ granted: Bool) -> some View {
        HStack(spacing: 4) {
            Circle().fill(granted ? Color.green : Color.orange).frame(width: 6, height: 6)
            Text(granted ? "Granted" : "Needed")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
        }
    }

    private func applyAgentPort() {
        guard let value = Int(agentPortDraft.trimmingCharacters(in: .whitespacesAndNewlines)), (1024...65535).contains(value) else {
            agentNotice = "Enter a port number between 1024 and 65535."
            return
        }
        settingsStore.settings.agentServerPort = value
        agentNotice = "Applying local agent port \(value)…"
    }

    private func saveSearchKey() {
        let provider = settingsStore.settings.activeAgentSearchProvider
        do {
            try WebSearchKeyStore.save(searchKeyDraft, for: provider)
            searchKeyDraft = ""
            agentNotice = WebSearchKeyStore.hasKey(for: provider)
                ? "Saved the \(provider.label) key locally (owner-only 0600)."
                : "Search key removed."
        } catch {
            agentNotice = error.localizedDescription
        }
    }

    private func deleteSearchKey() {
        let provider = settingsStore.settings.activeAgentSearchProvider
        WebSearchKeyStore.delete(for: provider)
        searchKeyDraft = ""
        agentNotice = "Deleted the \(provider.label) key from local credential storage."
    }

    private func copyToPasteboard(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        agentNotice = "Copied \(value) to the clipboard."
    }

    private var stockSection: some View {
        SettingsCard(title: "Stocks & Financial News", symbol: "chart.line.uptrend.xyaxis") {
            SettingsLine("Watchlist", subtitle: "Comma-separated symbols. Index symbols begin with ^. Quotes use Yahoo Finance with a Stooq fallback; headlines use Yahoo Finance RSS.") {
                TextField("AAPL, MSFT, NVDA, ^SPX", text: Binding(
                    get: { settingsStore.settings.stockSymbols.joined(separator: ", ") },
                    set: { settingsStore.settings.stockSymbols = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
                ))
                .textFieldStyle(.roundedBorder).frame(width: 270)
            }
            SettingsLine("Refresh interval") {
                Stepper("\(settingsStore.settings.stockRefreshMinutes) min", value: $settingsStore.settings.stockRefreshMinutes, in: 1...60)
            }
            SettingsLine("News refresh") {
                Stepper("\(settingsStore.settings.newsRefreshMinutes) min", value: $settingsStore.settings.newsRefreshMinutes, in: 5...180, step: 5)
            }
            SettingsLine("Market data", subtitle: stocks.errorMessage ?? "No credentials required. Providers are public and may rate-limit or change without notice.") {
                Button("Refresh Now") { Task { await stocks.refresh(symbols: settingsStore.settings.stockSymbols) } }
                    .buttonStyle(PillButtonStyle())
            }
        }
    }

    private var mediaSection: some View {
        SettingsCard(title: "Media", symbol: "play.rectangle.fill") {
            SettingsLine("Polling interval") {
                Stepper("\(settingsStore.settings.mediaRefreshSeconds) sec", value: $settingsStore.settings.mediaRefreshSeconds, in: 2...30)
            }
            SettingsLine("Playback history") {
                Toggle("Save history", isOn: $settingsStore.settings.mediaHistoryEnabled).labelsHidden().toggleStyle(.switch)
            }
            SettingsLine("Enabled now", subtitle: "The setting is remembered across launches. Metadata is queried only after CoreAudio reports active output.") {
                Toggle("Media service", isOn: Binding(
                    get: { media.isEnabled },
                    set: { $0 ? media.enable() : media.disable() }
                ))
                .labelsHidden().toggleStyle(.switch)
            }
            Text("CoreAudio identifies the app producing system audio. Firefox video details and accessible controls require Accessibility permission. Chrome/Safari media-session probes require JavaScript from Apple Events. Spotify, Music, and QuickTime use AppleScript. macOS has no public universal API for system-wide track metadata.")
                .font(.system(size: 9, design: .rounded)).foregroundStyle(.tertiary)
        }
    }

    private var permissionsSection: some View {
        SettingsCard(title: "Permissions", symbol: "hand.raised.fill") {
            SettingsLine("Notifications", subtitle: notificationStatus) {
                Button("Request Permission") { Task { await appModel.requestNotificationPermission() } }
                    .buttonStyle(PillButtonStyle())
            }
            SettingsLine("Calendar", subtitle: calendar.errorMessage ?? (calendar.hasAccess ? "Calendar access granted." : "EventKit requires explicit calendar access.")) {
                Button(calendar.hasAccess ? "Refresh Events" : "Connect Calendar") {
                    Task {
                        if calendar.hasAccess { await calendar.refresh(daysAhead: settingsStore.settings.calendarDaysToShow) }
                        else { await calendar.requestAccess() }
                    }
                }
                .buttonStyle(PillButtonStyle())
            }
            SettingsLine("Location", subtitle: location.errorMessage ?? "Requested only when you use the location action.") {
                Button("Request Location") { location.requestCurrentLocation() }.buttonStyle(PillButtonStyle())
            }
            SettingsLine("Microphone & Speech", subtitle: "Requested by voice input in MacPilot AI. macOS controls both permissions.") {
                Button("Open AI Workspace") { appModel.selectedSection = .ai }.buttonStyle(PillButtonStyle())
            }
            Text("Automation permission may be requested by macOS when media detection controls Spotify, Music, or Chrome. Grant it only if you want those integrations.")
                .font(.system(size: 9, design: .rounded)).foregroundStyle(.tertiary)
        }
    }

    private var dataSection: some View {
        SettingsCard(title: "Local Data", symbol: "internaldrive.fill") {
            SettingsLine("Transient caches", subtitle: "Weather and stock caches plus media history.") {
                Button("Clear Caches") { appModel.clearCachedData() }.buttonStyle(PillButtonStyle())
            }
            SettingsLine("Personal content", subtitle: "Chats, notes, tasks, focus statistics, and media history.") {
                Button("Delete Local Content", role: .destructive) { confirmReset = true }
                    .buttonStyle(PillButtonStyle())
            }
            HStack {
                Text("Database: \(appModel.database?.path ?? "unavailable")")
                    .font(.system(size: 8, design: .monospaced)).foregroundStyle(.tertiary).textSelection(.enabled)
                Spacer()
                Button("Reveal Data Folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([AppPaths.supportDirectory])
                }
                .buttonStyle(PillButtonStyle())
            }
        }
    }

    private var notificationStatus: String {
        switch notifications.authorizationStatus {
        case .authorized: return "Notifications are authorized."
        case .denied: return "Notifications are denied in System Settings."
        case .provisional: return "Provisional authorization."
        case .notDetermined: return "Permission has not been requested."
        case .ephemeral: return "Temporary authorization."
        @unknown default: return "Unknown notification status."
        }
    }
}

private enum SettingsMemoriesModal: String, Identifiable {
    case library
    case settings
    var id: String { rawValue }
}

struct SettingsCard<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Text(title).font(.system(size: 13, weight: .semibold, design: .rounded))
                Spacer()
            }
            .padding(.horizontal, 16).frame(height: 40)
            Divider().opacity(0.25)
            VStack(alignment: .leading, spacing: 11) { content }
                .padding(16)
        }
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.055), lineWidth: 0.7))
    }
}

struct SettingsLine<Content: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder let content: Content

    init(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 11, weight: .medium, design: .rounded))
                if let subtitle {
                    Text(subtitle).font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 360, alignment: .leading)
                }
            }
            Spacer(minLength: 12)
            content
        }
    }
}
