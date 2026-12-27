import AppKit
import CoreAudio
import CoreBluetooth
import Foundation
@preconcurrency import IOBluetooth
import IOKit

enum BluetoothDeviceCategory: String, Codable, Equatable {
    case earbuds
    case headphones
    case speaker
    case keyboard
    case mouse
    case trackpad
    case gamepad
    case phone
    case other

    var symbol: String {
        switch self {
        case .earbuds: return "airpodspro"
        case .headphones: return "headphones"
        case .speaker: return "hifispeaker.fill"
        case .keyboard: return "keyboard.fill"
        case .mouse: return "computermouse.fill"
        case .trackpad: return "rectangle.and.hand.point.up.left.fill"
        case .gamepad: return "gamecontroller.fill"
        case .phone: return "iphone"
        case .other: return "wave.3.right"
        }
    }

    var isAudio: Bool {
        switch self {
        case .earbuds, .headphones, .speaker: return true
        default: return false
        }
    }

    static func classify(name: String, majorClass: UInt32 = 0, minorClass: UInt32 = 0, isAudioHint: Bool = false) -> BluetoothDeviceCategory {
        let lower = name.lowercased()
        if lower.contains("airpods") || lower.contains("buds") || lower.contains("earbud") || lower.contains("earphone") || lower.contains("beats fit") || lower.contains("powerbeats") {
            return .earbuds
        }
        if lower.contains("headphone") || lower.contains("headset") || lower.contains("wh-1000") || lower.contains("xm4") || lower.contains("xm5") || lower.contains("bose") || lower.contains("quietcomfort") || lower.contains("beats studio") || lower.contains("beats solo") || lower.contains("airpods max") {
            return .headphones
        }
        if lower.contains("speaker") || lower.contains("homepod") || lower.contains("jbl") || lower.contains("sonos") || lower.contains("marshall") || lower.contains("soundbar") {
            return .speaker
        }
        if lower.contains("trackpad") { return .trackpad }
        if lower.contains("keyboard") || lower.contains("keychron") { return .keyboard }
        if lower.contains("mouse") || lower.contains("mx master") || lower.contains("mx anywhere") { return .mouse }
        if lower.contains("controller") || lower.contains("dualsense") || lower.contains("dualshock") || lower.contains("xbox") || lower.contains("gamepad") {
            return .gamepad
        }
        if lower.contains("iphone") || lower.contains("ipad") || lower.contains("pixel") || lower.contains("galaxy") {
            return .phone
        }

        if majorClass == UInt32(kBluetoothDeviceClassMajorAudio) {
            switch minorClass {
            case UInt32(kBluetoothDeviceClassMinorAudioHeadphones),
                 UInt32(kBluetoothDeviceClassMinorAudioHeadset),
                 UInt32(kBluetoothDeviceClassMinorAudioHandsFree):
                return .headphones
            case UInt32(kBluetoothDeviceClassMinorAudioLoudspeaker),
                 UInt32(kBluetoothDeviceClassMinorAudioPortable),
                 UInt32(kBluetoothDeviceClassMinorAudioHiFi):
                return .speaker
            default:
                return .headphones
            }
        }
        if majorClass == UInt32(kBluetoothDeviceClassMajorPeripheral) {
            if (minorClass & 0x40) != 0 { return .keyboard }
            if (minorClass & 0x80) != 0 { return .mouse }
            return .gamepad
        }
        if majorClass == UInt32(kBluetoothDeviceClassMajorPhone) {
            return .phone
        }
        return isAudioHint ? .headphones : .other
    }
}

struct BluetoothDeviceInfo: Identifiable, Equatable {
    let id: String
    var name: String
    var address: String?
    var category: BluetoothDeviceCategory
    var isConnected: Bool
    var isAudioDevice: Bool
    var isActiveAudioOutput: Bool
    var batteryPercent: Int?
    var leftBatteryPercent: Int?
    var rightBatteryPercent: Int?
    var caseBatteryPercent: Int?
    var canToggleConnection: Bool

    var bestBatteryPercent: Int? {
        if let batteryPercent { return batteryPercent }
        switch (leftBatteryPercent, rightBatteryPercent) {
        case (.some(let left), .some(let right)): return min(left, right)
        case (.some(let left), .none): return left
        case (.none, .some(let right)): return right
        default: return nil
        }
    }

