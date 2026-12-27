import Foundation

@MainActor
final class WeatherService: ObservableObject {
    @Published private(set) var snapshot: WeatherSnapshot?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var usingCachedData = false

    private let client: NetworkClient
    private let cache = JSONFileStore<WeatherSnapshot>(url: AppPaths.weatherCacheURL)
    private var refreshTask: Task<Void, Never>?

    init(client: NetworkClient = NetworkClient()) {
        self.client = client
        if let cached = cache.loadOptional(), cached.hasRenderableData {
            snapshot = cached
        } else {
            snapshot = nil
        }
    }

    func refresh(locationName: String, latitude: Double, longitude: Double) async {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            await self?.performRefresh(locationName: locationName, latitude: latitude, longitude: longitude)
        }
        await refreshTask?.value
    }

    private func performRefresh(locationName: String, latitude: Double, longitude: Double) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(latitude)),
            URLQueryItem(name: "longitude", value: String(longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,precipitation_probability,weather_code"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "7")
        ]
        guard let url = components?.url else {
            errorMessage = "Could not construct the weather request."
            return
        }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            let response = try await client.json(OpenMeteoResponse.self, from: request)
            let parsed = try Self.parse(response, locationName: locationName, latitude: latitude, longitude: longitude)
            snapshot = parsed
            usingCachedData = false
            errorMessage = nil
            cache.save(parsed)
            AppLog.shared.info("Weather refreshed for \(locationName)")
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
            usingCachedData = snapshot != nil
            AppLog.shared.error("Weather refresh failed: \(error.localizedDescription)")
        }
    }

    static func parse(
        _ response: OpenMeteoResponse,
        locationName: String,
        latitude: Double,
        longitude: Double
    ) throws -> WeatherSnapshot {
        let timeZone = TimeZone(identifier: response.timezone) ?? .current

        let minuteFormatter = DateFormatter()
        minuteFormatter.locale = Locale(identifier: "en_US_POSIX")
        minuteFormatter.calendar = Calendar(identifier: .gregorian)
        minuteFormatter.timeZone = timeZone
        minuteFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm"

        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.calendar = Calendar(identifier: .gregorian)
        dayFormatter.timeZone = timeZone
        dayFormatter.dateFormat = "yyyy-MM-dd"

        guard let currentDate = minuteFormatter.date(from: response.current.time) else {
            throw NetworkError.decoding("Invalid current weather timestamp")
        }
        let current = CurrentWeather(
            date: currentDate,
            temperatureCelsius: response.current.temperature2m,
            apparentTemperatureCelsius: response.current.apparentTemperature,
            humidity: response.current.relativeHumidity2m,
            precipitationMillimeters: response.current.precipitation,
            windSpeedKPH: response.current.windSpeed10m,
            isDay: response.current.isDay == 1,
            weatherCode: response.current.weatherCode
        )

        var hourly: [HourlyWeather] = []
        for (index, timestamp) in response.hourly.time.enumerated() {
            guard let date = minuteFormatter.date(from: timestamp),
                  response.hourly.temperature2m.indices.contains(index),
                  response.hourly.weatherCode.indices.contains(index) else { continue }
            let probability = response.hourly.precipitationProbability.indices.contains(index)
                ? response.hourly.precipitationProbability[index] ?? 0 : 0
            hourly.append(HourlyWeather(
                date: date,
                temperatureCelsius: response.hourly.temperature2m[index],
                precipitationProbability: probability,
                weatherCode: response.hourly.weatherCode[index]
            ))
        }

        var daily: [DailyWeather] = []
        for (index, timestamp) in response.daily.time.enumerated() {
            guard let date = dayFormatter.date(from: timestamp),
                  response.daily.temperature2mMax.indices.contains(index),
                  response.daily.temperature2mMin.indices.contains(index),
                  response.daily.weatherCode.indices.contains(index) else { continue }
            let sunrise = response.daily.sunrise.indices.contains(index) ? minuteFormatter.date(from: response.daily.sunrise[index]) : nil
            let sunset = response.daily.sunset.indices.contains(index) ? minuteFormatter.date(from: response.daily.sunset[index]) : nil
            let probability = response.daily.precipitationProbabilityMax.indices.contains(index)
                ? response.daily.precipitationProbabilityMax[index] ?? 0 : 0
            daily.append(DailyWeather(
                date: date,
                highCelsius: response.daily.temperature2mMax[index],
                lowCelsius: response.daily.temperature2mMin[index],
                precipitationProbability: probability,
                weatherCode: response.daily.weatherCode[index],
                sunrise: sunrise,
                sunset: sunset
            ))
        }

        return WeatherSnapshot(
            fetchedAt: Date(),
            locationName: locationName,
            latitude: latitude,
            longitude: longitude,
            timeZoneIdentifier: timeZone.identifier,
            current: current,
            hourly: Array(hourly.prefix(25)),
            daily: Array(daily.prefix(7))
        )
    }
}
