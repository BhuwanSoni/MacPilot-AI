import SwiftUI

struct MediaWidget: View {
    @EnvironmentObject private var media: MediaService
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("Now Playing", systemImage: "play.circle.fill").font(.system(size: 11, weight: .semibold, design: .rounded))
                Spacer()
                Button { media.isEnabled ? media.disable() : media.enable() } label: {
                    Image(systemName: media.isEnabled ? "stop.circle" : "power")
                }
                .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.secondary)
                .help(media.isEnabled ? "Stop media detection" : "Enable media detection")
            }
            if !media.isEnabled {
                EmptyStateView(symbol: "play.slash", title: "Media detection is off", message: "Enable to identify the app producing system audio and read YouTube, YouTube Music, Spotify, or Music metadata.")
                Button("Enable Media") { media.enable() }.buttonStyle(PillButtonStyle(prominent: true)).frame(maxWidth: .infinity)
            } else if let playback = media.nowPlaying {
                HStack(spacing: 10) {
                    ArtworkView(
                        url: playback.artworkURL,
                        bundleIdentifier: playback.sourceBundleIdentifier,
                        size: 66,
                        symbol: playback.source.symbol
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(playback.title).font(.system(size: 11, weight: .semibold, design: .rounded)).lineLimit(2)
                        Text(playback.artist).font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary).lineLimit(1)
                        Text(playback.sourceLabel).font(.system(size: 7, design: .rounded)).foregroundStyle(appModel.accentColor).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                if let progress = playback.progress {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.primary.opacity(0.08))
                            Capsule().fill(appModel.accentColor).frame(width: proxy.size.width * progress)
                        }
                    }.frame(height: 3)
                }
                HStack(spacing: 15) {
                    if playback.canSkip { Button { Task { await media.previous() } } label: { Image(systemName: "backward.fill") }.buttonStyle(.plain) }
                    if playback.canPlayPause {
                        Button { Task { await media.togglePlayPause() } } label: {
                            Image(systemName: playback.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 27)).foregroundStyle(appModel.accentColor)
                        }.buttonStyle(.plain)
                    }
                    if playback.canSkip { Button { Task { await media.next() } } label: { Image(systemName: "forward.fill") }.buttonStyle(.plain) }
                    Spacer()
                    if playback.sourceURL != nil || playback.sourceBundleIdentifier != nil {
                        Button("Open") { media.openCurrentSource() }.buttonStyle(PillButtonStyle())
                    }
                }
                if playback.browserTarget != nil {
                    Text("Chrome metadata uses Media Session, tab titles, and JavaScript from Apple Events when enabled.")
                        .font(.system(size: 7, design: .rounded)).foregroundStyle(.tertiary)
                }
            } else {
                EmptyStateView(symbol: "music.note.list", title: "Nothing detected", message: media.isRefreshing ? "Checking system audio and browser tabs…" : "Start playback in Chrome, YouTube Music, Spotify, Music, or another audio app.")
            }
            if let error = media.errorMessage {
                Text(error).font(.system(size: 8, design: .rounded)).foregroundStyle(.orange).lineLimit(2)
            }
            if media.isEnabled && !media.accessibilityTrusted {
                Button("Grant Accessibility for track details") { media.requestAccessibilityPermission() }
                    .buttonStyle(.plain)
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundStyle(appModel.accentColor)
            }
            if !media.history.isEmpty {
                Divider().opacity(0.25)
                HStack {
                    Text("RECENT").font(.system(size: 7, weight: .heavy, design: .rounded)).tracking(0.8).foregroundStyle(.secondary)
                    Spacer()
                    Button("History") { appModel.selectedSection = .media }.buttonStyle(.plain).font(.system(size: 7)).foregroundStyle(appModel.accentColor)
                }
                ForEach(media.history.prefix(2)) { item in
                    HStack(spacing: 6) {
                        ArtworkView(url: item.artworkURL, size: 24, symbol: "music.note")
                        Text(item.title).font(.system(size: 8, design: .rounded)).lineLimit(1)
                        Spacer()
                        Text(item.playedAt.formatted(date: .omitted, time: .shortened)).font(.system(size: 7, design: .rounded)).foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(15)
    }
}
