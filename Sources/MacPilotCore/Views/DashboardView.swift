import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var widgetEngine: WidgetEngine
    @EnvironmentObject private var system: SystemMonitor
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var calendar: CalendarService
    @EnvironmentObject private var chat: AIChatStore

    private let columns = [GridItem(.adaptive(minimum: 315, maximum: 480), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                statusStrip
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    WidgetCardShell(title: "Clock", symbol: "clock.fill", height: 246) {
                        ClockWidget()
                    }
                    WidgetCardShell(title: "Analog Clock", symbol: "clock", height: 268) {
                        AnalogClockWidget()
                    }
                    WidgetCardShell(title: "Weather", symbol: "cloud.sun.fill", height: 420) {
                        WeatherWidget()
                    }
                    WidgetCardShell(title: "All Apps", symbol: "square.grid.3x3.fill", height: 390) {
                        AppLibraryWidget()
                    }
                    WidgetCardShell(title: "Sun & Daylight", symbol: "sunrise.fill", height: 292) {
                        SunWidget()
                    }
                    WidgetCardShell(title: "Calculator", symbol: "function", height: 485) {
                        CalculatorWidget()
                    }
                }
                footer
            }
            .frame(maxWidth: 1320, alignment: .leading)
            .padding(.horizontal, 26)
            .padding(.top, 34)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 8) {
                ModeBadge(mode: appModel.settings.settings.widgetPlacementMode, visible: widgetEngine.isVisible)
                Button {
                    appModel.toggleWidgets()
                } label: {
                    Label(widgetEngine.isVisible ? "Hide Layer" : "Show Layer", systemImage: widgetEngine.isVisible ? "eye.slash" : "eye")
                }
                .buttonStyle(PillButtonStyle(prominent: !widgetEngine.isVisible))
            }
        }
    }

    private var statusStrip: some View {
        HStack(spacing: 12) {
            StatusTile(symbol: "checklist", title: "\(productivity.openTaskCount) open tasks", subtitle: "Personal queue", tint: .blue) {
                appModel.selectedSection = .productivity
            }
            StatusTile(symbol: "calendar", title: calendarTitle, subtitle: "Today", tint: .red) {
                appModel.selectedSection = .productivity
            }
            StatusTile(symbol: "cpu", title: "\(Int(system.metrics.cpuPercent))% CPU", subtitle: memorySubtitle, tint: .green) {
                appModel.selectedSection = .widgets
            }
            StatusTile(symbol: "sparkles", title: chat.hasAPIKey ? "AI ready" : "API key needed", subtitle: "Streaming assistant", tint: .purple) {
                appModel.selectedSection = .ai
            }
        }
    }

    private var footer: some View {
        HStack {
            Label("Native AppKit panels · SwiftUI widgets · local SQLite", systemImage: "swift")
            Spacer()
            Button("Manage Widgets") { appModel.selectedSection = .widgets }
                .buttonStyle(PillButtonStyle())
        }
        .font(.system(size: 9, weight: .medium, design: .rounded))
        .foregroundStyle(.tertiary)
        .padding(.top, 2)
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Working late"
        }
    }

    private var calendarTitle: String {
        calendar.hasAccess ? "\(calendar.todayEvents.count) events today" : "Connect Calendar"
    }

    private var memorySubtitle: String {
        let used = Double(system.metrics.memoryUsedBytes) / 1_073_741_824
        return String(format: "%.1f GB memory used", used)
    }
}

struct WidgetCardShell<Content: View>: View {
    @Environment(\.auroraPalette) private var palette
    let title: String
    let symbol: String
    var height: CGFloat?
    @ViewBuilder let content: Content

    private var _isHovered = State(initialValue: false)
    private var isHovered: Bool {
        get { _isHovered.wrappedValue }
        nonmutating set { _isHovered.wrappedValue = newValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            AuroraWidgetHeader(symbol: symbol, title: title, livePulse: isHovered)
                .padding(.horizontal, 14)
                .frame(height: 40)

            LinearGradient(
                colors: [.clear, palette.borderRim.opacity(0.45), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 0.75)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: height)
        .background {
            AuroraWidgetSurface(
                cornerRadius: MacPilotDesign.widgetCornerRadius,
                isHovered: isHovered
            )
        }
        .onHover { isHovered = $0 }
        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: isHovered)
    }
}

private struct ModeBadge: View {
    let mode: WidgetPlacementMode
    let visible: Bool

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(visible ? Color.green : .secondary.opacity(0.45)).frame(width: 6, height: 6)
            Text("\(mode.label) · \(visible ? "Live" : "Hidden")")
        }
        .font(.system(size: 9, weight: .semibold, design: .rounded))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(.primary.opacity(0.045), in: Capsule())
    }
}

private struct StatusTile: View {
    @Environment(\.auroraPalette) private var palette
    let symbol: String
    let title: String
    let subtitle: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(tint.opacity(0.28), lineWidth: 0.6)
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .frame(maxWidth: .infinity)
            .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.borderSubtle, lineWidth: 0.75)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .auroraHoverLift(1.015)
    }
}
