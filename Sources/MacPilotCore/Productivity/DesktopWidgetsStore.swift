import AppKit
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Darwin
import Foundation
import IOKit
import IOKit.ps

// MARK: - Models

struct DesktopCountdownItem: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var title: String
    var targetDate: Date
    var accentHex: String

    init(id: UUID = UUID(), title: String, targetDate: Date, accentHex: String = "#5E8BFF") {
        self.id = id
        self.title = title
        self.targetDate = targetDate
        self.accentHex = accentHex
    }
}

struct DesktopHabitItem: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var title: String
    var symbol: String
    var accentHex: String
    var completedDayKeys: [String]

    init(id: UUID = UUID(), title: String, symbol: String = "checkmark.circle.fill", accentHex: String = "#10B981", completedDayKeys: [String] = []) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.accentHex = accentHex
        self.completedDayKeys = completedDayKeys
    }

    static func dayKey(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    func isCompleted(on date: Date = Date()) -> Bool {
        completedDayKeys.contains(Self.dayKey(for: date))
    }

    func currentStreak(asOf date: Date = Date()) -> Int {
        let calendar = Calendar.current
        let completedSet = Set(completedDayKeys)
        var cursor = date
        if !completedSet.contains(Self.dayKey(for: cursor)),
           let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor),
           completedSet.contains(Self.dayKey(for: yesterday)) {
            cursor = yesterday
        }
        var streak = 0
        while completedSet.contains(Self.dayKey(for: cursor)) {
            streak += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return streak
    }
}

struct ClipboardClipItem: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var text: String
    var copiedAt: Date

    init(id: UUID = UUID(), text: String, copiedAt: Date = Date()) {
        self.id = id
        self.text = text
        self.copiedAt = copiedAt
    }
}

struct BatteryHealthInfo: Equatable, Sendable {
    var isPresent: Bool = false
    var percent: Int = 0
    var isCharging: Bool = false
    var isPluggedIn: Bool = false
    var cycleCount: Int?
    var designCapacityMah: Int?
    var maxCapacityMah: Int?
    var healthPercent: Int?
    var temperatureCelsius: Double?
    var adapterWatts: Int?
    var timeRemainingMinutes: Int?
}

struct HardwareSpecsInfo: Equatable, Sendable {
    var chipBrand: String = ""
    var modelIdentifier: String = ""
    var physicalCores: Int = 0
    var logicalCores: Int = 0
    var totalMemoryGB: Double = 0
    var osVersion: String = ""
    var hostName: String = ""
    var uptimeSeconds: TimeInterval = 0
    var thermalState: ProcessInfo.ThermalState = .nominal
    var localIPAddress: String?
}

struct FolderStorageItem: Identifiable, Equatable, Sendable {
    var id: String { name }
    var name: String
    var symbol: String
    var bytes: Int64
}

struct RunningAppTelemetry: Identifiable, Equatable, Sendable {
    var id: pid_t { pid }
    var pid: pid_t
    var name: String
    var bundleIdentifier: String?
    var residentMemoryMB: Double
    var isActive: Bool
}

struct AirQualitySnapshot: Codable, Equatable, Sendable {
    var usAQI: Int?
    var europeanAQI: Int?
    var pm25: Double?
    var pm10: Double?
    var uvIndex: Double?
    var fetchedAt: Date
    var locationName: String
}

struct CurrencyRatesSnapshot: Codable, Equatable, Sendable {
    var baseCurrency: String
    var dateText: String
    var rates: [String: Double]
    var fetchedAt: Date
}

enum AmbientSoundChannel: String, CaseIterable, Identifiable, Codable {
    case rain = "Rain"
    case ocean = "Ocean"
    case brown = "Deep Calm"
    case drone = "Warm Focus"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .rain: return "cloud.rain.fill"
        case .ocean: return "water.waves"
        case .brown: return "waveform"
        case .drone: return "tuningfork"
        }
    }
}

