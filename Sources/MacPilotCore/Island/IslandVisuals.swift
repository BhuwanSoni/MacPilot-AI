import SwiftUI

enum IslandPalette {
    static let electricBlue = Color(red: 0.29, green: 0.56, blue: 1.0)
    static let violet = Color(red: 0.56, green: 0.36, blue: 0.98)
    static let cyan = Color(red: 0.22, green: 0.82, blue: 0.96)
    static let deepSurface = Color(red: 0.04, green: 0.045, blue: 0.065)
    static let cardFill = Color(red: 0.10, green: 0.11, blue: 0.145)
}

struct DynamicNotchShape: Shape {
    var topEarFlare: CGFloat
    var bottomRadius: CGFloat
    var isTucked: Bool

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topEarFlare, bottomRadius) }
        set {
            topEarFlare = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        guard isTucked else {
            return RoundedRectangle(cornerRadius: bottomRadius, style: .continuous).path(in: rect)
        }

        let flare = min(topEarFlare, rect.width * 0.08, rect.height * 0.35)
        let radius = min(bottomRadius, max(8, (rect.width - flare * 2) * 0.45), rect.height - flare)
        var path = Path()

        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + flare, y: rect.minY + flare),
            control: CGPoint(x: rect.minX + flare, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + flare, y: rect.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + flare + radius, y: rect.maxY),
            control: CGPoint(x: rect.minX + flare, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - flare - radius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - flare, y: rect.maxY - radius),
            control: CGPoint(x: rect.maxX - flare, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - flare, y: rect.minY + flare))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - flare, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

struct IslandHUDCard<Content: View>: View {
    let title: String
    let symbol: String
    var badge: String? = nil
    var tint: Color = IslandPalette.electricBlue
    var onHeaderTap: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title.uppercased())
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .tracking(0.9)
                    .foregroundStyle(.white.opacity(0.62))
                Spacer(minLength: 4)
                if let badge {
                    Text(badge)
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(tint.opacity(0.14)))
                }
                if let onHeaderTap {
                    Button(action: onHeaderTap) {
                        Image(systemName: "arrow.up.forward")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.45))
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                }
            }
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(IslandPalette.cardFill.opacity(0.74))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.11), .white.opacity(0.03)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.65
                )
        )
    }
}

struct StaggeredCardModifier: ViewModifier {
    let index: Int
    let version: Int
    let intensity: IslandAnimationIntensity
    let animationsEnabled: Bool

    private var _appeared = State(initialValue: false)
    private var appeared: Bool {
        get { _appeared.wrappedValue }
        nonmutating set { _appeared.wrappedValue = newValue }
    }

    func body(content: Content) -> some View {
        content
            .opacity(appeared || !animationsEnabled ? 1 : 0)
            .scaleEffect(appeared || !animationsEnabled ? 1 : 0.94, anchor: .top)
            .offset(y: appeared || !animationsEnabled ? 0 : 8)
            .onAppear {
                guard animationsEnabled else { appeared = true; return }
                appeared = false
                let delay = Double(min(index, 8)) * intensity.staggerStep
                withAnimation(
                    .spring(response: intensity.springResponse, dampingFraction: intensity.springDamping)
                    .delay(delay)
                ) {
                    appeared = true
                }
            }
            .onChange(of: version) { _, _ in
                guard animationsEnabled else { appeared = true; return }
                appeared = false
                let delay = Double(min(index, 8)) * intensity.staggerStep
                withAnimation(
                    .spring(response: intensity.springResponse, dampingFraction: intensity.springDamping)
                    .delay(delay)
                ) {
                    appeared = true
                }
            }
    }
}

extension View {
    func islandStaggered(index: Int, version: Int, intensity: IslandAnimationIntensity, enabled: Bool) -> some View {
        modifier(StaggeredCardModifier(index: index, version: version, intensity: intensity, animationsEnabled: enabled))
    }
}

struct ReactiveAudioSpectrum: View {
    let active: Bool
    let tint: Color
    var barCount: Int = 5
    var maxHeight: CGFloat = 15
    var barWidth: CGFloat = 2.3
    var spacing: CGFloat = 2

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: spacing) {
                ForEach(0..<barCount, id: \.self) { index in
                    let norm = Double(index) / Double(max(1, barCount - 1))
                    let speed = 2.4 + Double(index % 4) * 0.55
                    let phase = Double(index) * 0.72
                    let wave = active ? (0.24 + 0.76 * abs(sin(t * speed + phase))) : 0.16
                    let barColor: Color = norm < 0.35 ? tint : (norm < 0.7 ? IslandPalette.violet : IslandPalette.cyan)
                    Capsule()
                        .fill(LinearGradient(colors: [barColor, barColor.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                        .frame(width: barWidth, height: 3 + (maxHeight - 3) * CGFloat(wave))
                }
            }
            .frame(height: maxHeight + 2, alignment: .center)
        }
        .accessibilityHidden(true)
    }
}

