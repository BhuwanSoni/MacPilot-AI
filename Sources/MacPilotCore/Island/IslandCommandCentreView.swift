import SwiftUI

struct IslandCommandCentreView: View {
    @ObservedObject var controller: DynamicIslandController
    @ObservedObject var media: MediaService
    @ObservedObject var videoActivity: VideoActivityManager
    @ObservedObject var volume: SystemVolumeController
    @ObservedObject var events: IslandEventCenter
    @ObservedObject var bluetooth: BluetoothMonitor
    @ObservedObject var environment: IslandLiveEnvironment
    @ObservedObject var weather: WeatherService
    @ObservedObject var calendar: CalendarService
    @ObservedObject var system: SystemMonitor
    @ObservedObject var focus: FocusTimer
    @ObservedObject var chat: AIChatStore
    @ObservedObject var agent: LocalAgentService
    @ObservedObject var settingsStore: SettingsStore

    let accent: Color
    let isTucked: Bool
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let earFlare: CGFloat

    private var _quickPrompt = State(initialValue: "")
    private var quickPrompt: String {
        get { _quickPrompt.wrappedValue }
        nonmutating set { _quickPrompt.wrappedValue = newValue }
    }

    private var intensity: IslandAnimationIntensity { settingsStore.settings.activeDynamicIslandAnimationIntensity }
    private var animationsEnabled: Bool { settingsStore.settings.animationsEnabled && !settingsStore.settings.reduceMotion }
    private var orderedModules: [IslandWidgetModule] { settingsStore.settings.orderedEnabledIslandModules }

