import SwiftUI

struct WeatherWidget: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var weather: WeatherService
    @EnvironmentObject private var settingsStore: SettingsStore

    private var _expanded = State(initialValue: false)
    private var expanded: Bool {
        get { _expanded.wrappedValue }
        nonmutating set { _expanded.wrappedValue = newValue }
    }

    private var unit: WeatherUnit { settingsStore.settings.weatherUnit }

    var body: some View {
        ZStack(alignment: .topLeading) {
            WeatherAtmosphere(snapshot: weather.snapshot)

            Group {
                if let snapshot = weather.snapshot, snapshot.hasRenderableData {
                    GeometryReader { proxy in
                        weatherContent(snapshot, compact: proxy.size.height < 330)
                    }
                } else if weather.isLoading {
                    loadingState
                } else {
                    unavailableState
                }
            }
        }
        .accessibilityElement(children: .contain)
        .onAppear { AppLog.shared.info("Weather widget rendered") }
        .task { await appModel.refreshWeatherIfNeeded() }
    }

    private func weatherContent(_ snapshot: WeatherSnapshot, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 13) {
            header(snapshot)
            current(snapshot, compact: compact)

            if !compact {
                metrics(snapshot)
            }

            HourlyStrip(hourly: snapshot.renderableHourly, unit: unit)

            if let error = weather.errorMessage {
                compactError(error)
            }

            if expanded {
                ScrollView(.vertical) {
                    DailyList(daily: snapshot.renderableDaily, unit: unit)
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: 136)
            } else {
                DailyMiniStrip(daily: snapshot.renderableDaily, unit: unit)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private func header(_ snapshot: WeatherSnapshot) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(WeatherCode.tint(snapshot.current.weatherCode))
                    Text(snapshot.locationName.isEmpty ? "Current location" : snapshot.locationName)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                }
                Text(weather.usingCachedData ? "Cached weather" : "Updated \(snapshot.fetchedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                Image(systemName: expanded ? "rectangle.compress.vertical" : "calendar.day.timeline.left")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 25, height: 25)
                    .background(.primary.opacity(0.055), in: Circle())
            }
            .buttonStyle(.plain)
            .help(expanded ? "Show compact forecast" : "Show 7-day forecast")
            .accessibilityLabel(expanded ? "Show compact forecast" : "Show seven day forecast")

            Button {
                Task { await appModel.refreshWeather() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 25, height: 25)
                    .background(.primary.opacity(0.055), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(weather.isLoading)
            .help("Refresh weather")
            .accessibilityLabel("Refresh weather")
        }
    }

    private func current(_ snapshot: WeatherSnapshot, compact: Bool) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: compact ? 1 : 3) {
                HStack(alignment: .top, spacing: 3) {
                    Text(snapshot.current.temperatureCelsius.temperature(in: unit))
                        .font(.system(size: compact ? 45 : 54, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.72)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                    Text(unit == .celsius ? "C" : "F")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.top, 7)
                }
                Text(WeatherCode.description(snapshot.current.weatherCode))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 5) {
                Image(systemName: WeatherCode.symbol(snapshot.current.weatherCode, isDay: snapshot.current.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: compact ? 31 : 40, weight: .light))
                    .accessibilityLabel(WeatherCode.description(snapshot.current.weatherCode))

                if let day = snapshot.renderableDaily.first {
                    HStack(spacing: 5) {
                        Text(day.highCelsius.temperature(in: unit))
                            .fontWeight(.semibold)
                        Text(day.lowCelsius.temperature(in: unit))
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 11, design: .rounded))
                }
            }
        }
    }

    private func metrics(_ snapshot: WeatherSnapshot) -> some View {
        HStack(spacing: 7) {
            WeatherMetric(symbol: "thermometer.medium", label: "Feels", value: snapshot.current.apparentTemperatureCelsius.temperature(in: unit))
            WeatherMetric(symbol: "humidity.fill", label: "Humidity", value: "\(max(0, min(100, snapshot.current.humidity)))%")
            WeatherMetric(symbol: "wind", label: "Wind", value: safeWind(snapshot.current.windSpeedKPH))
        }
    }

    private var loadingState: some View {
        AuroraShimmerLoadingView(
            symbol: "cloud.sun.fill",
            title: "Reading the sky",
            subtitle: "Connecting to Open-Meteo"
        )
    }

    private var unavailableState: some View {
        VStack(spacing: 10) {
            AuroraStatusEmptyView(
                symbol: "cloud.sun",
                title: "Live weather unavailable",
                message: weather.errorMessage ?? "MacPilot does not invent weather data. Check your connection or choose a location in Settings."
            )
            HStack(spacing: 8) {
                Button("Settings") { appModel.selectedSection = .settings }
                    .buttonStyle(PillButtonStyle())
                Button("Try Again") { Task { await appModel.refreshWeather() } }
                    .buttonStyle(PillButtonStyle(prominent: true))
            }
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func compactError(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "wifi.exclamationmark")
                .foregroundStyle(.orange)
            Text(message)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button("Retry") { Task { await appModel.refreshWeather() } }
                .buttonStyle(.plain)
                .fontWeight(.semibold)
        }
        .font(.system(size: 9, design: .rounded))
        .foregroundStyle(.secondary)
    }

    private func safeWind(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        return "\(Int(value.rounded())) km/h"
    }
}

