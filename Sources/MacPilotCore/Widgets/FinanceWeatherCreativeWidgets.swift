import SwiftUI

// MARK: - 1. Crypto Watchlist Widget

struct CryptoWatchWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                AuroraBadgePill(text: "CRYPTO LIVE", symbol: "bitcoinsign.circle.fill", tint: palette.warmAccent)
                Spacer()
                if let date = desktop.cryptoFetchedAt {
                    Text(date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 9, design: .rounded))
                        .foregroundStyle(palette.textTertiary)
                }
                Button {
                    Task { await desktop.refreshCryptoIfNeeded(force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.plain)
            }

            if let error = desktop.cryptoError, desktop.cryptoQuotes.isEmpty {
                AuroraStatusEmptyView(
                    symbol: "wifi.exclamationmark",
                    title: "Crypto feed unavailable",
                    message: error,
                    actionTitle: "Retry"
                ) {
                    Task { await desktop.refreshCryptoIfNeeded(force: true) }
                }
            } else if desktop.cryptoQuotes.isEmpty {
                AuroraShimmerLoadingView(symbol: "bitcoinsign.circle.fill", title: "Loading Crypto", subtitle: "Connecting to Yahoo Finance")
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 7) {
                        ForEach(desktop.cryptoQuotes) { quote in
                            HStack(spacing: 9) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(quote.symbol.replacingOccurrences(of: "-USD", with: ""))
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundStyle(palette.textPrimary)
                                    Text(quote.displayName)
                                        .font(.system(size: 9, design: .rounded))
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                AuroraBadgePill(
                                    text: String(format: "%+.2f%%", quote.changePercent),
                                    symbol: quote.changePercent >= 0 ? "arrow.up.right" : "arrow.down.right",
                                    tint: quote.changePercent >= 0 ? .green : .red
                                )

                                Text(String(format: "$%.2f", quote.price))
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.textPrimary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(palette.surfaceElevated.opacity(0.74), in: RoundedRectangle(cornerRadius: 11))
                            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
                        }
                    }
                }
            }
        }
        .padding(14)
        .task { await desktop.refreshCryptoIfNeeded() }
    }
}

// MARK: - 2. Currency Converter Widget

struct CurrencyConverterWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    private var _amountText = State(initialValue: "100")
    private var amountText: String {
        get { _amountText.wrappedValue }
        nonmutating set { _amountText.wrappedValue = newValue }
    }
    private var amountBinding: Binding<String> { _amountText.projectedValue }

    private var _fromCode = State(initialValue: "USD")
    private var fromCode: String {
        get { _fromCode.wrappedValue }
        nonmutating set { _fromCode.wrappedValue = newValue }
    }
    private var fromBinding: Binding<String> { _fromCode.projectedValue }

    private var _toCode = State(initialValue: "INR")
    private var toCode: String {
        get { _toCode.wrappedValue }
        nonmutating set { _toCode.wrappedValue = newValue }
    }
    private var toBinding: Binding<String> { _toCode.projectedValue }

    private let currencies = ["USD", "EUR", "GBP", "INR", "JPY", "CAD", "AUD", "CHF", "SGD"]

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                AuroraBadgePill(text: "ECB REFERENCE", symbol: "dollarsign.arrow.circlepath", tint: .green)
                Spacer()
                if let snap = desktop.currencySnapshot {
                    Text(snap.dateText)
                        .font(.system(size: 9, design: .rounded))
                        .foregroundStyle(palette.textTertiary)
                }
                Button {
                    Task { await desktop.refreshCurrencyIfNeeded(force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.plain)
            }

            if let snap = desktop.currencySnapshot {
                let amount = Double(amountText) ?? 0
                let fromRate = snap.rates[fromCode] ?? 1.0
                let toRate = snap.rates[toCode] ?? 1.0
                let converted = fromRate > 0 ? (amount / fromRate) * toRate : 0

                HStack(spacing: 8) {
                    TextField("Amount", text: amountBinding)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))

                    Picker("", selection: fromBinding) {
                        ForEach(currencies, id: \.self) { Text($0).tag($0) }
                    }
                    .frame(width: 72)

                    Button {
                        let tmp = fromCode
                        fromCode = toCode
                        toCode = tmp
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .bold))
                            .padding(6)
                            .background(palette.surfaceSubtle, in: Circle())
                    }
                    .buttonStyle(.plain)

                    Picker("", selection: toBinding) {
                        ForEach(currencies, id: \.self) { Text($0).tag($0) }
                    }
                    .frame(width: 72)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(String(format: "%.2f", amount)) \(fromCode) =")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                    Text(String(format: "%.2f %@", converted, toCode))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.cyanHighlight)
                    Text("1 \(fromCode) = \(String(format: "%.4f", fromRate > 0 ? toRate / fromRate : 0)) \(toCode)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(palette.textTertiary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
            } else if let err = desktop.currencyError {
                AuroraStatusEmptyView(symbol: "wifi.exclamationmark", title: "Rates Unavailable", message: err, actionTitle: "Retry") {
                    Task { await desktop.refreshCurrencyIfNeeded(force: true) }
                }
            } else {
                AuroraShimmerLoadingView(symbol: "dollarsign.circle.fill", title: "Loading FX Rates", subtitle: "Fetching European Central Bank rates")
            }
        }
        .padding(14)
        .task { await desktop.refreshCurrencyIfNeeded() }
    }
}

// MARK: - 3. Air Quality, UV Index & Moon Phase Widget

