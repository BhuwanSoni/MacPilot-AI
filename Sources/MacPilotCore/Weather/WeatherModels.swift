import Foundation
import SwiftUI

struct WeatherSnapshot: Codable, Equatable {
    var fetchedAt: Date
    var locationName: String
    var latitude: Double
    var longitude: Double
    var timeZoneIdentifier: String
    var current: CurrentWeather
    var hourly: [HourlyWeather]
    var daily: [DailyWeather]
}

extension WeatherSnapshot {
    var hasRenderableData: Bool {
        current.temperatureCelsius.isFinite
            && current.apparentTemperatureCelsius.isFinite
            && current.windSpeedKPH.isFinite
            && current.precipitationMillimeters.isFinite
    }

    var renderableHourly: [HourlyWeather] {
        var seen = Set<Date>()
        return hourly.filter { point in
            point.temperatureCelsius.isFinite && seen.insert(point.date).inserted
        }
    }

    var renderableDaily: [DailyWeather] {
        var seen = Set<Date>()
        return daily.filter { day in
            day.highCelsius.isFinite
                && day.lowCelsius.isFinite
                && seen.insert(day.date).inserted
        }
    }
}

struct CurrentWeather: Codable, Equatable {
    var date: Date
    var temperatureCelsius: Double
    var apparentTemperatureCelsius: Double
    var humidity: Int
    var precipitationMillimeters: Double
    var windSpeedKPH: Double
    var isDay: Bool
    var weatherCode: Int
}

struct HourlyWeather: Codable, Equatable, Identifiable {
    var date: Date
    var temperatureCelsius: Double
    var precipitationProbability: Int
    var weatherCode: Int
    var id: Date { date }
}

struct DailyWeather: Codable, Equatable, Identifiable {
    var date: Date
    var highCelsius: Double
    var lowCelsius: Double
    var precipitationProbability: Int
    var weatherCode: Int
    var sunrise: Date?
    var sunset: Date?
    var id: Date { date }
}

enum WeatherCode {
    static func description(_ code: Int) -> String {
        switch code {
        case 0: return "Clear sky"
        case 1: return "Mainly clear"
        case 2: return "Partly cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Fog"
        case 51, 53, 55: return "Drizzle"
        case 56, 57: return "Freezing drizzle"
        case 61, 63, 65: return "Rain"
        case 66, 67: return "Freezing rain"
        case 71, 73, 75: return "Snow"
        case 77: return "Snow grains"
        case 80, 81, 82: return "Rain showers"
        case 85, 86: return "Snow showers"
        case 95: return "Thunderstorm"
        case 96, 99: return "Thunderstorm with hail"
        default: return "Unknown conditions"
        }
    }

    static func symbol(_ code: Int, isDay: Bool = true) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1: return isDay ? "sun.min.fill" : "moon.fill"
        case 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 65, 66, 67, 80, 81, 82: return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func tint(_ code: Int) -> Color {
        switch code {
        case 0, 1: return .yellow
        case 2, 3: return .blue
        case 45, 48: return .gray
        case 51...67, 80...82, 95...99: return .cyan
        case 71...77, 85...86: return .white
        default: return .secondary
        }
    }
}

extension Double {
    func temperature(in unit: WeatherUnit) -> String {
        let value = unit == .celsius ? self : (self * 9 / 5) + 32
        return "\(Int(value.rounded()))°"
    }
}

struct OpenMeteoResponse: Decodable {
    struct Current: Decodable {
        let time: String
        let temperature2m: Double
        let relativeHumidity2m: Int
        let apparentTemperature: Double
        let isDay: Int
        let precipitation: Double
        let weatherCode: Int
        let windSpeed10m: Double

        enum CodingKeys: String, CodingKey {
            case time
            case temperature2m = "temperature_2m"
            case relativeHumidity2m = "relative_humidity_2m"
            case apparentTemperature = "apparent_temperature"
            case isDay = "is_day"
            case precipitation
            case weatherCode = "weather_code"
            case windSpeed10m = "wind_speed_10m"
        }
    }

    struct Hourly: Decodable {
        let time: [String]
        let temperature2m: [Double]
        let precipitationProbability: [Int?]
        let weatherCode: [Int]

        enum CodingKeys: String, CodingKey {
            case time
            case temperature2m = "temperature_2m"
            case precipitationProbability = "precipitation_probability"
            case weatherCode = "weather_code"
        }
    }

    struct Daily: Decodable {
        let time: [String]
        let weatherCode: [Int]
        let temperature2mMax: [Double]
        let temperature2mMin: [Double]
        let precipitationProbabilityMax: [Int?]
        let sunrise: [String]
        let sunset: [String]

        enum CodingKeys: String, CodingKey {
            case time
            case weatherCode = "weather_code"
            case temperature2mMax = "temperature_2m_max"
            case temperature2mMin = "temperature_2m_min"
            case precipitationProbabilityMax = "precipitation_probability_max"
            case sunrise
            case sunset
        }
    }

    let timezone: String
    let current: Current
    let hourly: Hourly
    let daily: Daily
}