private struct WeatherAtmosphere: View {
    let snapshot: WeatherSnapshot?

    var body: some View {
        let tint = snapshot.map { WeatherCode.tint($0.current.weatherCode) } ?? .blue
        ZStack(alignment: .topTrailing) {
            LinearGradient(
                colors: [tint.opacity(snapshot?.current.isDay == false ? 0.09 : 0.15), .clear],
                startPoint: .topTrailing,
                endPoint: .center
            )
            Circle()
                .fill(tint.opacity(0.16))
                .frame(width: 190, height: 190)
                .blur(radius: 48)
                .offset(x: 66, y: -85)
        }
        .allowsHitTesting(false)
    }
}

private struct WeatherMetric: View {
    @Environment(\.auroraPalette) private var palette
    let symbol: String
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(palette.cyanHighlight)
                .frame(width: 18, height: 18)
                .background(palette.cyanHighlight.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(label.uppercased())
                    .font(.system(size: 7.2, weight: .bold, design: .rounded))
                    .tracking(0.5)
                    .foregroundStyle(palette.textTertiary)
                Text(value)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.borderSubtle, lineWidth: 0.7)
        }
    }
}

private struct HourlyStrip: View {
    @Environment(\.auroraPalette) private var palette
    let hourly: [HourlyWeather]
    let unit: WeatherUnit

    var body: some View {
        let threshold = Calendar.current.date(byAdding: .hour, value: -1, to: Date()) ?? Date()
        let upcoming = Array(hourly.filter { $0.date >= threshold }.prefix(6))

        if !upcoming.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("HOURLY CURVE")
                        .font(.system(size: 8, weight: .heavy, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    AuroraBadgePill(text: "NEXT \(upcoming.count)H", tint: palette.cyanHighlight)
                }

                if upcoming.count >= 2 {
                    AuroraLineChart(
                        values: upcoming.map(\.temperatureCelsius),
                        color: palette.cyanHighlight,
                        showMinMaxDots: true
                    )
                    .frame(height: 24)
                    .padding(.horizontal, 6)
                }

                HStack(spacing: 5) {
                    ForEach(Array(upcoming.enumerated()), id: \.offset) { index, point in
                        VStack(spacing: 4) {
                            Text(index == 0 ? "Now" : point.date.formatted(.dateTime.hour()))
                                .font(.system(size: 8, weight: index == 0 ? .bold : .medium, design: .rounded))
                                .foregroundStyle(index == 0 ? palette.cyanHighlight : palette.textSecondary)
                                .lineLimit(1)
                            Image(systemName: WeatherCode.symbol(point.weatherCode))
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 13.5, weight: .light))
                            Text(point.temperatureCelsius.temperature(in: unit))
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.textPrimary)
                                .monospacedDigit()
                            HStack(spacing: 2) {
                                Image(systemName: "drop.fill")
                                    .font(.system(size: 5.5))
                                Text("\(max(0, min(100, point.precipitationProbability)))%")
                                    .font(.system(size: 7, design: .rounded))
                            }
                            .foregroundStyle(palette.cyanHighlight.opacity(point.precipitationProbability > 0 ? 0.92 : 0.35))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6.5)
                        .background(
                            (index == 0 ? palette.accentPrimary.opacity(0.14) : palette.surfaceElevated.opacity(0.65)),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(index == 0 ? palette.accentPrimary.opacity(0.32) : palette.borderSubtle, lineWidth: 0.7)
                        }
                    }
                }
            }
        }
    }
}

