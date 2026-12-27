import AppKit
import CoreAudio
import CoreGraphics
import CoreWLAN
import Foundation
import Network

struct ActiveDownloadItem: Identifiable, Equatable {
    let id: String
    var fileName: String
    var bytesDownloaded: Int64
    var bytesPerSecond: Double
    var isCompletedRecent: Bool
    var modifiedAt: Date

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: max(0, bytesDownloaded), countStyle: .file)
    }

    var formattedSpeed: String? {
        guard !isCompletedRecent, bytesPerSecond > 512 else { return nil }
        return "\(ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file))/s"
    }
}

struct ConnectivitySnapshot: Equatable {
    var isOnline: Bool = true
    var interfaceKind: String = "Checking…"
    var wifiPoweredOn: Bool = false
    var wifiSSID: String?
    var wifiRSSI: Int?
}

struct ActiveCallSnapshot: Equatable {
    var isMicActive: Bool = false
    var appName: String?
}

enum DisplayBrightnessBridge {
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    static func readBrightness() -> Double? {
        let displayID = CGMainDisplayID()
        guard CGDisplayIsBuiltin(displayID) != 0,
              let handle,
              let sym = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        let fn = unsafeBitCast(sym, to: GetFn.self)
        var value: Float = 0
        guard fn(displayID, &value) == 0, value.isFinite, value >= 0, value <= 1 else { return nil }
        return Double(value)
    }

    static func writeBrightness(_ newValue: Double) -> Bool {
        let displayID = CGMainDisplayID()
        guard CGDisplayIsBuiltin(displayID) != 0,
              let handle,
              let sym = dlsym(handle, "DisplayServicesSetBrightness") else { return false }
        let fn = unsafeBitCast(sym, to: SetFn.self)
        let clamped = Float(min(1, max(0, newValue)))
        return fn(displayID, clamped) == 0
    }
}

@MainActor
final class IslandLiveEnvironment: ObservableObject {
    @Published private(set) var activeDownloads: [ActiveDownloadItem] = []
    @Published private(set) var connectivity = ConnectivitySnapshot()
    @Published private(set) var callState = ActiveCallSnapshot()
    @Published private(set) var thermalState: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState
    @Published private(set) var brightness: Double?
    @Published private(set) var brightnessSupported = false

    private var pollTask: Task<Void, Never>?
    private var pathMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.macpilot.island.network", qos: .utility)
    private var previousDownloadSizes: [String: (bytes: Int64, date: Date)] = [:]
    private var hasStarted = false

    var primaryDownload: ActiveDownloadItem? {
        activeDownloads.first(where: { !$0.isCompletedRecent }) ?? activeDownloads.first
    }