struct IslandProgressRing: View {
    let progress: Double
    let tint: Color
    var size: CGFloat = 18
    var lineWidth: CGFloat = 2.2

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.14), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0.02, progress)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

enum IslandTime {
    static func format(_ value: TimeInterval?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "--:--" }
        let total = Int(value.rounded())
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func effectivePosition(for playback: MediaPlayback, at date: Date) -> TimeInterval? {
        guard let position = playback.position else { return nil }
        guard playback.isPlaying else { return position }
        let rate = playback.playbackRate ?? 1.0
        let elapsed = max(0, date.timeIntervalSince(playback.updatedAt)) * rate
        let advanced = position + elapsed
        if let duration = playback.duration, duration > 0 {
            return min(duration, advanced)
        }
        return advanced
    }
}

struct IslandSpeedSelector: View {
    let currentRate: Double
    let tint: Color
    var compact: Bool = false
    let onSelect: (Double) -> Void

    var body: some View {
        HStack(spacing: compact ? 3 : 4) {
            ForEach(MediaPlayback.speedPresets, id: \.self) { rate in
                let isSelected = abs(currentRate - rate) < 0.04
                Button {
                    onSelect(rate)
                } label: {
                    Text(MediaPlayback.formatSpeed(rate))
                        .font(.system(size: compact ? 8 : 8.5, weight: isSelected ? .bold : .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? .white : .white.opacity(0.62))
                        .padding(.horizontal, compact ? 5.5 : 7)
                        .padding(.vertical, compact ? 2.5 : 3.5)
                        .background(
                            Capsule().fill(isSelected ? tint.opacity(0.38) : .white.opacity(0.07))
                        )
                        .overlay(
                            Capsule().strokeBorder(isSelected ? tint.opacity(0.65) : .white.opacity(0.06), lineWidth: 0.6)
                        )
                }
                .buttonStyle(.plain)
                .help("Set playback speed to \(MediaPlayback.formatSpeed(rate))")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Playback speed")
    }
}

struct IslandHeaderTab: View {
    let title: String
    let symbol: String
    let selected: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 8, weight: .bold))
                Text(title)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? .white : .white.opacity(0.58))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(selected ? tint.opacity(0.28) : .white.opacity(0.06)))
            .overlay(Capsule().strokeBorder(selected ? tint.opacity(0.48) : .white.opacity(0.06), lineWidth: 0.6))
        }
        .buttonStyle(.plain)
    }
}

struct IslandLevelBar: View {
    let level: Double
    let tint: Color
    var segments: Int = 12

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<segments, id: \.self) { index in
                let threshold = Double(index + 1) / Double(segments)
                Capsule()
                    .fill(threshold <= level ? tint : Color.white.opacity(0.14))
                    .frame(width: 4.2, height: 5 + CGFloat(index) * 0.52)
            }
        }
        .frame(height: 13, alignment: .center)
        .animation(.easeOut(duration: 0.12), value: level)
        .accessibilityHidden(true)
    }
}

struct IslandTag: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.system(size: 7.5, weight: .bold, design: .rounded))
            .tracking(0.4)
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(tint.opacity(0.16)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 0.5))
    }
}

struct IslandIconButton: View {
    let symbol: String
    var active: Bool = false
    var tint: Color = IslandPalette.electricBlue
    let help: String
    let action: () -> Void
    private var _hover = State(initialValue: false)
    private var hover: Bool {
        get { _hover.wrappedValue }
        nonmutating set { _hover.wrappedValue = newValue }
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(active ? tint : .white.opacity(hover ? 0.96 : 0.65))
                .frame(width: 22, height: 22)
                .background(Circle().fill(active ? tint.opacity(0.18) : .white.opacity(hover ? 0.16 : 0.08)))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

struct IslandTransportButton: View {
    let symbol: String
    var prominent: Bool = false
    var enabled: Bool = true
    let tint: Color
    let help: String
    let action: () -> Void
    private var _hover = State(initialValue: false)
    private var hover: Bool {
        get { _hover.wrappedValue }
        nonmutating set { _hover.wrappedValue = newValue }
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 16 : 11.5, weight: prominent ? .bold : .semibold))
                .foregroundStyle(prominent ? Color.white.opacity(enabled ? 1 : 0.55) : Color.white.opacity(enabled ? 0.88 : 0.28))
                .frame(width: prominent ? 38 : 28, height: prominent ? 38 : 28)
                .background {
                    if prominent {
                        Circle()
                            .fill(LinearGradient(colors: [tint, IslandPalette.violet], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .shadow(color: tint.opacity(enabled ? 0.45 : 0), radius: 8, y: 3)
                    } else {
                        Circle().fill(.white.opacity(hover && enabled ? 0.16 : 0.07))
                    }
                }
                .scaleEffect(hover && enabled ? 1.06 : 1)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
        .accessibilityLabel(help)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.13), value: hover)
    }
}