private struct DailyMiniStrip: View {
    @Environment(\.auroraPalette) private var palette
    let daily: [DailyWeather]
    let unit: WeatherUnit

    var body: some View {
        let days = Array(daily.prefix(3))
        if !days.isEmpty {
            HStack(spacing: 6) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    HStack(spacing: 5) {
                        Image(systemName: WeatherCode.symbol(day.weatherCode))
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 13, weight: .light))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(index == 0 ? "Today" : day.date.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.textPrimary)
                            HStack(spacing: 4) {
                                Text(day.highCelsius.temperature(in: unit))
                                    .fontWeight(.bold)
                                    .foregroundStyle(palette.textPrimary)
                                Text(day.lowCelsius.temperature(in: unit))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .font(.system(size: 9, design: .rounded))
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 6)
                    .background(palette.surfaceElevated.opacity(0.7), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(palette.borderSubtle, lineWidth: 0.65)
                    }
                }
            }
        }
    }
}

private struct DailyList: View {
    @Environment(\.auroraPalette) private var palette
    let daily: [DailyWeather]
    let unit: WeatherUnit

    var body: some View {
        let weekMin = daily.map(\.lowCelsius).min() ?? 0
        let weekMax = max(weekMin + 1, daily.map(\.highCelsius).max() ?? 1)
        let span = weekMax - weekMin

        VStack(spacing: 3.5) {
            ForEach(Array(daily.enumerated()), id: \.offset) { index, day in
                let startFrac = max(0, min(1, (day.lowCelsius - weekMin) / span))
                let endFrac = max(startFrac + 0.08, min(1, (day.highCelsius - weekMin) / span))

                HStack(spacing: 8) {
                    Text(index == 0 ? "Today" : day.date.formatted(.dateTime.weekday(.abbreviated)))
                        .fontWeight(index == 0 ? .bold : .medium)
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 44, alignment: .leading)
                    Image(systemName: WeatherCode.symbol(day.weatherCode))
                        .symbolRenderingMode(.multicolor)
                        .frame(width: 17)
                    HStack(spacing: 2) {
                        Image(systemName: "drop.fill").font(.system(size: 6))
                        Text("\(max(0, min(100, day.precipitationProbability)))%")
                    }
                    .foregroundStyle(palette.cyanHighlight.opacity(0.88))
                    .frame(width: 34, alignment: .leading)

                    Text(day.lowCelsius.temperature(in: unit))
                        .foregroundStyle(palette.textSecondary)
                        .monospacedDigit()
                        .frame(width: 26, alignment: .trailing)

                    GeometryReader { bar in
                        let w = max(1, bar.size.width)
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(palette.surfaceSubtle)
                                .frame(height: 4)
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [palette.cyanHighlight, palette.warmAccent],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(6, w * CGFloat(endFrac - startFrac)), height: 4)
                                .offset(x: w * CGFloat(startFrac))
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(height: 10)

                    Text(day.highCelsius.temperature(in: unit))
                        .fontWeight(.bold)
                        .foregroundStyle(palette.textPrimary)
                        .monospacedDigit()
                        .frame(width: 26, alignment: .trailing)
                }
                .font(.system(size: 9.5, design: .rounded))
                .padding(.vertical, 4.5)
                .padding(.horizontal, 7)
                .background(palette.surfaceElevated.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }
}
