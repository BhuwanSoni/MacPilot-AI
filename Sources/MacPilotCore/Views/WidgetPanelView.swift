import SwiftUI

struct WidgetPanelView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var widgetEngine: WidgetEngine
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var wallpaper: WallpaperStore
    @EnvironmentObject private var auroraTheme: AuroraThemeManager
    let instanceID: UUID

    private var _isHovered = State(initialValue: false)
    private var isHovered: Bool {
        get { _isHovered.wrappedValue }
        nonmutating set { _isHovered.wrappedValue = newValue }
    }
    private var _appeared = State(initialValue: false)
    private var appeared: Bool {
        get { _appeared.wrappedValue }
        nonmutating set { _appeared.wrappedValue = newValue }
    }

    private var instance: WidgetInstance? { widgetEngine.instance(id: instanceID) }

    var body: some View {
        if let instance {
            let palette = auroraTheme.currentPalette
            let accent = palette.resolvedAccent(overrideHex: instance.accentHex ?? settingsStore.settings.accentHex)
            let shape = RoundedRectangle(cornerRadius: MacPilotDesign.widgetCornerRadius, style: .continuous)
            let effectiveOpacity = instance.resolvedOpacity * settingsStore.settings.activeWidgetGlobalOpacity * widgetEngine.foregroundFadeAlpha

            Group {
                if instance.kind == .wallpaper {
                    WallpaperWidget()
                        .background(palette.surfaceBase.opacity(0.55))
                        .clipShape(shape)
                        .overlay {
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: [palette.borderRim, accent.opacity(0.28), palette.borderSubtle],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: isHovered ? 1.2 : 1.0
                            )
                        }
                } else {
                    content(for: instance, accent: accent, palette: palette)
                        .background {
                            AuroraWidgetSurface(
                                cornerRadius: MacPilotDesign.widgetCornerRadius,
                                accent: accent,
                                backgroundStyle: instance.resolvedBackgroundStyle,
                                opacityLevel: effectiveOpacity,
                                borderOpacity: instance.resolvedBorderOpacity,
                                shadowIntensity: instance.resolvedShadowIntensity,
                                showAmbientGlow: settingsStore.settings.isAuroraAmbientLightingEnabled,
                                isHovered: isHovered
                            )
                        }
                }
            }
            .clipShape(shape)
            .environment(\.auroraPalette, palette)
            .scaleEffect(appeared ? 1.0 : 0.96)
            .opacity(appeared ? effectiveOpacity : 0.0)
            .animation(.spring(response: 0.34, dampingFraction: 0.82), value: appeared)
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: isHovered)
            .animation(.easeOut(duration: 0.25), value: widgetEngine.foregroundFadeAlpha)
            .onAppear { appeared = true }
            .onHover { isHovered = $0 }
            .frame(minWidth: instance.kind.minimumSize.width, minHeight: instance.kind.minimumSize.height)
            .contextMenu {
                if instance.kind == .wallpaper {
                    Button("Next Photo") { wallpaper.next() }
                    Button(wallpaper.isPaused ? "Resume Slideshow" : "Pause Slideshow") { wallpaper.togglePause() }
                    Button("Add Photos…") { wallpaper.chooseImages() }
                    Button("Memories Settings") { appModel.selectedSection = .settings }
                    Divider()
                }
                Menu("Size Preset") {
                    ForEach(instance.kind.supportedSizes) { preset in
                        Button {
                            widgetEngine.applySizePreset(preset, to: instance.id)
                        } label: {
                            Label(
                                preset.title,
                                systemImage: instance.resolvedSizePreset == preset ? "checkmark" : "arrow.up.left.and.arrow.down.right"
                            )
                        }
                    }
                }
                Button(instance.resolvedLocked ? "Unlock Position" : "Lock Position") {
                    widgetEngine.toggleLock(id: instance.id)
                }
                Button(instance.resolvedPinnedOnTop ? "Unpin Above Windows" : "Pin Above Windows") {
                    widgetEngine.togglePinOnTop(id: instance.id)
                }
                Button("Customize Appearance…") { appModel.selectedSection = .widgets }
                Button("Reset All Positions") { widgetEngine.resetPositions() }
                Divider()
                Button("Hide Widget") { widgetEngine.setEnabled(id: instance.id, enabled: false) }
                Button("Remove Widget", role: .destructive) { widgetEngine.remove(id: instance.id) }
            }
        } else {
            AuroraStatusEmptyView(
                symbol: "questionmark.square.dashed",
                title: "Widget removed",
                message: "This panel can be closed."
            )
            .frame(width: 280, height: 220)
            .background {
                AuroraWidgetSurface(cornerRadius: MacPilotDesign.widgetCornerRadius)
            }
        }
    }

    private func content(for instance: WidgetInstance, accent: Color, palette: AuroraThemePalette) -> some View {
        VStack(spacing: 0) {
            ZStack {
                if !instance.resolvedLocked {
                    WindowDragArea()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        HStack(spacing: 2.5) {
                            ForEach(0..<3, id: \.self) { _ in
                                Capsule()
                                    .fill(palette.textTertiary.opacity(instance.resolvedLocked ? 0.25 : (isHovered ? 0.9 : 0.5)))
                                    .frame(width: 2, height: 9)
                            }
                        }
                        .accessibilityHidden(true)

                        ZStack {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(accent.opacity(0.16))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(accent.opacity(0.30), lineWidth: 0.6)
                                }
                            Image(systemName: instance.kind.symbol)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(accent)
                        }
                        .frame(width: 22, height: 22)

                        Text(instance.displayName)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)

                        if let group = instance.resolvedGroupName {
                            Text(group.uppercased())
                                .font(.system(size: 7.5, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.cyanHighlight)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(palette.cyanHighlight.opacity(0.12), in: Capsule())
                        }

                        Spacer(minLength: 8)
                    }
                    .allowsHitTesting(false)

                    HStack(spacing: 5) {
                        if instance.resolvedPinnedOnTop || isHovered {
                            Button {
                                widgetEngine.togglePinOnTop(id: instance.id)
                            } label: {
                                Image(systemName: instance.resolvedPinnedOnTop ? "pin.fill" : "pin")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(instance.resolvedPinnedOnTop ? palette.cyanHighlight : palette.textSecondary)
                                    .frame(width: 20, height: 20)
                                    .background(palette.surfaceSubtle, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .help(instance.resolvedPinnedOnTop ? "Unpin above windows" : "Pin above windows")
                        }

                        if instance.resolvedLocked || isHovered {
                            Button {
                                widgetEngine.toggleLock(id: instance.id)
                            } label: {
                                Image(systemName: instance.resolvedLocked ? "lock.fill" : "lock.open")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(instance.resolvedLocked ? palette.warmAccent : palette.textSecondary)
                                    .frame(width: 20, height: 20)
                                    .background(palette.surfaceSubtle, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .help(instance.resolvedLocked ? "Unlock position" : "Lock position")
                        }

                        if isHovered {
                            Button {
                                widgetEngine.setEnabled(id: instance.id, enabled: false)
                            } label: {
                                Image(systemName: "eye.slash")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                    .frame(width: 20, height: 20)
                                    .background(palette.surfaceSubtle, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Hide widget")
                        }

                        Circle()
                            .fill(palette.cyanHighlight.opacity(isHovered ? 0.95 : 0.68))
                            .frame(width: 5, height: 5)
                            .shadow(color: accent.opacity(0.65), radius: 3)
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 36)
            .help(instance.resolvedLocked ? "Position locked (click lock to unlock)" : "Drag to move widget")
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(instance.displayName). \(instance.resolvedLocked ? "Position locked." : "Drag to move.")")

            LinearGradient(
                colors: [.clear, palette.borderRim.opacity(0.55), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 0.75)

            WidgetRenderer(instance: instance)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct WidgetRenderer: View {
    let kind: WidgetKind
    var instance: WidgetInstance? = nil

    init(kind: WidgetKind) {
        self.kind = kind
        self.instance = nil
    }

    init(instance: WidgetInstance) {
        self.kind = instance.kind
        self.instance = instance
    }

    @ViewBuilder
    var body: some View {
        switch kind {
        case .clock: ClockWidget()
        case .analogClock: AnalogClockWidget(instanceID: instance?.id)
        case .worldClock: WorldClockWidget()
        case .weather: WeatherWidget()
        case .airQuality: AirQualityUVWidget()
        case .launcher: AppLauncherWidget()
        case .allApps: AppLibraryWidget()
        case .sunrise: SunWidget()
        case .calculator: CalculatorWidget()
        case .calendar: CalendarWidget()
        case .notes: NotesWidget()
        case .tasks: TasksWidget()
        case .focus: FocusWidget()
        case .countdown: CountdownWidget()
        case .habits: HabitTrackerWidget()
        case .yearProgress: YearProgressWidget()
        case .stopwatch: StopwatchTimerWidget()
        case .system: SystemMonitorWidget()
        case .batteryHealth: BatteryHealthWidget()
        case .networkSpeed: NetworkSpeedWidget()
        case .storageBreakdown: StorageBreakdownWidget()
        case .processMonitor: ProcessMonitorWidget()
        case .media: MediaWidget()
        case .audioVisualizer: AudioVisualizerWidget()
        case .ambientSound: AmbientSoundWidget()
        case .videoPlayer: VideoActivityDesktopWidget()
        case .recentlyPlayed: RecentlyPlayedWidget()
        case .ai: AIWidget()
        case .stocks: StocksWidget()
        case .cryptoWatch: CryptoWatchWidget()
        case .currencyConverter: CurrencyConverterWidget()
        case .clipboardHistory: ClipboardHistoryWidget()
        case .qrGenerator: QRGeneratorWidget()
        case .unitConverter: UnitConverterWidget()
        case .fileDropZone: FileDropZoneWidget()
        case .wallpaper: WallpaperWidget()
        case .dailyQuote: DailyQuoteWidget()
        }
    }
}