    var batterySummary: String? {
        if let left = leftBatteryPercent, let right = rightBatteryPercent {
            if let caseBattery = caseBatteryPercent {
                return "L \(left)% · R \(right)% · Case \(caseBattery)%"
            }
            return "L \(left)% · R \(right)%"
        }
        if let battery = bestBatteryPercent {
            return "\(battery)%"
        }
        return nil
    }
}

struct BluetoothConnectionEvent: Identifiable, Equatable {
    let id: UUID
    let device: BluetoothDeviceInfo
    let connected: Bool
    let timestamp: Date

    init(id: UUID = UUID(), device: BluetoothDeviceInfo, connected: Bool, timestamp: Date = Date()) {
        self.id = id
        self.device = device
        self.connected = connected
        self.timestamp = timestamp
    }
}

private struct IORegistryBatteryEntry {
    let productName: String?
    let address: String?
    let batteryPercent: Int?
    let leftPercent: Int?
    let rightPercent: Int?
    let casePercent: Int?
}

private struct CoreAudioBluetoothDevice {
    let uid: String
    let name: String
    let isDefaultOutput: Bool
    let isAlive: Bool
}

@MainActor
final class BluetoothMonitor: NSObject, ObservableObject {
    @Published private(set) var devices: [BluetoothDeviceInfo] = []
    @Published private(set) var lastEvent: BluetoothConnectionEvent?
    @Published private(set) var isBluetoothAuthorized: Bool = false
    @Published private(set) var isBluetoothPoweredOn: Bool = true
    @Published private(set) var isBusyDeviceID: String?

    var connectedDevices: [BluetoothDeviceInfo] {
        devices.filter(\.isConnected)
    }

    var activeAudioDevice: BluetoothDeviceInfo? {
        connectedDevices.first(where: \.isActiveAudioOutput)
            ?? connectedDevices.first(where: \.isAudioDevice)
    }

    var hasConnectedDevices: Bool {
        !connectedDevices.isEmpty
    }

    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    private var audioListenerTokens: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private let listenerQueue = DispatchQueue(label: "com.macpilot.bluetooth-monitor", qos: .utility)
    private var pollTask: Task<Void, Never>?
    private var eventDismissTask: Task<Void, Never>?
    private var previousConnectedByID: [String: BluetoothDeviceInfo] = [:]
    private var hasSeededSnapshot = false
    private var hasStarted = false
    private var allowIOBluetoothAccess = false

    override init() {
        super.init()
        isBluetoothAuthorized = Self.hasBluetoothPermission()
    }

