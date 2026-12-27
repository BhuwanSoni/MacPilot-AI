import Foundation

struct SolarEvents: Equatable {
    let sunrise: Date?
    let sunset: Date?
    var daylightDuration: TimeInterval? {
        guard let sunrise, let sunset else { return nil }
        return max(0, sunset.timeIntervalSince(sunrise))
    }
}

struct SolarPosition: Equatable {
    let altitudeDegrees: Double
    let azimuthDegrees: Double
}

enum SolarCalculator {
    static func events(for date: Date, latitude: Double, longitude: Double, timeZone: TimeZone) -> SolarEvents {
        let calendar = Calendar(identifier: .gregorian)
        let localDay = calendar.dateComponents(in: timeZone, from: date)
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        var components = DateComponents()
        components.calendar = utcCalendar
        components.timeZone = utcCalendar.timeZone
        components.year = localDay.year
        components.month = localDay.month
        components.day = localDay.day
        components.hour = 12
        guard let noon = utcCalendar.date(from: components) else {
            return SolarEvents(sunrise: nil, sunset: nil)
        }

        let dayOfYear = utcCalendar.ordinality(of: .day, in: .year, for: noon) ?? 1
        let gamma = 2 * Double.pi / 365 * Double(dayOfYear - 1)
        let equationOfTime = 229.18 * (
            0.000075 + 0.001868 * cos(gamma) - 0.032077 * sin(gamma)
            - 0.014615 * cos(2 * gamma) - 0.040849 * sin(2 * gamma)
        )
        let declination = 0.006918 - 0.399912 * cos(gamma) + 0.070257 * sin(gamma)
            - 0.006758 * cos(2 * gamma) + 0.000907 * sin(2 * gamma)
            - 0.002697 * cos(3 * gamma) + 0.00148 * sin(3 * gamma)

        let latitudeRadians = latitude * .pi / 180
        let zenith = 90.833 * .pi / 180
        let cosineHourAngle = (cos(zenith) - sin(latitudeRadians) * sin(declination))
            / (cos(latitudeRadians) * cos(declination))
        guard cosineHourAngle > -1, cosineHourAngle < 1 else {
            return SolarEvents(sunrise: nil, sunset: nil)
        }
        let hourAngle = acos(cosineHourAngle)
        let solarNoonUTC = 720 - 4 * longitude - equationOfTime
        let sunriseMinutes = solarNoonUTC - 4 * hourAngle * 180 / .pi
        let sunsetMinutes = solarNoonUTC + 4 * hourAngle * 180 / .pi
        let midnightUTC = utcCalendar.startOfDay(for: noon)
        return SolarEvents(
            sunrise: midnightUTC.addingTimeInterval(sunriseMinutes * 60),
            sunset: midnightUTC.addingTimeInterval(sunsetMinutes * 60)
        )
    }

    static func position(at date: Date, latitude: Double, longitude: Double) -> SolarPosition {
        let calendar = Calendar(identifier: .gregorian)
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        let gamma = 2 * Double.pi / 365 * Double(dayOfYear - 1)
        let equationOfTime = 229.18 * (
            0.000075 + 0.001868 * cos(gamma) - 0.032077 * sin(gamma)
            - 0.014615 * cos(2 * gamma) - 0.040849 * sin(2 * gamma)
        )
        let declination = 0.006918 - 0.399912 * cos(gamma) + 0.070257 * sin(gamma)
            - 0.006758 * cos(2 * gamma) + 0.000907 * sin(2 * gamma)
            - 0.002697 * cos(3 * gamma) + 0.00148 * sin(3 * gamma)

        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = .gmt
        let components = utcCalendar.dateComponents([.hour, .minute, .second], from: date)
        let utcMinutes = Double((components.hour ?? 0) * 60 + (components.minute ?? 0)) + Double(components.second ?? 0) / 60
        let trueSolarMinutes = utcMinutes + equationOfTime + 4 * longitude
        let hourAngle = (trueSolarMinutes / 4 - 180) * .pi / 180
        let latitudeRadians = latitude * .pi / 180

        let cosineZenith = sin(latitudeRadians) * sin(declination)
            + cos(latitudeRadians) * cos(declination) * cos(hourAngle)
        let altitude = 90 - acos(min(1, max(-1, cosineZenith))) * 180 / .pi
        let azimuth = atan2(
            sin(hourAngle),
            cos(hourAngle) * sin(latitudeRadians) - tan(declination) * cos(latitudeRadians)
        ) * 180 / .pi + 180
        return SolarPosition(altitudeDegrees: altitude, azimuthDegrees: azimuth)
    }
}