    var thermalLabel: String {
        switch thermalState {
        case .nominal: return "Nominal"
        case .fair: return "Warm"
        case .serious: return "Elevated"
        case .critical: return "Critical"
        @unknown default: return "Normal"
        }
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        startNetworkMonitor()
        refreshAll()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                self?.refreshAll()
            }
        }
    }

    func stop() {
        hasStarted = false
        pollTask?.cancel()
        pollTask = nil
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    func setBrightness(_ value: Double) {
        let clamped = min(1, max(0, value))
        if DisplayBrightnessBridge.writeBrightness(clamped) {
            brightness = clamped
            brightnessSupported = true
        }
    }

    func refreshAll() {
        thermalState = ProcessInfo.processInfo.thermalState
        if let currentBrightness = DisplayBrightnessBridge.readBrightness() {
            brightness = currentBrightness
            brightnessSupported = true
        } else {
            brightness = nil
            brightnessSupported = false
        }
        refreshWiFiDetails()
        refreshMicActivity()
        refreshDownloads()
    }

    private func startNetworkMonitor() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        pathMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            let kind: String
            if !online {
                kind = "Offline"
            } else if path.usesInterfaceType(.wifi) {
                kind = "Wi-Fi"
            } else if path.usesInterfaceType(.wiredEthernet) {
                kind = "Ethernet"
            } else {
                kind = "Connected"
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.connectivity.isOnline = online
                self.connectivity.interfaceKind = kind
                self.refreshWiFiDetails()
            }
        }
        monitor.start(queue: monitorQueue)
    }

    private func refreshWiFiDetails() {
        if let iface = CWWiFiClient.shared().interface() {
            connectivity.wifiPoweredOn = iface.powerOn()
            connectivity.wifiSSID = iface.ssid()
            let rssi = iface.rssiValue()
            connectivity.wifiRSSI = rssi == 0 ? nil : rssi
        } else {
            connectivity.wifiPoweredOn = false
            connectivity.wifiSSID = nil
            connectivity.wifiRSSI = nil
        }
    }

    private func refreshMicActivity() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID: AudioDeviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID) == noErr,
              deviceID != kAudioObjectUnknown else {
            callState = ActiveCallSnapshot(isMicActive: false, appName: nil)
            return
        }
        var runningAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var running: UInt32 = 0
        var runSize = UInt32(MemoryLayout<UInt32>.size)
        let active = AudioObjectHasProperty(deviceID, &runningAddr)
            && AudioObjectGetPropertyData(deviceID, &runningAddr, 0, nil, &runSize, &running) == noErr
            && running != 0

        let callAppName: String? = active ? Self.activeCallAppName() : nil
        callState = ActiveCallSnapshot(isMicActive: active, appName: callAppName)
    }

    private static func activeCallAppName() -> String? {
        let knownBundleMap: [(String, String)] = [
            ("com.apple.FaceTime", "FaceTime"),
            ("us.zoom.xos", "Zoom"),
            ("com.microsoft.teams2", "Teams"),
            ("com.microsoft.teams", "Teams"),
            ("com.hnc.Discord", "Discord"),
            ("com.tinyspeck.slackmacgap", "Slack"),
            ("com.cisco.webexmeetingsapp", "Webex")
        ]
        let running = NSWorkspace.shared.runningApplications
        for (bundle, label) in knownBundleMap {
            if running.contains(where: { $0.bundleIdentifier == bundle }) {
                return label
            }
        }
        return nil
    }

    private func refreshDownloads() {
        guard let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            return
        }
        let keys: Set<URLResourceKey> = [
            .contentModificationDateKey,
            .fileSizeKey,
            .totalFileSizeKey,
            .isDirectoryKey
        ]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: downloadsURL,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let now = Date()
        let activeExtensions: Set<String> = ["crdownload", "download", "part", "opdownload", "tmp"]
        var detected: [ActiveDownloadItem] = []

        for url in urls {
            let ext = url.pathExtension.lowercased()
            let values = try? url.resourceValues(forKeys: keys)
            let modified = values?.contentModificationDate ?? .distantPast
            let isPartial = activeExtensions.contains(ext)
            let isRecentComplete = !isPartial && now.timeIntervalSince(modified) < 60

            guard isPartial || isRecentComplete else { continue }

            let bytes = Self.itemSize(url: url, values: values)
            let key = url.path
            var rate: Double = 0
            if let prev = previousDownloadSizes[key] {
                let dt = now.timeIntervalSince(prev.date)
                if dt > 0.2 && bytes >= prev.bytes {
                    rate = Double(bytes - prev.bytes) / dt
                }
            }
            if isPartial {
                previousDownloadSizes[key] = (bytes, now)
            }
            let displayName = isPartial ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
            detected.append(ActiveDownloadItem(
                id: key,
                fileName: displayName,
                bytesDownloaded: bytes,
                bytesPerSecond: rate,
                isCompletedRecent: !isPartial,
                modifiedAt: modified
            ))
        }

        detected.sort {
            if $0.isCompletedRecent != $1.isCompletedRecent { return !$0.isCompletedRecent && $1.isCompletedRecent }
            return $0.modifiedAt > $1.modifiedAt
        }
        activeDownloads = Array(detected.prefix(5))
    }

    private static func itemSize(url: URL, values: URLResourceValues?) -> Int64 {
        if let size = values?.totalFileSize ?? values?.fileSize {
            return Int64(size)
        }
        guard values?.isDirectory == true,
              let enumerator = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: [.fileSizeKey],
                options: [.skipsHiddenFiles]
              ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let fileSize = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                total += Int64(fileSize)
            }
        }
        return total
    }
}