    deinit {
        pollTask?.cancel()
        eventDismissTask?.cancel()
        for token in audioListenerTokens {
            var address = token.1
            AudioObjectRemovePropertyListenerBlock(token.0, &address, listenerQueue, token.2)
        }
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        installAudioDeviceListeners()
        if Self.hasBluetoothUsageDescription {
            allowIOBluetoothAccess = Self.hasBluetoothPermission()
        }
        refresh(emitEvents: false)
        registerIOBluetoothListenersIfAllowed()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(12))
                guard !Task.isCancelled else { return }
                self?.refresh(emitEvents: true)
            }
        }
    }

    func stop() {
        hasStarted = false
        pollTask?.cancel()
        pollTask = nil
        eventDismissTask?.cancel()
        eventDismissTask = nil
        connectNotification?.unregister()
        connectNotification = nil
        disconnectNotifications.values.forEach { $0.unregister() }
        disconnectNotifications.removeAll()
        for token in audioListenerTokens {
            var address = token.1
            AudioObjectRemovePropertyListenerBlock(token.0, &address, listenerQueue, token.2)
        }
        audioListenerTokens.removeAll()
    }

    func requestBluetoothAccess() {
        guard Self.hasBluetoothUsageDescription else { return }
        if CBManager.authorization == .denied || CBManager.authorization == .restricted {
            openBluetoothSettings()
            return
        }
        allowIOBluetoothAccess = true
        registerIOBluetoothListenersIfAllowed()
        refresh(emitEvents: false)
    }

    func openBluetoothSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    func dismissEvent() {
        eventDismissTask?.cancel()
        eventDismissTask = nil
        lastEvent = nil
    }

    func toggleConnection(for device: BluetoothDeviceInfo) {
        guard allowIOBluetoothAccess || Self.hasBluetoothPermission() else {
            requestBluetoothAccess()
            return
        }
        guard let target = findIOBluetoothDevice(matching: device),
              let address = Self.normalizedAddress(target.addressString) ?? device.address else { return }
        isBusyDeviceID = device.id
        let shouldDisconnect = target.isConnected()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if let btDevice = IOBluetoothDevice(addressString: address) {
                if shouldDisconnect {
                    _ = btDevice.closeConnection()
                } else {
                    _ = btDevice.openConnection()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                guard let self else { return }
                self.isBusyDeviceID = nil
                self.refresh(emitEvents: true)
            }
        }
    }

    func refresh(emitEvents: Bool = true) {
        isBluetoothAuthorized = Self.hasBluetoothPermission()
        if isBluetoothAuthorized && !allowIOBluetoothAccess {
            allowIOBluetoothAccess = true
            registerIOBluetoothListenersIfAllowed()
        }

        let audioDevices = Self.readCoreAudioBluetoothDevices()
        let batteries = Self.readIORegistryBatteries()
        var mergedByID: [String: BluetoothDeviceInfo] = [:]

        if let host = allowIOBluetoothAccess ? IOBluetoothHostController.default() : nil {
            isBluetoothPoweredOn = host.powerState == kBluetoothHCIPowerStateON
        }

        if allowIOBluetoothAccess, let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
            for btDevice in paired {
                let address = Self.normalizedAddress(btDevice.addressString)
                let name = btDevice.nameOrAddress ?? "Bluetooth Device"
                let connected = btDevice.isConnected()
                let major = UInt32(btDevice.deviceClassMajor)
                let minor = UInt32(btDevice.deviceClassMinor)
                let audioMatch = Self.matchAudioDevice(name: name, address: address, in: audioDevices)
                let category = BluetoothDeviceCategory.classify(
                    name: name,
                    majorClass: major,
                    minorClass: minor,
                    isAudioHint: audioMatch != nil
                )
                let battery = Self.matchBattery(name: name, address: address, in: batteries)
                let id = address ?? "bt:\(name.lowercased())"
                mergedByID[id] = BluetoothDeviceInfo(
                    id: id,
                    name: name,
                    address: address,
                    category: category,
                    isConnected: connected || (audioMatch?.isAlive == true),
                    isAudioDevice: category.isAudio || audioMatch != nil,
                    isActiveAudioOutput: audioMatch?.isDefaultOutput == true,
                    batteryPercent: battery?.batteryPercent,
                    leftBatteryPercent: battery?.leftPercent,
                    rightBatteryPercent: battery?.rightPercent,
                    caseBatteryPercent: battery?.casePercent,
                    canToggleConnection: true
                )
            }
        }

        for audio in audioDevices {
            if let existingKey = mergedByID.keys.first(where: { key in
                guard let existing = mergedByID[key] else { return false }
                return Self.namesMatch(existing.name, audio.name)
                    || (existing.address.map { audio.uid.lowercased().contains($0.replacingOccurrences(of: ":", with: "-")) } ?? false)
            }) {
                var existing = mergedByID[existingKey]!
                if audio.isAlive { existing.isConnected = true }
                if audio.isDefaultOutput { existing.isActiveAudioOutput = true }
                existing.isAudioDevice = true
                mergedByID[existingKey] = existing
                continue
            }

            let battery = Self.matchBattery(name: audio.name, address: nil, in: batteries)
            let category = BluetoothDeviceCategory.classify(name: audio.name, isAudioHint: true)
            let id = "audio:\(audio.uid)"
            mergedByID[id] = BluetoothDeviceInfo(
                id: id,
                name: audio.name,
                address: nil,
                category: category,
                isConnected: audio.isAlive,
                isAudioDevice: true,
                isActiveAudioOutput: audio.isDefaultOutput,
                batteryPercent: battery?.batteryPercent,
                leftBatteryPercent: battery?.leftPercent,
                rightBatteryPercent: battery?.rightPercent,
                caseBatteryPercent: battery?.casePercent,
                canToggleConnection: false
            )
        }

        let sorted = mergedByID.values.sorted { lhs, rhs in
            if lhs.isConnected != rhs.isConnected { return lhs.isConnected && !rhs.isConnected }
            if lhs.isActiveAudioOutput != rhs.isActiveAudioOutput { return lhs.isActiveAudioOutput && !rhs.isActiveAudioOutput }
            if lhs.isAudioDevice != rhs.isAudioDevice { return lhs.isAudioDevice && !rhs.isAudioDevice }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        let newConnected = Dictionary(uniqueKeysWithValues: sorted.filter(\.isConnected).map { ($0.id, $0) })
        if hasSeededSnapshot && emitEvents {
            detectConnectionDiff(previous: previousConnectedByID, current: newConnected)
        }
        previousConnectedByID = newConnected
        hasSeededSnapshot = true
        devices = sorted
    }

    private func detectConnectionDiff(previous: [String: BluetoothDeviceInfo], current: [String: BluetoothDeviceInfo]) {
        let newlyConnected = current.values.filter { previous[$0.id] == nil }
            .sorted { ($0.isAudioDevice ? 0 : 1) < ($1.isAudioDevice ? 0 : 1) }
        if let device = newlyConnected.first {
            publishEvent(BluetoothConnectionEvent(device: device, connected: true))
            return
        }

        let newlyDisconnected = previous.values.filter { current[$0.id] == nil }
            .sorted { ($0.isAudioDevice ? 0 : 1) < ($1.isAudioDevice ? 0 : 1) }
        if var device = newlyDisconnected.first {
            device.isConnected = false
            device.isActiveAudioOutput = false
            publishEvent(BluetoothConnectionEvent(device: device, connected: false))
        }
    }

    private func publishEvent(_ event: BluetoothConnectionEvent) {
        lastEvent = event
        eventDismissTask?.cancel()
        eventDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            if self?.lastEvent?.id == event.id {
                self?.lastEvent = nil
            }
        }
    }

    private func registerIOBluetoothListenersIfAllowed() {
        guard allowIOBluetoothAccess, connectNotification == nil else { return }
        connectNotification = IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(handleBluetoothConnect(_:device:))
        )
        if let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
            for device in paired where device.isConnected() {
                registerDisconnectListener(for: device)
            }
        }
    }

    private func registerDisconnectListener(for device: IOBluetoothDevice) {
        let key = Self.normalizedAddress(device.addressString) ?? device.nameOrAddress ?? UUID().uuidString
        guard disconnectNotifications[key] == nil else { return }
        if let token = device.register(forDisconnectNotification: self, selector: #selector(handleBluetoothDisconnect(_:device:))) {
            disconnectNotifications[key] = token
        }
    }

    @objc private func handleBluetoothConnect(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        registerDisconnectListener(for: device)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            self?.refresh(emitEvents: true)
        }
    }

    @objc private func handleBluetoothDisconnect(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let key = Self.normalizedAddress(device.addressString) ?? device.nameOrAddress ?? ""
        disconnectNotifications.removeValue(forKey: key)?.unregister()
        Task { @MainActor [weak self] in
            self?.refresh(emitEvents: true)
        }
    }

    private func installAudioDeviceListeners() {
        guard audioListenerTokens.isEmpty else { return }
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultOutputDevice
        ]
        for selector in selectors {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(250))
                    self?.refresh(emitEvents: true)
                }
            }
            let status = AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                listenerQueue,
                block
            )
            if status == noErr {
                audioListenerTokens.append((AudioObjectID(kAudioObjectSystemObject), address, block))
            }
        }
    }

    private func findIOBluetoothDevice(matching info: BluetoothDeviceInfo) -> IOBluetoothDevice? {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return nil }
        return paired.first { btDevice in
            if let address = info.address, let btAddr = Self.normalizedAddress(btDevice.addressString), address == btAddr {
                return true
            }
            return Self.namesMatch(btDevice.nameOrAddress ?? "", info.name)
        }
    }

    private static var hasBluetoothUsageDescription: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil
    }

    private static func hasBluetoothPermission() -> Bool {
        guard hasBluetoothUsageDescription else { return false }
        return CBManager.authorization == .allowedAlways
    }

    private static func normalizedAddress(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: ":")
            .lowercased()
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func namesMatch(_ lhs: String, _ rhs: String) -> Bool {
        let a = lhs.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let b = rhs.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a == b || a.contains(b) || b.contains(a)
    }

    private static func matchAudioDevice(name: String, address: String?, in devices: [CoreAudioBluetoothDevice]) -> CoreAudioBluetoothDevice? {
        devices.first { audio in
            if let address {
                let dashed = address.replacingOccurrences(of: ":", with: "-")
                if audio.uid.lowercased().contains(dashed) || audio.uid.lowercased().contains(address) {
                    return true
                }
            }
            return namesMatch(name, audio.name)
        }
    }

    private static func matchBattery(name: String, address: String?, in entries: [IORegistryBatteryEntry]) -> IORegistryBatteryEntry? {
        entries.first { entry in
            if let address, let entryAddr = entry.address, address == entryAddr {
                return true
            }
            if let productName = entry.productName {
                return namesMatch(name, productName)
            }
            return false
        }
    }

    private static func readCoreAudioBluetoothDevices() -> [CoreAudioBluetoothDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: kAudioObjectUnknown, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceIDs) == noErr else {
            return []
        }

        let defaultOutputID = currentDefaultOutputDeviceID()
        var results: [CoreAudioBluetoothDevice] = []
        for id in deviceIDs where id != kAudioObjectUnknown {
            guard let transport = readUInt32Property(id, selector: kAudioDevicePropertyTransportType, scope: kAudioObjectPropertyScopeGlobal),
                  transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE else {
                continue
            }
            let hasOutput = hasOutputStreams(id)
            guard hasOutput else { continue }
            let name = readStringProperty(id, selector: kAudioDevicePropertyDeviceNameCFString, scope: kAudioObjectPropertyScopeGlobal) ?? "Bluetooth Audio"
            let uid = readStringProperty(id, selector: kAudioDevicePropertyDeviceUID, scope: kAudioObjectPropertyScopeGlobal) ?? "\(id)"
            let alive = (readUInt32Property(id, selector: kAudioDevicePropertyDeviceIsAlive, scope: kAudioObjectPropertyScopeGlobal) ?? 1) != 0
            results.append(CoreAudioBluetoothDevice(
                uid: uid,
                name: name,
                isDefaultOutput: id == defaultOutputID,
                isAlive: alive
            ))
        }
        return results
    }

    private static func currentDefaultOutputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID: AudioDeviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID)
        guard status == noErr, deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }

    private static func hasOutputStreams(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr else { return false }
        return size > 0
    }

    private static func readUInt32Property(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func readStringProperty(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        guard status == noErr, let cfString = value?.takeRetainedValue() else { return nil }
        return cfString as String
    }

    private static func readIORegistryBatteries() -> [IORegistryBatteryEntry] {
        var entries: [IORegistryBatteryEntry] = []
        let serviceNames = [
            "AppleDeviceManagementHIDEventService",
            "AppleHSBluetoothDevice",
            "BNBMouseDevice"
        ]
        for serviceName in serviceNames {
            guard let matching = IOServiceMatching(serviceName) else { continue }
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iterator) }
            while true {
                let service = IOIteratorNext(iterator)
                guard service != 0 else { break }
                defer { IOObjectRelease(service) }
                var propsRef: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let props = propsRef?.takeRetainedValue() as? [String: Any] else { continue }
                let product = props["Product"] as? String ?? props["DeviceName"] as? String
                let rawAddr = props["DeviceAddress"] as? String ?? props["BD_ADDR"] as? String
                let battery = props["BatteryPercent"] as? Int
                let left = props["BatteryPercentLeft"] as? Int
                let right = props["BatteryPercentRight"] as? Int
                let casePct = props["BatteryPercentCase"] as? Int
                guard battery != nil || left != nil || right != nil else { continue }
                entries.append(IORegistryBatteryEntry(
                    productName: product,
                    address: normalizedAddress(rawAddr),
                    batteryPercent: battery,
                    leftPercent: left,
                    rightPercent: right,
                    casePercent: casePct
                ))
            }
        }
        return entries
    }
}
