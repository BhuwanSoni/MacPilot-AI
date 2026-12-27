import Foundation

enum AppPaths {
    static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.macpilot.desktop"

    static let supportDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let directory = base.appendingPathComponent("MacPilotDesktop", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        return directory
    }()

    static let cacheDirectory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("MacPilotDesktop", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    static let logsDirectory: URL = {
        let directory = supportDirectory.appendingPathComponent("Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        return directory
    }()

    static var settingsURL: URL { supportDirectory.appendingPathComponent("settings.json") }
    static var databaseURL: URL { supportDirectory.appendingPathComponent("MacPilot.sqlite3") }
    static var widgetLayoutsURL: URL { supportDirectory.appendingPathComponent("widget-layouts.json") }
    static var launcherURL: URL { supportDirectory.appendingPathComponent("launcher.json") }
    static var calculatorHistoryURL: URL { supportDirectory.appendingPathComponent("calculator-history.json") }
    static var wallpaperLibraryURL: URL { supportDirectory.appendingPathComponent("wallpaper-library.json") }
    static var weatherCacheURL: URL { cacheDirectory.appendingPathComponent("weather.json") }
    static var stocksCacheURL: URL { cacheDirectory.appendingPathComponent("stocks.json") }
    static var logURL: URL { logsDirectory.appendingPathComponent("MacPilot.log") }
}
