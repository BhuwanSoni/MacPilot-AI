import SwiftUI

struct DynamicIslandView: View {
    @ObservedObject var controller: DynamicIslandController
    @ObservedObject var media: MediaService
    @ObservedObject var videoActivity: VideoActivityManager
    @ObservedObject var communication: CommunicationManager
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

    private var accent: Color { Color(hex: settingsStore.settings.accentHex) }
    private var isPlaying: Bool { media.nowPlaying?.isPlaying == true }
    private var isTucked: Bool { controller.isTuckedInNotch }
    private var notchWidth: CGFloat { isTucked ? controller.notchMetrics.width : 0 }
    private var notchHeight: CGFloat { isTucked ? max(30, controller.notchMetrics.height) : 0 }

    private var bottomRadius: CGFloat {
        switch controller.level {
        case .micro:
            return controller.presentation == .banner ? 20 : (isTucked ? 14 : 18)
        case .expanded:
            return 24
        case .commandCentre:
            return 26
        case .immersive:
            return 28
        }
    }

    private var earFlare: CGFloat {
        guard isTucked else { return 0 }
        switch controller.level {
        case .micro: return 7
        case .expanded: return 10
        case .commandCentre: return 12
        case .immersive: return 14
        }
    }

    private var islandShape: DynamicNotchShape {
        DynamicNotchShape(topEarFlare: earFlare, bottomRadius: bottomRadius, isTucked: isTucked)
    }

    var body: some View {
        ZStack(alignment: .top) {
            surface
            levelContent
        }
        .frame(width: controller.targetSize.width, height: controller.targetSize.height, alignment: .top)
        .contentShape(Rectangle())
        .onHover { controller.setHovering($0) }
        .onExitCommand { controller.collapse() }
    }

    private var surface: some View {
        ZStack {
            if isTucked {
                Color.black
            } else {
                IslandPalette.deepSurface.opacity(0.97)
            }

            if controller.level > .micro {
                RadialGradient(
                    colors: [
                        accent.opacity(isPlaying ? 0.14 : 0.08),
                        IslandPalette.violet.opacity(controller.level == .immersive ? 0.08 : 0.03),
                        .clear
                    ],
                    center: .bottom,
                    startRadius: 20,
                    endRadius: controller.level == .immersive ? 460 : 280
                )
                .allowsHitTesting(false)
            }

            if !isTucked {
                islandShape
                    .stroke(
                        LinearGradient(
                            colors: [.white.opacity(0.20), .white.opacity(0.05), accent.opacity(0.24)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            } else if controller.level > .micro {
                islandShape
                    .stroke(.white.opacity(0.08), lineWidth: 0.6)
            }
        }
        .clipShape(islandShape)
        .shadow(
            color: .black.opacity(controller.level > .micro ? 0.68 : (isTucked ? 0.35 : 0.5)),
            radius: controller.level == .immersive ? 34 : (controller.level > .micro ? 24 : 10),
            x: 0,
            y: controller.level > .micro ? 12 : 4
        )
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var levelContent: some View {
        switch controller.level {
        case .micro:
            IslandMicroView(
                controller: controller,
                media: media,
                videoActivity: videoActivity,
                communication: communication,
                volume: volume,
                events: events,
                bluetooth: bluetooth,
                environment: environment,
                focus: focus,
                accent: accent,
                isTucked: isTucked,
                notchWidth: notchWidth,
                notchHeight: notchHeight,
                earFlare: earFlare
            )
            .transition(.opacity)
        case .expanded:
            IslandExpandedView(
                controller: controller,
                media: media,
                videoActivity: videoActivity,
                communication: communication,
                volume: volume,
                bluetooth: bluetooth,
                environment: environment,
                weather: weather,
                system: system,
                focus: focus,
                settingsStore: settingsStore,
                accent: accent,
                isTucked: isTucked,
                notchWidth: notchWidth,
                notchHeight: notchHeight,
                earFlare: earFlare
            )
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        case .commandCentre:
            IslandCommandCentreView(
                controller: controller,
                media: media,
                videoActivity: videoActivity,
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
                settingsStore: settingsStore,
                accent: accent,
                isTucked: isTucked,
                notchWidth: notchWidth,
                notchHeight: notchHeight,
                earFlare: earFlare
            )
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        case .immersive:
            IslandImmersiveView(
                controller: controller,
                media: media,
                videoActivity: videoActivity,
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
                settingsStore: settingsStore,
                accent: accent,
                isTucked: isTucked,
                notchWidth: notchWidth,
                notchHeight: notchHeight,
                earFlare: earFlare
            )
            .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
        }
    }
}
