import AppKit
import SwiftUI

// MARK: - 1. Battery Health & Power Widget

struct BatteryHealthWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    var body: some View {
        let info = desktop.batteryHealth
        VStack(alignment: .leading, spacing: 11) {
            if info.isPresent {
                HStack(spacing: 14) {
                    AuroraRingGauge(
                        progress: Double(info.percent) / 100.0,
                        valueText: "\(info.percent)%",
                        label: info.isCharging ? "CHARGING" : (info.isPluggedIn ? "AC POWER" : "BATTERY"),
                        symbol: info.isCharging ? "bolt.fill" : "battery.100",
                        tint: info.percent < 20 ? .red : (info.isCharging ? .green : palette.cyanHighlight),
                        lineWidth: 7
                    )
                    .frame(width: 96, height: 96)

                    VStack(alignment: .leading, spacing: 7) {
                        if let health = info.healthPercent {
                            AuroraMetricTile(
                                symbol: "heart.fill",
                                label: "Battery Health",
                                value: "\(health)%",
                                detail: info.maxCapacityMah.map { "\($0) mAh" },
                                tint: health >= 85 ? .green : palette.warmAccent
                            )
                        }
                        if let cycles = info.cycleCount {
                            AuroraMetricTile(
                                symbol: "arrow.triangle.2.circlepath",
                                label: "Cycle Count",
                                value: "\(cycles)",
                                tint: palette.accentPrimary
                            )
                        }
                    }
                }

                HStack(spacing: 8) {
                    if let watts = info.adapterWatts {
                        AuroraBadgePill(text: "\(watts)W ADAPTER", symbol: "powerplug.fill", tint: palette.cyanHighlight)
                    }
                    if let temp = info.temperatureCelsius {
                        AuroraBadgePill(text: String(format: "%.1f°C", temp), symbol: "thermometer.medium", tint: palette.warmAccent)
                    }
                    if let mins = info.timeRemainingMinutes {
                        AuroraBadgePill(text: "\(mins / 60)h \(mins % 60)m", symbol: "clock", tint: palette.accentSecondary)
                    }
                }
            } else {
                AuroraStatusEmptyView(
                    symbol: "powerplug.fill",
                    title: "AC Desktop Mac",
                    message: "No internal battery sensor detected via IOKit AppleSmartBattery."
                )
            }
        }
        .padding(14)
        .onAppear { desktop.refreshHardwareAndBattery() }
    }
}

// MARK: - 2. Network Telemetry & Speed Widget

struct NetworkSpeedWidget: View {
    @EnvironmentObject private var system: SystemMonitor
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    var body: some View {
        let down = system.metrics.networkDownBytesPerSecond
        let up = system.metrics.networkUpBytesPerSecond
        let ip = desktop.hardwareSpecs.localIPAddress

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                AuroraBadgePill(
                    text: ip ?? "ONLINE",
                    symbol: "network",
                    tint: palette.cyanHighlight
                )
                Spacer()
                Text("REAL INTERFACES")
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textTertiary)
            }

            HStack(spacing: 9) {
                AuroraMetricTile(
                    symbol: "arrow.down.circle.fill",
                    label: "Download",
                    value: formatRate(down),
                    tint: palette.cyanHighlight
                )
                AuroraMetricTile(
                    symbol: "arrow.up.circle.fill",
                    label: "Upload",
                    value: formatRate(up),
                    tint: palette.accentSecondary
                )
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("THROUGHPUT HISTORY")
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(palette.textTertiary)
                AuroraLineChart(
                    values: desktop.networkDownHistory.count >= 2 ? desktop.networkDownHistory : [0, down],
                    color: palette.cyanHighlight,
                    showMinMaxDots: true
                )
                .frame(height: 64)
                .padding(8)
                .background(palette.surfaceBase.opacity(0.6), in: RoundedRectangle(cornerRadius: 11))
            }
        }
        .padding(14)
        .onChange(of: system.metrics.sampledAt) { _, _ in
            desktop.recordNetworkTick(downBytesPerSec: down, upBytesPerSec: up)
        }
    }

    private func formatRate(_ bps: Double) -> String {
        if bps >= 1_048_576 { return String(format: "%.1f MB/s", bps / 1_048_576.0) }
        if bps >= 1024 { return String(format: "%.0f KB/s", bps / 1024.0) }
        return String(format: "%.0f B/s", max(0, bps))
    }
}

// MARK: - 3. Storage Breakdown Widget

