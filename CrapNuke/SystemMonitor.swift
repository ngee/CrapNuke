import Foundation

struct SystemStats {
    var cpu = 0.0
    var memoryUsed: Int64 = 0
    var memoryTotal = Int64(ProcessInfo.processInfo.physicalMemory)
    var diskUsed: Int64 = 0
    var diskTotal: Int64 = 0

    var memory: Double { Double(memoryUsed) / Double(max(memoryTotal, 1)) }
    var disk: Double { Double(diskUsed) / Double(max(diskTotal, 1)) }
}

/// Reads processor, memory and disk use. It changes nothing.
struct SystemMonitor {
    private var previous: (busy: Double, total: Double)?

    mutating func read() -> SystemStats {
        var stats = SystemStats()

        // Processor use is the busy share of the time since the last reading.
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let cpuOK = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        if cpuOK == KERN_SUCCESS {
            let (user, system, idle, nice) = load.cpu_ticks
            let busy = Double(user) + Double(system) + Double(nice)
            let total = busy + Double(idle)
            if let previous, total > previous.total {
                stats.cpu = min(max((busy - previous.busy) / (total - previous.total), 0), 1)
            }
            previous = (busy, total)
        }

        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let vmOK = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount)
            }
        }
        if vmOK == KERN_SUCCESS {
            let pages = Int64(vm.internal_page_count) - Int64(vm.purgeable_count)
                + Int64(vm.wire_count) + Int64(vm.compressor_page_count)
            stats.memoryUsed = pages * Int64(getpagesize())
        }

        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        if let v = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: keys),
           let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacityForImportantUsage {
            stats.diskTotal = Int64(total)
            stats.diskUsed = Int64(total) - free
        }
        return stats
    }
}
