import Combine
import CoreAudio
import Foundation

@MainActor
final class SystemVolumeController: ObservableObject {
    @Published private(set) var volume: Double?
    @Published private(set) var isMuted = false
    @Published private(set) var deviceName = "System Output"
    @Published private(set) var isAvailable = false
    @Published private(set) var lastChangeAt: Date?

    private var deviceID: AudioDeviceID = kAudioObjectUnknown
    private var listenerTokens: [ListenerToken] = []
    private let listenerQueue = DispatchQueue(label: "com.macpilot.system-volume", qos: .utility)
    private var lastPublishedVolume: Double?
    private var lastPublishedMute: Bool?

    private struct ListenerToken {
        let objectID: AudioObjectID
        var address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }

    init() {
        refresh(notifyChange: false)
        installDefaultDeviceListener()
    }

    deinit {
        for token in listenerTokens {
            var address = token.address
            AudioObjectRemovePropertyListenerBlock(token.objectID, &address, listenerQueue, token.block)
        }
    }

    func setVolume(_ newValue: Double) {
        let clamped = Float32(min(1, max(0, newValue)))
        volume = Double(clamped)
        guard deviceID != kAudioObjectUnknown else { return }
        var wrote = false
        var mainAddress = Self.outputAddress(kAudioDevicePropertyVolumeScalar, element: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(deviceID, &mainAddress) {
            wrote = writeScalar(deviceID, selector: kAudioDevicePropertyVolumeScalar, element: kAudioObjectPropertyElementMain, value: clamped)
        }
        if !wrote {
            for channel in [UInt32(1), UInt32(2)] {
                if writeScalar(deviceID, selector: kAudioDevicePropertyVolumeScalar, element: channel, value: clamped) {
                    wrote = true
                }
            }
        }
        if !wrote {
            isAvailable = false
            volume = nil
            return
        }
        if clamped > 0, isMuted {
            _ = writeUInt32(deviceID, selector: kAudioDevicePropertyMute, element: kAudioObjectPropertyElementMain, value: 0)
                || writeUInt32(deviceID, selector: kAudioDevicePropertyMute, element: 1, value: 0)
                || writeUInt32(deviceID, selector: kAudioDevicePropertyMute, element: 2, value: 0)
            isMuted = false
        }
        lastChangeAt = Date()
    }

    func toggleMute() {
        let target: UInt32 = isMuted ? 0 : 1
        var wrote = writeUInt32(deviceID, selector: kAudioDevicePropertyMute, element: kAudioObjectPropertyElementMain, value: target)
        if !wrote {
            wrote = writeUInt32(deviceID, selector: kAudioDevicePropertyMute, element: 1, value: target)
                || writeUInt32(deviceID, selector: kAudioDevicePropertyMute, element: 2, value: target)
        }
        guard wrote else { return }
        isMuted = target == 1
        lastChangeAt = Date()
        lastPublishedMute = isMuted
    }

    func refresh(notifyChange: Bool = true) {
        let newDevice = Self.defaultOutputDevice()
        if newDevice != deviceID {
            if deviceID != kAudioObjectUnknown {
                removeDeviceListeners()
            }
            deviceID = newDevice ?? kAudioObjectUnknown
            if deviceID != kAudioObjectUnknown {
                installDeviceListeners()
            }
        }
        guard deviceID != kAudioObjectUnknown else {
            isAvailable = false
            volume = nil
            deviceName = "No Output Device"
            return
        }
        deviceName = Self.deviceName(deviceID) ?? "System Output"
        let readVolume = Self.readVolume(deviceID)
        let readMute = Self.readMute(deviceID) ?? false
        let changed = (lastPublishedVolume != nil && readVolume != nil && abs((lastPublishedVolume ?? 0) - (readVolume ?? 0)) > 0.002)
            || (lastPublishedMute != nil && lastPublishedMute != readMute)
        volume = readVolume
        isMuted = readMute
        isAvailable = readVolume != nil
        lastPublishedVolume = readVolume
        lastPublishedMute = readMute
        if notifyChange && changed {
            lastChangeAt = Date()
        }
    }

    private func installDefaultDeviceListener() {
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refresh(notifyChange: true) }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, listenerQueue, block
        )
        if status == noErr {
            listenerTokens.append(ListenerToken(
                objectID: AudioObjectID(kAudioObjectSystemObject),
                address: address,
                block: block
            ))
        }
    }

    private func installDeviceListeners() {
        guard deviceID != kAudioObjectUnknown else { return }
        let selectors: [AudioObjectPropertySelector] = [
            kAudioDevicePropertyVolumeScalar,
            kAudioDevicePropertyMute
        ]
        let elements: [UInt32] = [kAudioObjectPropertyElementMain, 1, 2]
        for selector in selectors {
            for element in elements {
                var address = Self.outputAddress(selector, element: element)
                guard AudioObjectHasProperty(deviceID, &address) else { continue }
                let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                    Task { @MainActor [weak self] in
                        self?.refresh(notifyChange: true)
                    }
                }
                let status = AudioObjectAddPropertyListenerBlock(deviceID, &address, listenerQueue, block)
                if status == noErr {
                    listenerTokens.append(ListenerToken(objectID: deviceID, address: address, block: block))
                }
            }
        }
    }

    private func removeDeviceListeners() {
        guard deviceID != kAudioObjectUnknown else { return }
        let tokens = listenerTokens.filter { $0.objectID == deviceID }
        listenerTokens.removeAll { $0.objectID == deviceID }
        for token in tokens {
            var address = token.address
            AudioObjectRemovePropertyListenerBlock(token.objectID, &address, listenerQueue, token.block)
        }
    }

    private func writeScalar(_ device: AudioDeviceID, selector: AudioObjectPropertySelector, element: UInt32, value: Float32) -> Bool {
        var address = Self.outputAddress(selector, element: element)
        var mutableValue = value
        let status = AudioObjectSetPropertyData(
            device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &mutableValue
        )
        return status == noErr
    }

    private func writeUInt32(_ device: AudioDeviceID, selector: AudioObjectPropertySelector, element: UInt32, value: UInt32) -> Bool {
        guard device != kAudioObjectUnknown else { return false }
        var address = Self.outputAddress(selector, element: element)
        guard AudioObjectHasProperty(device, &address) else { return false }
        var mutableValue = value
        let status = AudioObjectSetPropertyData(
            device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &mutableValue
        )
        return status == noErr
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func outputAddress(_ selector: AudioObjectPropertySelector, element: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: element
        )
    }

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        guard status == noErr, device != kAudioObjectUnknown else { return nil }
        return device
    }

    private static func deviceName(_ device: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func readVolume(_ device: AudioDeviceID) -> Double? {
        if let main = readScalar(device, selector: kAudioDevicePropertyVolumeScalar, element: kAudioObjectPropertyElementMain) {
            return Double(main)
        }
        let channelValues = [UInt32(1), UInt32(2)].compactMap {
            readScalar(device, selector: kAudioDevicePropertyVolumeScalar, element: $0)
        }
        guard !channelValues.isEmpty else { return nil }
        return Double(channelValues.reduce(0, +) / Float32(channelValues.count))
    }

    private static func readScalar(_ device: AudioDeviceID, selector: AudioObjectPropertySelector, element: UInt32) -> Float32? {
        var address = outputAddress(selector, element: element)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        guard status == noErr, value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    private static func readMute(_ device: AudioDeviceID) -> Bool? {
        if let main = readUInt32(device, selector: kAudioDevicePropertyMute, element: kAudioObjectPropertyElementMain) {
            return main != 0
        }
        if let channel = readUInt32(device, selector: kAudioDevicePropertyMute, element: 1) {
            return channel != 0
        }
        return nil
    }

    private static func readUInt32(_ device: AudioDeviceID, selector: AudioObjectPropertySelector, element: UInt32) -> UInt32? {
        var address = outputAddress(selector, element: element)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }
}