struct StorageBreakdownWidget: View {
    @EnvironmentObject private var system: SystemMonitor
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    var body: some View {
        let totalGB = Double(system.metrics.diskTotalBytes) / 1_000_000_000.0
        let freeGB = Double(system.metrics.diskFreeBytes) / 1_000_000_000.0
        let usedPct = system.metrics.diskUsedPercent

        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 14) {
                AuroraRingGauge(
                    progress: usedPct / 100.0,
                    valueText: "\(Int(usedPct.rounded()))%",
                    label: "APFS USED",
                    symbol: "internaldrive.fill",
                    tint: usedPct > 85 ? .orange : palette.accentPrimary,
                    lineWidth: 6.5
                )
                .frame(width: 88, height: 88)

                VStack(alignment: .leading, spacing: 6) {
                    AuroraMetricTile(
                        symbol: "checkmark.circle.fill",
                        label: "Free Capacity",
                        value: String(format: "%.1f GB", freeGB),
                        detail: String(format: "of %.0f GB", totalGB),
                        tint: .green
                    )
                    Button {
                        desktop.refreshStorageBreakdown(force: true)
                    } label: {
                        Label(desktop.isScanningStorage ? "Scanning…" : "Rescan Folders", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(PillButtonStyle())
                    .disabled(desktop.isScanningStorage)
                }
            }

            if !desktop.storageBreakdown.isEmpty {
                VStack(spacing: 5) {
                    let maxFolder = max(1, desktop.storageBreakdown.map(\.bytes).max() ?? 1)
                    ForEach(desktop.storageBreakdown) { folder in
                        HStack(spacing: 8) {
                            Image(systemName: folder.symbol)
                                .font(.system(size: 10))
                                .foregroundStyle(palette.cyanHighlight)
                                .frame(width: 14)
                            Text(folder.name)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .frame(width: 78, alignment: .leading)
                            GeometryReader { bar in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(palette.surfaceSubtle)
                                    Capsule()
                                        .fill(palette.accentPrimary)
                                        .frame(width: max(4, bar.size.width * CGFloat(Double(folder.bytes) / Double(maxFolder))))
                                }
                            }
                            .frame(height: 5)
                            Text(formatBytes(folder.bytes))
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 58, alignment: .trailing)
                        }
                    }
                }
                .padding(10)
                .background(palette.surfaceElevated.opacity(0.68), in: RoundedRectangle(cornerRadius: 11))
            }
        }
        .padding(14)
        .onAppear { desktop.refreshStorageBreakdown() }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - 4. Running Apps & Hardware Intelligence Widget

struct ProcessMonitorWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    var body: some View {
        let hw = desktop.hardwareSpecs
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(hw.chipBrand.isEmpty ? hw.modelIdentifier : hw.chipBrand)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Text("\(hw.physicalCores)C/\(hw.logicalCores)T · \(String(format: "%.0f GB RAM", hw.totalMemoryGB)) · Uptime \(formatUptime(hw.uptimeSeconds))")
                        .font(.system(size: 9, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer()
                AuroraBadgePill(text: thermalLabel(hw.thermalState), tint: thermalTint(hw.thermalState))
                Button { desktop.refreshHardwareAndBattery() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(desktop.runningApps.prefix(8)) { proc in
                        HStack(spacing: 8) {
                            if let app = NSRunningApplication(processIdentifier: proc.pid), let icon = app.icon {
                                Image(nsImage: icon)
                                    .resizable()
                                    .frame(width: 18, height: 18)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            } else {
                                Image(systemName: "app.fill").frame(width: 18, height: 18)
                            }

                            Text(proc.name)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)

                            if proc.isActive {
                                AuroraBadgePill(text: "FRONT", tint: palette.cyanHighlight)
                            }

                            Spacer()

                            Text(String(format: "%.0f MB", proc.residentMemoryMB))
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)

                            Button {
                                NSRunningApplication(processIdentifier: proc.pid)?.activate()
                            } label: {
                                Image(systemName: "arrow.up.forward.square")
                                    .font(.system(size: 10))
                                    .foregroundStyle(palette.accentPrimary)
                            }
                            .buttonStyle(.plain)
                            .help("Bring app to front")
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(palette.surfaceElevated.opacity(0.68), in: RoundedRectangle(cornerRadius: 9))
                    }
                }
            }
        }
        .padding(14)
        .onAppear { desktop.refreshHardwareAndBattery() }
    }

    private func thermalLabel(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "NOMINAL"
        case .fair: return "WARM"
        case .serious: return "HIGH TEMP"
        case .critical: return "THROTTLED"
        @unknown default: return "THERMAL"
        }
    }

    private func thermalTint(_ state: ProcessInfo.ThermalState) -> Color {
        switch state {
        case .nominal: return .green
        case .fair: return palette.warmAccent
        case .serious, .critical: return .red
        @unknown default: return palette.textSecondary
        }
    }

    private func formatUptime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let days = total / 86_400
        let hours = (total % 86_400) / 3600
        if days > 0 { return "\(days)d \(hours)h" }
        return "\(hours)h \((total % 3600) / 60)m"
    }
}
