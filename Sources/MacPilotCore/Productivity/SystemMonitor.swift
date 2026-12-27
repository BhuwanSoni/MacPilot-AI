import Darwin
import Foundation
import IOKit.ps

struct SystemMetrics: Equatable {
    var cpuPercent: Double = 0
    var memoryPercent: Double = 0
    var memoryUsedBytes: UInt64 = 0
    var memoryTotalBytes: UInt64 = 0
    var diskUsedPercent: Double = 0
    var diskFreeBytes: Int64 = 0
    var diskTotalBytes: Int64 = 0
    var batteryPercent: Int?
    var isCharging = false
    var networkDownBytesPerSecond: Double = 0
    var networkUpBytesPerSecond: Double = 0
    var cpuHistory: [Double] = []
    var memoryHistory: [Double] = []
    var sampledAt = Date()
}

@MainActor
final class SystemMonitor: ObservableObject {
    @Published private(set) var metrics = SystemMetrics()
    @Published private(set) var errorMessage: String?

    private var timer: Timer?
    private var previousCPUTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private var previousNetwork: (down: UInt64, up: UInt64, date: Date)?

    init() {
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    deinit {
        timer?.invalidate()
    }

    func sample() {
        var updated = metrics
        updated.cpuPercent = sampleCPU() ?? updated.cpuPercent
        let memory = sampleMemory()
        updated.memoryPercent = memory.percent
        updated.memoryUsedBytes = memory.used
        updated.memoryTotalBytes = memory.total
        let disk = sampleDisk()
        updated.diskUsedPercent = disk.percent
        updated.diskFreeBytes = disk.free
        updated.diskTotalBytes = disk.total
        let battery = sampleBattery()
        updated.batteryPercent = battery.percent
        updated.isCharging = battery.charging
        let network = sampleNetwork()
        updated.networkDownBytesPerSecond = network.down
        updated.networkUpBytesPerSecond = network.up
        updated.cpuHistory = Array((updated.cpuHistory + [updated.cpuPercent]).suffix(40))
        updated.memoryHistory = Array((updated.memoryHistory + [updated.memoryPercent]).suffix(40))
        updated.sampledAt = Date()
        metrics = updated
    }

    private func sampleCPU() -> Double? {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &load) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let current = (
            user: UInt64(load.cpu_ticks.0),
            system: UInt64(load.cpu_ticks.1),
            idle: UInt64(load.cpu_ticks.2),
            nice: UInt64(load.cpu_ticks.3)
        )
        defer { previousCPUTicks = current }
        guard let previous = previousCPUTicks else { return 0 }
        let userDelta = current.user &- previous.user
        let systemDelta = current.system &- previous.system
        let idleDelta = current.idle &- previous.idle
        let niceDelta = current.nice &- previous.nice
        let busy = Double(userDelta + systemDelta + niceDelta)
        let total = busy + Double(idleDelta)
        guard total > 0 else { return 0 }
        return min(100, max(0, busy / total * 100))
    }

    private func sampleMemory() -> (used: UInt64, total: UInt64, percent: Double) {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        let total = ProcessInfo.processInfo.physicalMemory
        guard result == KERN_SUCCESS else { return (0, total, 0) }
        let page = UInt64(vm_kernel_page_size)
        let active = UInt64(stats.active_count) * page
        let wired = UInt64(stats.wire_count) * page
        let compressed = UInt64(stats.compressor_page_count) * page
        let used = min(total, active + wired + compressed)
        return (used, total, total > 0 ? Double(used) / Double(total) * 100 : 0)
    }

    private func sampleDisk() -> (percent: Double, free: Int64, total: Int64) {
        do {
            let values = try URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
            let total = Int64(values.volumeTotalCapacity ?? 0)
            let free = values.volumeAvailableCapacityForImportantUsage ?? 0
            let percent = total > 0 ? Double(total - free) / Double(total) * 100 : 0
            return (percent, free, total)
        } catch {
            return (0, 0, 0)
        }
    }

    private func sampleBattery() -> (percent: Int?, charging: Bool) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return (nil, false)
        }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else { continue }
            let current = description[kIOPSCurrentCapacityKey as String] as? Int
            let maximum = description[kIOPSMaxCapacityKey as String] as? Int ?? 100
            let charging = description[kIOPSIsChargingKey as String] as? Bool ?? false
            if let current, maximum > 0 { return (Int(Double(current) / Double(maximum) * 100), charging) }
        }
        return (nil, false)
    }

    private func sampleNetwork() -> (down: Double, up: Double) {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return (0, 0) }
        defer { freeifaddrs(addresses) }
        var down: UInt64 = 0
        var up: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let pointer = cursor {
            let interface = pointer.pointee
            if let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
               let dataPointer = interface.ifa_data {
                let name = String(cString: interface.ifa_name)
                if name != "lo0" {
                    let data = dataPointer.assumingMemoryBound(to: if_data.self).pointee
                    down &+= UInt64(data.ifi_ibytes)
                    up &+= UInt64(data.ifi_obytes)
                }
            }
            cursor = interface.ifa_next
        }
        let now = Date()
        defer { previousNetwork = (down, up, now) }
        guard let previous = previousNetwork else { return (0, 0) }
        let elapsed = max(0.001, now.timeIntervalSince(previous.date))
        return (
            down >= previous.down ? Double(down - previous.down) / elapsed : 0,
            up >= previous.up ? Double(up - previous.up) / elapsed : 0
        )
    }
}