    var body: some View {
        VStack(spacing: 0) {
            commandHeader
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10)
                    ],
                    spacing: 10
                ) {
                    ForEach(Array(orderedModules.enumerated()), id: \.element) { index, module in
                        moduleCard(for: module)
                            .frame(minHeight: module == .ai || module == .music ? 156 : 124)
                            .islandStaggered(
                                index: index,
                                version: controller.activityVersion,
                                intensity: intensity,
                                enabled: animationsEnabled
                            )
                    }
                }
                .padding(.horizontal, isTucked ? (earFlare + 16) : 16)
                .padding(.top, 10)
                .padding(.bottom, 14)
            }
        }
        .frame(width: controller.targetSize.width, height: controller.targetSize.height, alignment: .top)
    }

    private var commandHeader: some View {
        let headerHeight: CGFloat = isTucked ? max(36, notchHeight) : 38
        return Group {
            if isTucked {
                let sideWidth = max(140, (controller.targetSize.width - notchWidth) / 2 - earFlare)
                HStack(spacing: 0) {
                    HStack(spacing: 5) {
                        IslandHeaderTab(
                            title: "Expanded",
                            symbol: "rectangle.compress.vertical",
                            selected: false,
                            tint: accent
                        ) { controller.expand(activateKeyFocus: false) }
                        IslandHeaderTab(
                            title: "Command",
                            symbol: "square.grid.2x2.fill",
                            selected: true,
                            tint: accent
                        ) {}
                        if settingsStore.settings.isDynamicIslandImmersiveEnabled {
                            IslandHeaderTab(
                                title: "Immersive",
                                symbol: "sparkles.rectangle.stack",
                                selected: false,
                                tint: IslandPalette.violet
                            ) { controller.toggleImmersiveMode() }
                        }
                    }
                    .padding(.leading, 8)
                    .frame(width: sideWidth, alignment: .leading)

                    Spacer(minLength: notchWidth)

                    HStack(spacing: 6) {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text(context.date.formatted(.dateTime.weekday(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute()))
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.68))
                        }
                        Spacer(minLength: 4)
                        IslandIconButton(symbol: "slider.horizontal.3", tint: accent, help: "Customize Dynamic Island") {
                            controller.openSettings()
                        }
                        IslandIconButton(
                            symbol: controller.isPinned ? "pin.fill" : "pin",
                            active: controller.isPinned,
                            tint: accent,
                            help: controller.isPinned ? "Unpin" : "Pin Command Centre"
                        ) { controller.togglePinned() }
                        IslandIconButton(symbol: "chevron.up", help: "Collapse") { controller.collapse() }
                    }
                    .padding(.trailing, 8)
                    .frame(width: sideWidth, alignment: .trailing)
                }
                .padding(.horizontal, earFlare)
                .frame(height: headerHeight)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(accent)
                        .rotationEffect(.degrees(-8))
                    Text("MacPilot Command Centre")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer(minLength: 6)
                    if settingsStore.settings.isDynamicIslandImmersiveEnabled {
                        IslandHeaderTab(
                            title: "Immersive",
                            symbol: "sparkles.rectangle.stack",
                            selected: false,
                            tint: IslandPalette.violet
                        ) { controller.toggleImmersiveMode() }
                    }
                    IslandIconButton(symbol: "slider.horizontal.3", tint: accent, help: "Customize Dynamic Island") {
                        controller.openSettings()
                    }
                    IslandIconButton(
                        symbol: controller.isPinned ? "pin.fill" : "pin",
                        active: controller.isPinned,
                        tint: accent,
                        help: controller.isPinned ? "Unpin" : "Pin"
                    ) { controller.togglePinned() }
                    IslandIconButton(symbol: "chevron.up", help: "Collapse") { controller.collapse() }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .frame(height: headerHeight)
            }
        }
    }

    @ViewBuilder
    private func moduleCard(for module: IslandWidgetModule) -> some View {
        switch module {
        case .music: musicCard
        case .weather: weatherCard
        case .calendar: calendarCard
        case .system: systemCard
        case .controls: controlsCard
        case .activity: activityCard
        case .ai: aiCard
        }
    }

    private var musicCard: some View {
        let activePlayback = videoActivity.effectivePlayback
        let isVideo = videoActivity.isVideoPrioritized && videoActivity.primaryVideo != nil
        return IslandHUDCard(
            title: isVideo ? "Video & Media" : "Music & Media",
            symbol: isVideo ? "play.tv.fill" : "music.note",
            badge: activePlayback?.sourceLabel,
            tint: accent,
            onHeaderTap: {
                if isVideo { Task { await videoActivity.focusVideoWindow() } }
                else { controller.openMediaHub() }
            }
        ) {
            if let playback = activePlayback {
                VStack(spacing: 8) {
                    if videoActivity.hasBothMusicAndVideo {
                        HStack(spacing: 6) {
                            IslandHeaderTab(
                                title: "Video",
                                symbol: "play.tv.fill",
                                selected: videoActivity.isVideoPrioritized,
                                tint: accent
                            ) { videoActivity.switchToVideo() }
                            IslandHeaderTab(
                                title: "Music",
                                symbol: "music.note",
                                selected: !videoActivity.isVideoPrioritized,
                                tint: accent
                            ) { videoActivity.switchToMusic() }
                            Spacer(minLength: 0)
                        }
                    }
                    HStack(spacing: 10) {
                        Button {
                            if isVideo { Task { await videoActivity.focusVideoWindow() } }
                        } label: {
                            ArtworkView(
                                url: playback.artworkURL,
                                bundleIdentifier: playback.sourceBundleIdentifier,
                                size: 50,
                                symbol: playback.source.symbol
                            )
                            .frame(width: playback.contentKind == .video ? 68 : 50, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(playback.title)
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(playback.artist)
                                .font(.system(size: 10, design: .rounded))
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                ReactiveAudioSpectrum(active: playback.isPlaying, tint: accent, barCount: 6, maxHeight: 11)
                                Spacer(minLength: 2)
                                if playback.canSkip || playback.contentKind == .video {
                                    IslandIconButton(
                                        symbol: playback.contentKind == .video ? "gobackward.10" : "backward.fill",
                                        tint: accent,
                                        help: "Previous"
                                    ) {
                                        Task {
                                            if playback.contentKind == .video { await media.seek(by: -10, for: playback) }
                                            else { await media.previous() }
                                        }
                                    }
                                }
                                IslandIconButton(
                                    symbol: playback.isPlaying ? "pause.fill" : "play.fill",
                                    active: true,
                                    tint: accent,
                                    help: playback.isPlaying ? "Pause" : "Play"
                                ) { Task { await media.togglePlayPause(for: playback) } }
                                if playback.canSkip || playback.contentKind == .video {
                                    IslandIconButton(
                                        symbol: playback.contentKind == .video ? "goforward.10" : "forward.fill",
                                        tint: accent,
                                        help: "Next"
                                    ) {
                                        Task {
                                            if playback.contentKind == .video { await media.seek(by: 10, for: playback) }
                                            else { await media.next() }
                                        }
                                    }
                                }
                                if playback.canMute {
                                    IslandIconButton(
                                        symbol: playback.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                        active: playback.isMuted,
                                        tint: .orange,
                                        help: playback.isMuted ? "Unmute" : "Mute"
                                    ) { Task { await media.toggleMute(for: playback) } }
                                }
                            }
                        }
                    }

                    TimelineView(.periodic(from: .now, by: playback.isPlaying ? 1.0 : 60.0)) { context in
                        let livePosition = IslandTime.effectivePosition(for: playback, at: context.date)
                        let liveProgress: Double = {
                            guard let livePosition, let duration = playback.duration, duration > 0 else {
                                return playback.progress ?? 0
                            }
                            return min(1, max(0, livePosition / duration))
                        }()
                        VStack(spacing: 1) {
                            IslandScrubber(
                                progress: liveProgress,
                                duration: playback.duration ?? 0,
                                enabled: playback.canSeek && playback.duration != nil,
                                tint: accent
                            ) { fraction in
                                Task { await media.seek(toFraction: fraction, for: playback) }
                            }
                            HStack {
                                Text(IslandTime.format(livePosition))
                                Spacer()
                                Text(IslandTime.format(playback.duration))
                            }
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.45))
                        }
                    }

                    if playback.canAdjustSpeed {
                        HStack(spacing: 6) {
                            Text("SPEED")
                                .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white.opacity(0.45))
                            IslandSpeedSelector(
                                currentRate: playback.playbackRate ?? 1.0,
                                tint: accent,
                                compact: true
                            ) { rate in
                                Task { await media.setPlaybackSpeed(rate, for: playback) }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No active media detected")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Supports Spotify, Apple Music, QuickTime, Chrome, Safari, Firefox, and YouTube Music.")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(2)
                    Spacer(minLength: 2)
                    HStack(spacing: 6) {
                        if !media.isEnabled {
                            IslandPillButton(title: "Enable Detection", symbol: "play.circle.fill", prominent: true, tint: accent) {
                                media.enable()
                            }
                        } else {
                            IslandPillButton(title: "Open Media Hub", symbol: "play.rectangle.fill", tint: accent) {
                                controller.openMediaHub()
                            }
                        }
                    }
                }
            }
        }
    }

    private var weatherCard: some View {
        let unit = settingsStore.settings.weatherUnit
        return IslandHUDCard(
            title: "Weather",
            symbol: weather.snapshot.map { WeatherCode.symbol($0.current.weatherCode, isDay: $0.current.isDay) } ?? "cloud.sun.fill",
            badge: weather.snapshot?.locationName,
            tint: IslandPalette.cyan,
            onHeaderTap: { controller.openWeather() }
        ) {
            if let snapshot = weather.snapshot {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: WeatherCode.symbol(snapshot.current.weatherCode, isDay: snapshot.current.isDay))
                            .font(.system(size: 26))
                            .foregroundStyle(WeatherCode.tint(snapshot.current.weatherCode))
                            .symbolRenderingMode(.multicolor)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(snapshot.current.temperatureCelsius.temperature(in: unit))
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Text(WeatherCode.description(snapshot.current.weatherCode))
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.68))
                        }
                    }
                    Spacer(minLength: 2)
                    HStack(spacing: 10) {
                        Label("\(snapshot.current.humidity)%", systemImage: "humidity")
                        Label("\(Int(round(snapshot.current.windSpeedKPH))) km/h", systemImage: "wind")
                        Spacer(minLength: 0)
                        Button {
                            Task { await weather.refresh(locationName: snapshot.locationName, latitude: snapshot.latitude, longitude: snapshot.longitude) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        .buttonStyle(.plain)
                    }
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.56))
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(weather.errorMessage ?? "Weather snapshot unavailable")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(2)
                    Spacer(minLength: 2)
                    IslandPillButton(title: "Refresh Weather", symbol: "arrow.clockwise", tint: IslandPalette.cyan) {
                        Task {
                            await weather.refresh(
                                locationName: settingsStore.settings.weatherLocationName,
                                latitude: settingsStore.settings.weatherLatitude,
                                longitude: settingsStore.settings.weatherLongitude
                            )
                        }
                    }
                }
            }
        }
    }

    private var calendarCard: some View {
        let upcoming = Array(calendar.upcomingEvents.prefix(2))
        return IslandHUDCard(
            title: "Calendar",
            symbol: "calendar",
            badge: Date().formatted(.dateTime.month(.abbreviated).day()),
            tint: IslandPalette.violet,
            onHeaderTap: { controller.openProductivity() }
        ) {
            if !calendar.hasAccess {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Connect Apple Calendar to preview meetings and reminders.")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(2)
                    Spacer(minLength: 2)
                    IslandPillButton(title: "Allow Calendar", symbol: "calendar.badge.plus", tint: IslandPalette.violet) {
                        Task { await calendar.requestAccess() }
                    }
                }
            } else if upcoming.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Clear schedule")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.88))
                    Text("No remaining events today or upcoming.")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(.white.opacity(0.5))
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(upcoming) { event in
                        HStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(event.calendarColor)
                                .frame(width: 3, height: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title)
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(event.isAllDay ? "All day" : event.start.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                                    .font(.system(size: 9, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.52))
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }

    private var systemCard: some View {
        let m = system.metrics
        return IslandHUDCard(
            title: "System Monitor",
            symbol: "cpu",
            badge: "Thermal: \(environment.thermalLabel)",
            tint: IslandPalette.cyan
        ) {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    metricGauge(label: "CPU", value: "\(Int(round(m.cpuPercent)))%", fraction: m.cpuPercent / 100, tint: accent)
                    metricGauge(label: "RAM", value: "\(Int(round(m.memoryPercent)))%", fraction: m.memoryPercent / 100, tint: IslandPalette.violet)
                    if let battery = m.batteryPercent {
                        metricGauge(
                            label: m.isCharging ? "CHG" : "BAT",
                            value: "\(battery)%",
                            fraction: Double(battery) / 100,
                            tint: m.isCharging ? .green : IslandPalette.cyan
                        )
                    }
                }
                HStack {
                    Text("Disk \(Int(round(m.diskUsedPercent)))% used")
                    Spacer()
                    Text("↓ \(formatRate(m.networkDownBytesPerSecond)) · ↑ \(formatRate(m.networkUpBytesPerSecond))")
                }
                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private var controlsCard: some View {
        let activeBT = bluetooth.activeAudioDevice ?? bluetooth.connectedDevices.first
        return IslandHUDCard(
            title: "Quick Controls",
            symbol: "slider.horizontal.3",
            badge: bluetooth.hasConnectedDevices ? "\(bluetooth.connectedDevices.count) BT" : "No BT",
            tint: accent
        ) {
            VStack(spacing: 7) {
                HStack(spacing: 7) {
                    Button { volume.toggleMute() } label: {
                        Image(systemName: volume.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(volume.isMuted ? Color.orange : .white.opacity(0.86))
                    }
                    .buttonStyle(.plain)
                    .disabled(!volume.isAvailable)
                    IslandVolumeSlider(value: volume.volume ?? 0, enabled: volume.isAvailable, tint: accent) { volume.setVolume($0) }
                    Text(volume.isAvailable ? "\(Int(round((volume.volume ?? 0) * 100)))%" : "--")
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.52))
                        .frame(width: 26, alignment: .trailing)
                }

                if environment.brightnessSupported, let brightness = environment.brightness {
                    HStack(spacing: 7) {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.yellow.opacity(0.9))
                        IslandVolumeSlider(value: brightness, enabled: true, tint: .yellow) {
                            environment.setBrightness($0)
                        }
                        Text("\(Int(round(brightness * 100)))%")
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.52))
                            .frame(width: 26, alignment: .trailing)
                    }
                }

                HStack(spacing: 6) {
                    // Wi-Fi chip
                    HStack(spacing: 4) {
                        Image(systemName: environment.connectivity.isOnline ? "wifi" : "wifi.slash")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(environment.connectivity.isOnline ? IslandPalette.cyan : .orange)
                        Text(environment.connectivity.wifiSSID ?? environment.connectivity.interfaceKind)
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(.white.opacity(0.07)))

                    // Bluetooth chip
                    Button {
                        if let activeBT, activeBT.canToggleConnection {
                            bluetooth.toggleConnection(for: activeBT)
                        } else {
                            bluetooth.openBluetoothSettings()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(bluetooth.hasConnectedDevices ? Color.green : Color.white.opacity(0.28))
                                .frame(width: 5, height: 5)
                            Image(systemName: activeBT?.category.symbol ?? "wave.3.right")
                                .font(.system(size: 9, weight: .semibold))
                            Text(activeBT?.name ?? "Bluetooth")
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white.opacity(0.82))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(.white.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var activityCard: some View {
        IslandHUDCard(
            title: "Activity Centre",
            symbol: "bolt.horizontal.circle.fill",
            badge: focus.isRunning ? focus.formattedTime : nil,
            tint: IslandPalette.violet,
            onHeaderTap: { controller.openProductivity() }
        ) {
            VStack(alignment: .leading, spacing: 6) {
                // Focus Timer Row
                HStack(spacing: 6) {
                    IslandProgressRing(progress: focus.progress, tint: focus.phase == .focus ? accent : .green, size: 16, lineWidth: 2)
                    Text("\(focus.phase.label) · \(focus.formattedTime)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer(minLength: 2)
                    Button(focus.isRunning ? "Pause" : "Start") {
                        if focus.isRunning { focus.pause() }
                        else {
                            focus.start(
                                workMinutes: settingsStore.settings.focusWorkMinutes,
                                breakMinutes: settingsStore.settings.focusBreakMinutes
                            )
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(accent.opacity(0.16)))
                }

                if let download = environment.primaryDownload {
                    HStack(spacing: 6) {
                        Image(systemName: download.isCompletedRecent ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(download.isCompletedRecent ? .green : IslandPalette.cyan)
                        Text(download.fileName)
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.84))
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text(download.formattedSpeed ?? download.formattedSize)
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                } else if let latestNote = events.recentHistory.first {
                    HStack(spacing: 6) {
                        Image(systemName: latestNote.symbol)
                            .font(.system(size: 9.5))
                            .foregroundStyle(accent)
                        Text("\(latestNote.title): \(latestNote.message)")
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }
                } else {
                    Text("No active downloads or pending alerts. \(agent.activities.count) recent agent logs.")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(.white.opacity(0.48))
                        .lineLimit(2)
                }
            }
        }
    }

    private var aiCard: some View {
        IslandHUDCard(
            title: "MacPilot AI",
            symbol: "sparkles",
            badge: chat.isStreaming ? "Thinking…" : settingsStore.settings.activeAIProvider.rawValue,
            tint: IslandPalette.violet,
            onHeaderTap: { controller.openAIWorkspace() }
        ) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    TextField("Ask MacPilot AI or give a command…", text: Binding(
                        get: { quickPrompt },
                        set: { quickPrompt = $0 }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.07)))
                    .onSubmit { submitQuickAI() }

                    Button(action: submitQuickAI) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 19))
                            .foregroundStyle(quickPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .white.opacity(0.25) : accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(quickPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                HStack(spacing: 5) {
                    suggestionChip("Summarize today")
                    suggestionChip("System health")
                    if media.nowPlaying != nil {
                        suggestionChip("About this track")
                    }
                    Spacer(minLength: 0)
                }

                if let recent = agent.activities.first {
                    Text("Last activity: \(recent.title)")
                        .font(.system(size: 8.5, design: .rounded))
                        .foregroundStyle(.white.opacity(0.48))
                        .lineLimit(1)
                } else if let lastMsg = chat.messages.last(where: { $0.role == .assistant && !$0.content.isEmpty }) {
                    Text(lastMsg.content)
                        .font(.system(size: 9, design: .rounded))
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(1)
                }
            }
        }
    }

    private func suggestionChip(_ text: String) -> some View {
        Button {
            quickPrompt = text
            submitQuickAI()
        } label: {
            Text(text)
                .font(.system(size: 8.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(.white.opacity(0.07)))
        }
        .buttonStyle(.plain)
    }

    private func submitQuickAI() {
        let trimmed = quickPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        quickPrompt = ""
        chat.draft = trimmed
        chat.send()
        controller.openAIWorkspace()
    }

    private func metricGauge(label: String, value: String, fraction: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 2)
                Text(value)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule().fill(tint).frame(width: max(3, proxy.size.width * min(1, max(0, fraction))))
                }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: .infinity)
    }

    private func formatRate(_ bytesPerSec: Double) -> String {
        if bytesPerSec < 1024 { return "0 KB/s" }
        return "\(ByteCountFormatter.string(fromByteCount: Int64(bytesPerSec), countStyle: .file))/s"
    }
}
