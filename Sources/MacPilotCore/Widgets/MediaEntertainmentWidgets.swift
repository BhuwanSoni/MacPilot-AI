import SwiftUI

// MARK: - 1. Audio Spectrum & Now Playing Visualizer Widget

struct AudioVisualizerWidget: View {
    @EnvironmentObject private var media: MediaService
    @Environment(\.auroraPalette) private var palette

    private var _audioClientsCount = State(initialValue: 0)
    private var audioClientsCount: Int {
        get { _audioClientsCount.wrappedValue }
        nonmutating set { _audioClientsCount.wrappedValue = newValue }
    }

    var body: some View {
        let playing = media.nowPlaying?.isPlaying == true
        TimelineView(.periodic(from: .now, by: playing ? 0.14 : 2.0)) { context in
            let phase = context.date.timeIntervalSince1970
            let bars: [Double] = (0..<18).map { i in
                guard playing else { return 0.14 }
                let n = abs(sin(phase * 4.2 + Double(i) * 0.55) * 0.55 + cos(phase * 2.8 - Double(i) * 0.32) * 0.35)
                return min(1.0, max(0.16, n))
            }

            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(palette.accentSecondary.opacity(0.18))
                        if let art = media.nowPlaying?.artworkURL {
                            AsyncImage(url: art) { img in
                                img.resizable().aspectRatio(contentMode: .fill)
                            } placeholder: {
                                Image(systemName: "waveform").foregroundStyle(palette.accentSecondary)
                            }
                        } else {
                            Image(systemName: playing ? "waveform" : "music.note")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(palette.accentSecondary)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(media.nowPlaying?.title.isEmpty == false ? media.nowPlaying!.title : "No Active Audio")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        Text(media.nowPlaying?.artist.isEmpty == false ? media.nowPlaying!.artist : "Apple Music · Spotify · Browsers")
                            .font(.system(size: 10, design: .rounded))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    AuroraBadgePill(
                        text: audioClientsCount > 0 ? "\(audioClientsCount) COREAUDIO" : (playing ? "LIVE" : "IDLE"),
                        tint: playing ? palette.cyanHighlight : palette.textTertiary
                    )
                }

                // Spectrum Bars
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { idx, level in
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [palette.cyanHighlight, idx % 2 == 0 ? palette.accentPrimary : palette.accentSecondary],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(maxWidth: .infinity)
                            .scaleEffect(x: 1, y: level, anchor: .bottom)
                            .animation(.easeOut(duration: 0.14), value: level)
                    }
                }
                .frame(height: 54)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(palette.surfaceBase.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))

                HStack(spacing: 12) {
                    Spacer()
                    Button { Task { await media.previous() } } label: {
                        Image(systemName: "backward.fill").font(.system(size: 13))
                    }
                    .buttonStyle(.plain)
                    .disabled(!(media.nowPlaying?.canSkip ?? false))

                    Button { Task { await media.togglePlayPause() } } label: {
                        Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(palette.cyanHighlight)
                    }
                    .buttonStyle(.plain)
                    .disabled(!(media.nowPlaying?.canPlayPause ?? false))

                    Button { Task { await media.next() } } label: {
                        Image(systemName: "forward.fill").font(.system(size: 13))
                    }
                    .buttonStyle(.plain)
                    .disabled(!(media.nowPlaying?.canSkip ?? false))
                    Spacer()
                }
            }
            .padding(14)
            .onChange(of: playing) { _, _ in
                audioClientsCount = SystemAudioMonitor.activeOutputClients()?.count ?? 0
            }
            .onAppear {
                audioClientsCount = SystemAudioMonitor.activeOutputClients()?.count ?? 0
            }
        }
    }
}

// MARK: - 2. Ambient Sound Synthesizer Widget

struct AmbientSoundWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                AuroraBadgePill(
                    text: desktop.isAmbientPlaying ? "AVAUDIO ACTIVE" : "SYNTHESIZER READY",
                    symbol: desktop.isAmbientPlaying ? "speaker.wave.2.fill" : "speaker.slash",
                    tint: desktop.isAmbientPlaying ? palette.cyanHighlight : palette.textSecondary
                )
                Spacer()
                Button {
                    desktop.toggleAmbientPlayback()
                } label: {
                    Label(desktop.isAmbientPlaying ? "Stop" : "Play Focus Audio", systemImage: desktop.isAmbientPlaying ? "stop.fill" : "play.fill")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
            }

            if let error = desktop.ambientError {
                ErrorBanner(message: error)
            }

            VStack(spacing: 8) {
                ForEach(AmbientSoundChannel.allCases) { channel in
                    let val = desktop.ambientLevels[channel] ?? 0
                    HStack(spacing: 9) {
                        Image(systemName: channel.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(val > 0.05 && desktop.isAmbientPlaying ? palette.cyanHighlight : palette.textSecondary)
                            .frame(width: 22)
                        Text(channel.rawValue)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 78, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { desktop.ambientLevels[channel] ?? 0 },
                                set: { desktop.ambientLevels[channel] = $0 }
                            ),
                            in: 0...1
                        )
                        Text("\(Int(val * 100))%")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                }
            }
            .padding(10)
            .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
        }
        .padding(14)
    }
}

