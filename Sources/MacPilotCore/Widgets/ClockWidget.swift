import SwiftUI

// MARK: - Analog Watch Dial Styles

enum AnalogDialStyle: String, CaseIterable, Identifiable {
    case chronograph = "Chronograph"
    case bauhaus = "Bauhaus"
    case orbital = "Orbital HUD"

    var id: String { rawValue }
    var shortTitle: String {
        switch self {
        case .chronograph: return "Chrono"
        case .bauhaus: return "Minimal"
        case .orbital: return "Orbital"
        }
    }
}

// MARK: - Digital Chronometer Clock Widget

struct ClockWidget: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var weather: WeatherService
    @Environment(\.auroraPalette) private var palette

    private var _isHovering = State(initialValue: false)
    private var isHovering: Bool {
        get { _isHovering.wrappedValue }
        nonmutating set { _isHovering.wrappedValue = newValue }
    }

    private var _compactHUD = State(initialValue: false)
    private var compactHUD: Bool {
        get { _compactHUD.wrappedValue }
        nonmutating set { _compactHUD.wrappedValue = newValue }
    }

    private var timeZone: TimeZone {
        TimeZone(identifier: settingsStore.settings.clockTimeZone) ?? .current
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: settingsStore.settings.clockShowSeconds ? 1 : 10)) { timeline in
            let now = timeline.date
            let isDay = daylight(now)

            ZStack {
                ClockAtmosphere(accent: palette.accentPrimary, isDaylight: isDay)

                if settingsStore.settings.clockStyle == .analog {
                    AnalogClockCanvas(
                        date: now,
                        timeZone: timeZone,
                        dialStyle: .chronograph,
                        showSeconds: settingsStore.settings.clockShowSeconds,
                        smoothSweep: false,
                        showDate: settingsStore.settings.clockShowDate,
                        locationLabel: settingsStore.settings.weatherLocationName
                    )
                    .padding(14)
                } else {
                    digitalHUD(now, minimal: settingsStore.settings.clockStyle == .minimal || compactHUD, isDay: isDay)
                }
            }
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.18)) { isHovering = hovering }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityDescription(now))
        }
    }

    private func digitalHUD(_ date: Date, minimal: Bool, isDay: Bool) -> some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 215
            let tightWidth = proxy.size.width < 305

            VStack(alignment: .leading, spacing: compact ? 8 : 11) {
                // Top Telemetry Header
                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(isDay ? palette.warmAccent : palette.cyanHighlight)
                            .frame(width: 5.5, height: 5.5)
                            .shadow(color: (isDay ? palette.warmAccent : palette.cyanHighlight).opacity(0.8), radius: 4)
                        Text(isDay ? "SOLAR DAY" : "NIGHT WATCH")
                            .font(.system(size: 8, weight: .heavy, design: .rounded))
                            .tracking(0.9)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(palette.surfaceElevated.opacity(0.78), in: Capsule())

                    Spacer(minLength: 4)

                    if isHovering {
                        HStack(spacing: 4) {
                            Button(settingsStore.settings.clockUse24Hour ? "24H" : "12H") {
                                settingsStore.settings.clockUse24Hour.toggle()
                            }
                            .buttonStyle(ClockMiniPillStyle(active: settingsStore.settings.clockUse24Hour, palette: palette))

                            Button(settingsStore.settings.clockShowSeconds ? "SEC" : "NO SEC") {
                                settingsStore.settings.clockShowSeconds.toggle()
                            }
                            .buttonStyle(ClockMiniPillStyle(active: settingsStore.settings.clockShowSeconds, palette: palette))

                            Button {
                                withAnimation(.spring(response: 0.25)) { compactHUD.toggle() }
                            } label: {
                                Image(systemName: compactHUD ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                            }
                            .buttonStyle(ClockMiniPillStyle(active: compactHUD, palette: palette))
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    } else {
                        AuroraBadgePill(
                            text: "\(timeZone.abbreviation(for: date) ?? "LOCAL") · \(gmtOffsetLabel(date))",
                            symbol: "globe.asia.australia.fill",
                            tint: palette.cyanHighlight
                        )
                    }
                }

                Spacer(minLength: 0)

                // Hero Time Readout
                HStack(alignment: .center, spacing: 8) {
                    Text(mainTime(date))
                        .font(.system(size: compact ? 44 : (tightWidth ? 48 : 56), weight: .light, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(
                            LinearGradient(
                                colors: [palette.textPrimary, palette.textPrimary.opacity(0.92), palette.cyanHighlight.opacity(0.88)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .minimumScaleFactor(0.45)
                        .lineLimit(1)
                        .contentTransition(.numericText())

                    VStack(alignment: .leading, spacing: 3) {
                        if settingsStore.settings.clockShowSeconds {
                            Text(secondsText(date))
                                .font(.system(size: compact ? 14 : 17, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.cyanHighlight)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(palette.cyanHighlight.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(palette.cyanHighlight.opacity(0.32), lineWidth: 0.6)
                                }
                                .contentTransition(.numericText())
                        }

                        if !settingsStore.settings.clockUse24Hour {
                            Text(periodText(date))
                                .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                                .tracking(0.6)
                                .foregroundStyle(palette.accentPrimary)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(palette.accentPrimary.opacity(0.14), in: Capsule())
                        }
                    }

                    Spacer(minLength: 0)
                }

                // Segmented 60-Second Precision Sweep Bar
                if settingsStore.settings.clockShowSeconds {
                    ClockSecondBar(fraction: secondFraction(date), accent: palette.accentPrimary, cyan: palette.cyanHighlight, track: palette.surfaceSubtle)
                        .frame(height: 5)
                }

                Spacer(minLength: 0)

                // Contextual Date & Telemetry Strip
                if settingsStore.settings.clockShowDate {
                    if minimal {
                        Text(dateText(date))
                            .font(.system(size: compact ? 12.5 : 14, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    } else {
                        HStack(spacing: 7) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(weekdayText(date).uppercased())
                                    .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                                    .tracking(0.8)
                                    .foregroundStyle(palette.cyanHighlight)
                                Text(shortDateText(date))
                                    .font(.system(size: compact ? 11.5 : 12.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.surfaceElevated.opacity(0.76), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }

                            VStack(alignment: .leading, spacing: 1) {
                                Text("CALENDAR")
                                    .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                                    .tracking(0.8)
                                    .foregroundStyle(palette.accentSecondary)
                                Text("D\(dayOfYear(date)) · W\(weekOfYear(date))")
                                    .font(.system(size: compact ? 11 : 12, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(palette.surfaceElevated.opacity(0.76), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }

                            if !tightWidth, let snap = weather.snapshot {
                                HStack(spacing: 5) {
                                    Image(systemName: WeatherCode.symbol(snap.current.weatherCode))
                                        .symbolRenderingMode(.multicolor)
                                        .font(.system(size: 13))
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(snap.current.temperatureCelsius.temperature(in: settingsStore.settings.weatherUnit))
                                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                            .foregroundStyle(palette.textPrimary)
                                        Text(snap.locationName)
                                            .font(.system(size: 8, design: .rounded))
                                            .foregroundStyle(palette.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(palette.surfaceElevated.opacity(0.76), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
                            }
                        }
                    }
                }
            }
            .padding(compact ? 13 : 16)
        }
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private func components(_ date: Date) -> DateComponents {
        calendar.dateComponents([.hour, .minute, .second], from: date)
    }

    private func mainTime(_ date: Date) -> String {
        let value = components(date)
        let rawHour = value.hour ?? 0
        let hour = settingsStore.settings.clockUse24Hour ? rawHour : ((rawHour % 12) == 0 ? 12 : rawHour % 12)
        return String(format: "%02d:%02d", hour, value.minute ?? 0)
    }

    private func secondsText(_ date: Date) -> String {
        String(format: "%02d", components(date).second ?? 0)
    }

    private func secondFraction(_ date: Date) -> Double {
        Double(components(date).second ?? 0) / 59.0
    }

    private func periodText(_ date: Date) -> String {
        (components(date).hour ?? 0) < 12 ? "AM" : "PM"
    }

    private func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE, MMMM d"
        return formatter.string(from: date)
    }

    private func weekdayText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }

    private func shortDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM d, yyyy"
        return formatter.string(from: date)
    }

    private func gmtOffsetLabel(_ date: Date) -> String {
        let seconds = timeZone.secondsFromGMT(for: date)
        let hours = seconds / 3600
        let mins = abs((seconds % 3600) / 60)
        if mins == 0 { return String(format: "UTC%+d", hours) }
        return String(format: "UTC%+d:%02d", hours, mins)
    }

    private func locationText(_ date: Date) -> String {
        "\(settingsStore.settings.weatherLocationName) · \(timeZone.abbreviation(for: date) ?? timeZone.identifier)"
    }

    private func dayOfYear(_ date: Date) -> Int {
        calendar.ordinality(of: .day, in: .year, for: date) ?? 0
    }

    private func weekOfYear(_ date: Date) -> Int {
        calendar.component(.weekOfYear, from: date)
    }

    private func daylight(_ date: Date) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return (7..<19).contains(hour)
    }

    private func accessibilityDescription(_ date: Date) -> String {
        "\(mainTime(date)) \(settingsStore.settings.clockShowSeconds ? secondsText(date) : ""), \(dateText(date)), \(locationText(date))"
    }
}

// MARK: - Dedicated Analog Clock Widget

struct AnalogClockWidget: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var widgetEngine: WidgetEngine
    @Environment(\.auroraPalette) private var palette

    var instanceID: UUID? = nil

    private var _dialStyle = State<AnalogDialStyle>(initialValue: .chronograph)
    private var dialStyle: AnalogDialStyle {
        get { _dialStyle.wrappedValue }
        nonmutating set { _dialStyle.wrappedValue = newValue }
    }

    private var _smoothSweep = State(initialValue: true)
    private var smoothSweep: Bool {
        get { _smoothSweep.wrappedValue }
        nonmutating set { _smoothSweep.wrappedValue = newValue }
    }

    private var _isHovered = State(initialValue: false)
    private var isHovered: Bool {
        get { _isHovered.wrappedValue }
        nonmutating set { _isHovered.wrappedValue = newValue }
    }

    private var timeZone: TimeZone {
        TimeZone(identifier: settingsStore.settings.clockTimeZone) ?? .current
    }

    private var activeDialStyle: AnalogDialStyle {
        if let instanceID,
           let raw = widgetEngine.instance(id: instanceID)?.resolvedConfig["dialStyle"],
           let parsed = AnalogDialStyle(rawValue: raw) {
            return parsed
        }
        return dialStyle
    }

    var body: some View {
        let interval: TimeInterval = (smoothSweep && settingsStore.settings.clockShowSeconds) ? (1.0 / 15.0) : (settingsStore.settings.clockShowSeconds ? 1.0 : 10.0)
        TimelineView(.periodic(from: .now, by: interval)) { timeline in
            let now = timeline.date

            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    AuroraBadgePill(
                        text: activeDialStyle.shortTitle.uppercased(),
                        symbol: "clock.fill",
                        tint: palette.cyanHighlight
                    )

                    Spacer()

                    if isHovered {
                        HStack(spacing: 4) {
                            ForEach(AnalogDialStyle.allCases) { style in
                                Button(style.shortTitle) {
                                    selectDialStyle(style)
                                }
                                .buttonStyle(ClockMiniPillStyle(active: activeDialStyle == style, palette: palette))
                            }
                            if settingsStore.settings.clockShowSeconds {
                                Button(smoothSweep ? "Sweep" : "Tick") {
                                    smoothSweep.toggle()
                                }
                                .buttonStyle(ClockMiniPillStyle(active: smoothSweep, palette: palette))
                            }
                        }
                    } else {
                        Text(timeZone.abbreviation(for: now) ?? timeZone.identifier)
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textSecondary)
                    }
                }

                AnalogClockCanvas(
                    date: now,
                    timeZone: timeZone,
                    dialStyle: activeDialStyle,
                    showSeconds: settingsStore.settings.clockShowSeconds,
                    smoothSweep: smoothSweep,
                    showDate: settingsStore.settings.clockShowDate,
                    locationLabel: settingsStore.settings.weatherLocationName
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack {
                    Label(settingsStore.settings.weatherLocationName, systemImage: "location.fill")
                        .lineLimit(1)
                    Spacer()
                    Text(formattedDigitalMicro(now))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.cyanHighlight)
                }
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(palette.textSecondary)
            }
            .padding(14)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.16)) { isHovered = hovering }
            }
        }
    }

    private func selectDialStyle(_ style: AnalogDialStyle) {
        dialStyle = style
        if let instanceID, let existing = widgetEngine.instance(id: instanceID) {
            var config = existing.resolvedConfig
            config["dialStyle"] = style.rawValue
            widgetEngine.updateCustomization(
                id: instanceID,
                name: existing.customName,
                accentHex: existing.accentHex,
                groupName: existing.groupName,
                configPayload: config
            )
        }
    }

    private func formattedDigitalMicro(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = settingsStore.settings.clockUse24Hour ? "HH:mm:ss" : "h:mm:ss a"
        return formatter.string(from: date)
    }
}

// MARK: - Precision Multi-Dial Analog Canvas

private struct AnalogClockCanvas: View {
    @Environment(\.auroraPalette) private var palette
    let date: Date
    let timeZone: TimeZone
    let dialStyle: AnalogDialStyle
    let showSeconds: Bool
    let smoothSweep: Bool
    let showDate: Bool
    let locationLabel: String

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal
    }

    var body: some View {
        GeometryReader { proxy in
            let side = max(90, min(proxy.size.width, proxy.size.height))
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            let radius = side / 2 - 4

            let comps = calendar.dateComponents([.hour, .minute, .second, .nanosecond, .day], from: date)
            let nanos = Double(comps.nanosecond ?? 0) / 1_000_000_000.0
            let rawSec = Double(comps.second ?? 0)
            let sec = smoothSweep ? (rawSec + nanos) : rawSec
            let minVal = Double(comps.minute ?? 0) + sec / 60.0
            let hourVal = Double((comps.hour ?? 0) % 12) + minVal / 60.0
            let dayNum = comps.day ?? 1
            let weekdayShort = dayAbbrev(date)

            ZStack {
                switch dialStyle {
                case .chronograph:
                    chronographDial(radius: radius, center: center, sec: sec, minVal: minVal, hourVal: hourVal, dayNum: dayNum, weekday: weekdayShort)
                case .bauhaus:
                    bauhausDial(radius: radius, center: center, sec: sec, minVal: minVal, hourVal: hourVal, dayNum: dayNum)
                case .orbital:
                    orbitalDial(radius: radius, center: center, sec: sec, minVal: minVal, hourVal: hourVal, dayNum: dayNum, weekday: weekdayShort)
                }
            }
            .frame(width: side, height: side)
            .position(center)
        }
    }

    @ViewBuilder
    private func chronographDial(
        radius: CGFloat,
        center: CGPoint,
        sec: Double,
        minVal: Double,
        hourVal: Double,
        dayNum: Int,
        weekday: String
    ) -> some View {
        let bezelCenter = CGPoint(x: radius + 4, y: radius + 4)

        ZStack {
            // Outer Sapphire Bezel + Recessed Metallic Track
            Circle()
                .fill(
                    RadialGradient(
                        colors: [palette.surfaceElevated, palette.surfaceBase, Color.black.opacity(palette.isDark ? 0.65 : 0.08)],
                        center: .center,
                        startRadius: radius * 0.15,
                        endRadius: radius
                    )
                )
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [palette.borderRim, palette.accentPrimary.opacity(0.42), palette.borderSubtle],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2.2
                )
            Circle()
                .strokeBorder(palette.accentPrimary.opacity(0.18), lineWidth: 0.8)
                .padding(8)

            // 60 Precision Indices
            ForEach(0..<60, id: \.self) { tick in
                let isMajor = tick % 5 == 0
                Capsule()
                    .fill(isMajor ? palette.textPrimary.opacity(0.85) : palette.textTertiary.opacity(0.38))
                    .frame(width: isMajor ? 2.2 : 1.0, height: isMajor ? max(8, radius * 0.11) : max(3.5, radius * 0.05))
                    .offset(y: -radius + (isMajor ? 10 : 8))
                    .rotationEffect(.degrees(Double(tick) * 6.0))
            }

            // Hour Numerals (12, 3, 6, 9)
            ForEach([12, 6, 9], id: \.self) { number in
                let angle = (Double(number) / 12.0 * 2.0 * .pi) - (.pi / 2.0)
                Text("\(number)")
                    .font(.system(size: max(9, radius * 0.15), weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
                    .position(
                        x: bezelCenter.x + cos(angle) * (radius * 0.69),
                        y: bezelCenter.y + sin(angle) * (radius * 0.69)
                    )
            }

            // Chronograph Top Brand Signature & Bottom 24h Subdial Indicator
            Text("AURORA")
                .font(.system(size: max(6.5, radius * 0.085), weight: .heavy, design: .rounded))
                .tracking(1.6)
                .foregroundStyle(palette.textTertiary)
                .offset(y: -radius * 0.34)

            if showDate {
                // Luxury Framed 3 o'clock Date Window
                HStack(spacing: 3) {
                    Text(weekday.uppercased())
                        .font(.system(size: max(6.5, radius * 0.08), weight: .bold, design: .rounded))
                        .foregroundStyle(palette.cyanHighlight)
                    Text("\(dayNum)")
                        .font(.system(size: max(8, radius * 0.11), weight: .heavy, design: .monospaced))
                        .foregroundStyle(palette.textPrimary)
                }
                .padding(.horizontal, 5.5)
                .padding(.vertical, 2.5)
                .background(palette.surfaceBase.opacity(0.92), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .strokeBorder(palette.borderRim.opacity(0.7), lineWidth: 0.7)
                }
                .offset(x: radius * 0.44)
            }

            // Hands
            DialHand(length: radius * 0.48, width: max(3.5, radius * 0.055), angle: hourVal * 30.0, color: palette.textPrimary, hasLumeStripe: true)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)

            DialHand(length: radius * 0.70, width: max(2.2, radius * 0.036), angle: minVal * 6.0, color: palette.textPrimary.opacity(0.94), hasLumeStripe: true)
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)

            if showSeconds {
                // Counterweighted Sweep Seconds Hand
                SecondHandWithTail(length: radius * 0.79, tailLength: radius * 0.20, angle: sec * 6.0, color: palette.cyanHighlight)
                    .shadow(color: palette.cyanHighlight.opacity(0.7), radius: 4)
            }

            // Hub Cap
            Circle()
                .fill(palette.cyanHighlight)
                .frame(width: max(6, radius * 0.095), height: max(6, radius * 0.095))
            Circle()
                .fill(palette.surfaceBase)
                .frame(width: max(2.5, radius * 0.04), height: max(2.5, radius * 0.04))
        }
    }

    @ViewBuilder
    private func bauhausDial(
        radius: CGFloat,
        center: CGPoint,
        sec: Double,
        minVal: Double,
        hourVal: Double,
        dayNum: Int
    ) -> some View {
        ZStack {
            Circle()
                .fill(palette.surfaceElevated.opacity(0.82))
            Circle()
                .strokeBorder(palette.borderRim.opacity(0.6), lineWidth: 1.2)

            ForEach(0..<12, id: \.self) { hourIdx in
                Capsule()
                    .fill(hourIdx % 3 == 0 ? palette.accentPrimary : palette.textSecondary.opacity(0.5))
                    .frame(width: hourIdx % 3 == 0 ? 2.4 : 1.4, height: hourIdx % 3 == 0 ? radius * 0.14 : radius * 0.07)
                    .offset(y: -radius + radius * 0.10)
                    .rotationEffect(.degrees(Double(hourIdx) * 30.0))
            }

            if showDate {
                Text("\(dayNum)")
                    .font(.system(size: max(8.5, radius * 0.13), weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
                    .offset(y: radius * 0.42)
            }

            DialHand(length: radius * 0.46, width: 3.6, angle: hourVal * 30.0, color: palette.textPrimary)
            DialHand(length: radius * 0.72, width: 2.0, angle: minVal * 6.0, color: palette.textPrimary.opacity(0.9))

            if showSeconds {
                SecondHandWithTail(length: radius * 0.80, tailLength: radius * 0.16, angle: sec * 6.0, color: palette.warmAccent)
            }

            Circle().fill(palette.warmAccent).frame(width: 6, height: 6)
        }
    }

    @ViewBuilder
    private func orbitalDial(
        radius: CGFloat,
        center: CGPoint,
        sec: Double,
        minVal: Double,
        hourVal: Double,
        dayNum: Int,
        weekday: String
    ) -> some View {
        ZStack {
            Circle().fill(palette.surfaceBase.opacity(0.9))

            // Outer Seconds Ring
            Circle()
                .stroke(palette.surfaceSubtle, lineWidth: 5)
                .padding(4)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0.01, sec / 60.0))))
                .stroke(
                    AngularGradient(colors: [palette.cyanHighlight, palette.accentPrimary, palette.cyanHighlight], center: .center),
                    style: StrokeStyle(lineWidth: 5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .padding(4)
                .shadow(color: palette.cyanHighlight.opacity(0.45), radius: 5)

            // Middle Minutes Ring
            Circle()
                .stroke(palette.surfaceSubtle, lineWidth: 4)
                .padding(14)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0.01, minVal / 60.0))))
                .stroke(palette.accentPrimary, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(14)

            // Inner Hour Ring
            Circle()
                .stroke(palette.surfaceSubtle, lineWidth: 3.5)
                .padding(23)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0.01, hourVal / 12.0))))
                .stroke(palette.accentSecondary, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(23)

            DialHand(length: radius * 0.42, width: 3.4, angle: hourVal * 30.0, color: palette.textPrimary)
            DialHand(length: radius * 0.62, width: 2.0, angle: minVal * 6.0, color: palette.textPrimary.opacity(0.9))

            if showSeconds {
                SecondHandWithTail(length: radius * 0.72, tailLength: radius * 0.14, angle: sec * 6.0, color: palette.cyanHighlight)
            }

            if showDate {
                Text("\(weekday.uppercased()) \(dayNum)")
                    .font(.system(size: max(7.5, radius * 0.10), weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
                    .offset(y: radius * 0.34)
            }

            Circle().fill(palette.cyanHighlight).frame(width: 6, height: 6)
        }
    }

    private func dayAbbrev(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }
}

