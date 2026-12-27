import SwiftUI

struct IslandExpandedView: View {
    @ObservedObject var controller: DynamicIslandController
    @ObservedObject var media: MediaService
    @ObservedObject var videoActivity: VideoActivityManager
    @ObservedObject var communication: CommunicationManager
    @ObservedObject var volume: SystemVolumeController
    @ObservedObject var bluetooth: BluetoothMonitor
    @ObservedObject var environment: IslandLiveEnvironment
    @ObservedObject var weather: WeatherService
    @ObservedObject var system: SystemMonitor
    @ObservedObject var focus: FocusTimer
    @ObservedObject var settingsStore: SettingsStore

    let accent: Color
    let isTucked: Bool
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let earFlare: CGFloat

    private var intensity: IslandAnimationIntensity { settingsStore.settings.activeDynamicIslandAnimationIntensity }
    private var animationsEnabled: Bool { settingsStore.settings.animationsEnabled && !settingsStore.settings.reduceMotion }

    var body: some View {
        VStack(spacing: 0) {
            topHeader
            if let call = communication.currentCall, call.phase == .incoming {
                IncomingCallView(
                    call: call,
                    communication: communication,
                    accent: accent,
                    onOpenApp: { communication.focusCurrentCallApp() }
                )
            } else if let call = communication.currentCall, call.phase.isLive, controller.expandedTab == .media {
                ActiveCallView(
                    call: call,
                    communication: communication,
                    accent: accent,
                    onOpenApp: { communication.focusCurrentCallApp() }
                )
            } else if controller.expandedTab == .media, videoActivity.isVideoPrioritized, let video = videoActivity.primaryVideo {
                expandedVideoPreviewCard(video)
            } else if let playback = videoActivity.effectivePlayback, controller.expandedTab == .media {
                expandedMediaBody(playback)
            } else {
                expandedContextBody
            }
        }
        .frame(width: controller.targetSize.width, height: controller.targetSize.height, alignment: .top)
    }

