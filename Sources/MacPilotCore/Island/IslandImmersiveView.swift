import SwiftUI

struct IslandImmersiveView: View {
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

    private var _aiCommand = State(initialValue: "")
    private var aiCommand: String {
        get { _aiCommand.wrappedValue }
        nonmutating set { _aiCommand.wrappedValue = newValue }
    }

    private var intensity: IslandAnimationIntensity { settingsStore.settings.activeDynamicIslandAnimationIntensity }
    private var animationsEnabled: Bool { settingsStore.settings.animationsEnabled && !settingsStore.settings.reduceMotion }

    var body: some View {
        VStack(spacing: 0) {
            immersiveHeader
            HStack(alignment: .top, spacing: 12) {
                heroShowcasePanel
                    .frame(width: 288)
                    .islandStaggered(index: 0, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)

                telemetryAndContextPanel
                    .frame(maxWidth: .infinity)
                    .islandStaggered(index: 1, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)

                activityAndAIPanel
                    .frame(width: 274)
                    .islandStaggered(index: 2, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)
            }
            .padding(.horizontal, isTucked ? (earFlare + 18) : 18)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .frame(maxHeight: .infinity)
        }
        .frame(width: controller.targetSize.width, height: controller.targetSize.height, alignment: .top)
    }

    private var immersiveHeader: some View {
        let headerHeight: CGFloat = isTucked ? max(36, notchHeight) : 40
        let activeBT = bluetooth.activeAudioDevice ?? bluetooth.connectedDevices.first
        return Group {
            if isTucked {
                let sideWidth = max(180, (controller.targetSize.width - notchWidth) / 2 - earFlare)
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        IslandHeaderTab(title: "Command", symbol: "square.grid.2x2", selected: false, tint: accent) {
                            controller.openCommandCentre()
                        }
                        IslandHeaderTab(title: "Immersive HUD", symbol: "sparkles.rectangle.stack", selected: true, tint: IslandPalette.violet) {}
                    }
                    .padding(.leading, 8)
                    .frame(width: sideWidth, alignment: .leading)

                    Spacer(minLength: notchWidth)

                    HStack(spacing: 7) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(bluetooth.hasConnectedDevices ? Color.green : Color.white.opacity(0.28))
                                .frame(width: 5, height: 5)
                            Text(activeBT?.name ?? "No Bluetooth")
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.74))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        IslandIconButton(symbol: controller.isPinned ? "pin.fill" : "pin", active: controller.isPinned, tint: accent, help: "Pin") {
                            controller.togglePinned()
                        }
                        IslandIconButton(symbol: "chevron.up", help: "Collapse") { controller.collapse() }
                    }
                    .padding(.trailing, 8)
                    .frame(width: sideWidth, alignment: .trailing)
                }
                .padding(.horizontal, earFlare)
                .frame(height: headerHeight)
            } else {
                HStack(spacing: 8) {
                    IslandHeaderTab(title: "Command Centre", symbol: "square.grid.2x2", selected: false, tint: accent) {
                        controller.openCommandCentre()
                    }
                    IslandHeaderTab(title: "Immersive HUD", symbol: "sparkles.rectangle.stack", selected: true, tint: IslandPalette.violet) {}
                    Spacer(minLength: 6)
                    Text(activeBT.map { "BT · \($0.name)" } ?? "No Bluetooth")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.65))
                    IslandIconButton(symbol: controller.isPinned ? "pin.fill" : "pin", active: controller.isPinned, tint: accent, help: "Pin") {
                        controller.togglePinned()
                    }
                    IslandIconButton(symbol: "chevron.up", help: "Collapse") { controller.collapse() }
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .frame(height: headerHeight)
            }
        }
    }

    private var heroShowcasePanel: some View {
        let activePlayback = videoActivity.effectivePlayback
        return VStack(alignment: .leading, spacing: 10) {
            if let playback = activePlayback {
                let isVideo = playback.contentKind == .video
                if videoActivity.hasBothMusicAndVideo {
                    HStack(spacing: 6) {
                        IslandHeaderTab(title: "Video", symbol: "play.tv.fill", selected: videoActivity.isVideoPrioritized, tint: accent) {
                            videoActivity.switchToVideo()
                        }
                        IslandHeaderTab(title: "Music", symbol: "music.note", selected: !videoActivity.isVideoPrioritized, tint: accent) {
                            videoActivity.switchToMusic()
                        }
                        Spacer(minLength: 0)
                    }
                }
                Button {
                    Task { await media.focusSourceWindow(for: playback) }
                } label: {
                    ZStack(alignment: .bottomLeading) {
                        ArtworkView(
                            url: playback.artworkURL,
                            bundleIdentifier: playback.sourceBundleIdentifier,
                            size: 260,
                            symbol: playback.source.symbol
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: isVideo ? 152 : 186)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(.white.opacity(0.14), lineWidth: 0.7)
                        )
                        .shadow(color: accent.opacity(playback.isPlaying ? 0.34 : 0.1), radius: 18, y: 8)

                        HStack(spacing: 6) {
                            IslandTag(text: isVideo ? "VIDEO · \(playback.sourceLabel)" : playback.sourceLabel, tint: accent)
                            Spacer()
                            ReactiveAudioSpectrum(active: playback.isPlaying, tint: .white, barCount: 10, maxHeight: 16)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(.black.opacity(0.55), in: Capsule())
                        }
                        .padding(10)
                    }
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    Text(playback.title)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(playback.artist)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.66))
                        .lineLimit(1)
                }

                TimelineView(.periodic(from: .now, by: playback.isPlaying ? 1.0 : 60.0)) { context in
                    let livePosition = IslandTime.effectivePosition(for: playback, at: context.date)
                    let liveProgress: Double = {
                        guard let livePosition, let duration = playback.duration, duration > 0 else {
                            return playback.progress ?? 0
                        }
                        return min(1, max(0, livePosition / duration))
                    }()
                    VStack(spacing: 0) {
                        IslandScrubber(progress: liveProgress, duration: playback.duration ?? 0, enabled: playback.canSeek && playback.duration != nil, tint: accent) { fraction in
                            Task { await media.seek(toFraction: fraction, for: playback) }
                        }
                        HStack {
                            Text(IslandTime.format(livePosition))
                            Spacer()
                            Text(IslandTime.format(playback.duration))
                        }
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.48))
                    }
                }

                HStack(spacing: 10) {
                    Spacer()
                    if playback.contentKind == .video {
                        IslandTransportButton(symbol: "gobackward.10", enabled: playback.canSeek, tint: accent, help: "Back 10s") {
                            Task { await media.seek(by: -10, for: playback) }
                        }
                    } else if playback.canSkip {
                        IslandTransportButton(symbol: "backward.fill", tint: accent, help: "Previous") {
                            Task { await media.previous() }
                        }
                    }
                    IslandTransportButton(symbol: playback.isPlaying ? "pause.fill" : "play.fill", prominent: true, enabled: playback.canPlayPause, tint: accent, help: "Play/Pause") {
                        Task { await media.togglePlayPause(for: playback) }
                    }
                    if playback.contentKind == .video {
                        IslandTransportButton(symbol: "goforward.10", enabled: playback.canSeek, tint: accent, help: "Forward 10s") {
                            Task { await media.seek(by: 10, for: playback) }
                        }
                    } else if playback.canSkip {
                        IslandTransportButton(symbol: "forward.fill", tint: accent, help: "Next") {
                            Task { await media.next() }
                        }
                    }
                    if playback.canMute {
                        IslandIconButton(symbol: playback.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", active: playback.isMuted, tint: .orange, help: playback.isMuted ? "Unmute" : "Mute") {
                            Task { await media.toggleMute(for: playback) }
                        }
                    }
                    if playback.canFullscreen {
                        IslandIconButton(symbol: playback.isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", active: playback.isFullscreen, tint: accent, help: "Fullscreen") {
                            Task { await media.toggleFullscreen(for: playback) }
                        }
                    }
                    Spacer()
                }

                if playback.canAdjustSpeed {
                    HStack(spacing: 6) {
                        Text("SPEED")
                            .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                            .tracking(0.6)
                            .foregroundStyle(.white.opacity(0.42))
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
            } else {
                // Atmospheric Ambient HUD when idle
                VStack(alignment: .leading, spacing: 10) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(context.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(IslandPalette.cyan)
                        Text(context.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second()))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                    Spacer(minLength: 4)
                    ReactiveAudioSpectrum(active: false, tint: accent, barCount: 16, maxHeight: 28, barWidth: 3, spacing: 4)
                        .frame(maxWidth: .infinity)
                    Spacer(minLength: 4)
                    Text("No active media playback. Start Spotify, Music, YouTube, or QuickTime to activate live visual showcase.")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                    HStack(spacing: 8) {
                        if !media.isEnabled {
                            IslandPillButton(title: "Enable Media", symbol: "play.circle.fill", prominent: true, tint: accent) {
                                media.enable()
                            }
                        } else {
                            IslandPillButton(title: "Media Hub", symbol: "play.rectangle.fill", prominent: true, tint: accent) {
                                controller.openMediaHub()
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(IslandPalette.cardFill.opacity(0.76)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.09), lineWidth: 0.65))
    }

    private var telemetryAndContextPanel: some View {
        let m = system.metrics
        return VStack(spacing: 10) {
            // System Telemetry
            IslandHUDCard(title: "System Telemetry", symbol: "cpu", badge: environment.thermalLabel, tint: IslandPalette.cyan) {
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        telemetryRing(title: "CPU", value: "\(Int(round(m.cpuPercent)))%", progress: m.cpuPercent / 100, tint: accent)
                        telemetryRing(title: "Memory", value: "\(Int(round(m.memoryPercent)))%", progress: m.memoryPercent / 100, tint: IslandPalette.violet)
                        if let battery = m.batteryPercent {
                            telemetryRing(title: m.isCharging ? "Charging" : "Battery", value: "\(battery)%", progress: Double(battery) / 100, tint: m.isCharging ? .green : IslandPalette.cyan)
                        }
                    }
                    HStack {
                        Text("Wi-Fi: \(environment.connectivity.wifiSSID ?? environment.connectivity.interfaceKind)")
                        Spacer()
                        Text("Disk Free \(ByteCountFormatter.string(fromByteCount: m.diskFreeBytes, countStyle: .file))")
                    }
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.54))
                }
            }
            .frame(height: 136)

            HStack(spacing: 10) {
                // Weather
                IslandHUDCard(title: "Weather", symbol: "cloud.sun.fill", tint: IslandPalette.cyan, onHeaderTap: { controller.openWeather() }) {
                    if let current = weather.snapshot?.current {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Image(systemName: WeatherCode.symbol(current.weatherCode, isDay: current.isDay))
                                    .font(.system(size: 20))
                                    .foregroundStyle(WeatherCode.tint(current.weatherCode))
                                Text(current.temperatureCelsius.temperature(in: settingsStore.settings.weatherUnit))
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                            }
                            Text(WeatherCode.description(current.weatherCode))
                                .font(.system(size: 9.5, design: .rounded))
                                .foregroundStyle(.white.opacity(0.65))
                            Text(weather.snapshot?.locationName ?? "")
                                .font(.system(size: 8.5, design: .rounded))
                                .foregroundStyle(.white.opacity(0.45))
                                .lineLimit(1)
                        }
                    } else {
                        Text("Weather unavailable")
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }

                // Calendar
                IslandHUDCard(title: "Up Next", symbol: "calendar", tint: IslandPalette.violet, onHeaderTap: { controller.openProductivity() }) {
                    if let nextEvent = calendar.upcomingEvents.first {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(nextEvent.title)
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                            Text(nextEvent.isAllDay ? "All day" : nextEvent.start.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                                .font(.system(size: 9.5, design: .rounded))
                                .foregroundStyle(IslandPalette.violet)
                        }
                    } else {
                        Text(calendar.hasAccess ? "No upcoming events" : "Calendar not connected")
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundStyle(.white.opacity(0.52))
                    }
                }
            }
            .frame(height: 116)

            // Quick Audio & Bluetooth strip
            IslandHUDCard(title: "Audio & Devices", symbol: "headphones", tint: .green) {
                HStack(spacing: 8) {
                    Button { volume.toggleMute() } label: {
                        Image(systemName: volume.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(volume.isMuted ? Color.orange : .white.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    IslandVolumeSlider(value: volume.volume ?? 0, enabled: volume.isAvailable, tint: accent) { volume.setVolume($0) }
                    Text("\(Int(round((volume.volume ?? 0) * 100)))%")
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(width: 28, alignment: .trailing)
                }
            }
        }
    }

    private var activityAndAIPanel: some View {
        VStack(spacing: 10) {
            IslandHUDCard(title: "Live Activities", symbol: "bolt.horizontal.circle.fill", tint: accent) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        IslandProgressRing(progress: focus.progress, tint: accent, size: 16, lineWidth: 2)
                        Text("\(focus.phase.label) · \(focus.formattedTime)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                        Spacer()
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
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                    }

                    if let dl = environment.primaryDownload {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(IslandPalette.cyan)
                            Text(dl.fileName)
                                .font(.system(size: 9.5, design: .rounded))
                                .foregroundStyle(.white.opacity(0.84))
                                .lineLimit(1)
                            Spacer()
                            Text(dl.formattedSpeed ?? dl.formattedSize)
                                .font(.system(size: 8.5, design: .monospaced))
                                .foregroundStyle(IslandPalette.cyan)
                        }
                    }

                    if bluetooth.hasConnectedDevices {
                        ForEach(bluetooth.connectedDevices.prefix(2)) { dev in
                            HStack(spacing: 5) {
                                Image(systemName: dev.category.symbol)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.green)
                                Text(dev.name)
                                    .font(.system(size: 9.5, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .lineLimit(1)
                                Spacer()
                                if let pct = dev.bestBatteryPercent {
                                    Text("\(pct)%")
                                        .font(.system(size: 8.5, design: .monospaced))
                                        .foregroundStyle(.green)
                                }
                            }
                        }
                    }
                }
            }
            .frame(height: 158)

            IslandHUDCard(title: "MacPilot AI", symbol: "sparkles", tint: IslandPalette.violet, onHeaderTap: { controller.openAIWorkspace() }) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        TextField("Command or ask AI…", text: Binding(
                            get: { aiCommand },
                            set: { aiCommand = $0 }
                        ))
                        .textFieldStyle(.plain)
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.08)))
                        .onSubmit { sendCommand() }

                        Button(action: sendCommand) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(aiCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .white.opacity(0.25) : accent)
                        }
                        .buttonStyle(.plain)
                    }

                    if let recent = agent.activities.first {
                        Text("Agent: \(recent.title)")
                            .font(.system(size: 9, design: .rounded))
                            .foregroundStyle(.white.opacity(0.56))
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        IslandPillButton(title: "Open AI", symbol: "sparkles", prominent: true, tint: IslandPalette.violet) {
                            controller.openAIWorkspace()
                        }
                        IslandPillButton(title: "Settings", symbol: "gearshape.fill", tint: accent) {
                            controller.openSettings()
                        }
                    }
                }
            }
        }
    }

    private func sendCommand() {
        let trimmed = aiCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        aiCommand = ""
        chat.draft = trimmed
        chat.send()
        controller.openAIWorkspace()
    }

    private func telemetryRing(title: String, value: String, progress: Double, tint: Color) -> some View {
        HStack(spacing: 7) {
            IslandProgressRing(progress: progress, tint: tint, size: 28, lineWidth: 3)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                Text(title)
                    .font(.system(size: 8.5, design: .rounded))
                    .foregroundStyle(.white.opacity(0.52))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
