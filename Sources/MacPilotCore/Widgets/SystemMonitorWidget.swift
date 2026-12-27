import SwiftUI

struct SystemMonitorWidget: View {
    @EnvironmentObject private var system: SystemMonitor
    @EnvironmentObject private var appModel: AppModel

    private var metrics: SystemMetrics { system.metrics }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                MetricRing(value: metrics.cpuPercent / 100, title: "CPU", detail: "\(Int(metrics.cpuPercent))%", color: .blue)
                MetricRing(value: metrics.memoryPercent / 100, title: "Memory", detail: "\(Int(metrics.memoryPercent))%", color: .purple)
                MetricRing(value: metrics.diskUsedPercent / 100, title: "Disk", detail: "\(Int(metrics.diskUsedPercent))%", color: .orange)
            }
            HStack(spacing: 8) {
                MiniMetric(symbol: "memorychip", value: byteText(metrics.memoryUsedBytes), label: "in use", tint: .purple)
                MiniMetric(symbol: "internaldrive", value: byteText(UInt64(max(0, metrics.diskFreeBytes))), label: "free", tint: .orange)
            }
            HStack(spacing: 8) {
                MiniMetric(symbol: metrics.isCharging ? "battery.100percent.bolt" : "battery.75percent", value: metrics.batteryPercent.map { "\($0)%" } ?? "AC", label: metrics.isCharging ? "charging" : "battery", tint: .green)
                MiniMetric(symbol: "arrow.down", value: rateText(metrics.networkDownBytesPerSecond), label: "download", tint: .cyan)
                MiniMetric(symbol: "arrow.up", value: rateText(metrics.networkUpBytesPerSecond), label: "upload", tint: .blue)
            }
            Sparkline(values: metrics.cpuHistory, tint: appModel.accentColor)
                .frame(height: 28)
            HStack {
                Circle().fill(healthColor).frame(width: 6, height: 6)
                Text(healthText).font(.system(size: 8, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                Spacer()
                Text("3s sampling").font(.system(size: 7, design: .rounded)).foregroundStyle(.tertiary)
            }
            if let error = system.errorMessage { Text(error).font(.system(size: 8)).foregroundStyle(.red) }
        }
        .padding(16)
    }

    private var healthColor: Color {
        if metrics.cpuPercent > 85 || metrics.memoryPercent > 88 { return .red }
        if metrics.cpuPercent > 65 || metrics.memoryPercent > 75 { return .orange }
        return .green
    }

    private var healthText: String {
        if metrics.cpuPercent > 85 || metrics.memoryPercent > 88 { return "High load" }
        if metrics.cpuPercent > 65 || metrics.memoryPercent > 75 { return "Elevated load" }
        return "System healthy"
    }

    private func byteText(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }

    private func rateText(_ value: Double) -> String {
        if value < 1_024 { return "\(Int(value)) B/s" }
        if value < 1_048_576 { return String(format: "%.0f KB/s", value / 1_024) }
        return String(format: "%.1f MB/s", value / 1_048_576)
    }
}

private struct MetricRing: View {
    let value: Double
    let title: String
    let detail: String
    let color: Color

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.07), lineWidth: 6)
            Circle().trim(from: 0, to: min(1, max(0, value)))
                .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.45), value: value)
            VStack(spacing: 1) {
                Text(detail).font(.system(size: 13, weight: .bold, design: .rounded)).monospacedDigit()
                Text(title).font(.system(size: 7, design: .rounded)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1, contentMode: .fit)
        .frame(maxHeight: 84)
    }
}

private struct MiniMetric: View {
    let symbol: String
    let value: String
    let label: String
    let tint: Color
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.system(size: 9, weight: .semibold, design: .rounded)).lineLimit(1)
                Text(label).font(.system(size: 7, design: .rounded)).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(7).frame(maxWidth: .infinity)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct Sparkline: View {
    let values: [Double]
    let tint: Color
    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            var path = Path()
            for (index, value) in values.enumerated() {
                let x = size.width * CGFloat(index) / CGFloat(values.count - 1)
                let y = size.height - (size.height * CGFloat(min(100, max(0, value)) / 100))
                if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(tint.opacity(0.8)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
        .background(LinearGradient(colors: [tint.opacity(0.08), .clear], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 6))
    }
}