private struct PersistedDesktopWidgetsState: Codable {
    var worldClockZoneIDs: [String]
    var countdowns: [DesktopCountdownItem]
    var habits: [DesktopHabitItem]
    var dailyGoals: [String]
    var dailyGoalsCompleted: [Bool]
    var droppedFilePaths: [String]
    var qrInputText: String
}

// MARK: - Unit & Moon Helpers

enum UnitCategory: String, CaseIterable, Identifiable {
    case length = "Length"
    case weight = "Weight"
    case temperature = "Temperature"
    case data = "Data"
    case speed = "Speed"
    case time = "Time"

    var id: String { rawValue }
}

enum UnitConverterEngine {
    static func units(for category: UnitCategory) -> [String] {
        switch category {
        case .length: return ["m", "km", "cm", "mm", "mi", "ft", "in"]
        case .weight: return ["kg", "g", "mg", "lb", "oz"]
        case .temperature: return ["°C", "°F", "K"]
        case .data: return ["MB", "GB", "TB", "KB", "B"]
        case .speed: return ["km/h", "mph", "m/s", "knots"]
        case .time: return ["sec", "min", "hr", "day"]
        }
    }

    static func convert(_ value: Double, from: String, to: String, category: UnitCategory) -> Double {
        guard value.isFinite else { return 0 }
        if from == to { return value }
        switch category {
        case .temperature:
            let celsius: Double
            switch from {
            case "°F": celsius = (value - 32.0) * 5.0 / 9.0
            case "K": celsius = value - 273.15
            default: celsius = value
            }
            switch to {
            case "°F": return celsius * 9.0 / 5.0 + 32.0
            case "K": return celsius + 273.15
            default: return celsius
            }
        default:
            let factors: [String: Double]
            switch category {
            case .length:
                factors = ["m": 1, "km": 1000, "cm": 0.01, "mm": 0.001, "mi": 1609.344, "ft": 0.3048, "in": 0.0254]
            case .weight:
                factors = ["kg": 1, "g": 0.001, "mg": 0.000001, "lb": 0.45359237, "oz": 0.028349523125]
            case .data:
                factors = ["B": 1, "KB": 1024, "MB": 1_048_576, "GB": 1_073_741_824, "TB": 1_099_511_627_776]
            case .speed:
                factors = ["m/s": 1, "km/h": 1.0 / 3.6, "mph": 0.44704, "knots": 0.514444]
            case .time:
                factors = ["sec": 1, "min": 60, "hr": 3600, "day": 86400]
            case .temperature:
                factors = [:]
            }
            guard let fFrom = factors[from], let fTo = factors[to], fTo > 0 else { return value }
            return (value * fFrom) / fTo
        }
    }
}

enum MoonPhaseCalculator {
    static func phaseInfo(for date: Date = Date()) -> (name: String, symbol: String, illuminationPercent: Int) {
        let synodicMonth = 29.53058867
        // Known New Moon epoch: 2000-01-06 18:14 UTC
        let epochSeconds: TimeInterval = 947_182_440
        let daysSinceEpoch = date.timeIntervalSince1970 / 86_400.0 - epochSeconds / 86_400.0
        var age = daysSinceEpoch.truncatingRemainder(dividingBy: synodicMonth)
        if age < 0 { age += synodicMonth }
        let phaseFraction = age / synodicMonth
        let illumination = Int(((1.0 - cos(phaseFraction * 2.0 * .pi)) / 2.0 * 100.0).rounded())

        let info: (String, String) = {
            switch phaseFraction {
            case 0..<0.03, 0.97...1.0: return ("New Moon", "moonphase.new.moon")
            case 0.03..<0.22: return ("Waxing Crescent", "moonphase.waxing.crescent")
            case 0.22..<0.28: return ("First Quarter", "moonphase.first.quarter")
            case 0.28..<0.47: return ("Waxing Gibbous", "moonphase.waxing.gibbous")
            case 0.47..<0.53: return ("Full Moon", "moonphase.full.moon")
            case 0.53..<0.72: return ("Waning Gibbous", "moonphase.waning.gibbous")
            case 0.72..<0.78: return ("Last Quarter", "moonphase.last.quarter")
            default: return ("Waning Crescent", "moonphase.waning.crescent")
            }
        }()
        return (info.0, info.1, illumination)
    }
}

