import AppKit
import SwiftUI

struct MediaHubView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var media: MediaService
    @EnvironmentObject private var settingsStore: SettingsStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if !media.isEnabled {
                    disabledState
                } else {
                    nowPlayingCard
                    if !media.accessibilityTrusted { accessibilityBanner }
                    historySection
                }
            }
            .frame(maxWidth: 1050, alignment: .leading)
            .padding(.horizontal, 26)
            .padding(.top, 34)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            SectionHeading(title: "Media", subtitle: "System audio activity and current playback from supported players and browsers.")
            Spacer()
            HStack(spacing: 9) {
                if let checked = media.lastChecked {
                    Text("Checked \(checked.formatted(date: .omitted, time: .standard))")
                        .font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
                }
                Toggle("Media service", isOn: Binding(
                    get: { media.isEnabled },
                    set: { $0 ? media.enable() : media.disable() }
                ))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                Button { Task { await media.refreshNow() } } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(PillButtonStyle())
                .disabled(!media.isEnabled || media.isRefreshing)
            }
        }
    }

    private var disabledState: some View {
        VStack(spacing: 15) {
            Image(systemName: "play.slash.fill")
                .font(.system(size: 31, weight: .light)).foregroundStyle(.secondary)
            Text("Media detection is off").font(.system(size: 17, weight: .semibold, design: .rounded))
            Text("Enable it to detect whichever app is producing system audio. YouTube and YouTube Music use browser media sessions where available. Firefox video titles and player controls use Device Control and Data Access (called Accessibility on older macOS).")
                .font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
            Button("Enable Media Detection") { media.enable() }.buttonStyle(PillButtonStyle(prominent: true))
        }
        .frame(maxWidth: .infinity).frame(height: 280)
        .background(GlassBackground(cornerRadius: 18))
    }

    private var nowPlayingCard: some View {
        HStack(alignment: .top, spacing: 22) {
            ArtworkView(
                url: media.nowPlaying?.artworkURL,
                bundleIdentifier: media.nowPlaying?.sourceBundleIdentifier,
                size: 178,
                symbol: media.nowPlaying?.source.symbol ?? "music.note"
            )
            VStack(alignment: .leading, spacing: 12) {
                if let playback = media.nowPlaying {
                    HStack {
                        Label(playback.sourceLabel, systemImage: playback.source.symbol)
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(appModel.accentColor)
                        Spacer()
                        Circle().fill(playback.isPlaying ? Color.green : Color.orange).frame(width: 6, height: 6)
                        Text(playback.isPlaying ? "Playing" : "Paused")
                            .font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
                    }
                    Text(playback.title)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .lineLimit(2)
                    Text(playback.artist)
                        .font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                    if let album = playback.album {
                        Text(album).font(.system(size: 10, design: .rounded)).foregroundStyle(.tertiary)
                    }
                    if let progress = playback.progress {
                        VStack(spacing: 4) {
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(.primary.opacity(0.08))
                                    Capsule().fill(appModel.accentColor).frame(width: proxy.size.width * progress)
                                }
                            }.frame(height: 4)
                            HStack {
                                Text(timeText(playback.position))
                                Spacer()
                                Text(timeText(playback.duration))
                            }.font(.system(size: 8, design: .monospaced)).foregroundStyle(.tertiary)
                        }
                    }
                    if playback.canPlayPause || playback.canSkip {
                        HStack(spacing: 16) {
                            if playback.canSkip {
                                Button { Task { await media.previous() } } label: { Image(systemName: "backward.fill") }.buttonStyle(.plain)
                            }
                            if playback.canPlayPause {
                                Button { Task { await media.togglePlayPause() } } label: {
                                    Image(systemName: playback.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                        .font(.system(size: 33, weight: .light)).foregroundStyle(appModel.accentColor)
                                }.buttonStyle(.plain)
                            }
                            if playback.canSkip {
                                Button { Task { await media.next() } } label: { Image(systemName: "forward.fill") }.buttonStyle(.plain)
                            }
                            if playback.canAdjustSpeed {
                                Divider().frame(height: 16).padding(.horizontal, 4)
                                HStack(spacing: 4) {
                                    ForEach(MediaPlayback.speedPresets, id: \.self) { rate in
                                        let selected = abs((playback.playbackRate ?? 1.0) - rate) < 0.04
                                        Button(MediaPlayback.formatSpeed(rate)) {
                                            Task { await media.setPlaybackSpeed(rate) }
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 9.5, weight: selected ? .bold : .medium, design: .rounded))
                                        .foregroundStyle(selected ? .white : .secondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(selected ? appModel.accentColor : Color.primary.opacity(0.06)))
                                    }
                                }
                            }
                        }
                    } else if playback.sourceURL != nil || playback.sourceBundleIdentifier != nil {
                        HStack(spacing: 8) {
                            Button("Open Source") { media.openCurrentSource() }.buttonStyle(PillButtonStyle(prominent: true))
                            Text("Playback controls appear when the browser exposes them. MacPilot identifies active system audio with CoreAudio; macOS has no public API for universal track metadata.")
                                .font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
                        }
                    }
                } else {
                    EmptyStateView(symbol: "music.note.list", title: "Nothing detected", message: media.isRefreshing ? "Checking system audio and browser tabs…" : "Start playback in Firefox, Chrome, Safari, YouTube Music, Spotify, Music, or another media app.")
                        .frame(maxWidth: .infinity, minHeight: 175)
                }
                if let error = media.errorMessage { ErrorBanner(message: error) { Task { await media.refreshNow() } } }
            }
        }
        .padding(24)
        .background(GlassBackground(cornerRadius: 20))
    }

    private var accessibilityBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 16, weight: .medium)).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 3) {
            Text("Device Control and Data Access unlocks browser video details and playback controls")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
            Text("Enable MacPilot in System Settings > Privacy & Security > Device Control and Data Access (called Accessibility on older macOS), then click Refresh. If it is already enabled but this warning remains, turn the MacPilot switch off and on once, then quit and reopen MacPilot. macOS keeps this approval tied to the app signature.")
                    .font(.system(size: 8, design: .rounded)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Request Access") { media.requestAccessibilityPermission() }
                .buttonStyle(PillButtonStyle(prominent: true))
            Button("Settings") { media.openAccessibilitySettings() }
                .buttonStyle(PillButtonStyle())
        }
        .padding(14)
        .background(GlassBackground(cornerRadius: 14))
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("RECENTLY PLAYED").font(.system(size: 9, weight: .heavy, design: .rounded)).tracking(1.2).foregroundStyle(.secondary)
                Spacer()
                if !media.history.isEmpty {
                    Button("Clear History") { media.clearHistory() }.buttonStyle(.plain).font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
            if media.history.isEmpty {
                EmptyStateView(symbol: "clock.arrow.circlepath", title: "No listening history", message: "Tracks detected while media monitoring is enabled appear here.")
                    .frame(height: 150).frame(maxWidth: .infinity)
                    .background(.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 14))
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280, maximum: 370), spacing: 10)], spacing: 10) {
                    ForEach(media.history) { item in
                        Button { media.openHistory(item) } label: {
                            HStack(spacing: 10) {
                                ArtworkView(url: item.artworkURL, size: 48, symbol: "music.note")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).font(.system(size: 10, weight: .semibold, design: .rounded)).lineLimit(1)
                                    Text(item.artist).font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary).lineLimit(1)
                                    Text("\(item.source) · \(item.playedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.system(size: 7, design: .rounded)).foregroundStyle(.tertiary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(9)
                            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 11))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func timeText(_ value: TimeInterval?) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%d:%02d", Int(value) / 60, Int(value) % 60)
    }
}

struct ArtworkView: View {
    let url: URL?
    let bundleIdentifier: String?
    let size: CGFloat
    let symbol: String

    init(url: URL?, bundleIdentifier: String? = nil, size: CGFloat, symbol: String) {
        self.url = url
        self.bundleIdentifier = bundleIdentifier
        self.size = size
        self.symbol = symbol
    }

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase { image.resizable().scaledToFill() }
                    else { placeholder }
                }
            } else if let bundleIdentifier, let icon = Self.appIcon(bundleIdentifier) {
                ZStack {
                    LinearGradient(colors: [.secondary.opacity(0.16), .secondary.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(nsImage: icon)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.12)
                }
            } else { placeholder }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: min(18, size * 0.14), style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: min(18, size * 0.14)).strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [.secondary.opacity(0.18), .secondary.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: symbol).font(.system(size: size * 0.27, weight: .light)).foregroundStyle(.secondary)
        }
    }

    private static func appIcon(_ bundleIdentifier: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