// MARK: - Supporting Clock Subviews & Styles

private struct ClockSecondBar: View {
    let fraction: Double
    let accent: Color
    let cyan: Color
    let track: Color

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let clamped = min(1.0, max(0.0, fraction))
            ZStack(alignment: .leading) {
                Capsule().fill(track).frame(height: 3)
                Capsule()
                    .fill(LinearGradient(colors: [accent, cyan], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, w * CGFloat(clamped)), height: 3)
                Circle()
                    .fill(.white)
                    .frame(width: 5, height: 5)
                    .shadow(color: cyan, radius: 4)
                    .offset(x: max(0, min(w - 5, w * CGFloat(clamped) - 2.5)))
            }
            .frame(maxHeight: .infinity)
        }
    }
}

private struct ClockMiniPillStyle: ButtonStyle {
    let active: Bool
    let palette: AuroraThemePalette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 8.5, weight: .bold, design: .rounded))
            .foregroundStyle(active ? .white : palette.textSecondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(active ? palette.accentPrimary : palette.surfaceElevated.opacity(0.9), in: Capsule())
            .overlay {
                Capsule().strokeBorder(active ? palette.borderRim : palette.borderSubtle, lineWidth: 0.6)
            }
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
    }
}

private struct ClockAtmosphere: View {
    @Environment(\.auroraPalette) private var palette
    let accent: Color
    let isDaylight: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(
                colors: [
                    (isDaylight ? palette.warmAccent : accent).opacity(0.14),
                    palette.accentSecondary.opacity(0.05),
                    .clear
                ],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )
            Circle()
                .fill((isDaylight ? palette.warmAccent : palette.cyanHighlight).opacity(0.16))
                .frame(width: 170, height: 170)
                .blur(radius: 48)
                .offset(x: 62, y: -78)
        }
        .allowsHitTesting(false)
    }
}

private struct DialHand: View {
    let length: CGFloat
    let width: CGFloat
    let angle: Double
    let color: Color
    var hasLumeStripe: Bool = false

    var body: some View {
        ZStack(alignment: .top) {
            Capsule(style: .continuous)
                .fill(color)
                .frame(width: width, height: length)
            if hasLumeStripe && width >= 2.2 {
                Capsule()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: max(1.0, width * 0.36), height: length * 0.45)
                    .padding(.top, 3)
            }
        }
        .offset(y: -length / 2.0)
        .rotationEffect(.degrees(angle))
    }
}

private struct SecondHandWithTail: View {
    let length: CGFloat
    let tailLength: CGFloat
    let angle: Double
    let color: Color

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(color)
                .frame(width: 1.5, height: length)
            Circle()
                .fill(color)
                .frame(width: 4.5, height: 4.5)
            Capsule()
                .fill(color.opacity(0.85))
                .frame(width: 2.2, height: tailLength)
        }
        .offset(y: -(length - tailLength) / 2.0)
        .rotationEffect(.degrees(angle))
    }
}