    private var topHeader: some View {
        let btConnected = bluetooth.hasConnectedDevices
        let activeBT = bluetooth.activeAudioDevice ?? bluetooth.connectedDevices.first
        let headerHeight: CGFloat = isTucked ? max(34, notchHeight) : 34
        let liveCall = communication.currentCall?.phase.isLive == true ? communication.currentCall : nil
        let hasMedia = videoActivity.effectivePlayback != nil || liveCall != nil
        let mediaLabel = liveCall != nil ? "Call" : (videoActivity.isVideoPrioritized ? "Video" : "Media")
        let mediaSymbol = liveCall?.provider.symbol ?? (videoActivity.isVideoPrioritized ? "play.tv.fill" : "play.fill")

        return Group {
            if isTucked {
                let sideWidth = max(118, (controller.targetSize.width - notchWidth) / 2 - earFlare)
                HStack(spacing: 0) {
                    HStack(spacing: 5) {
                        if hasMedia {
                            IslandHeaderTab(
                                title: mediaLabel,
                                symbol: mediaSymbol,
                                selected: controller.expandedTab == .media,
                                tint: videoActivity.isVideoPrioritized ? Color(hex: videoActivity.primaryVideo?.platform.accentHex ?? settingsStore.settings.accentHex) : accent
                            ) { controller.selectExpandedTab(.media) }
                        }
                        if videoActivity.hasBothMusicAndVideo {
                            IslandHeaderTab(
                                title: videoActivity.isVideoPrioritized ? "Music" : "Video",
                                symbol: videoActivity.isVideoPrioritized ? "music.note" : "play.tv",
                                selected: false,
                                tint: accent
                            ) {
                                controller.selectExpandedTab(.media)
                                videoActivity.toggleMediaFocus()
                            }
                        } else {
                            IslandHeaderTab(
                                title: btConnected ? "BT \(bluetooth.connectedDevices.count)" : "Devices",
                                symbol: activeBT?.category.symbol ?? "wave.3.right",
                                selected: controller.expandedTab == .devices || !hasMedia,
                                tint: btConnected ? .green : accent
                            ) { controller.selectExpandedTab(.devices) }
                        }
                    }
                    .padding(.leading, 8)
                    .frame(width: sideWidth, alignment: .leading)

                    Spacer(minLength: notchWidth)

                    HStack(spacing: 6) {
                        statusVitalsChip
                        Spacer(minLength: 2)
                        if videoActivity.hasBothMusicAndVideo {
                            IslandIconButton(
                                symbol: activeBT?.category.symbol ?? "wave.3.right",
                                active: controller.expandedTab == .devices,
                                tint: btConnected ? .green : accent,
                                help: "Bluetooth & Devices"
                            ) { controller.selectExpandedTab(controller.expandedTab == .devices ? .media : .devices) }
                        }
                        IslandIconButton(
                            symbol: "square.grid.2x2.fill",
                            tint: accent,
                            help: "Open Command Centre"
                        ) { controller.openCommandCentre() }
                        IslandIconButton(
                            symbol: controller.isPinned ? "pin.fill" : "pin",
                            active: controller.isPinned,
                            tint: accent,
                            help: controller.isPinned ? "Unpin" : "Pin open"
                        ) { controller.togglePinned() }
                    }
                    .padding(.trailing, 8)
                    .frame(width: sideWidth, alignment: .trailing)
                }
                .padding(.horizontal, earFlare)
                .frame(height: headerHeight)
            } else {
                HStack(spacing: 6) {
                    if hasMedia {
                        IslandHeaderTab(
                            title: mediaLabel,
                            symbol: mediaSymbol,
                            selected: controller.expandedTab == .media,
                            tint: accent
                        ) { controller.selectExpandedTab(.media) }
                    }
                    if videoActivity.hasBothMusicAndVideo {
                        IslandHeaderTab(
                            title: videoActivity.isVideoPrioritized ? "Music" : "Video",
                            symbol: videoActivity.isVideoPrioritized ? "music.note" : "play.tv",
                            selected: false,
                            tint: accent
                        ) {
                            controller.selectExpandedTab(.media)
                            videoActivity.toggleMediaFocus()
                        }
                    }
                    IslandHeaderTab(
                        title: btConnected ? "Bluetooth (\(bluetooth.connectedDevices.count))" : "Devices",
                        symbol: activeBT?.category.symbol ?? "wave.3.right",
                        selected: controller.expandedTab == .devices || !hasMedia,
                        tint: btConnected ? .green : accent
                    ) { controller.selectExpandedTab(.devices) }
                    Spacer(minLength: 4)
                    statusVitalsChip
                    IslandIconButton(
                        symbol: "square.grid.2x2.fill",
                        tint: accent,
                        help: "Open Command Centre"
                    ) { controller.openCommandCentre() }
                    IslandIconButton(
                        symbol: controller.isPinned ? "pin.fill" : "pin",
                        active: controller.isPinned,
                        tint: accent,
                        help: controller.isPinned ? "Unpin" : "Pin open"
                    ) { controller.togglePinned() }
                }
                .padding(.horizontal, 14)
                .padding(.top, 6)
                .frame(height: headerHeight)
            }
        }
    }

