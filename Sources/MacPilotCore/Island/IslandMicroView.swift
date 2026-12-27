import SwiftUI

struct IslandMicroView: View {
    @ObservedObject var controller: DynamicIslandController
    @ObservedObject var media: MediaService
    @ObservedObject var videoActivity: VideoActivityManager
    @ObservedObject var communication: CommunicationManager
    @ObservedObject var volume: SystemVolumeController
    @ObservedObject var events: IslandEventCenter
    @ObservedObject var bluetooth: BluetoothMonitor
    @ObservedObject var environment: IslandLiveEnvironment
    @ObservedObject var focus: FocusTimer

    let accent: Color
    let isTucked: Bool
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let earFlare: CGFloat

    var body: some View {
        switch controller.presentation {
        case .banner:
            if let banner = events.banner { bannerMicro(banner) } else { idleMicro }
        case .bluetooth:
            if let event = bluetooth.lastEvent { bluetoothMicro(event) } else { idleMicro }
        case .volume:
            volumeMicro
        case .incomingCall:
            if let call = communication.currentCall { incomingCallMicro(call) } else { idleMicro }
        case .activeCall:
            if let call = communication.currentCall { activeCallMicro(call) } else { idleMicro }
        case .callNotice:
            if let call = communication.recentCallNotice { callNoticeMicro(call) } else { idleMicro }
        case .call:
            callMicro
        case .download:
            if let item = environment.primaryDownload { downloadMicro(item) } else { idleMicro }
        case .playing, .paused:
            if videoActivity.isVideoPrioritized, let video = videoActivity.primaryVideo {
                videoMicro(video)
            } else if let playback = videoActivity.effectivePlayback {
                musicMicro(playback)
            } else {
                idleMicro
            }
        case .timer:
            timerMicro
        case .idle:
            idleMicro
        }
    }

    private var idleMicro: some View {
        let size = controller.targetSize
        let activeBT = bluetooth.activeAudioDevice ?? bluetooth.connectedDevices.first
        let btConnected = bluetooth.hasConnectedDevices

        return Button(action: { controller.handlePrimaryIslandTap() }) {
            if isTucked {
                let earWidth = max(40, (size.width - notchWidth) / 2 - earFlare)
                HStack(spacing: 0) {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(context.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()))
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.84))
                            .frame(width: earWidth, alignment: .center)
                    }

                    Spacer(minLength: notchWidth)

