import Foundation
import Darwin.Mach
import IOKit.ps
import SmoothCore

@MainActor
final class SystemMonitorService: ObservableObject {
    @Published var stats = SystemStats()

    private var timer: Timer?
    private var prevCPUInfo: processor_info_array_t?
    private var prevCPUCount: mach_msg_type_number_t = 0

    init() {
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sample()
            }
        }
    }

    deinit {
        timer?.invalidate()
        if let prev = prevCPUInfo {
            let size = vm_size_t(Int(prevCPUCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: prev), size)
        }
    }

    func sample() {
        let cpu = readCPUUsage()
        let (memUsed, memTotal) = readMemoryUsage()
        let disks = readDisks()
        let battery = readBattery()

        var next = stats
        next.cpuUsage = cpu
        next.cpuHistory.append(cpu)
        if next.cpuHistory.count > 40 {
            next.cpuHistory.removeFirst(next.cpuHistory.count - 40)
        }
        next.memoryUsedBytes = memUsed
        next.memoryTotalBytes = memTotal
        next.disks = disks
        next.battery = battery
        stats = next
    }

    private func readCPUUsage() -> Double {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let kr = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard kr == KERN_SUCCESS, let info = cpuInfo else { return stats.cpuUsage }

        var totalInUse: Double = 0
        var totalAll: Double = 0

        if let prev = prevCPUInfo, prevCPUCount == numCPUInfo {
            for i in 0..<Int(numCPUs) {
                let base = Int(CPU_STATE_MAX) * i
                let user = Double(info[base + Int(CPU_STATE_USER)] - prev[base + Int(CPU_STATE_USER)])
                let sys = Double(info[base + Int(CPU_STATE_SYSTEM)] - prev[base + Int(CPU_STATE_SYSTEM)])
                let nice = Double(info[base + Int(CPU_STATE_NICE)] - prev[base + Int(CPU_STATE_NICE)])
                let idle = Double(info[base + Int(CPU_STATE_IDLE)] - prev[base + Int(CPU_STATE_IDLE)])
                let inUse = max(0, user + sys + nice)
                let total = inUse + max(0, idle)
                totalInUse += inUse
                totalAll += total
            }
            let prevSize = vm_size_t(Int(prevCPUCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: prev), prevSize)
        }

        prevCPUInfo = info
        prevCPUCount = numCPUInfo

        guard totalAll > 0 else { return stats.cpuUsage }
        return min(max(totalInUse / totalAll, 0.0), 1.0)
    }

    private func readMemoryUsage() -> (used: UInt64, total: UInt64) {
        let total = ProcessInfo.processInfo.physicalMemory
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)

        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return (0, total) }

        let pageSize = UInt64(getpagesize())
        let active = UInt64(vmStats.active_count) * pageSize
        let wired = UInt64(vmStats.wire_count) * pageSize
        let compressed = UInt64(vmStats.compressor_page_count) * pageSize
        let used = min(active + wired + compressed, total)
        return (used, total)
    }

    private func readDisks() -> [DiskStats] {
        var result: [DiskStats] = []
        let rootURL = URL(fileURLWithPath: "/")
        if let vals = try? rootURL.resourceValues(forKeys: [
            .volumeNameKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
            .volumeTotalCapacityKey
        ]) {
            let name = vals.volumeName ?? "Macintosh HD"
            let free = UInt64(max(vals.volumeAvailableCapacityForImportantUsage ?? Int64(vals.volumeAvailableCapacity ?? 0), 0))
            let total = UInt64(max(vals.volumeTotalCapacity ?? 0, 0))
            result.append(DiskStats(name: name, mountPoint: "/", freeBytes: free, totalBytes: total))
        }
        return result
    }

    private func readBattery() -> BatteryStats {
        var b = BatteryStats()
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty
        else { return b }

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let type = desc[kIOPSTypeKey] as? String, type == kIOPSInternalBatteryType {
                b.hasBattery = true
                b.percentage = (desc[kIOPSCurrentCapacityKey] as? Int) ?? 100
                b.isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
                let powerState = (desc[kIOPSPowerSourceStateKey] as? String) ?? ""
                b.isPluggedIn = (powerState == kIOPSACPowerValue)
                if let timeToEmpty = desc[kIOPSTimeToEmptyKey] as? Int, timeToEmpty > 0 {
                    b.minutesRemaining = timeToEmpty
                } else if let timeToFull = desc[kIOPSTimeToFullChargeKey] as? Int, timeToFull > 0 {
                    b.minutesRemaining = timeToFull
                }
                break
            }
        }
        return b
    }
}