// MARK: - 3. Video Activity Widget

struct VideoActivityDesktopWidget: View {
    @EnvironmentObject private var videoActivity: VideoActivityManager
    @EnvironmentObject private var media: MediaService
    @Environment(\.auroraPalette) private var palette

    private let speeds: [Double] = [0.5, 1.0, 1.25, 1.5, 2.0]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let video = videoActivity.primaryVideo {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(palette.surfaceBase)
                        if let art = video.thumbnailURL {
                            AsyncImage(url: art) { img in
                                img.resizable().aspectRatio(contentMode: .fill)
                            } placeholder: {
                                Image(systemName: "play.rectangle.fill").foregroundStyle(palette.cyanHighlight)
                            }
                        } else {
                            Image(systemName: "play.rectangle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(palette.cyanHighlight)
                        }
                    }
                    .frame(width: 66, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(video.title)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(2)
                        HStack(spacing: 6) {
                            AuroraBadgePill(text: video.platform.rawValue.uppercased(), tint: palette.accentSecondary)
                            Text(video.sourceDisplayName)
                                .font(.system(size: 9.5, design: .rounded))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    Spacer()
                }

                if let duration = video.playback.duration, duration > 0, let position = video.playback.position {
                    VStack(spacing: 3) {
                        ProgressView(value: min(1, max(0, position / duration)))
                            .tint(palette.cyanHighlight)
                        HStack {
                            Text(formatTime(position))
                            Spacer()
                            Text(formatTime(duration))
                        }
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(palette.textTertiary)
                    }
                }

                HStack(spacing: 6) {
                    Button {
                        Task { await media.togglePlayPause(for: video.playback) }
                    } label: {
                        Label(video.playback.isPlaying ? "Pause" : "Play", systemImage: video.playback.isPlaying ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))

                    Button {
                        Task { await media.toggleMute(for: video.playback) }
                    } label: {
                        Image(systemName: "speaker.slash.fill")
                    }
                    .buttonStyle(PillButtonStyle())

                    Button {
                        Task { await media.focusSourceWindow(for: video.playback) }
                    } label: {
                        Label("Focus Tab", systemImage: "arrow.up.forward.app")
                    }
                    .buttonStyle(PillButtonStyle())
                }

                if video.playback.canAdjustSpeed {
                    HStack(spacing: 4) {
                        Text("SPEED")
                            .font(.system(size: 8, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textTertiary)
                        ForEach(speeds, id: \.self) { rate in
                            let current = video.playback.playbackRate ?? 1.0
                            Button(String(format: rate == floor(rate) ? "%.0fx" : "%.2gx", rate)) {
                                Task { await media.setPlaybackSpeed(rate, for: video.playback) }
                            }
                            .buttonStyle(PillButtonStyle(prominent: abs(current - rate) < 0.05))
                        }
                    }
                }
            } else {
                AuroraStatusEmptyView(
                    symbol: "tv",
                    title: "No Active Video Playback",
                    message: "Start a video in YouTube, Netflix, Prime Video, Safari, Chrome, or Firefox to control playback here."
                )
            }
        }
        .padding(14)
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - 4. Recently Played Media Widget

struct RecentlyPlayedWidget: View {
    @EnvironmentObject private var media: MediaService
    @Environment(\.auroraPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                AuroraBadgePill(text: "\(media.history.count) PLAYED", symbol: "clock.arrow.circlepath", tint: palette.accentSecondary)
                Spacer()
                if !media.history.isEmpty {
                    Button("Clear") { media.clearHistory() }
                        .buttonStyle(PillButtonStyle())
                }
            }

            if media.history.isEmpty {
                AuroraStatusEmptyView(
                    symbol: "music.note.list",
                    title: "No Media History Yet",
                    message: "Played tracks from Apple Music, Spotify, and supported browsers appear here automatically."
                )
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(media.history.prefix(10)) { item in
                            HStack(spacing: 9) {
                                Image(systemName: MediaSource(rawValue: item.source)?.symbol ?? "music.note")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(palette.cyanHighlight)
                                    .frame(width: 24, height: 24)
                                    .background(palette.cyanHighlight.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text("\(item.artist.isEmpty ? item.source : item.artist) · \(item.playedAt.formatted(date: .omitted, time: .shortened))")
                                        .font(.system(size: 9, design: .rounded))
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6.5)
                            .background(palette.surfaceElevated.opacity(0.7), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
            }
        }
        .padding(14)
    }
}