// MARK: - Ambient Procedural Synthesizer

private final class AmbientAudioSynthesizer {
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private let lock = NSLock()
    private var rainLevel: Float = 0.35
    private var oceanLevel: Float = 0.25
    private var brownLevel: Float = 0.30
    private var droneLevel: Float = 0.15

    func updateLevels(rain: Double, ocean: Double, brown: Double, drone: Double) {
        lock.lock()
        rainLevel = Float(min(1, max(0, rain)))
        oceanLevel = Float(min(1, max(0, ocean)))
        brownLevel = Float(min(1, max(0, brown)))
        droneLevel = Float(min(1, max(0, drone)))
        lock.unlock()
    }

    func start() throws {
        if engine?.isRunning == true { return }
        let engine = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

        var lastBrown: Float = 0
        var lastRain: Float = 0
        var phaseL: Double = 0
        var phaseR: Double = 0
        var lfoPhase: Double = 0

        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            self.lock.lock()
            let rGain = self.rainLevel
            let oGain = self.oceanLevel
            let bGain = self.brownLevel
            let dGain = self.droneLevel
            self.lock.unlock()

            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let sampleRate = 44_100.0

            for frame in 0..<Int(frameCount) {
                let white = Float.random(in: -1...1)
                lastBrown = (lastBrown + (0.025 * white)) / 1.025
                let brownSample = lastBrown * 3.2

                lastRain = lastRain * 0.72 + white * 0.28
                let rainSample = (white - lastRain) * 0.35

                lfoPhase += (2.0 * .pi * 0.11) / sampleRate
                let swell = Float(0.5 + 0.5 * sin(lfoPhase))
                let oceanSample = brownSample * swell * 0.85

                phaseL += (2.0 * .pi * 174.0) / sampleRate
                phaseR += (2.0 * .pi * 178.0) / sampleRate
                let droneL = Float(sin(phaseL)) * 0.12
                let droneR = Float(sin(phaseR)) * 0.12

                let left = max(-0.85, min(0.85, brownSample * bGain + rainSample * rGain + oceanSample * oGain + droneL * dGain))
                let right = max(-0.85, min(0.85, brownSample * bGain * 0.96 + rainSample * rGain + oceanSample * oGain + droneR * dGain))

                if abl.count >= 2 {
                    abl[0].mData?.assumingMemoryBound(to: Float.self)[frame] = left
                    abl[1].mData?.assumingMemoryBound(to: Float.self)[frame] = right
                } else if let first = abl.first {
                    first.mData?.assumingMemoryBound(to: Float.self)[frame] = (left + right) * 0.5
                }
            }
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.65
        try engine.start()
        self.engine = engine
        self.sourceNode = node
    }

    func stop() {
        engine?.stop()
        if let sourceNode { engine?.detach(sourceNode) }
        sourceNode = nil
        engine = nil
    }
}

// MARK: - Shared Desktop Widgets Store

@MainActor
final class DesktopWidgetsStore: ObservableObject {
    @Published var worldClockZoneIDs: [String] = [] { didSet { scheduleSave() } }
    @Published var countdowns: [DesktopCountdownItem] = [] { didSet { scheduleSave() } }
    @Published var habits: [DesktopHabitItem] = [] { didSet { scheduleSave() } }
    @Published var dailyGoals: [String] = [] { didSet { scheduleSave() } }
    @Published var dailyGoalsCompleted: [Bool] = [] { didSet { scheduleSave() } }
    @Published var clipHistory: [ClipboardClipItem] = []
    @Published var droppedFileURLs: [URL] = [] { didSet { scheduleSave() } }
    @Published var qrInputText: String = "https://github.com" { didSet { scheduleSave() } }