                    HStack(spacing: 4) {
                        Circle()
                            .fill(btConnected ? Color.green : Color.white.opacity(0.24))
                            .frame(width: 5, height: 5)
                        Image(systemName: activeBT?.category.symbol ?? "wave.3.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(btConnected ? Color.white.opacity(0.88) : Color.white.opacity(0.35))
                        if let pct = activeBT?.bestBatteryPercent {
                            Text("\(pct)%")
                                .font(.system(size: 9, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    .frame(width: earWidth, alignment: .center)
                }
                .padding(.horizontal, earFlare)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(accent)
                        .rotationEffect(.degrees(-8))
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(context.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()))
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.88))
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 4) {
                        Circle()
                            .fill(btConnected ? Color.green : Color.white.opacity(0.26))
                            .frame(width: 5, height: 5)
                        Image(systemName: activeBT?.category.symbol ?? "wave.3.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(btConnected ? Color.green : Color.white.opacity(0.42))
                    }
                }
                .padding(.horizontal, 12)
                .frame(width: size.width, height: size.height)
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .help("Hover to expand · Click for MacPilot Command Centre")
    }

    private func videoMicro(_ video: VideoActivity) -> some View {
        let size = controller.targetSize
        let progressVisible = video.progress != nil || video.isLive
        let platformColor = Color(hex: video.platform.accentHex)

        return Button(action: { controller.handlePrimaryIslandTap() }) {
            VStack(spacing: 0) {
                if isTucked {
                    let earWidth = max(66, (size.width - notchWidth) / 2 - earFlare)
                    HStack(spacing: 0) {
                        HStack(spacing: 6) {
                            showcaseThumb(video.playback, isVideo: true)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(video.title)
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.94))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Text(video.platform.label)
                                    .font(.system(size: 8, weight: .medium, design: .rounded))
                                    .foregroundStyle(platformColor.opacity(0.9))
                                    .lineLimit(1)
                            }
                        }
                        .padding(.leading, 5)
                        .padding(.trailing, 4)
                        .frame(width: earWidth, alignment: .leading)

                        Spacer(minLength: notchWidth)

                        HStack(spacing: 5) {
                            if video.isLive {
                                HStack(spacing: 3) {
                                    Circle().fill(Color.red).frame(width: 4.5, height: 4.5)
                                    Text("LIVE")
                                        .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                                        .foregroundStyle(.white)
                                }
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.red.opacity(0.28)))
                            }
                            if videoActivity.hasBothMusicAndVideo {
                                Image(systemName: "music.note")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                            if video.isMuted {
                                Image(systemName: "speaker.slash.fill")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.orange)
                            }
                            if video.canAdjustSpeed, let rate = video.playbackRate, abs(rate - 1.0) > 0.04 {
                                Text(MediaPlayback.formatSpeed(rate))
                                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(IslandPalette.cyan)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(IslandPalette.cyan.opacity(0.16)))
                            }
                            if video.isPlaying {
                                ReactiveAudioSpectrum(active: true, tint: platformColor, barCount: 4, maxHeight: 14)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(platformColor)
                                    .frame(width: 18, height: 18)
                                    .background(Circle().fill(platformColor.opacity(0.18)))
                            }
                        }
                        .padding(.trailing, 6)
                        .frame(width: earWidth, alignment: .trailing)
                    }
                    .padding(.horizontal, earFlare)
                    .frame(height: size.height - (progressVisible ? 4 : 0))
                } else {
                    HStack(spacing: 8) {
                        showcaseThumb(video.playback, isVideo: true)
                        Text(video.title)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.94))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        if video.isLive {
                            HStack(spacing: 3) {
                                Circle().fill(Color.red).frame(width: 4.5, height: 4.5)
                                Text("LIVE")
                                    .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.red.opacity(0.28)))
                        }
                        if video.isMuted {
                            Image(systemName: "speaker.slash.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.orange)
                        }
                        if video.isPlaying {
                            ReactiveAudioSpectrum(active: true, tint: platformColor, barCount: 4, maxHeight: 14)
                        } else {
                            Image(systemName: "play.fill")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(platformColor)
                                .frame(width: 18, height: 18)
                                .background(Circle().fill(platformColor.opacity(0.18)))
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: size.height - (progressVisible ? 4 : 0))
                }

                if video.isLive {
                    Capsule()
                        .fill(LinearGradient(colors: [Color.red, platformColor], startPoint: .leading, endPoint: .trailing))
                        .frame(height: 2)
                        .padding(.horizontal, isTucked ? (earFlare + 12) : 12)
                        .padding(.bottom, 2)
                } else if let progress = video.progress {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.10))
                            Capsule()
                                .fill(LinearGradient(colors: [platformColor, accent], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(2, proxy.size.width * min(1, max(0, progress))))
                        }
                    }
                    .frame(height: 2)
                    .padding(.horizontal, isTucked ? (earFlare + 12) : 12)
                    .padding(.bottom, 2)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(video.title) (\(video.sourceDisplayName)) — hover for preview")
    }

    private func musicMicro(_ playback: MediaPlayback) -> some View {
        let size = controller.targetSize
        let progressVisible = playback.progress != nil
        let isVideo = playback.contentKind == .video
        let activeBT = bluetooth.activeAudioDevice
        let extraActivities = max(0, controller.concurrentActivitiesCount - 1)

        return Button(action: { controller.handlePrimaryIslandTap() }) {
            VStack(spacing: 0) {
                if isTucked {
                    let earWidth = max(64, (size.width - notchWidth) / 2 - earFlare)
                    HStack(spacing: 0) {
                        HStack(spacing: 6) {
                            showcaseThumb(playback, isVideo: isVideo)
                            Text(playback.title)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.94))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .padding(.leading, 5)
                        .padding(.trailing, 4)
                        .frame(width: earWidth, alignment: .leading)

                        Spacer(minLength: notchWidth)

                        HStack(spacing: 5) {
                            if extraActivities > 0 {
                                Circle()
                                    .fill(IslandPalette.cyan)
                                    .frame(width: 4.5, height: 4.5)
                            }
                            if playback.canAdjustSpeed, let rate = playback.playbackRate, abs(rate - 1.0) > 0.04 {
                                Text(MediaPlayback.formatSpeed(rate))
                                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(IslandPalette.cyan)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(IslandPalette.cyan.opacity(0.16)))
                            }
                            if let activeBT {
                                Image(systemName: activeBT.category.symbol)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.green.opacity(0.9))
                            }
                            if playback.isPlaying {
                                ReactiveAudioSpectrum(active: true, tint: accent, barCount: 5, maxHeight: 15)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(accent)
                                    .frame(width: 19, height: 19)
                                    .background(Circle().fill(accent.opacity(0.18)))
                            }
                        }
                        .padding(.trailing, 6)
                        .frame(width: earWidth, alignment: .trailing)
                    }
                    .padding(.horizontal, earFlare)
                    .frame(height: size.height - (progressVisible ? 4 : 0))
                } else {
                    HStack(spacing: 8) {
                        showcaseThumb(playback, isVideo: isVideo)
                        Text(playback.title)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.94))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        if playback.canAdjustSpeed, let rate = playback.playbackRate, abs(rate - 1.0) > 0.04 {
                            Text(MediaPlayback.formatSpeed(rate))
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(IslandPalette.cyan)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(IslandPalette.cyan.opacity(0.16)))
                        }
                        if let activeBT {
                            Image(systemName: activeBT.category.symbol)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.green.opacity(0.9))
                        }
                        if playback.isPlaying {
                            ReactiveAudioSpectrum(active: true, tint: accent, barCount: 5, maxHeight: 15)
                        } else {
                            Image(systemName: "play.fill")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(accent)
                                .frame(width: 19, height: 19)
                                .background(Circle().fill(accent.opacity(0.18)))
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: size.height - (progressVisible ? 4 : 0))
                }

                if let progress = playback.progress {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.10))
                            Capsule()
                                .fill(LinearGradient(colors: [accent, IslandPalette.violet, IslandPalette.cyan], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(2, proxy.size.width * min(1, max(0, progress))))
                        }
                    }
                    .frame(height: 2)
                    .padding(.horizontal, isTucked ? (earFlare + 12) : 12)
                    .padding(.bottom, 2)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func showcaseThumb(_ playback: MediaPlayback, isVideo: Bool) -> some View {
        ZStack(alignment: .bottomTrailing) {
            ArtworkView(
                url: playback.artworkURL,
                bundleIdentifier: playback.sourceBundleIdentifier,
                size: isVideo ? 32 : 24,
                symbol: playback.source.symbol
            )
            .frame(width: isVideo ? 34 : 24, height: 22)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.6))
            .shadow(color: accent.opacity(playback.isPlaying ? 0.45 : 0.14), radius: 5)

            if isVideo && playback.isPlaying {
                Circle()
                    .fill(Color.red)
                    .frame(width: 5, height: 5)
                    .overlay(Circle().stroke(Color.black, lineWidth: 1))
                    .offset(x: 1, y: 1)
            }
        }
    }

    private func bluetoothMicro(_ event: BluetoothConnectionEvent) -> some View {
        let size = controller.targetSize
        let statusColor: Color = event.connected ? .green : .orange
        let statusText = event.connected ? "Connected" : "Disconnected"
        let detail = event.device.bestBatteryPercent.map { "\(statusText) · \($0)%" } ?? statusText

        return Button(action: {
            bluetooth.dismissEvent()
            controller.openCommandCentre()
        }) {
            if isTucked {
                let earWidth = max(60, (size.width - notchWidth) / 2 - earFlare)
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        ZStack {
                            Circle().fill(statusColor.opacity(0.20))
                            Image(systemName: event.device.category.symbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(statusColor)
                        }
                        .frame(width: 24, height: 24)
                        Text(event.device.name)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                    }
                    .padding(.leading, 5)
                    .frame(width: earWidth, alignment: .leading)

                    Spacer(minLength: notchWidth)

                    HStack(spacing: 5) {
                        Circle().fill(statusColor).frame(width: 6, height: 6)
                        Text(detail)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(statusColor)
                            .lineLimit(1)
                    }
                    .padding(.trailing, 6)
                    .frame(width: earWidth, alignment: .trailing)
                }
                .padding(.horizontal, earFlare)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(statusColor.opacity(0.20))
                        Image(systemName: event.device.category.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(statusColor)
                    }
                    .frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event.device.name)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(detail)
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .foregroundStyle(statusColor)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .frame(width: size.width, height: size.height)
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
    }

    private func downloadMicro(_ item: ActiveDownloadItem) -> some View {
        let size = controller.targetSize
        return Button(action: { controller.handlePrimaryIslandTap() }) {
            if isTucked {
                let earWidth = max(56, (size.width - notchWidth) / 2 - earFlare)
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(IslandPalette.cyan)
                        Text(item.fileName)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                    }
                    .padding(.leading, 5)
                    .frame(width: earWidth, alignment: .leading)

                    Spacer(minLength: notchWidth)

                    HStack(spacing: 4) {
                        Text(item.formattedSpeed ?? item.formattedSize)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IslandPalette.cyan)
                    }
                    .padding(.trailing, 6)
                    .frame(width: earWidth, alignment: .trailing)
                }
                .padding(.horizontal, earFlare)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(IslandPalette.cyan)
                    Text(item.fileName)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(item.formattedSpeed ?? item.formattedSize)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(IslandPalette.cyan)
                }
                .padding(.horizontal, 12)
                .frame(width: size.width, height: size.height)
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
    }

    private var timerMicro: some View {
        let size = controller.targetSize
        let timerColor: Color = focus.phase == .focus ? accent : .green
        return Button(action: { controller.handlePrimaryIslandTap() }) {
            if isTucked {
                let earWidth = max(50, (size.width - notchWidth) / 2 - earFlare)
                HStack(spacing: 0) {
                    HStack(spacing: 5) {
                        IslandProgressRing(progress: focus.progress, tint: timerColor, size: 16, lineWidth: 2)
                        Text(focus.phase.label)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(.leading, 6)
                    .frame(width: earWidth, alignment: .leading)

                    Spacer(minLength: notchWidth)

                    Text(focus.formattedTime)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(timerColor)
                        .padding(.trailing, 7)
                        .frame(width: earWidth, alignment: .trailing)
                }
                .padding(.horizontal, earFlare)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 8) {
                    IslandProgressRing(progress: focus.progress, tint: timerColor, size: 16, lineWidth: 2)
                    Text(focus.phase.label)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer(minLength: 4)
                    Text(focus.formattedTime)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(timerColor)
                }
                .padding(.horizontal, 12)
                .frame(width: size.width, height: size.height)
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
    }

    private func incomingCallMicro(_ call: CallActivity) -> some View {
        let size = controller.targetSize
        let providerColor = Color(hex: call.provider.accentHex)
        return Button(action: { controller.expand(activateKeyFocus: false) }) {
            if isTucked {
                let earWidth = max(66, (size.width - notchWidth) / 2 - earFlare)
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Image(systemName: call.mediaKind.symbol)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(providerColor, in: Circle())
                        VStack(alignment: .leading, spacing: 0) {
                            Text(call.callerName)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(call.appName)
                                .font(.system(size: 8, weight: .semibold, design: .rounded))
                                .foregroundStyle(providerColor)
                                .lineLimit(1)
                        }
                    }
                    .padding(.leading, 6)
                    .frame(width: earWidth, alignment: .leading)

                    Spacer(minLength: notchWidth)

                    HStack(spacing: 6) {
                        Image(systemName: "phone.down.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Color.red, in: Circle())
                        Image(systemName: call.mediaKind == .video ? "video.fill" : "phone.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Color.green, in: Circle())
                    }
                    .padding(.trailing, 7)
                    .frame(width: earWidth, alignment: .trailing)
                }
                .padding(.horizontal, earFlare)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 8) {
                    Image(systemName: call.provider.symbol)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(providerColor)
                    Text(call.callerName)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Circle().fill(Color.green).frame(width: 7, height: 7)
                    Text("Incoming")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.green)
                }
                .padding(.horizontal, 12)
                .frame(width: size.width, height: size.height)
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
    }

    private func activeCallMicro(_ call: CallActivity) -> some View {
        let size = controller.targetSize
        let tint: Color = call.isMuted ? .orange : Color(hex: call.provider.accentHex)
        return Button(action: { controller.expand(activateKeyFocus: false) }) {
            if isTucked {
                let earWidth = max(58, (size.width - notchWidth) / 2 - earFlare)
                HStack(spacing: 0) {
                    HStack(spacing: 5) {
                        Circle().fill(tint).frame(width: 7, height: 7)
                        Image(systemName: call.isMuted ? "mic.slash.fill" : call.provider.symbol)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(tint)
                        Text(call.callerName)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                    }
                    .padding(.leading, 6)
                    .frame(width: earWidth, alignment: .leading)

                    Spacer(minLength: notchWidth)

                    if call.phase == .active {
                        TimelineView(.periodic(from: .now, by: 1.0)) { context in
                            Text(call.formattedDuration(at: context.date))
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.green)
                                .padding(.trailing, 7)
                                .frame(width: earWidth, alignment: .trailing)
                        }
                    } else {
                        Text("Calling")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.orange)
                            .padding(.trailing, 7)
                            .frame(width: earWidth, alignment: .trailing)
                    }
                }
                .padding(.horizontal, earFlare)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 8) {
                    Circle().fill(tint).frame(width: 7, height: 7)
                    Text(call.callerName)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if call.phase == .active {
                        TimelineView(.periodic(from: .now, by: 1.0)) { context in
                            Text(call.formattedDuration(at: context.date))
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.green)
                        }
                    } else {
                        Text(call.phase.label)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.orange)
                    }
                }
                .padding(.horizontal, 12)
                .frame(width: size.width, height: size.height)
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
    }

    private func callNoticeMicro(_ call: CallActivity) -> some View {
        let size = controller.targetSize
        let isMissed = call.phase == .missed
        let color: Color = isMissed ? .red : .white.opacity(0.75)
        let title = isMissed ? "Missed Call" : (call.statusMessage ?? "Call Ended")
        return Button(action: { communication.dismissNotice() }) {
            HStack(spacing: 8) {
                Image(systemName: isMissed ? "phone.down.fill" : "phone.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(color)
                Text("\(title) · \(call.callerName)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var callMicro: some View {
        let size = controller.targetSize
        let label = environment.callState.appName ?? "Mic Active"
        return Button(action: { controller.handlePrimaryIslandTap() }) {
            if isTucked {
                let earWidth = max(54, (size.width - notchWidth) / 2 - earFlare)
                HStack(spacing: 0) {
                    HStack(spacing: 5) {
                        Circle().fill(Color.green).frame(width: 7, height: 7)
                        Image(systemName: "mic.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.green)
                        Text(label)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                    }
                    .padding(.leading, 6)
                    .frame(width: earWidth, alignment: .leading)

                    Spacer(minLength: notchWidth)

                    ReactiveAudioSpectrum(active: true, tint: .green, barCount: 4, maxHeight: 13)
                        .padding(.trailing, 7)
                        .frame(width: earWidth, alignment: .trailing)
                }
                .padding(.horizontal, earFlare)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 8) {
                    Circle().fill(Color.green).frame(width: 7, height: 7)
                    Text(label)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer(minLength: 4)
                    ReactiveAudioSpectrum(active: true, tint: .green, barCount: 4, maxHeight: 13)
                }
                .padding(.horizontal, 12)
                .frame(width: size.width, height: size.height)
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
    }

    private var volumeMicro: some View {
        let size = controller.targetSize
        let pct = Int(round((volume.volume ?? 0) * 100))
        return Button(action: { controller.handlePrimaryIslandTap() }) {
            if isTucked {
                let earWidth = max(46, (size.width - notchWidth) / 2 - earFlare)
                HStack(spacing: 0) {
                    HStack(spacing: 5) {
                        Image(systemName: volume.isMuted ? "speaker.slash.fill" : speakerSymbol(for: volume.volume ?? 0))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(volume.isMuted ? Color.orange : .white.opacity(0.92))
                        Text("\(pct)%")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.84))
                    }
                    .padding(.leading, 6)
                    .frame(width: earWidth, alignment: .leading)

                    Spacer(minLength: notchWidth)

                    IslandLevelBar(level: volume.isMuted ? 0 : (volume.volume ?? 0), tint: volume.isMuted ? .orange : accent, segments: 8)
                        .padding(.trailing, 6)
                        .frame(width: earWidth, alignment: .trailing)
                }
                .padding(.horizontal, earFlare)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 8) {
                    Image(systemName: volume.isMuted ? "speaker.slash.fill" : speakerSymbol(for: volume.volume ?? 0))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(volume.isMuted ? Color.orange : .white.opacity(0.9))
                        .frame(width: 16)
                    IslandLevelBar(level: volume.isMuted ? 0 : (volume.volume ?? 0), tint: volume.isMuted ? .orange : accent, segments: 12)
                    Text("\(pct)%")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.82))
                        .frame(width: 34, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .frame(width: size.width, height: size.height)
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
    }

    private func bannerMicro(_ banner: IslandBanner) -> some View {
        let tint = banner.tintHex.map { Color(hex: $0) } ?? accent
        let size = controller.targetSize
        return Button(action: { events.dismiss() }) {
            VStack(spacing: 0) {
                if isTucked { Spacer(minLength: max(28, notchHeight)) }
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(tint.opacity(0.22))
                        Image(systemName: banner.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                    .frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(banner.title)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Text(banner.message)
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundStyle(.white.opacity(0.66))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white.opacity(0.4))
                }
                .padding(.horizontal, isTucked ? (earFlare + 14) : 14)
                .padding(.bottom, isTucked ? 10 : 0)
                .frame(maxHeight: .infinity)
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func speakerSymbol(for value: Double) -> String {
        if value <= 0.001 { return "speaker.fill" }
        if value < 0.34 { return "speaker.wave.1.fill" }
        if value < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}
