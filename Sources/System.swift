import Foundation

/// Auslastung des ganzen Systems, wie die Aktivitätsanzeige sie zählt.
struct SystemLoad: Equatable {
    /// Anteil aller Kerne seit der letzten Messung, 0…1; nil bis zum zweiten Wert.
    var cpuUser: Double?
    var cpuSystem: Double?
    var cores = ProcessInfo.processInfo.activeProcessorCount

    /// Speicherarten wie in der Aktivitätsanzeige, in Byte.
    var memoryApp: UInt64 = 0
    var memoryWired: UInt64 = 0
    var memoryCompressed: UInt64 = 0
    var memoryTotal: UInt64 = 0
    var pressure = MemoryPressure.normal
    /// Belegte Auslagerungsdatei auf der SSD, in Byte.
    var swapUsed: UInt64 = 0
    /// Seit dem Systemstart ausgelagert (kumulativ), in Byte.
    var swappedOut: UInt64 = 0
    /// Netzwerk aller echten Schnittstellen (WLAN, Ethernet, Mobilfunk), Byte pro Sekunde;
    /// nil bis zum zweiten Wert.
    var networkIn: Double?
    var networkOut: Double?
    var network: Double? {
        guard let networkIn, let networkOut else { return nil }
        return networkIn + networkOut
    }

    var cpu: Double? {
        guard let cpuUser, let cpuSystem else { return nil }
        return cpuUser + cpuSystem
    }
    /// „Benutzter Speicher“: App-Speicher + fest zugeteilt + komprimiert.
    var memoryUsed: UInt64 { memoryApp + memoryWired + memoryCompressed }
}

/// Speicherdruck laut Kernel (kern.memorystatus_vm_pressure_level).
enum MemoryPressure: Equatable {
    case normal, warning, critical
}

/// Liest Prozessor-Ticks und Speicherseiten über host_statistics; braucht keine Rechte
/// und kostet pro Messung wenige Mikrosekunden.
final class SystemLoadSampler {
    private let host = mach_host_self()
    private let pageSize: UInt64 = {
        var size: vm_size_t = 0
        host_page_size(mach_host_self(), &size)
        return UInt64(size)
    }()
    private var last: (user: UInt64, system: UInt64, total: UInt64)?
    private var lastNetwork: (in: UInt64, out: UInt64, time: UInt64)?

    func reset() {
        last = nil
        lastNetwork = nil
    }

    /// Bytes aller physischen Schnittstellen seit dem Start, mit 64-Bit-Zählern
    /// (NET_RT_IFLIST2). VPN-Tunnel und lo0 zählen nicht, sonst wäre Verkehr doppelt.
    private static func interfaceCounters() -> (in: UInt64, out: UInt64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return nil }
        var received: UInt64 = 0
        var sent: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2,
                   offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(info.ifm_index), &name) != nil {
                        let interface = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) },
                                               as: UTF8.self)
                        if interface.hasPrefix("en") || interface.hasPrefix("pdp_ip") {
                            received += info.ifm_data.ifi_ibytes
                            sent += info.ifm_data.ifi_obytes
                        }
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return (received, sent)
    }

    func sample() -> SystemLoad {
        var load = SystemLoad(memoryTotal: ProcessInfo.processInfo.physicalMemory)

        var cpu = host_cpu_load_info()
        var cpuCount = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let cpuResult = withUnsafeMutablePointer(to: &cpu) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(cpuCount)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &cpuCount)
            }
        }
        if cpuResult == KERN_SUCCESS {
            let ticks = cpu.cpu_ticks
            // Reihenfolge: Nutzer, System, Leerlauf, Nice (zählt zum Nutzer).
            let user = UInt64(ticks.0) + UInt64(ticks.3)
            let system = UInt64(ticks.1)
            let total = user + system + UInt64(ticks.2)
            if let last, total > last.total, user >= last.user, system >= last.system {
                let span = Double(total - last.total)
                load.cpuUser = Double(user - last.user) / span
                load.cpuSystem = Double(system - last.system) / span
            }
            last = (user, system, total)
        }

        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let vmResult = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &vmCount)
            }
        }
        if vmResult == KERN_SUCCESS {
            let anonymous = UInt64(vm.internal_page_count)
            load.memoryApp = (anonymous - min(UInt64(vm.purgeable_count), anonymous)) * pageSize
            load.memoryWired = UInt64(vm.wire_count) * pageSize
            load.memoryCompressed = UInt64(vm.compressor_page_count) * pageSize
            load.swappedOut = UInt64(vm.swapouts) * pageSize
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            load.swapUsed = swap.xsu_used
        }

        if let counters = Self.interfaceCounters() {
            let now = DispatchTime.now().uptimeNanoseconds
            if let lastNetwork, now > lastNetwork.time,
               counters.in >= lastNetwork.in, counters.out >= lastNetwork.out {
                let seconds = Double(now - lastNetwork.time) / 1e9
                load.networkIn = Double(counters.in - lastNetwork.in) / seconds
                load.networkOut = Double(counters.out - lastNetwork.out) / seconds
            }
            lastNetwork = (counters.in, counters.out, now)
        }

        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            load.pressure = level >= 4 ? .critical : level >= 2 ? .warning : .normal
        }
        return load
    }
}