    // Ambient sound controls
    @Published private(set) var isAmbientPlaying = false
    @Published var ambientLevels: [AmbientSoundChannel: Double] = [
        .rain: 0.40, .ocean: 0.25, .brown: 0.35, .drone: 0.15
    ] {
        didSet {
            synthesizer.updateLevels(
                rain: ambientLevels[.rain] ?? 0,
                ocean: ambientLevels[.ocean] ?? 0,
                brown: ambientLevels[.brown] ?? 0,
                drone: ambientLevels[.drone] ?? 0
            )
        }
    }
    @Published private(set) var ambientError: String?

    // Clipboard capture state
    @Published var isClipboardPaused = false

    // Shared real-time telemetry & feeds
    @Published private(set) var hardwareSpecs = HardwareSpecsInfo()
    @Published private(set) var batteryHealth = BatteryHealthInfo()
    @Published private(set) var storageBreakdown: [FolderStorageItem] = []
    @Published private(set) var runningApps: [RunningAppTelemetry] = []
    @Published private(set) var networkDownHistory: [Double] = []
    @Published private(set) var networkUpHistory: [Double] = []
    @Published private(set) var isScanningStorage = false

    // Environment AQI & UV
    @Published private(set) var airQuality: AirQualitySnapshot?
    @Published private(set) var airQualityError: String?
    @Published private(set) var isLoadingAirQuality = false

    // Crypto & Currency
    @Published private(set) var cryptoQuotes: [StockQuote] = []
    @Published private(set) var cryptoFetchedAt: Date?
    @Published private(set) var cryptoError: String?
    @Published private(set) var isLoadingCrypto = false

    @Published private(set) var currencySnapshot: CurrencyRatesSnapshot?
    @Published private(set) var currencyError: String?
    @Published private(set) var isLoadingCurrency = false

    private let storeURL: URL
    private let networkClient = NetworkClient()
    private let cryptoProvider = YahooFinanceMarketProvider()
    private let synthesizer = AmbientAudioSynthesizer()
    private var saveTask: Task<Void, Never>?
    private var clipboardTimer: Timer?
    private var lastPasteboardChangeCount: Int
    private var lastStorageScanDate: Date?
    private var lastAQIRefreshDate: Date?
    private var lastCryptoRefreshDate: Date?
    private var lastCurrencyRefreshDate: Date?

    init(supportDirectory: URL = AppPaths.supportDirectory) {
        try? SecureFileIO.prepareDirectory(supportDirectory, forcePermissions: true)
        self.storeURL = supportDirectory.appendingPathComponent("desktop-widgets-data.json")
        self.lastPasteboardChangeCount = NSPasteboard.general.changeCount

        let fallback = PersistedDesktopWidgetsState(
            worldClockZoneIDs: ["America/New_York", "Europe/London", "Asia/Tokyo", "Asia/Kolkata"],
            countdowns: [
                DesktopCountdownItem(
                    title: "Weekend Reset",
                    targetDate: Date().addingTimeInterval(3 * 86_400),
                    accentHex: "#5E8BFF"
                )
            ],
            habits: [
                DesktopHabitItem(title: "Deep Work Block", symbol: "bolt.fill", accentHex: "#5E8BFF"),
                DesktopHabitItem(title: "Hydrate & Stretch", symbol: "drop.fill", accentHex: "#38BDF8"),
                DesktopHabitItem(title: "Evening Review", symbol: "moon.stars.fill", accentHex: "#8B5CF6")
            ],
            dailyGoals: ["Ship priority feature", "Zero inbox before 6 PM", "30m exercise or walk"],
            dailyGoalsCompleted: [false, false, false],
            droppedFilePaths: [],
            qrInputText: "https://apple.com"
        )

        if let data = try? Data(contentsOf: storeURL),
           let decoded = try? JSONDecoder().decode(PersistedDesktopWidgetsState.self, from: data) {
            self.worldClockZoneIDs = decoded.worldClockZoneIDs
            self.countdowns = decoded.countdowns
            self.habits = decoded.habits
            self.dailyGoals = decoded.dailyGoals
            self.dailyGoalsCompleted = decoded.dailyGoalsCompleted
            self.clipHistory = []
            self.droppedFileURLs = decoded.droppedFilePaths.map { URL(fileURLWithPath: $0) }
            self.qrInputText = decoded.qrInputText
        } else {
            self.worldClockZoneIDs = fallback.worldClockZoneIDs
            self.countdowns = fallback.countdowns
            self.habits = fallback.habits
            self.dailyGoals = fallback.dailyGoals
            self.dailyGoalsCompleted = fallback.dailyGoalsCompleted
            self.clipHistory = []
            self.droppedFileURLs = []
            self.qrInputText = fallback.qrInputText
        }

        synthesizer.updateLevels(
            rain: ambientLevels[.rain] ?? 0,
            ocean: ambientLevels[.ocean] ?? 0,
            brown: ambientLevels[.brown] ?? 0,
            drone: ambientLevels[.drone] ?? 0
        )
        refreshHardwareAndBattery()
    }

