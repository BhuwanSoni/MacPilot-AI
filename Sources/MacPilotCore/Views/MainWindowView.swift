import SwiftUI

struct MainWindowView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var settingsStore: SettingsStore

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: MacPilotDesign.sidebarWidth)
            ZStack {
                WindowBackdrop()
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let message = appModel.globalMessage {
                    ToastView(message: message) { appModel.globalMessage = nil }
                        .padding(22)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .frame(minWidth: 980, minHeight: 660)
        .preferredColorScheme(settingsStore.settings.appearance.colorScheme)
        .animation(settingsStore.settings.animationsEnabled ? .easeInOut(duration: 0.2) : nil, value: appModel.selectedSection)
        .onReceive(settingsStore.$settings) { settings in
            NSApp.appearance = settings.appearance.colorScheme.map { NSAppearance(named: $0 == .dark ? .darkAqua : .aqua) } ?? nil
        }
    }

    @ViewBuilder
    private var content: some View {
        switch appModel.selectedSection {
        case .dashboard: DashboardView()
        case .ai: AIWorkspaceView()
        case .productivity: ProductivityHubView()
        case .media: MediaHubView()
        case .markets: MarketsHubView()
        case .widgets: WidgetGalleryView()
        case .settings: SettingsView()
        }
    }
}

private struct WindowBackdrop: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        ZStack {
            VisualEffectView(material: .underWindowBackground, blendingMode: .behindWindow)
            LinearGradient(
                colors: [
                    appModel.accentColor.opacity(0.09),
                    Color.clear,
                    Color.indigo.opacity(0.035)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [appModel.accentColor.opacity(0.10), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 620
            )
        }
        .ignoresSafeArea()
    }
}

private struct SidebarView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var widgetEngine: WidgetEngine

    var body: some View {
        ZStack {
            VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
                .ignoresSafeArea()
            LinearGradient(colors: [.white.opacity(0.035), .black.opacity(0.05)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 7) {
                brand.padding(.top, 34).padding(.bottom, 16)
                ForEach(AppSection.allCases) { section in
                    SidebarButton(section: section, selected: appModel.selectedSection == section) {
                        withAnimation { appModel.selectedSection = section }
                    }
                }
                Spacer(minLength: 20)
                widgetControl
                Divider().opacity(0.35).padding(.horizontal, 10)
                HStack(spacing: 6) {
                    Circle().fill(appModel.database == nil ? Color.orange : Color.green).frame(width: 6, height: 6)
                    Text(appModel.database == nil ? "Local storage unavailable" : "Local-first · SQLite")
                    Spacer()
                }
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
            .padding(.horizontal, 12)
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(.primary.opacity(0.08)).frame(width: 1)
        }
    }

    private var brand: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(LinearGradient(colors: [appModel.accentColor, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 35, height: 35)
                    .shadow(color: appModel.accentColor.opacity(0.3), radius: 8, y: 3)
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(-8))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("MacPilot")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Text("DESKTOP")
                    .font(.system(size: 7, weight: .heavy, design: .rounded))
                    .tracking(1.8)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 7)
    }

    private var widgetControl: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Widget layer", systemImage: "rectangle.3.group")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                Spacer()
                Circle().fill(widgetEngine.isVisible ? Color.green : Color.secondary.opacity(0.4))
                    .frame(width: 6, height: 6)
            }
            Picker("Mode", selection: Binding(
                get: { appModel.settings.settings.widgetPlacementMode },
                set: { appModel.setWidgetMode($0) }
            )) {
                ForEach(WidgetPlacementMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Button {
                appModel.toggleWidgets()
            } label: {
                Label(widgetEngine.isVisible ? "Hide Widgets" : "Show Widgets", systemImage: widgetEngine.isVisible ? "eye.slash" : "eye")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(prominent: !widgetEngine.isVisible))
        }
        .padding(11)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
        .padding(.horizontal, 4)
    }
}

private struct SidebarButton: View {
    @Environment(\.auroraPalette) private var palette
    let section: AppSection
    let selected: Bool
    let action: () -> Void
    private var _hovered = State(initialValue: false)
    private var hovered: Bool {
        get { _hovered.wrappedValue }
        nonmutating set { _hovered.wrappedValue = newValue }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: section.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? palette.cyanHighlight : palette.textSecondary)
                    .frame(width: 18)
                Text(section.rawValue)
                    .font(.system(size: 12, weight: selected ? .bold : .medium, design: .rounded))
                    .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                Spacer()
                if selected {
                    Circle()
                        .fill(palette.cyanHighlight)
                        .frame(width: 5, height: 5)
                        .shadow(color: palette.cyanHighlight.opacity(0.8), radius: 4)
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 35)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        selected
                        ? LinearGradient(
                            colors: [palette.accentPrimary.opacity(0.24), palette.accentSecondary.opacity(0.14)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        : LinearGradient(
                            colors: [palette.surfaceElevated.opacity(hovered ? 0.65 : 0), palette.surfaceElevated.opacity(hovered ? 0.45 : 0)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .overlay {
                        if selected {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(palette.borderRim.opacity(0.75), lineWidth: 0.75)
                        }
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct ToastView: View {
    @Environment(\.auroraPalette) private var palette
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.cyanHighlight)
            Text(message)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.textPrimary)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .font(.system(size: 9))
                .foregroundStyle(palette.textSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(palette.surfaceElevated.opacity(0.94), in: Capsule())
        .overlay(Capsule().strokeBorder(palette.borderRim, lineWidth: 0.8))
        .shadow(color: palette.shadowColor, radius: 14, y: 5)
    }
}