struct IslandPillButton: View {
    let title: String
    let symbol: String
    var prominent: Bool = false
    let tint: Color
    let action: () -> Void
    private var _hover = State(initialValue: false)
    private var hover: Bool {
        get { _hover.wrappedValue }
        nonmutating set { _hover.wrappedValue = newValue }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 9, weight: .semibold))
                Text(title).font(.system(size: 9.5, weight: .semibold, design: .rounded)).lineLimit(1)
            }
            .foregroundStyle(prominent ? Color.white : Color.white.opacity(0.86))
            .padding(.horizontal, 10)
            .frame(height: 25)
            .background {
                if prominent {
                    Capsule().fill(LinearGradient(colors: [tint, IslandPalette.violet], startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    Capsule().fill(.white.opacity(hover ? 0.14 : 0.08))
                }
            }
            .overlay(Capsule().strokeBorder(.white.opacity(0.10), lineWidth: 0.6))
            .scaleEffect(hover ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

struct IslandVolumeSlider: View {
    let value: Double
    let enabled: Bool
    let tint: Color
    let onChange: (Double) -> Void
    private var _dragValue = State<Double?>(initialValue: nil)
    private var dragValue: Double? {
        get { _dragValue.wrappedValue }
        nonmutating set { _dragValue.wrappedValue = newValue }
    }

    var body: some View {
        GeometryReader { proxy in
            let level = min(1, max(0, dragValue ?? value))
            let knobSize: CGFloat = enabled ? 10 : 6
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.14))
                    .frame(height: 4)
                Capsule()
                    .fill(LinearGradient(colors: [tint, IslandPalette.cyan], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, proxy.size.width * level), height: 4)
                Circle()
                    .fill(.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .offset(x: max(0, min(proxy.size.width - knobSize, proxy.size.width * level - knobSize / 2)))
            }
            .frame(height: 16)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard enabled, proxy.size.width > 0 else { return }
                        let next = min(1, max(0, gesture.location.x / proxy.size.width))
                        dragValue = next
                        onChange(next)
                    }
                    .onEnded { gesture in
                        guard enabled, proxy.size.width > 0 else { return }
                        let next = min(1, max(0, gesture.location.x / proxy.size.width))
                        dragValue = nil
                        onChange(next)
                    }
            )
            .opacity(enabled ? 1 : 0.45)
        }
        .frame(height: 16)
        .accessibilityElement()
        .accessibilityLabel("System output volume")
        .accessibilityValue("\(Int(round((dragValue ?? value) * 100))) percent")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            let step = 0.05
            let next = direction == .increment ? min(1, value + step) : max(0, value - step)
            onChange(next)
        }
    }
}

struct IslandScrubber: View {
    let progress: Double
    let duration: TimeInterval
    let enabled: Bool
    let tint: Color
    let onScrub: (Double) -> Void
    private var _dragFraction = State<Double?>(initialValue: nil)
    private var dragFraction: Double? {
        get { _dragFraction.wrappedValue }
        nonmutating set { _dragFraction.wrappedValue = newValue }
    }

    var body: some View {
        GeometryReader { proxy in
            let fraction = min(1, max(0, dragFraction ?? progress))
            let knobSize: CGFloat = enabled ? 10 : 6
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.13))
                    .frame(height: 4)
                Capsule()
                    .fill(LinearGradient(colors: [tint, IslandPalette.violet, IslandPalette.cyan], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, proxy.size.width * fraction), height: 4)
                Circle()
                    .fill(.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: tint.opacity(0.75), radius: 4)
                    .offset(x: max(0, min(proxy.size.width - knobSize, proxy.size.width * fraction - knobSize / 2)))
            }
            .frame(height: 16)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard enabled, proxy.size.width > 0 else { return }
                        dragFraction = min(1, max(0, value.location.x / proxy.size.width))
                    }
                    .onEnded { value in
                        guard enabled, proxy.size.width > 0 else { return }
                        let fraction = min(1, max(0, value.location.x / proxy.size.width))
                        dragFraction = fraction
                        onScrub(fraction)
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(2))
                            if let pending = dragFraction, abs(pending - fraction) < 0.001 {
                                dragFraction = nil
                            }
                        }
                    }
            )
            .opacity(enabled ? 1 : 0.66)
        }
        .frame(height: 16)
        .onChange(of: progress) { _, updatedProgress in
            guard let pending = dragFraction else { return }
            let seekTolerance = duration > 0 ? 6 / duration : 0.01
            if abs(updatedProgress - pending) <= seekTolerance {
                dragFraction = nil
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Int((dragFraction ?? progress) * 100)) percent")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            let current = dragFraction ?? progress
            let step = 0.05
            let next = direction == .increment ? min(1, current + step) : max(0, current - step)
            onScrub(next)
        }
    }
}
