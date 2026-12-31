import Foundation
import IOKit
import SystemConfiguration

/// One reading of the whole Mac. What a Mac doesn't have stays nil.
struct SystemSample: Equatable, Sendable {
    var cpu: Double?
    var gpu: Double?
    var cpuCelsius: Double?
    var gpuCelsius: Double?
    var memory: MemoryReading?
    var uptime: TimeInterval = 0
    /// Names of the connected USB devices.
    var devices: [String] = []
    var network: TrafficRate?
    /// Since Barkeeper opened.
    var session = Traffic()
    var address: String?
    var battery: BatteryReading?
    var systemWatts: Double?
}

protocol SystemReading: Sendable {
    func sample() async -> SystemSample
}

/// Reads macOS counters. Nothing here needs a permission or a password.
actor SystemProbe: SystemReading {
    private lazy var smc = SMC()
    private lazy var interfaceNames = Self.readInterfaceNames()
    private let firstTraffic: [String: Traffic]
    private var ticks: CPUTicks?
    private var traffic: (values: [String: Traffic], time: ContinuousClock.Instant)?

    init() { firstTraffic = Self.readTraffic() }

    func sample() -> SystemSample {
        var sample = SystemSample()
        if let now = Self.readTicks() {
            sample.cpu = ticks.flatMap(now.use)
            ticks = now
        }
        sample.gpu = Self.readGPU()
        sample.cpuCelsius = smc?.cpuCelsius
        sample.gpuCelsius = smc?.gpuCelsius
        sample.memory = Self.readMemory()
        sample.uptime = Self.readUptime()
        sample.devices = Self.readDevices()

        let bytes = Self.readTraffic(), time = ContinuousClock.now
        if let traffic, time > traffic.time {
            let change = Traffic.change(from: traffic.values, to: bytes), seconds = (time - traffic.time) / .seconds(1)
            sample.network = TrafficRate(down: Double(change.down) / seconds, up: Double(change.up) / seconds)
        }
        traffic = (bytes, time)
        sample.session = Traffic.change(from: firstTraffic, to: bytes)
        sample.address = Self.readAddress().map { interface, address in
            interfaceNames[interface].map { "\(address) (\($0))" } ?? address
        }

        let battery = Self.entries("AppleSmartBattery").first
        sample.battery = battery.flatMap(BatteryReading.init(registry:))
        let load = ((battery?["PowerTelemetryData"] as? [String: Any])?["SystemLoad"] as? NSNumber)?.doubleValue
        sample.systemWatts = smc?.systemWatts ?? load.flatMap { $0 > 0 ? $0 / 1000 : nil }
        return sample
    }

    // MARK: - Processor and memory

    /// Adds up the cores: macOS refreshes the total for the whole processor less often.
    private static func readTicks() -> CPUTicks? {
        var cores: natural_t = 0, count: mach_msg_type_number_t = 0
        var info: processor_info_array_t?
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cores, &info, &count) == KERN_SUCCESS, let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.size)) }
        var ticks = CPUTicks(busy: 0, idle: 0)
        for core in 0..<Int(cores) {
            func value(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[core * Int(CPU_STATE_MAX) + Int(state)]) }
            ticks.busy &+= value(CPU_STATE_USER) &+ value(CPU_STATE_SYSTEM) &+ value(CPU_STATE_NICE)
            ticks.idle &+= value(CPU_STATE_IDLE)
        }
        return ticks
    }

    private static func readGPU() -> Double? {
        registry("IOAccelerator", "PerformanceStatistics").compactMap {
            (($0 as? [String: Any])?["Device Utilization %"] as? NSNumber)?.doubleValue
        }.max().map { min(1, $0 / 100) }
    }

    private static func readMemory() -> MemoryReading? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard status == KERN_SUCCESS else { return nil }
        let page = UInt64(getpagesize()), total = ProcessInfo.processInfo.physicalMemory
        let purgeable = UInt64(info.purgeable_count), compressed = UInt64(info.compressor_page_count)
        let app = UInt64(info.internal_page_count)
        let used = (app > purgeable ? app - purgeable : 0) + UInt64(info.wire_count) + compressed
        var swap = xsw_usage(), level: Int32 = 1
        return MemoryReading(used: min(used * page, total), total: total, compressed: compressed * page,
                             cached: (UInt64(info.external_page_count) + purgeable) * page,
                             swap: read("vm.swapusage", into: &swap) ? swap.xsu_used : 0,
                             pressure: read("kern.memorystatus_vm_pressure_level", into: &level) && level > 1
                                 ? (level >= 4 ? .critical : .high) : .normal)
    }

    private static func readUptime() -> TimeInterval {
        var start = timeval()
        guard read("kern.boottime", into: &start) else { return 0 }
        return Date.now.timeIntervalSince1970 - Double(start.tv_sec)
    }

    private static func read<T: BitwiseCopyable>(_ name: String, into value: inout T) -> Bool {
        var size = MemoryLayout<T>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0
    }

    // MARK: - Network

    /// Bytes through each real interface. VPNs are left out: their traffic also goes through one of these.
    /// The usual calls cut these counters to 32 bits; this one gives them whole.
    static func readTraffic() -> [String: Traffic] {
        guard let interfaces = if_nameindex() else { return [:] }
        defer { if_freenameindex(interfaces) }
        var result: [String: Traffic] = [:]
        for entry in sequence(first: interfaces, next: { $0 + 1 }).prefix(while: { $0.pointee.if_index != 0 }) {
            let name = String(cString: entry.pointee.if_name)
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            var query = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(entry.pointee.if_index), IFDATA_GENERAL]
            var data = ifmibdata(), size = MemoryLayout<ifmibdata>.size
            if sysctl(&query, 6, &data, &size, nil, 0) == 0 {
                result[name] = Traffic(down: data.ifmd_data.ifi_ibytes, up: data.ifmd_data.ifi_obytes)
            }
        }
        return result
    }

    /// The address other devices on the network see: the interface in use, or the first one with an address.
    private static func readAddress() -> (interface: String, address: String)? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var found: [(String, String)] = []
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let entry = entry?.pointee, let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  entry.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
            let interface = String(cString: entry.ifa_name)
            guard interface.hasPrefix("en") || interface.hasPrefix("pdp_ip") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                found.append((interface, text(host)))
            }
        }
        let route = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        let primary = route?["PrimaryInterface"] as? String
        return found.first { $0.0 == primary } ?? found.first
    }

    private static func readInterfaceNames() -> [String: String] {
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        return Dictionary(interfaces.compactMap { interface in
            guard let id = SCNetworkInterfaceGetBSDName(interface), let name = SCNetworkInterfaceGetLocalizedDisplayName(interface) else { return nil }
            return (id as String, name as String)
        }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: - Registry

    private static func services<T>(_ name: String, _ read: (io_service_t) -> T?) -> [T] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &iterator) == kIOReturnSuccess else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [T] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let value = read(service) { result.append(value) }
        }
        return result
    }

    /// What the user plugged in: hubs, such as the ones inside a dock, and built-in parts don't count.
    private static func readDevices() -> [String] {
        services("IOUSBHostDevice") { device in
            func property(_ name: String) -> Any? { IORegistryEntryCreateCFProperty(device, name as CFString, nil, 0)?.takeRetainedValue() }
            let isHub = (property("bDeviceClass") as? NSNumber)?.intValue == 9
            guard !isHub, property("Built-In") as? Bool != true, property("non-removable") as? String != "yes" else { return nil }
            return property("USB Product Name") as? String
        }.sorted()
    }

    private static func registry(_ service: String, _ property: String) -> [Any] {
        services(service) { IORegistryEntryCreateCFProperty($0, property as CFString, nil, 0)?.takeRetainedValue() }
    }

    private static func entries(_ service: String) -> [[String: Any]] {
        services(service) {
            var values: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties($0, &values, nil, 0) == kIOReturnSuccess else { return nil }
            return values?.takeRetainedValue() as? [String: Any]
        }
    }
}
