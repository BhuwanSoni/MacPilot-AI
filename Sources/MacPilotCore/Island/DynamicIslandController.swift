import AppKit
import Combine
import QuartzCore
import SwiftUI

@MainActor
final class DynamicIslandController: ObservableObject {
    @Published private(set) var isEnabled = true
    @Published private(set) var level: IslandLevel = .micro
    @Published private(set) var isHovering = false
    @Published private(set) var isPinned = false
    @Published private(set) var presentation: IslandPresentation = .idle
    @Published private(set) var targetSize: CGSize = IslandLayout.idleCompact
    @Published private(set) var notchMetrics: IslandNotchMetrics = .none
    @Published private(set) var isTuckedInNotch = false
    @Published private(set) var activityVersion = 0
    @Published var expandedTab: IslandExpandedTab = .media

    var isExpanded: Bool { level > .micro }

    let media: MediaService
    let videoActivity: VideoActivityManager
    let communication: CommunicationManager
    let volume: SystemVolumeController
    let events: IslandEventCenter
    let bluetooth: BluetoothMonitor
    let environment: IslandLiveEnvironment
    let weather: WeatherService
    let calendar: CalendarService
    let system: SystemMonitor
    let focus: FocusTimer
    let chat: AIChatStore
    let agent: LocalAgentService
    let settingsStore: SettingsStore

    var onOpenMedia: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onOpenAI: (() -> Void)?
    var onOpenWeather: (() -> Void)?
    var onOpenProductivity: (() -> Void)?
    var onToggleWidgets: (() -> Void)?

    private var panel: DynamicIslandPanel?
    private var pointerMonitor: Any?
    private var localPointerMonitor: Any?
    private var collapseTask: Task<Void, Never>?
    private var hoverExpandTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var volumeHUDTask: Task<Void, Never>?
    private var resignObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var hasStarted = false
    private var showVolumeHUD = false
    private var previousCallPhase: CallPhase?
    private var autoExpandedForCall = false

    init(
        media: MediaService,
        videoActivity: VideoActivityManager,
        communication: CommunicationManager,
        volume: SystemVolumeController,
        events: IslandEventCenter,
        bluetooth: BluetoothMonitor,
        environment: IslandLiveEnvironment,
        weather: WeatherService,
        calendar: CalendarService,
        system: SystemMonitor,
        focus: FocusTimer,
        chat: AIChatStore,
        agent: LocalAgentService,
        settingsStore: SettingsStore
    ) {
        self.media = media
        self.videoActivity = videoActivity
        self.communication = communication
        self.volume = volume
        self.events = events
        self.bluetooth = bluetooth
        self.environment = environment
        self.weather = weather
        self.calendar = calendar
        self.system = system
        self.focus = focus
        self.chat = chat
        self.agent = agent
        self.settingsStore = settingsStore

        settingsStore.$settings
            .receive(on: RunLoop.main)
            .sink { [weak self] settings in self?.settingsChanged(settings) }
            .store(in: &cancellables)

        media.$nowPlaying
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let hasEffective = self.videoActivity.effectivePlayback != nil
                if !hasEffective && self.level == .expanded {
                    self.expandedTab = .devices
                } else if hasEffective && self.level == .micro {
                    self.expandedTab = .media
                }
                self.refreshPresentation()
            }
            .store(in: &cancellables)

        videoActivity.$primaryVideo
            .receive(on: RunLoop.main)
            .sink { [weak self] video in
                guard let self else { return }
                if video != nil && self.level == .micro {
                    self.expandedTab = .media
                }
                self.refreshPresentation()
            }
            .store(in: &cancellables)