    private var statusVitalsChip: some View {
        HStack(spacing: 5) {
            if let battery = system.metrics.batteryPercent {
                HStack(spacing: 2) {
                    Image(systemName: system.metrics.isCharging ? "bolt.fill" : "battery.75percent")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(system.metrics.isCharging ? .green : .white.opacity(0.72))
                    Text("\(battery)%")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.76))
                }
            }
            Text("\(Int(round(system.metrics.cpuPercent)))% CPU")
                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                .foregroundStyle(IslandPalette.cyan.opacity(0.85))
        }
    }

    private func expandedVideoPreviewCard(_ video: VideoActivity) -> some View {
        let platformColor = Color(hex: video.platform.accentHex)
        let activeBT = bluetooth.activeAudioDevice
        return VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                // Clickable video thumbnail/preview bringing original browser tab or app to foreground
                Button {
                    Task { await videoActivity.focusVideoWindow() }
                } label: {
                    ZStack(alignment: .topLeading) {
                        ArtworkView(
                            url: video.thumbnailURL,
                            bundleIdentifier: video.bundleIdentifier,
                            size: 162,
                            symbol: video.platform.symbol
                        )
                        .frame(width: 162, height: 102)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(.white.opacity(0.16), lineWidth: 0.7)
                        )
                        .shadow(color: platformColor.opacity(video.isPlaying ? 0.30 : 0.08), radius: 14, y: 5)

                        HStack(spacing: 4) {
                            Circle()
                                .fill(video.isLive ? Color.red : (video.isPlaying ? platformColor : Color.orange))
                                .frame(width: 5, height: 5)
                            Text(video.isLive ? "\(video.platform.label.uppercased()) · LIVE" : video.platform.label.uppercased())
                                .font(.system(size: 7, weight: .heavy, design: .rounded))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.76), in: Capsule())
                        .padding(7)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if video.isPlaying {
                            ReactiveAudioSpectrum(active: true, tint: .white, barCount: 4, maxHeight: 13)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .padding(6)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help("Click to jump to \(video.sourceDisplayName)")
                .islandStaggered(index: 0, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        IslandTag(text: video.sourceDisplayName, tint: platformColor)
                        if videoActivity.videoSessions.count > 1,
                           let currentIdx = videoActivity.videoSessions.firstIndex(where: { $0.id == video.id }) {
                            Button {
                                let nextIdx = (currentIdx + 1) % videoActivity.videoSessions.count
                                videoActivity.selectVideo(id: videoActivity.videoSessions[nextIdx].id)
                            } label: {
                                Text("Tab \(currentIdx + 1)/\(videoActivity.videoSessions.count)")
                                    .font(.system(size: 8, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.78))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .background(Capsule().fill(.white.opacity(0.09)))
                            }
                            .buttonStyle(.plain)
                            .help("Switch active browser video tab")
                        }
                        Spacer(minLength: 2)
                    }

                    Button {
                        Task { await videoActivity.focusVideoWindow() }
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(video.title)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .minimumScaleFactor(0.85)
                            Text(video.subtitle)
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Click to bring video window to foreground")

                    Spacer(minLength: 2)

                    if video.isLive {
                        VStack(spacing: 4) {
                            Capsule()
                                .fill(LinearGradient(colors: [Color.red, platformColor], startPoint: .leading, endPoint: .trailing))
                                .frame(height: 3)
                            HStack(spacing: 5) {
                                Circle().fill(Color.red).frame(width: 5.5, height: 5.5)
                                Text("LIVE STREAM")
                                    .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                                    .tracking(0.5)
                                    .foregroundStyle(.white.opacity(0.88))
                                Spacer()
                                Text(video.isPlaying ? "Playing" : "Paused")
                                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                        }
                        .padding(.vertical, 2)
                    } else {
                        TimelineView(.periodic(from: .now, by: video.isPlaying ? 1.0 : 60.0)) { context in
                            let livePosition = IslandTime.effectivePosition(for: video.playback, at: context.date)
                            let liveProgress: Double = {
                                guard let livePosition, let duration = video.duration, duration > 0 else {
                                    return video.progress ?? 0
                                }
                                return min(1, max(0, livePosition / duration))
                            }()
                            VStack(spacing: 0) {
                                IslandScrubber(
                                    progress: liveProgress,
                                    duration: video.duration ?? 0,
                                    enabled: video.canSeek && video.duration != nil,
                                    tint: platformColor
                                ) { fraction in
                                    Task { await videoActivity.seek(toFraction: fraction) }
                                }
                                HStack {
                                    Text(IslandTime.format(livePosition))
                                    Spacer()
                                    Text(IslandTime.format(video.duration))
                                }
                                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.46))
                                .padding(.top, -3)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        if !video.isLive {
                            IslandTransportButton(symbol: "gobackward.10", enabled: video.canSeek, tint: platformColor, help: "Back 10 seconds") {
                                Task { await videoActivity.seek(by: -10) }
                            }
                        }
                        IslandTransportButton(
                            symbol: video.isPlaying ? "pause.fill" : "play.fill",
                            prominent: true,
                            enabled: video.canPlayPause,
                            tint: platformColor,
                            help: video.isPlaying ? "Pause video" : "Play video"
                        ) { Task { await videoActivity.togglePlayPause() } }
                        if !video.isLive {
                            IslandTransportButton(symbol: "goforward.10", enabled: video.canSeek, tint: platformColor, help: "Forward 10 seconds") {
                                Task { await videoActivity.seek(by: 10) }
                            }
                        }

                        if video.canMute {
                            IslandIconButton(
                                symbol: video.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                active: video.isMuted,
                                tint: .orange,
                                help: video.isMuted ? "Unmute video" : "Mute video"
                            ) { Task { await videoActivity.toggleMute() } }
                        }

                        if video.canFullscreen {
                            IslandIconButton(
                                symbol: video.isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                active: video.isFullscreen,
                                tint: platformColor,
                                help: "Toggle fullscreen"
                            ) { Task { await videoActivity.toggleFullscreen() } }
                        }

                        Spacer(minLength: 0)

                        Button {
                            Task { await videoActivity.focusVideoWindow() }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.forward.app")
                                    .font(.system(size: 9, weight: .semibold))
                                Text("Return")
                                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                            }
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 8)
                            .frame(height: 25)
                            .background(Capsule().fill(.white.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                        .help("Return to video tab / window")
                    }

                    if video.canAdjustSpeed {
                        HStack(spacing: 6) {
                            Text("SPEED")
                                .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                                .tracking(0.6)
                                .foregroundStyle(.white.opacity(0.42))
                            IslandSpeedSelector(
                                currentRate: video.playbackRate ?? 1.0,
                                tint: platformColor,
                                compact: true
                            ) { rate in
                                Task { await videoActivity.setPlaybackSpeed(rate) }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .islandStaggered(index: 1, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)
            }

            // Contextual footer bar
            HStack(spacing: 8) {
                Button { volume.toggleMute() } label: {
                    Image(systemName: volume.isMuted ? "speaker.slash.fill" : speakerSymbol(for: volume.volume ?? 0))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(volume.isMuted ? Color.orange : Color.white.opacity(0.85))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(!volume.isAvailable)
                IslandVolumeSlider(value: volume.volume ?? 0, enabled: volume.isAvailable, tint: accent) { volume.setVolume($0) }
                Text("\(Int(round((volume.volume ?? 0) * 100)))%")
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.46))
                    .frame(width: 28, alignment: .trailing)

                contextualMiniChip(activeBT: activeBT)
            }
            .islandStaggered(index: 2, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)
        }
        .padding(.horizontal, isTucked ? (earFlare + 16) : 16)
        .padding(.top, 10)
        .padding(.bottom, 13)
        .frame(maxHeight: .infinity)
    }

    private func expandedMediaBody(_ playback: MediaPlayback) -> some View {
        let isVideo = playback.contentKind == .video
        let activeBT = bluetooth.activeAudioDevice

        return VStack(spacing: 11) {
            HStack(alignment: .center, spacing: 14) {
                Button { media.openCurrentSource() } label: {
                    ZStack(alignment: .topLeading) {
                        ArtworkView(
                            url: playback.artworkURL,
                            bundleIdentifier: playback.sourceBundleIdentifier,
                            size: isVideo ? 148 : 108,
                            symbol: playback.source.symbol
                        )
                        .frame(width: isVideo ? 152 : 108, height: isVideo ? 98 : 108)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(.white.opacity(0.14), lineWidth: 0.7)
                        )
                        .shadow(color: accent.opacity(playback.isPlaying ? 0.28 : 0.08), radius: 14, y: 5)

                        if isVideo {
                            HStack(spacing: 4) {
                                Circle().fill(Color.red).frame(width: 5, height: 5)
                                Text("VIDEO")
                                    .font(.system(size: 7, weight: .heavy, design: .rounded))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.72), in: Capsule())
                            .padding(7)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if playback.isPlaying {
                            ReactiveAudioSpectrum(active: true, tint: .white, barCount: 4, maxHeight: 13)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .padding(6)
                        }
                    }
                }
                .buttonStyle(.plain)
                .islandStaggered(index: 0, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        IslandTag(text: playback.sourceLabel, tint: accent)
                        Spacer(minLength: 4)
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text(context.date.formatted(.dateTime.weekday(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute()))
                                .font(.system(size: 8.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.42))
                        }
                    }
                    Text(playback.title)
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    Text(playback.artist)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.66))
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    TimelineView(.periodic(from: .now, by: playback.isPlaying ? 1.0 : 60.0)) { context in
                        let livePosition = IslandTime.effectivePosition(for: playback, at: context.date)
                        let liveProgress: Double = {
                            guard let livePosition, let duration = playback.duration, duration > 0 else {
                                return playback.progress ?? 0
                            }
                            return min(1, max(0, livePosition / duration))
                        }()
                        VStack(spacing: 0) {
                            IslandScrubber(
                                progress: liveProgress,
                                duration: playback.duration ?? 0,
                                enabled: playback.canSeek && playback.duration != nil,
                                tint: accent
                            ) { fraction in
                                Task { await media.seek(toFraction: fraction) }
                            }
                            HStack {
                                Text(IslandTime.format(livePosition))
                                Spacer()
                                Text(IslandTime.format(playback.duration))
                            }
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.46))
                            .padding(.top, -3)
                        }
                    }

                    HStack(spacing: 10) {
                        if playback.contentKind == .video {
                            IslandTransportButton(symbol: "gobackward.10", enabled: playback.canSeek, tint: accent, help: "Back 10 seconds") {
                                Task { await media.seek(by: -10) }
                            }
                        } else if playback.canSkip {
                            IslandTransportButton(symbol: "backward.fill", tint: accent, help: "Previous track") {
                                Task { await media.previous() }
                            }
                        }
                        IslandTransportButton(
                            symbol: playback.isPlaying ? "pause.fill" : "play.fill",
                            prominent: true,
                            enabled: playback.canPlayPause,
                            tint: accent,
                            help: playback.isPlaying ? "Pause" : "Play"
                        ) { Task { await media.togglePlayPause() } }
                        if playback.contentKind == .video {
                            IslandTransportButton(symbol: "goforward.10", enabled: playback.canSeek, tint: accent, help: "Forward 10 seconds") {
                                Task { await media.seek(by: 10) }
                            }
                        } else if playback.canSkip {
                            IslandTransportButton(symbol: "forward.fill", tint: accent, help: "Next track") {
                                Task { await media.next() }
                            }
                        }
                        Spacer(minLength: 0)
                        Button { controller.openCommandCentre() } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "square.grid.2x2")
                                    .font(.system(size: 9, weight: .semibold))
                                Text("Command")
                                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                            }
                            .foregroundStyle(.white.opacity(0.84))
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(Capsule().fill(.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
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
                                Task { await media.setPlaybackSpeed(rate) }
                            }
                        }
                        .padding(.top, 3)
                    }
                }
                .islandStaggered(index: 1, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)
            }

            // Contextual footer bar
            HStack(spacing: 8) {
                Button { volume.toggleMute() } label: {
                    Image(systemName: volume.isMuted ? "speaker.slash.fill" : speakerSymbol(for: volume.volume ?? 0))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(volume.isMuted ? Color.orange : Color.white.opacity(0.85))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(!volume.isAvailable)
                IslandVolumeSlider(value: volume.volume ?? 0, enabled: volume.isAvailable, tint: accent) { volume.setVolume($0) }
                Text("\(Int(round((volume.volume ?? 0) * 100)))%")
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.46))
                    .frame(width: 28, alignment: .trailing)

                contextualMiniChip(activeBT: activeBT)
            }
            .islandStaggered(index: 2, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)
        }
        .padding(.horizontal, isTucked ? (earFlare + 16) : 16)
        .padding(.top, 10)
        .padding(.bottom, 13)
        .frame(maxHeight: .infinity)
    }

    private var expandedContextBody: some View {
        let connected = bluetooth.connectedDevices
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                // Date, Time & Weather card
                VStack(alignment: .leading, spacing: 5) {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(context.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.55))
                        Text(context.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                    if let current = weather.snapshot?.current {
                        HStack(spacing: 5) {
                            Image(systemName: WeatherCode.symbol(current.weatherCode, isDay: current.isDay))
                                .font(.system(size: 11))
                                .foregroundStyle(WeatherCode.tint(current.weatherCode))
                            Text(current.temperatureCelsius.temperature(in: settingsStore.settings.weatherUnit))
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.9))
                            Text(WeatherCode.description(current.weatherCode))
                                .font(.system(size: 9.5, design: .rounded))
                                .foregroundStyle(.white.opacity(0.55))
                                .lineLimit(1)
                        }
                    } else {
                        Text(environment.connectivity.isOnline ? "\(environment.connectivity.interfaceKind) Online" : "Offline")
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundStyle(.white.opacity(0.52))
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(IslandPalette.cardFill.opacity(0.74)))
                .islandStaggered(index: 0, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)

                // Bluetooth & System card
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(bluetooth.hasConnectedDevices ? Color.green : Color.white.opacity(0.28))
                            .frame(width: 6, height: 6)
                        Text(bluetooth.hasConnectedDevices ? "\(connected.count) Bluetooth Connected" : "No Bluetooth Connected")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    if let primary = bluetooth.activeAudioDevice ?? connected.first {
                        HStack(spacing: 6) {
                            Image(systemName: primary.category.symbol)
                                .font(.system(size: 11))
                                .foregroundStyle(.green)
                            Text(primary.name)
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            if let pct = primary.bestBatteryPercent {
                                Text("\(pct)%")
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.green)
                            }
                        }
                    } else {
                        Text("Audio routed to \(volume.deviceName)")
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundStyle(.white.opacity(0.52))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    HStack(spacing: 8) {
                        Text("CPU \(Int(round(system.metrics.cpuPercent)))%")
                        Text("RAM \(Int(round(system.metrics.memoryPercent)))%")
                        if focus.isRunning {
                            Text("Focus \(focus.formattedTime)")
                                .foregroundStyle(accent)
                        }
                    }
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.56))
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(IslandPalette.cardFill.opacity(0.74)))
                .islandStaggered(index: 1, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)
            }
            .frame(height: 98)

            HStack(spacing: 8) {
                Button { volume.toggleMute() } label: {
                    Image(systemName: volume.isMuted ? "speaker.slash.fill" : speakerSymbol(for: volume.volume ?? 0))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(volume.isMuted ? Color.orange : Color.white.opacity(0.85))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(!volume.isAvailable)
                IslandVolumeSlider(value: volume.volume ?? 0, enabled: volume.isAvailable, tint: accent) { volume.setVolume($0) }
                Text(volume.isAvailable ? "\(Int(round((volume.volume ?? 0) * 100)))%" : "--")
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(width: 28, alignment: .trailing)
            }
            .islandStaggered(index: 2, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)

            HStack(spacing: 6) {
                IslandPillButton(title: "Command Centre", symbol: "square.grid.2x2.fill", prominent: true, tint: accent) {
                    controller.openCommandCentre()
                }
                if settingsStore.settings.isDynamicIslandImmersiveEnabled {
                    IslandPillButton(title: "Immersive", symbol: "sparkles.rectangle.stack", tint: IslandPalette.violet) {
                        controller.toggleImmersiveMode()
                    }
                }
                if !media.isEnabled {
                    IslandPillButton(title: "Enable Media", symbol: "play.circle.fill", tint: accent) {
                        media.enable()
                    }
                }
                Spacer(minLength: 0)
                IslandPillButton(title: "Settings", symbol: "gearshape.fill", tint: accent) {
                    controller.openSettings()
                }
            }
            .islandStaggered(index: 3, version: controller.activityVersion, intensity: intensity, enabled: animationsEnabled)
        }
        .padding(.horizontal, isTucked ? (earFlare + 16) : 16)
        .padding(.top, 10)
        .padding(.bottom, 13)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func contextualMiniChip(activeBT: BluetoothDeviceInfo?) -> some View {
        if focus.isRunning {
            Button { controller.openCommandCentre() } label: {
                HStack(spacing: 4) {
                    IslandProgressRing(progress: focus.progress, tint: accent, size: 12, lineWidth: 1.8)
                    Text(focus.formattedTime)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
        } else {
            Button { controller.selectExpandedTab(.devices) } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(activeBT != nil ? Color.green : Color.white.opacity(0.28))
                        .frame(width: 5, height: 5)
                    Image(systemName: activeBT?.category.symbol ?? "speaker.wave.2")
                        .font(.system(size: 9, weight: .semibold))
                    Text(activeBT?.name ?? "Built-in")
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .lineLimit(1)
                }
                .foregroundStyle(.white.opacity(0.76))
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 120)
        }
    }

    private func speakerSymbol(for value: Double) -> String {
        if value <= 0.001 { return "speaker.fill" }
        if value < 0.34 { return "speaker.wave.1.fill" }
        if value < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}