    deinit {
        clipboardTimer?.invalidate()
        synthesizer.stop()
    }

    // MARK: - Time & Productivity Mutations

    func addWorldClock(identifier: String) {
        guard TimeZone(identifier: identifier) != nil, !worldClockZoneIDs.contains(identifier) else { return }
        worldClockZoneIDs.append(identifier)
    }

    func removeWorldClock(identifier: String) {
        worldClockZoneIDs.removeAll { $0 == identifier }
    }

    @discardableResult
    func addCountdown(title: String, targetDate: Date, accentHex: String = "#5E8BFF") -> DesktopCountdownItem {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = DesktopCountdownItem(
            title: cleaned.isEmpty ? "Milestone" : cleaned,
            targetDate: targetDate,
            accentHex: accentHex
        )
        countdowns.append(item)
        return item
    }

    func removeCountdown(id: UUID) {
        countdowns.removeAll { $0.id == id }
    }

    func addHabit(title: String, symbol: String = "checkmark.circle.fill") {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        habits.append(DesktopHabitItem(title: cleaned, symbol: symbol, accentHex: "#10B981"))
    }

    func toggleHabitToday(id: UUID, date: Date = Date()) {
        guard let idx = habits.firstIndex(where: { $0.id == id }) else { return }
        let key = DesktopHabitItem.dayKey(for: date)
        if habits[idx].completedDayKeys.contains(key) {
            habits[idx].completedDayKeys.removeAll { $0 == key }
        } else {
            habits[idx].completedDayKeys.append(key)
        }
    }

    func removeHabit(id: UUID) {
        habits.removeAll { $0.id == id }
    }

    func toggleGoal(at index: Int) {
        guard dailyGoals.indices.contains(index) else { return }
        while dailyGoalsCompleted.count < dailyGoals.count { dailyGoalsCompleted.append(false) }
        dailyGoalsCompleted[index].toggle()
    }

    func addGoal(_ text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        dailyGoals.append(cleaned)
        dailyGoalsCompleted.append(false)
    }

    // MARK: - Ambient Audio

    func toggleAmbientPlayback() {
        if isAmbientPlaying {
            synthesizer.stop()
            isAmbientPlaying = false
            ambientError = nil
        } else {
            do {
                try synthesizer.start()
                isAmbientPlaying = true
                ambientError = nil
            } catch {
                ambientError = error.localizedDescription
                isAmbientPlaying = false
            }
        }
    }

    // MARK: - Clipboard & Files