struct AirQualityUVWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.auroraPalette) private var palette

    var body: some View {
        let s = settingsStore.settings
        let moon = MoonPhaseCalculator.phaseInfo()

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                AuroraBadgePill(text: s.weatherLocationName.uppercased(), symbol: "aqi.medium", tint: palette.cyanHighlight)
                Spacer()
                Button {
                    Task {
                        await desktop.refreshAirQualityIfNeeded(
                            locationName: s.weatherLocationName,
                            latitude: s.weatherLatitude,
                            longitude: s.weatherLongitude,
                            force: true
                        )
                    }
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.plain)
            }

            if let aqi = desktop.airQuality {
                let usAQI = aqi.usAQI ?? 0
                HStack(spacing: 12) {
                    AuroraRingGauge(
                        progress: min(1.0, Double(usAQI) / 200.0),
                        valueText: "\(usAQI)",
                        label: aqiLabel(usAQI),
                        tint: aqiColor(usAQI),
                        lineWidth: 6.5
                    )
                    .frame(width: 86, height: 86)

                    VStack(alignment: .leading, spacing: 6) {
                        AuroraMetricTile(
                            symbol: "sun.max.trianglebadge.exclamationmark",
                            label: "UV Index",
                            value: aqi.uvIndex.map { String(format: "%.1f", $0) } ?? "—",
                            tint: palette.warmAccent
                        )
                        AuroraMetricTile(
                            symbol: "smoke.fill",
                            label: "PM2.5 / PM10",
                            value: "\(aqi.pm25.map { String(format: "%.1f", $0) } ?? "—") / \(aqi.pm10.map { String(format: "%.0f", $0) } ?? "—")",
                            tint: palette.cyanHighlight
                        )
                    }
                }
            } else if let err = desktop.airQualityError {
                Text(err).font(.system(size: 10)).foregroundStyle(.orange)
            } else {
                ProgressView("Loading Open-Meteo Air Quality…")
                    .font(.system(size: 11))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Astronomical Moon Phase Card
            HStack(spacing: 10) {
                Image(systemName: moon.symbol)
                    .font(.system(size: 20))
                    .foregroundStyle(palette.warmAccent)
                    .frame(width: 32, height: 32)
                    .background(palette.warmAccent.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(moon.name)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                    Text("\(moon.illuminationPercent)% illuminated lunar cycle")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer()
            }
            .padding(10)
            .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
        }
        .padding(14)
        .task {
            await desktop.refreshAirQualityIfNeeded(
                locationName: s.weatherLocationName,
                latitude: s.weatherLatitude,
                longitude: s.weatherLongitude
            )
        }
    }

    private func aqiLabel(_ value: Int) -> String {
        switch value {
        case ...50: return "GOOD"
        case ...100: return "MODERATE"
        case ...150: return "SENSITIVE"
        default: return "POOR"
        }
    }

    private func aqiColor(_ value: Int) -> Color {
        switch value {
        case ...50: return .green
        case ...100: return palette.warmAccent
        case ...150: return .orange
        default: return .red
        }
    }
}

// MARK: - 4. Daily Inspiration & Personal Goals Widget

struct DailyQuoteWidget: View {
    @EnvironmentObject private var desktop: DesktopWidgetsStore
    @Environment(\.auroraPalette) private var palette

    private var _quoteOffset = State(initialValue: 0)
    private var quoteOffset: Int {
        get { _quoteOffset.wrappedValue }
        nonmutating set { _quoteOffset.wrappedValue = newValue }
    }

    private var _newGoal = State(initialValue: "")
    private var newGoal: String {
        get { _newGoal.wrappedValue }
        nonmutating set { _newGoal.wrappedValue = newValue }
    }
    private var newGoalBinding: Binding<String> { _newGoal.projectedValue }

    private static let quotes: [(quote: String, author: String)] = [
        ("Simplicity is about subtracting the obvious and adding the meaningful.", "John Maeda"),
        ("Design is not just what it looks like and feels like. Design is how it works.", "Steve Jobs"),
        ("Details are not the details. They make the design.", "Charles Eames"),
        ("Focus is saying no to a hundred other good ideas.", "Steve Jobs"),
        ("Quality is never an accident; it is always the result of intelligent effort.", "John Ruskin"),
        ("Small daily improvements over time lead to stunning results.", "Robin Sharma"),
        ("Make it work, make it right, make it fast.", "Kent Beck")
    ]

    var body: some View {
        let dayIndex = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        let entry = Self.quotes[(dayIndex + quoteOffset) % Self.quotes.count]

        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    AuroraBadgePill(text: "DAILY FOCUS", symbol: "quote.opening", tint: palette.accentSecondary)
                    Spacer()
                    Button {
                        quoteOffset += 1
                    } label: {
                        Image(systemName: "shuffle").font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                }

                Text("“\(entry.quote)”")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("— \(entry.author)")
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(11)
            .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }

            HStack {
                Text("TODAY'S INTENTIONS")
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(palette.textTertiary)
                Spacer()
                TextField("Add goal…", text: newGoalBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10))
                    .frame(maxWidth: 140)
                    .onSubmit {
                        desktop.addGoal(newGoal)
                        newGoal = ""
                    }
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 5) {
                    ForEach(Array(desktop.dailyGoals.enumerated()), id: \.offset) { idx, goal in
                        let done = desktop.dailyGoalsCompleted.indices.contains(idx) ? desktop.dailyGoalsCompleted[idx] : false
                        Button {
                            desktop.toggleGoal(at: idx)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(done ? .green : palette.textTertiary)
                                Text(goal)
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                                    .foregroundStyle(palette.textPrimary)
                                    .strikethrough(done)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(palette.surfaceElevated.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
    }
}
