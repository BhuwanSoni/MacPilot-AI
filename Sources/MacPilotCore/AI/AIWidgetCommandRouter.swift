import AppKit
import Foundation

struct AIWidgetCommandResult: Equatable {
    let handled: Bool
    let summary: String
    let openedWidgets: [WidgetKind]
}

@MainActor
final class AIWidgetCommandRouter {
    private let networkClient = NetworkClient()

    func executeIfLocalCommand(
        _ rawPrompt: String,
        widgetEngine: WidgetEngine,
        auroraTheme: AuroraThemeManager,
        desktopWidgets: DesktopWidgetsStore,
        focus: FocusTimer,
        settingsStore: SettingsStore,
        weather: WeatherService,
        launcher: LauncherStore,
        smartDesktop: SmartDesktopService
    ) async -> AIWidgetCommandResult? {
        let trimmed = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        // 1. Focus mode commands
        if lower.contains("enable focus mode") || lower == "focus mode on" {
            smartDesktop.setFocusMode(true)
            return AIWidgetCommandResult(handled: true, summary: "Enabled Smart Focus Mode (Focus Timer, Tasks & Calendar).", openedWidgets: [.focus, .tasks, .calendar])
        }
        if lower.contains("disable focus mode") || lower == "focus mode off" || lower.contains("exit focus mode") {
            smartDesktop.setFocusMode(false)
            return AIWidgetCommandResult(handled: true, summary: "Exited Smart Focus Mode and restored your widget visibility.", openedWidgets: [])
        }

        // 2. Pomodoro / Focus Timer creation (e.g. "Create a Pomodoro timer for 50 minutes")
        if (lower.contains("pomodoro") || lower.contains("focus timer") || lower.contains("timer for"))
            && (lower.contains("create") || lower.contains("start") || lower.contains("set")) {
            let minutes = Self.extractFirstInt(from: lower) ?? settingsStore.settings.focusWorkMinutes
            let clamped = min(180, max(1, minutes))
            settingsStore.settings.focusWorkMinutes = clamped
            focus.reset(workMinutes: clamped)
            focus.start(workMinutes: clamped, breakMinutes: settingsStore.settings.focusBreakMinutes)
            _ = widgetEngine.ensureVisibleWidget(kind: .focus)
            return AIWidgetCommandResult(
                handled: true,
                summary: "Started a \(clamped)-minute Pomodoro focus session and opened the Focus Timer widget.",
                openedWidgets: [.focus]
            )
        }

        // 3. Countdown creation (e.g. "Add a countdown for my next exam")
        if lower.contains("countdown") && (lower.contains("add") || lower.contains("create") || lower.contains("set")) {
            let days = Self.extractFirstInt(from: lower) ?? 7
            let targetDate = Date().addingTimeInterval(TimeInterval(max(1, days)) * 86_400)
            let cleanedTitle = Self.extractCountdownTitle(from: trimmed)
            let item = desktopWidgets.addCountdown(title: cleanedTitle, targetDate: targetDate)
            _ = widgetEngine.ensureVisibleWidget(kind: .countdown)
            return AIWidgetCommandResult(
                handled: true,
                summary: "Added countdown \"\(item.title)\" for \(targetDate.formatted(date: .abbreviated, time: .omitted)) and opened Countdown widget.",
                openedWidgets: [.countdown]
            )
        }

        // 4. Desktop layout switching (e.g. "Change my desktop to the productivity layout")
        if lower.contains("layout") || lower.contains("workspace preset") {
            for preset in DesktopLayoutPresetKind.allCases where preset != .custom {
                if lower.contains(preset.rawValue) || lower.contains(preset.title.lowercased()) {
                    let instances = widgetEngine.applyPreset(preset)
                    if !widgetEngine.isVisible { widgetEngine.showAll() }
                    return AIWidgetCommandResult(
                        handled: true,
                        summary: "Switched desktop to the \(preset.title) layout (\(instances.count) widgets active).",
                        openedWidgets: instances.map(\.kind)
                    )
                }
            }
        }

        // 5. Theme switching (e.g. "Switch theme to cyberpunk")
        if lower.contains("theme") {
            for theme in AuroraThemeKind.allCases {
                if lower.contains(theme.title.lowercased()) || lower.contains(theme.rawValue.replacingOccurrences(of: "_", with: " ")) {
                    auroraTheme.selectTheme(theme)
                    return AIWidgetCommandResult(
                        handled: true,
                        summary: "Applied the \(theme.title) Aurora theme across widgets and desktop glass.",
                        openedWidgets: []
                    )
                }
            }
        }

        // 6. Weather city lookup (e.g. "Show the weather for Jaipur")
        if lower.contains("weather") && (lower.contains(" for ") || lower.contains(" in ")) {
            if let city = Self.extractCityName(from: trimmed) {
                return await handleWeatherLookup(
                    city: city,
                    widgetEngine: widgetEngine,
                    desktopWidgets: desktopWidgets,
                    settingsStore: settingsStore,
                    weather: weather
                )
            }
        }

        // 7. Launch macOS application (e.g. "Open Safari", "Launch Terminal")
        if lower.hasPrefix("open ") || lower.hasPrefix("launch ") {
            let candidate = trimmed
                .replacingOccurrences(of: "^(?i)(open|launch)\\s+", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let allApps = launcher.items + launcher.appLibrary
            if let matchedApp = allApps.first(where: { $0.name.localizedCaseInsensitiveCompare(candidate) == .orderedSame })
                ?? allApps.first(where: { $0.name.localizedCaseInsensitiveContains(candidate) }) {
                launcher.launch(matchedApp)
                return AIWidgetCommandResult(
                    handled: true,
                    summary: "Launched \(matchedApp.name).",
                    openedWidgets: []
                )
            }
        }

        // 8. Hide desktop widgets
        if lower.contains("hide desktop") || lower.contains("hide all widgets") || lower == "hide widgets" {
            widgetEngine.hideAll()
            return AIWidgetCommandResult(handled: true, summary: "Hid desktop widgets.", openedWidgets: [])
        }

        // 9. Multi-widget show/open intent (e.g. "Show my calendar and tasks", "Show my CPU and memory usage")
        if lower.contains("show ") || lower.contains("open ") || lower.contains("display ") || lower.contains("add ") {
            let matchedKinds = Self.matchedWidgetKinds(in: lower)
            if !matchedKinds.isEmpty {
                for kind in matchedKinds {
                    _ = widgetEngine.ensureVisibleWidget(kind: kind)
                }
                let names = matchedKinds.map(\.title).joined(separator: ", ")
                return AIWidgetCommandResult(
                    handled: true,
                    summary: "Activated and opened on desktop: \(names).",
                    openedWidgets: matchedKinds
                )
            }
        }

        return nil
    }

    private func handleWeatherLookup(
        city: String,
        widgetEngine: WidgetEngine,
        desktopWidgets: DesktopWidgetsStore,
        settingsStore: SettingsStore,
        weather: WeatherService
    ) async -> AIWidgetCommandResult {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        components?.queryItems = [
            URLQueryItem(name: "name", value: city),
            URLQueryItem(name: "count", value: "1"),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components?.url else {
            return AIWidgetCommandResult(handled: true, summary: "Could not build geocoding URL for \"\(city)\".", openedWidgets: [])
        }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 12
            let data = try await networkClient.data(for: request).0
            struct GeoResponse: Decodable {
                struct Place: Decodable {
                    let name: String
                    let country: String?
                    let latitude: Double
                    let longitude: Double
                }
                let results: [Place]?
            }
            let decoded = try JSONDecoder().decode(GeoResponse.self, from: data)
            guard let place = decoded.results?.first else {
                return AIWidgetCommandResult(
                    handled: true,
                    summary: "Open-Meteo Geocoding could not find \"\(city)\". Try a full city name.",
                    openedWidgets: []
                )
            }

            let label = [place.name, place.country].compactMap { $0 }.joined(separator: ", ")
            settingsStore.settings.weatherLocationName = label
            settingsStore.settings.weatherLatitude = place.latitude
            settingsStore.settings.weatherLongitude = place.longitude
            settingsStore.settings.weatherUseCurrentLocation = false

            await weather.refresh(locationName: label, latitude: place.latitude, longitude: place.longitude)
            await desktopWidgets.refreshAirQualityIfNeeded(locationName: label, latitude: place.latitude, longitude: place.longitude, force: true)
            _ = widgetEngine.ensureVisibleWidget(kind: .weather)

            if let snap = weather.snapshot {
                let temp = snap.current.temperatureCelsius.temperature(in: settingsStore.settings.weatherUnit)
                let condition = WeatherCode.description(snap.current.weatherCode)
                return AIWidgetCommandResult(
                    handled: true,
                    summary: "Switched Weather widget to \(label): \(temp), \(condition).",
                    openedWidgets: [.weather]
                )
            }
            return AIWidgetCommandResult(handled: true, summary: "Updated Weather location to \(label).", openedWidgets: [.weather])
        } catch {
            return AIWidgetCommandResult(
                handled: true,
                summary: "Weather lookup for \(city) failed: \(error.localizedDescription)",
                openedWidgets: []
            )
        }
    }

    // MARK: - Pure Deterministic NLP Helpers

    nonisolated static func matchedWidgetKinds(in lowerPrompt: String) -> [WidgetKind] {
        var found: [WidgetKind] = []
        let mappings: [(keywords: [String], kind: WidgetKind)] = [
            (["calendar", "meeting", "schedule", "events"], .calendar),
            (["task", "todo", "checklist"], .tasks),
            (["note", "notes", "scratchpad"], .notes),
            (["pomodoro", "focus timer"], .focus),
            (["cpu", "memory", "ram", "system monitor"], .system),
            (["battery", "power", "cycles"], .batteryHealth),
            (["network", "internet speed", "bandwidth"], .networkSpeed),
            (["storage", "disk space"], .storageBreakdown),
            (["process", "running apps"], .processMonitor),
            (["weather", "forecast", "temperature"], .weather),
            (["air quality", "aqi", "uv index", "moon"], .airQuality),
            (["sunrise", "sunset", "sun", "daylight"], .sunrise),
            (["analog clock", "watch face", "chronograph"], .analogClock),
            (["world clock", "time zone"], .worldClock),
            (["clock", "time"], .clock),
            (["year progress"], .yearProgress),
            (["stopwatch"], .stopwatch),
            (["habit"], .habits),
            (["countdown"], .countdown),
            (["stock", "market", "equities"], .stocks),
            (["crypto", "bitcoin", "btc", "eth"], .cryptoWatch),
            (["currency", "exchange rate", "fx"], .currencyConverter),
            (["music", "now playing"], .media),
            (["visualizer", "spectrum"], .audioVisualizer),
            (["ambient", "rain", "white noise"], .ambientSound),
            (["video", "youtube", "netflix"], .videoPlayer),
            (["clipboard"], .clipboardHistory),
            (["qr"], .qrGenerator),
            (["unit converter", "convert units"], .unitConverter),
            (["drop zone", "file drop"], .fileDropZone),
            (["quote", "inspiration"], .dailyQuote),
            (["photo", "memories", "slideshow"], .wallpaper),
            (["calculator"], .calculator),
            (["launcher", "apps"], .launcher)
        ]

        for entry in mappings {
            if entry.keywords.contains(where: { lowerPrompt.contains($0) }) {
                if !found.contains(entry.kind) { found.append(entry.kind) }
            }
        }
        return found
    }

    nonisolated static func extractFirstInt(from text: String) -> Int? {
        let pattern = #"\b(\d{1,4})\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[range])
    }

    nonisolated static func extractCityName(from text: String) -> String? {
        let pattern = #"(?i)(?:weather|forecast)\s+(?:for|in|at)\s+([A-Za-z\s\-]+?)(?:[?.!]|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        let city = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        return city.isEmpty ? nil : city
    }

    nonisolated static func extractCountdownTitle(from text: String) -> String {
        let pattern = #"(?i)countdown\s+(?:for|to)\s+(?:my\s+)?(.+?)(?:\s+in\s+\d+\s+days?|[?.!]|$)"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text) {
            let extracted = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !extracted.isEmpty { return extracted.capitalized }
        }
        return "Milestone"
    }
}