    func copyClipToPasteboard(_ item: ClipboardClipItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.text, forType: .string)
        lastPasteboardChangeCount = NSPasteboard.general.changeCount
    }

    func clearClipHistory() {
        clipHistory.removeAll()
    }

    func addDroppedFiles(_ urls: [URL]) {
        for url in urls where !droppedFileURLs.contains(url) {
            droppedFileURLs.insert(url, at: 0)
        }
        if droppedFileURLs.count > 16 {
            droppedFileURLs = Array(droppedFileURLs.prefix(16))
        }
    }

    func removeDroppedFile(_ url: URL) {
        droppedFileURLs.removeAll { $0 == url }
    }

    func qrImage(for text: String) -> NSImage? {
        guard !text.isEmpty, let data = text.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }

    // MARK: - System Intelligence Sampling

    func recordNetworkTick(downBytesPerSec: Double, upBytesPerSec: Double) {
        networkDownHistory.append(max(0, downBytesPerSec))
        networkUpHistory.append(max(0, upBytesPerSec))
        if networkDownHistory.count > 48 { networkDownHistory.removeFirst() }
        if networkUpHistory.count > 48 { networkUpHistory.removeFirst() }
    }

    func refreshHardwareAndBattery() {
        hardwareSpecs = Self.readHardwareSpecs()
        batteryHealth = Self.readBatteryHealth()
        runningApps = Self.readRunningApps()
    }

    func refreshStorageBreakdown(force: Bool = false) {
        if !force, let last = lastStorageScanDate, Date().timeIntervalSince(last) < 180 { return }
        guard !isScanningStorage else { return }
        isScanningStorage = true
        lastStorageScanDate = Date()

        Task.detached(priority: .utility) { [weak self] in
            let fm = FileManager.default
            let targets: [(String, String, FileManager.SearchPathDirectory)] = [
                ("Documents", "doc.fill", .documentDirectory),
                ("Downloads", "arrow.down.circle.fill", .downloadsDirectory),
                ("Desktop", "menubar.dock.rectangle", .desktopDirectory),
                ("Pictures", "photo.fill", .picturesDirectory),
                ("Movies", "film.fill", .moviesDirectory)
            ]
            var results: [FolderStorageItem] = []
            for (name, symbol, dir) in targets {
                guard let url = fm.urls(for: dir, in: .userDomainMask).first else { continue }
                let bytes = Self.directorySize(at: url, maxEntries: 2500)
                results.append(FolderStorageItem(name: name, symbol: symbol, bytes: bytes))
            }
            let sorted = results.sorted { $0.bytes > $1.bytes }
            await MainActor.run { [weak self] in
                self?.storageBreakdown = sorted
                self?.isScanningStorage = false
            }
        }
    }

    // MARK: - Real Network Feeds (AQI, Crypto, FX)

    func refreshAirQualityIfNeeded(locationName: String, latitude: Double, longitude: Double, force: Bool = false) async {
        if !force, let last = lastAQIRefreshDate, Date().timeIntervalSince(last) < 900, airQuality != nil {
            return
        }
        guard !isLoadingAirQuality else { return }
        isLoadingAirQuality = true
        airQualityError = nil
        defer { isLoadingAirQuality = false }

        var components = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", longitude)),
            URLQueryItem(name: "current", value: "us_aqi,european_aqi,pm10,pm2_5,uv_index")
        ]
        guard let url = components?.url else {
            airQualityError = "Invalid AQI request URL."
            return
        }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            let data = try await networkClient.data(for: request).0
            struct Response: Decodable {
                struct Current: Decodable {
                    let us_aqi: Double?
                    let european_aqi: Double?
                    let pm10: Double?
                    let pm2_5: Double?
                    let uv_index: Double?
                }
                let current: Current
            }
            let decoded = try JSONDecoder().decode(Response.self, from: data)
            airQuality = AirQualitySnapshot(
                usAQI: decoded.current.us_aqi.map { Int($0.rounded()) },
                europeanAQI: decoded.current.european_aqi.map { Int($0.rounded()) },
                pm25: decoded.current.pm2_5,
                pm10: decoded.current.pm10,
                uvIndex: decoded.current.uv_index,
                fetchedAt: Date(),
                locationName: locationName
            )
            lastAQIRefreshDate = Date()
        } catch {
            airQualityError = error.localizedDescription
        }
    }

    func refreshCryptoIfNeeded(force: Bool = false) async {
        if !force, let last = lastCryptoRefreshDate, Date().timeIntervalSince(last) < 60, !cryptoQuotes.isEmpty {
            return
        }
        guard !isLoadingCrypto else { return }
        isLoadingCrypto = true
        cryptoError = nil
        defer { isLoadingCrypto = false }

        do {
            let fetched = try await cryptoProvider.quotes(for: ["BTC-USD", "ETH-USD", "SOL-USD", "XRP-USD"])
            cryptoQuotes = fetched
            cryptoFetchedAt = Date()
            lastCryptoRefreshDate = Date()
        } catch {
            cryptoError = error.localizedDescription
        }
    }

    func refreshCurrencyIfNeeded(force: Bool = false) async {
        if !force, let last = lastCurrencyRefreshDate, Date().timeIntervalSince(last) < 1800, currencySnapshot != nil {
            return
        }
        guard !isLoadingCurrency else { return }
        isLoadingCurrency = true
        currencyError = nil
        defer { isLoadingCurrency = false }

        guard let url = URL(string: "https://api.frankfurter.app/latest?from=USD") else { return }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            let data = try await networkClient.data(for: request).0
            struct Response: Decodable {
                let base: String
                let date: String
                let rates: [String: Double]
            }
            let decoded = try JSONDecoder().decode(Response.self, from: data)
            var fullRates = decoded.rates
            fullRates[decoded.base] = 1.0
            currencySnapshot = CurrencyRatesSnapshot(
                baseCurrency: decoded.base,
                dateText: decoded.date,
                rates: fullRates,
                fetchedAt: Date()
            )
            lastCurrencyRefreshDate = Date()
        } catch {
            currencyError = error.localizedDescription
        }
    }

    // MARK: - Private Native Readers & Timers

    func startClipboardMonitoring() {
        guard clipboardTimer == nil else { return }
        lastPasteboardChangeCount = NSPasteboard.general.changeCount
        clipboardTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isClipboardPaused else { return }
                let pasteboard = NSPasteboard.general
                let count = pasteboard.changeCount
                guard count != self.lastPasteboardChangeCount else { return }
                self.lastPasteboardChangeCount = count
                // Respect macOS password-manager concealed/transient clipboard markers.
                let sensitiveTypes: Set<String> = [
                    "org.nspasteboard.ConcealedType",
                    "org.nspasteboard.TransientType",
                    "org.nspasteboard.AutoGeneratedType",
                    "com.agilebits.onepassword"
                ]
                let types = Set((pasteboard.types ?? []).map(\.rawValue))
                guard types.isDisjoint(with: sensitiveTypes) else { return }
                if let copied = pasteboard.string(forType: .string) {
                    let trimmed = copied.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty, trimmed.count <= 4000 else { return }
                    self.clipHistory.removeAll { $0.text == trimmed }
                    self.clipHistory.insert(ClipboardClipItem(text: trimmed), at: 0)
                    if self.clipHistory.count > 20 {
                        self.clipHistory = Array(self.clipHistory.prefix(20))
                    }
                }
            }
        }
        if let clipboardTimer { RunLoop.main.add(clipboardTimer, forMode: .common) }
    }

    func stopClipboardMonitoring() {
        clipboardTimer?.invalidate()
        clipboardTimer = nil
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = PersistedDesktopWidgetsState(
            worldClockZoneIDs: worldClockZoneIDs,
            countdowns: countdowns,
            habits: habits,
            dailyGoals: dailyGoals,
            dailyGoalsCompleted: dailyGoalsCompleted,
            droppedFilePaths: droppedFileURLs.map(\.path),
            qrInputText: qrInputText
        )
        let targetURL = storeURL
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            if let data = try? JSONEncoder().encode(snapshot) {
                try? SecureFileIO.writeAtomic(data, to: targetURL, forceDirectoryPermissions: true)
            }
        }
    }

    private static func readHardwareSpecs() -> HardwareSpecsInfo {
        let chip = sysctlString("machdep.cpu.brand_string") ?? sysctlString("hw.model") ?? "Apple Silicon"
        let model = sysctlString("hw.model") ?? "Mac"
        let processInfo = ProcessInfo.processInfo
        return HardwareSpecsInfo(
            chipBrand: chip,
            modelIdentifier: model,
            physicalCores: sysctlInt("hw.physicalcpu") ?? processInfo.activeProcessorCount,
            logicalCores: processInfo.processorCount,
            totalMemoryGB: Double(processInfo.physicalMemory) / 1_073_741_824.0,
            osVersion: processInfo.operatingSystemVersionString,
            hostName: processInfo.hostName,
            uptimeSeconds: processInfo.systemUptime,
            thermalState: processInfo.thermalState,
            localIPAddress: primaryIPv4Address()
        )
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    private static func readBatteryHealth() -> BatteryHealthInfo {
        var info = BatteryHealthInfo()
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in sources {
                guard let dict = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                      (dict[kIOPSTypeKey as String] as? String) == kIOPSInternalBatteryType else { continue }
                info.isPresent = true
                info.percent = dict[kIOPSCurrentCapacityKey as String] as? Int ?? 0
                info.isCharging = dict[kIOPSIsChargingKey as String] as? Bool ?? false
                info.isPluggedIn = (dict[kIOPSPowerSourceStateKey as String] as? String) == kIOPSACPowerValue
                if let t = dict[kIOPSTimeToEmptyKey as String] as? Int, t > 0 { info.timeRemainingMinutes = t }
                else if let c = dict[kIOPSTimeToFullChargeKey as String] as? Int, c > 0 { info.timeRemainingMinutes = c }
            }
        }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            var propsRef: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = propsRef?.takeRetainedValue() as? [String: Any] {
                info.isPresent = true
                info.cycleCount = dict["CycleCount"] as? Int
                let design = dict["DesignCapacity"] as? Int
                let rawMax = dict["AppleRawMaxCapacity"] as? Int ?? (dict["NominalChargeCapacity"] as? Int)
                info.designCapacityMah = design
                info.maxCapacityMah = rawMax
                if let design, let rawMax, design > 0 {
                    info.healthPercent = min(100, Int((Double(rawMax) / Double(design) * 100.0).rounded()))
                }
                if let decikelvin = dict["Temperature"] as? Int, decikelvin > 2000 {
                    info.temperatureCelsius = Double(decikelvin) / 10.0 - 273.15
                }
                if let adapter = dict["AdapterDetails"] as? [String: Any], let watts = adapter["Watts"] as? Int {
                    info.adapterWatts = watts
                }
            }
        }
        return info
    }

    private static func readRunningApps() -> [RunningAppTelemetry] {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        return apps.compactMap { app in
            var taskInfo = proc_taskinfo()
            let size = Int32(MemoryLayout<proc_taskinfo>.size)
            let bytesReturned = proc_pidinfo(app.processIdentifier, PROC_PIDTASKINFO, 0, &taskInfo, size)
            let memMB = bytesReturned == size ? Double(taskInfo.pti_resident_size) / 1_048_576.0 : 0
            return RunningAppTelemetry(
                pid: app.processIdentifier,
                name: app.localizedName ?? "App",
                bundleIdentifier: app.bundleIdentifier,
                residentMemoryMB: memMB,
                isActive: app.isActive
            )
        }
        .sorted { $0.residentMemoryMB > $1.residentMemoryMB }
    }

    private static func primaryIPv4Address() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var fallbackIP: String?

        var ptr = firstAddr
        while true {
            let flags = Int32(ptr.pointee.ifa_flags)
            if (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING),
               (flags & IFF_LOOPBACK) == 0,
               let addr = ptr.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    let name = String(cString: ptr.pointee.ifa_name)
                    if name == "en0" { return ip }
                    if fallbackIP == nil { fallbackIP = ip }
                }
            }
            guard let next = ptr.pointee.ifa_next else { break }
            ptr = next
        }
        return fallbackIP
    }

    private nonisolated static func directorySize(at url: URL, maxEntries: Int) -> Int64 {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileAllocatedSizeKey]
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            return 0
        }
        var total: Int64 = 0
        var count = 0
        for case let fileURL as URL in enumerator {
            count += 1
            if count > maxEntries { break }
            if let values = try? fileURL.resourceValues(forKeys: Set(keys)),
               values.isRegularFile == true,
               let allocated = values.fileAllocatedSize {
                total += Int64(allocated)
            }
        }
        return total
    }
}