        videoActivity.$primaryMusic
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPresentation() }
            .store(in: &cancellables)

        videoActivity.$focusMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPresentation() }
            .store(in: &cancellables)

        events.$banner
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPresentation() }
            .store(in: &cancellables)

        bluetooth.$lastEvent
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPresentation() }
            .store(in: &cancellables)

        bluetooth.$devices
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPresentation() }
            .store(in: &cancellables)

        environment.$activeDownloads
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPresentation() }
            .store(in: &cancellables)

        environment.$callState
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPresentation() }
            .store(in: &cancellables)

        communication.$currentCall
            .receive(on: RunLoop.main)
            .sink { [weak self] call in
                guard let self else { return }
                let oldPhase = self.previousCallPhase
                let newPhase = call?.phase
                self.previousCallPhase = newPhase

                if newPhase == .incoming, oldPhase != .incoming {
                    self.autoExpandedForCall = (self.level == .micro)
                    self.expandedTab = .media
                    self.transition(to: .expanded, activateKeyFocus: false)
                } else if newPhase == nil, oldPhase != nil {
                    if self.autoExpandedForCall, self.level == .expanded, !self.isPinned, !self.isHovering {
                        self.autoExpandedForCall = false
                        self.collapse()
                    } else {
                        self.autoExpandedForCall = false
                    }
                }
                self.refreshPresentation()
            }
            .store(in: &cancellables)

        communication.$recentCallNotice
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPresentation() }
            .store(in: &cancellables)

        focus.$isRunning
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPresentation() }
            .store(in: &cancellables)

        focus.$remainingSeconds
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                if self?.presentation == .timer {
                    self?.objectWillChange.send()
                }
            }
            .store(in: &cancellables)

        volume.$lastChangeAt
            .compactMap { $0 }
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.handleVolumeActivity() }
            .store(in: &cancellables)

        volume.$volume
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPresentation() }
            .store(in: &cancellables)

        volume.$isMuted
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPresentation() }
            .store(in: &cancellables)
    }

    deinit {
        volumeHUDTask?.cancel()
        if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }
        if let localPointerMonitor { NSEvent.removeMonitor(localPointerMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    var animationCurve: Animation? {
        guard settingsStore.settings.animationsEnabled && !settingsStore.settings.reduceMotion else {
            return nil
        }
        let intensity = settingsStore.settings.activeDynamicIslandAnimationIntensity
        return .spring(response: intensity.springResponse, dampingFraction: intensity.springDamping)
    }

    var concurrentActivitiesCount: Int {
        var count = 0
        if media.nowPlaying != nil { count += 1 }
        if focus.isRunning { count += 1 }
        if environment.primaryDownload != nil { count += 1 }
        if environment.callState.isMicActive || communication.currentCall?.phase.isLive == true { count += 1 }
        if events.banner != nil || !events.recentHistory.isEmpty { count += 1 }
        if bluetooth.hasConnectedDevices { count += 1 }
        return count
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        let screen = preferredScreen()
        AppLog.shared.info(
            "Dynamic Island 2.0 screen frame=\(NSStringFromRect(screen.frame)) visible=\(NSStringFromRect(screen.visibleFrame)) notch=\(IslandLayout.hasCameraHousing(screen: screen))"
        )
        createPanelIfNeeded()
        installPointerMonitor()
        bluetooth.start()
        environment.start()
        settingsChanged(settingsStore.settings)
    }

    func stop() {
        hasStarted = false
        collapseTask?.cancel()
        hoverExpandTask?.cancel()
        bluetooth.stop()
        environment.stop()
        if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor); self.pointerMonitor = nil }
        if let localPointerMonitor { NSEvent.removeMonitor(localPointerMonitor); self.localPointerMonitor = nil }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver); self.resignObserver = nil }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver); self.screenObserver = nil }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver); self.wakeObserver = nil }
        panel?.orderOut(nil)
        panel = nil
    }

    func setHovering(_ hovering: Bool) {
        guard isHovering != hovering else { return }
        isHovering = hovering
        collapseTask?.cancel()
        hoverExpandTask?.cancel()

        let behavior = settingsStore.settings.activeDynamicIslandExpansionBehavior
        if hovering {
            if level == .micro, behavior.allowsHoverExpand {
                let sensitivity = settingsStore.settings.activeDynamicIslandCursorSensitivity
                let dwellMs = Int(round(max(80, min(280, 200.0 / sensitivity))))
                hoverExpandTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(dwellMs))
                    guard !Task.isCancelled, let self, self.isHovering, self.level == .micro else { return }
                    self.transition(to: .expanded, activateKeyFocus: false)
                }
            }
        } else if level == .expanded && !isPinned {
            let delay = settingsStore.settings.activeDynamicIslandAutoCollapseDelay
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self, !self.isHovering, self.level == .expanded, !self.isPinned else { return }
                self.collapse()
            }
        }
    }

    func handlePrimaryIslandTap() {
        switch level {
        case .micro:
            let behavior = settingsStore.settings.activeDynamicIslandExpansionBehavior
            if behavior == .hoverExpands {
                transition(to: .expanded, activateKeyFocus: true)
            } else {
                transition(to: .commandCentre, activateKeyFocus: true)
            }
        case .expanded:
            transition(to: .commandCentre, activateKeyFocus: true)
        case .commandCentre:
            if settingsStore.settings.isDynamicIslandImmersiveEnabled {
                transition(to: .immersive, activateKeyFocus: true)
            } else {
                collapse()
            }
        case .immersive:
            transition(to: .commandCentre, activateKeyFocus: true)
        }
    }

    func transition(to targetLevel: IslandLevel, activateKeyFocus: Bool = true) {
        hoverExpandTask?.cancel()
        collapseTask?.cancel()
        guard isEnabled else { return }
        if targetLevel == .immersive && !settingsStore.settings.isDynamicIslandImmersiveEnabled {
            transition(to: .commandCentre, activateKeyFocus: activateKeyFocus)
            return
        }
        if targetLevel == .expanded {
            expandedTab = videoActivity.effectivePlayback != nil ? .media : .devices
        }
        let changed = level != targetLevel
        if let curve = animationCurve {
            withAnimation(curve) {
                level = targetLevel
                if changed { activityVersion += 1 }
            }
        } else {
            level = targetLevel
            if changed { activityVersion += 1 }
        }
        if activateKeyFocus && targetLevel != .micro {
            panel?.makeKeyAndOrderFront(nil)
        } else if targetLevel == .micro {
            panel?.resignKey()
        } else {
            panel?.orderFrontRegardless()
        }
        refreshPresentation()
    }

    func expand(activateKeyFocus: Bool = true) {
        transition(to: .expanded, activateKeyFocus: activateKeyFocus)
    }

    func openCommandCentre() {
        transition(to: .commandCentre, activateKeyFocus: true)
    }

    func toggleImmersiveMode() {
        if level == .immersive {
            transition(to: .commandCentre, activateKeyFocus: true)
        } else {
            transition(to: .immersive, activateKeyFocus: true)
        }
    }

    func collapse() {
        hoverExpandTask?.cancel()
        collapseTask?.cancel()
        guard level != .micro else { return }
        isPinned = false
        if let curve = animationCurve {
            withAnimation(curve) {
                level = .micro
                activityVersion += 1
            }
        } else {
            level = .micro
            activityVersion += 1
        }
        panel?.resignKey()
        refreshPresentation()
    }

    func toggleExpanded() {
        isExpanded ? collapse() : expand(activateKeyFocus: true)
    }

    func togglePinned() {
        isPinned.toggle()
        if isPinned, level == .micro {
            transition(to: .commandCentre, activateKeyFocus: true)
        }
    }

    func toggleEnabled() {
        settingsStore.settings.isDynamicIslandEnabled.toggle()
    }

    func present() {
        if !settingsStore.settings.isDynamicIslandEnabled {
            settingsStore.settings.isDynamicIslandEnabled = true
            isEnabled = true
        }
        createPanelIfNeeded()
        panel?.orderFrontRegardless()
        if level == .micro {
            transition(to: .commandCentre, activateKeyFocus: true)
        } else {
            panel?.makeKeyAndOrderFront(nil)
        }
    }

    func selectExpandedTab(_ tab: IslandExpandedTab) {
        guard expandedTab != tab else { return }
        if let curve = animationCurve {
            withAnimation(curve) { expandedTab = tab }
        } else {
            expandedTab = tab
        }
        refreshPresentation()
    }

    func openMediaHub() {
        collapse()
        onOpenMedia?()
    }

    func openSettings() {
        collapse()
        onOpenSettings?()
    }

    func openAIWorkspace() {
        collapse()
        onOpenAI?()
    }

    func openWeather() {
        collapse()
        onOpenWeather?()
    }

    func openProductivity() {
        collapse()
        onOpenProductivity?()
    }

    func toggleWidgets() {
        collapse()
        onToggleWidgets?()
    }

    private func settingsChanged(_ settings: AppSettings) {
        isEnabled = settings.isDynamicIslandEnabled
        if level == .immersive && !settings.isDynamicIslandImmersiveEnabled {
            level = .commandCentre
        }
        if let panel {
            applyCollectionBehavior(to: panel, fullScreen: settings.isDynamicIslandFullScreen)
        }
        guard hasStarted else { return }
        if isEnabled {
            createPanelIfNeeded()
            refreshPresentation()
        } else {
            volumeHUDTask?.cancel()
            showVolumeHUD = false
            panel?.orderOut(nil)
        }
    }

    private func handleVolumeActivity() {
        guard isEnabled, level == .micro, settingsStore.settings.isDynamicIslandShowVolumeHUD, volume.isAvailable else { return }
        showVolumeHUD = true
        refreshPresentation()
        volumeHUDTask?.cancel()
        volumeHUDTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1700))
            guard !Task.isCancelled else { return }
            self?.showVolumeHUD = false
            self?.refreshPresentation()
        }
    }

    private func refreshPresentation() {
        let activeScreen = panel?.screen ?? preferredScreen()
        syncNotchState(for: activeScreen)
        let newPresentation = computePresentation()
        let newSize = desiredSize(for: newPresentation, on: activeScreen)
        let sizeChanged = targetSize != newSize
        if let curve = animationCurve {
            withAnimation(curve) {
                presentation = newPresentation
                if sizeChanged { targetSize = newSize }
            }
        } else {
            presentation = newPresentation
            if sizeChanged { targetSize = newSize }
        }
        if sizeChanged {
            updatePanelFrame(size: newSize)
        }
        guard isEnabled, let panel else { return }
        let hideForIdle = level == .micro
            && settingsStore.settings.isDynamicIslandHideWhenIdle
            && newPresentation == .idle
        let shouldHide = hideForIdle && !isHovering
        if shouldHide {
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    private func installPointerMonitor() {
        guard pointerMonitor == nil else { return }
        pointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            Task { @MainActor [weak self] in self?.updatePointerActivation() }
        }
        localPointerMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            Task { @MainActor [weak self] in self?.updatePointerActivation() }
            return event
        }
    }

    private func updatePointerActivation() {
        guard isEnabled, let panel else { return }
        let point = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? primaryScreen()
        let sensitivity = settingsStore.settings.activeDynamicIslandCursorSensitivity
        let notch = IslandLayout.activationFrame(screen: screen, sensitivity: sensitivity)
        if notch.contains(point), panel.screen != screen {
            syncNotchState(for: screen)
            let newSize = desiredSize(for: presentation, on: screen)
            targetSize = newSize
            let frame = IslandLayout.anchoredFrame(
                size: newSize,
                screenFrame: screen.frame,
                visibleFrame: screen.visibleFrame,
                tuckUnderCamera: isTuckedInNotch
            )
            panel.setFrame(frame, display: true)
        }
        let margin = CGFloat(8.0 * sensitivity)
        let hovering = notch.contains(point) || panel.frame.insetBy(dx: -margin, dy: -margin).contains(point)
        if hovering != isHovering { setHovering(hovering) }
    }

    private func computePresentation() -> IslandPresentation {
        if level != .micro {
            if communication.currentCall?.phase == .incoming { return .incomingCall }
            if communication.currentCall?.phase.isLive == true { return .activeCall }
            return (videoActivity.effectivePlayback != nil && expandedTab == .media) ? .playing : .idle
        }
        if let call = communication.currentCall {
            if call.phase == .incoming { return .incomingCall }
            if call.phase.isLive { return .activeCall }
        }
        if communication.recentCallNotice != nil { return .callNotice }
        if events.banner != nil { return .banner }
        if bluetooth.lastEvent != nil { return .bluetooth }
        if showVolumeHUD { return .volume }
        if environment.callState.isMicActive { return .call }
        if let dl = environment.primaryDownload, !dl.isCompletedRecent { return .download }
        if let playback = videoActivity.effectivePlayback {
            return playback.isPlaying ? .playing : .paused
        }
        if focus.isRunning { return .timer }
        return .idle
    }

    private func desiredSize(for presentation: IslandPresentation, on screen: NSScreen) -> CGSize {
        let isCallFocused = communication.currentCall?.phase == .incoming
            || (communication.currentCall?.phase.isLive == true && expandedTab == .media)
        let hasMediaForExpanded = videoActivity.effectivePlayback != nil && expandedTab == .media
        return IslandLayout.size(
            for: level,
            presentation: presentation,
            hasMedia: hasMediaForExpanded,
            isCallFocused: isCallFocused,
            notch: notchMetrics,
            tuckUnderCamera: isTuckedInNotch,
            preset: settingsStore.settings.activeDynamicIslandCompactSize,
            screenSize: screen.visibleFrame.size
        )
    }

    private func syncNotchState(for screen: NSScreen) {
        let metrics = IslandLayout.notchMetrics(for: screen)
        let tucked = metrics.hasNotch && settingsStore.settings.isDynamicIslandTuckUnderCamera
        if notchMetrics != metrics { notchMetrics = metrics }
        if isTuckedInNotch != tucked { isTuckedInNotch = tucked }
    }

    private func createPanelIfNeeded() {
        guard panel == nil else { return }
        let screen = preferredScreen()
        syncNotchState(for: screen)
        let initialSize = desiredSize(for: .idle, on: screen)
        targetSize = initialSize
        let frame = IslandLayout.anchoredFrame(
            size: initialSize,
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            tuckUnderCamera: isTuckedInNotch
        )
        let panel = DynamicIslandPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isFloatingPanel = false
        panel.level = Self.islandWindowLevel
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = false
        panel.minSize = CGSize(width: 120, height: 28)
        panel.maxSize = CGSize(width: 1200, height: 640)
        applyCollectionBehavior(to: panel, fullScreen: settingsStore.settings.isDynamicIslandFullScreen)
        panel.onCancel = { [weak self] in self?.collapse() }
        AppLog.shared.info("Dynamic Island panel created level=\(panel.level.rawValue) frame=\(NSStringFromRect(frame))")

        let rootView = DynamicIslandView(
            controller: self,
            media: media,
            videoActivity: videoActivity,
            communication: communication,
            volume: volume,
            events: events,
            bluetooth: bluetooth,
            environment: environment,
            weather: weather,
            calendar: calendar,
            system: system,
            focus: focus,
            chat: chat,
            agent: agent,
            settingsStore: settingsStore
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.autoresizingMask = [.width, .height]
        hosting.frame = CGRect(origin: .zero, size: frame.size)
        panel.contentView = hosting
        panel.setFrame(frame, display: false)
        self.panel = panel

        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.level != .micro, !self.isPinned else { return }
                self.collapse()
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let active = self.panel?.screen ?? self.preferredScreen()
                self.syncNotchState(for: active)
                self.updatePanelFrame(size: self.desiredSize(for: self.presentation, on: active))
                self.refreshPresentation()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.hasStarted else { return }
                let active = self.preferredScreen()
                self.syncNotchState(for: active)
                self.updatePanelFrame(size: self.desiredSize(for: self.presentation, on: active))
                self.refreshPresentation()
            }
        }
    }

    private static let islandWindowLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 4)

    private func applyCollectionBehavior(to panel: NSPanel, fullScreen: Bool) {
        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if fullScreen { behavior.insert(.fullScreenAuxiliary) }
        panel.collectionBehavior = behavior
        panel.isFloatingPanel = false
        panel.level = Self.islandWindowLevel
    }

    private func primaryScreen() -> NSScreen {
        NSScreen.screens.first ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func preferredScreen() -> NSScreen {
        NSScreen.screens.first(where: IslandLayout.hasCameraHousing(screen:)) ?? NSScreen.main ?? primaryScreen()
    }

    private func updatePanelFrame(size: CGSize) {
        guard let panel else { return }
        let screen = panel.screen ?? preferredScreen()
        syncNotchState(for: screen)
        let frame = IslandLayout.anchoredFrame(
            size: size,
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            tuckUnderCamera: isTuckedInNotch
        )
        panel.setFrame(frame, display: true)
    }
}

final class DynamicIslandPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}
