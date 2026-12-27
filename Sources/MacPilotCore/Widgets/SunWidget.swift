import SwiftUI

struct SunWidget: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var weather: WeatherService

    private var settings: AppSettings { settingsStore.settings }

    private var locationTimeZone: TimeZone {
        if let snapshot = weather.snapshot,
           abs(snapshot.latitude - settings.weatherLatitude) < 0.02,
           abs(snapshot.longitude - settings.weatherLongitude) < 0.02,
           let zone = TimeZone(identifier: snapshot.timeZoneIdentifier) {
            return zone
        }
        let halfHours = Int(((settings.weatherLongitude / 15.0) * 2).rounded())
        return TimeZone(secondsFromGMT: halfHours * 1_800) ?? .current
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let zone = locationTimeZone
            let events = solarEvents(for: timeline.date, timeZone: zone)
            let position = SolarCalculator.position(
                at: timeline.date,
                latitude: settings.weatherLatitude,
                longitude: settings.weatherLongitude
            )
            GeometryReader { proxy in
                let compact = proxy.size.height < 225
                let arcHeight = max(54, min(108, proxy.size.height - (compact ? 114 : 136)))
                VStack(alignment: .leading, spacing: compact ? 5 : 8) {
                    header(events: events, position: position, date: timeline.date, timeZone: zone, compact: compact)
                    SolarArcView(
                        date: timeline.date,
                        events: events,
                        timeZone: zone,
                        compact: compact
                    )
                    .frame(height: arcHeight)
                    .accessibilityHidden(true)
                    metricsRow(events: events, timeZone: zone, compact: compact)
                    if !compact {
                        HStack {
                            Label("Altitude \(Int(position.altitudeDegrees.rounded()))°", systemImage: "arrow.up.to.line")
                            Spacer()
                            Label("Azimuth \(Int(position.azimuthDegrees.rounded()))°", systemImage: "location.north.line")
                        }
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                    }
                }
                .padding(compact ? 11 : 15)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sun and daylight for \(settings.weatherLocationName)")
    }

    private func header(
        events: SolarEvents,
        position: SolarPosition,
        date: Date,
        timeZone: TimeZone,
        compact: Bool
    ) -> some View {
        HStack(alignment: .center, spacing: 8) {
            ZStack {
                Circle()
                    .fill(daylightTint(events: events, date: date).opacity(0.16))
                    .frame(width: compact ? 27 : 32, height: compact ? 27 : 32)
                Image(systemName: isDaylight(events: events, date: date) ? "sun.max.fill" : "moon.stars.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: compact ? 13 : 15, weight: .medium))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(settings.weatherLocationName)
                    .font(.system(size: compact ? 10 : 11, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Text(daySummary(events: events, date: date, isDay: isDaylight(events: events, date: date), altitude: position.altitudeDegrees))
                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(timeZoneLabel(for: timeZone, at: date))
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.primary.opacity(0.07), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
        }
    }

    private func metricsRow(events: SolarEvents, timeZone: TimeZone, compact: Bool) -> some View {
        HStack(spacing: 0) {
            SolarTime(
                label: "Sunrise",
                symbol: "sunrise.fill",
                date: events.sunrise,
                timeText: formattedTime(events.sunrise, in: timeZone),
                tint: .orange,
                compact: compact
            )
            Divider().frame(height: compact ? 30 : 36).opacity(0.24)
            SolarTime(
                label: "Sunset",
                symbol: "sunset.fill",
                date: events.sunset,
                timeText: formattedTime(events.sunset, in: timeZone),
                tint: .pink,
                compact: compact
            )
            Divider().frame(height: compact ? 30 : 36).opacity(0.24)
            VStack(spacing: 2) {
                Label("Daylight", systemImage: "sun.horizon.fill")
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(daylightText(events))
                    .font(.system(size: compact ? 10.5 : 12, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sunrise \(formattedTime(events.sunrise, in: timeZone)), sunset \(formattedTime(events.sunset, in: timeZone)), daylight \(daylightText(events))")
    }

    private func solarEvents(for date: Date, timeZone: TimeZone) -> SolarEvents {
        if let snapshot = weather.snapshot,
           abs(snapshot.latitude - settings.weatherLatitude) < 0.02,
           abs(snapshot.longitude - settings.weatherLongitude) < 0.02,
           let day = snapshot.renderableDaily.first(where: {
               var calendar = Calendar(identifier: .gregorian)
               calendar.timeZone = timeZone
               return calendar.isDate($0.date, inSameDayAs: date)
           }),
           let sunrise = day.sunrise,
           let sunset = day.sunset,
           sunset > sunrise {
            return SolarEvents(sunrise: sunrise, sunset: sunset)
        }
        return SolarCalculator.events(
            for: date,
            latitude: settings.weatherLatitude,
            longitude: settings.weatherLongitude,
            timeZone: timeZone
        )
    }

    private func isDaylight(events: SolarEvents, date: Date) -> Bool {
        guard let sunrise = events.sunrise, let sunset = events.sunset else { return false }
        return date >= sunrise && date <= sunset
    }

    private func daylightTint(events: SolarEvents, date: Date) -> Color {
        isDaylight(events: events, date: date) ? .orange : .indigo
    }

    private func daySummary(events: SolarEvents, date: Date, isDay: Bool, altitude: Double) -> String {
        guard altitude > -1.0 || isDay else { return "Night · below the horizon" }
        guard let sunrise = events.sunrise, let sunset = events.sunset else { return "Polar day or night" }
        if date < sunrise {
            return "Sunrise in \(shortDuration(sunrise.timeIntervalSince(date)))"
        }
        if date > sunset {
            return "Night · sunset was \(shortDuration(date.timeIntervalSince(sunset))) ago"
        }
        let progress = min(1, max(0, date.timeIntervalSince(sunrise) / sunset.timeIntervalSince(sunrise)))
        return "Daylight · \(Int((progress * 100).rounded()))% elapsed"
    }

    private func daylightText(_ events: SolarEvents) -> String {
        guard let duration = events.daylightDuration else { return "—" }
        let hours = Int(duration / 3_600)
        let minutes = Int(duration.truncatingRemainder(dividingBy: 3_600) / 60)
        return "\(hours)h \(minutes)m"
    }

    private func shortDuration(_ interval: TimeInterval) -> String {
        let totalMinutes = max(1, Int(interval / 60))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    private func formattedTime(_ date: Date?, in timeZone: TimeZone) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = settings.clockUse24Hour ? "HH:mm" : "h:mm a"
        return formatter.string(from: date)
    }

    private func timeZoneLabel(for timeZone: TimeZone, at date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "zzz"
        return formatter.string(from: date)
    }
}

private struct SolarArcView: View {
    @Environment(\.auroraPalette) private var palette
    let date: Date
    let events: SolarEvents
    let timeZone: TimeZone
    let compact: Bool

    private var fraction: Double? {
        guard let sunrise = events.sunrise, let sunset = events.sunset, sunset > sunrise else { return nil }
        return date.timeIntervalSince(sunrise) / sunset.timeIntervalSince(sunrise)
    }

    private var daylightProgress: Double {
        min(1, max(0, fraction ?? 0))
    }

    private var isDaylight: Bool {
        guard let fraction else { return false }
        return fraction >= 0 && fraction <= 1
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let height = max(1, proxy.size.height)
            let horizonY = height - (compact ? 16 : 19)
            let amplitude = max(12, horizonY - (compact ? 12 : 15))

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: isDaylight
                                ? [palette.warmAccent.opacity(0.16), palette.cyanHighlight.opacity(0.06), palette.surfaceElevated.opacity(0.5)]
                                : [palette.accentSecondary.opacity(0.20), palette.accentPrimary.opacity(0.06), palette.surfaceElevated.opacity(0.6)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(palette.borderSubtle, lineWidth: 0.75)
                    }

                arcPath(width: width, horizonY: horizonY, amplitude: amplitude, progress: 1)
                    .stroke(
                        LinearGradient(colors: [palette.warmAccent.opacity(0.32), palette.accentSecondary.opacity(0.28)], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [4, 4])
                    )

                if isDaylight, let sunrise = events.sunrise, let sunset = events.sunset {
                    let elapsed = (date.timeIntervalSince(sunrise) / max(1, sunset.timeIntervalSince(sunrise))).clamped(to: 0...1)
                    arcPath(width: width, horizonY: horizonY, amplitude: amplitude, progress: elapsed)
                        .stroke(
                            LinearGradient(colors: [palette.warmAccent.opacity(0.75), .yellow, palette.accentSecondary.opacity(0.85)], startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
                        )
                    let point = pointOnPath(width: width, horizonY: horizonY, amplitude: amplitude, progress: elapsed)
                    ZStack {
                        Circle().fill(palette.warmAccent.opacity(0.28)).frame(width: compact ? 28 : 36, height: compact ? 28 : 36).blur(radius: 7)
                        Circle()
                            .fill(RadialGradient(colors: [.white, .yellow, palette.warmAccent], center: .center, startRadius: 1, endRadius: compact ? 8 : 10))
                            .frame(width: compact ? 16 : 20, height: compact ? 16 : 20)
                            .overlay(Circle().strokeBorder(.white.opacity(0.82), lineWidth: 0.8))
                            .shadow(color: palette.warmAccent.opacity(0.85), radius: 8)
                    }
                    .position(point)
                } else {
                    ZStack {
                        Circle().fill(palette.accentSecondary.opacity(0.30)).frame(width: compact ? 26 : 34, height: compact ? 26 : 34).blur(radius: 8)
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: compact ? 16 : 20, weight: .medium))
                            .foregroundStyle(palette.accentSecondary, palette.warmAccent.opacity(0.9))
                    }
                    .position(x: width / 2, y: max(compact ? 16 : 19, horizonY - amplitude - 4))
                }

                Rectangle()
                    .fill(palette.borderRim.opacity(0.38))
                    .frame(width: max(0, width - 14), height: 0.75)
                    .position(x: width / 2, y: horizonY + 1)

                HStack {
                    Text(formattedEvent(events.sunrise))
                    Spacer()
                    Text(formattedEvent(events.sunset))
                }
                .font(.system(size: 8, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 8)
                .position(x: width / 2, y: height - 6)
            }
        }
    }

    private func arcPath(width: CGFloat, horizonY: CGFloat, amplitude: CGFloat, progress: Double) -> Path {
        var path = Path()
        let steps = max(12, Int(64 * progress))
        guard steps > 0 else { return path }
        for index in 0...steps {
            let t = progress * Double(index) / Double(steps)
            let point = pointOnPath(width: width, horizonY: horizonY, amplitude: amplitude, progress: t)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    private func pointOnPath(width: CGFloat, horizonY: CGFloat, amplitude: CGFloat, progress: Double) -> CGPoint {
        let horizontalPadding: CGFloat = 11
        let usableWidth = max(1, width - horizontalPadding * 2)
        let angle = progress * .pi
        return CGPoint(
            x: horizontalPadding + usableWidth * progress,
            y: horizonY - sin(angle) * amplitude
        )
    }

    private func formattedEvent(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }
}

private struct SolarTime: View {
    @Environment(\.auroraPalette) private var palette
    let label: String
    let symbol: String
    let date: Date?
    let timeText: String
    let tint: Color
    let compact: Bool

    var body: some View {
        VStack(spacing: 3) {
            Label(label.uppercased(), systemImage: symbol)
                .font(.system(size: 7.5, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(timeText)
                .font(.system(size: compact ? 10.5 : 12, weight: .bold, design: .rounded))
                .foregroundStyle(palette.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(palette.surfaceElevated.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.borderSubtle, lineWidth: 0.65)
        }
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(range.upperBound, max(range.lowerBound, self))
    }
}
