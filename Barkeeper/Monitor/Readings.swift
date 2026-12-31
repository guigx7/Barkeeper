import Foundation

// The math and parsing behind the monitoring tabs, apart from the calls that read macOS.

/// Processor time since the Mac started, in kernel ticks. The counters are 32 bits wide and wrap around.
struct CPUTicks: Equatable, Sendable {
    var busy: UInt32
    var idle: UInt32

    /// Share of the processor in use between two readings.
    func use(since old: CPUTicks) -> Double? {
        let busy = Double(self.busy &- old.busy), idle = Double(self.idle &- old.idle)
        return busy + idle > 0 ? busy / (busy + idle) : nil
    }
}

struct Traffic: Equatable, Sendable {
    var down: UInt64 = 0
    var up: UInt64 = 0

    /// Bytes moved between two readings of each interface's counters. One that restarted counts from zero.
    static func change(from old: [String: Traffic], to new: [String: Traffic]) -> Traffic {
        new.reduce(into: Traffic()) { sum, entry in
            let now = entry.value, before = old[entry.key] ?? Traffic()
            sum.down += now.down >= before.down ? now.down - before.down : now.down
            sum.up += now.up >= before.up ? now.up - before.up : now.up
        }
    }
}

struct TrafficRate: Equatable, Sendable {
    /// Bytes per second.
    var down: Double
    var up: Double
}

struct MemoryReading: Equatable, Sendable {
    enum Pressure: Sendable { case normal, high, critical }
    var used: UInt64
    var total: UInt64
    var compressed: UInt64
    var cached: UInt64
    var swap: UInt64
    var pressure: Pressure
}

/// The last readings of one value, oldest first.
struct History: Equatable {
    static let length = 60
    private(set) var values: [Double] = []

    mutating func add(_ value: Double) {
        values.append(value)
        if values.count > Self.length { values.removeFirst(values.count - Self.length) }
    }
}

struct BatteryReading: Equatable, Sendable {
    enum State: Sendable {
        case discharging, charging, pluggedIn
        /// The charger doesn't give enough, so the battery helps.
        case pluggedInDraining
    }
    var charge: Double
    var state: State
    var health: Double?
    var cycles: Int?
    var celsius: Double?
    /// Power going in or out of the battery.
    var watts: Double?
    /// Until empty, or until full while charging.
    var minutesLeft: Int?

    /// From the `AppleSmartBattery` registry entry.
    init?(registry: [String: Any]) {
        func number(_ key: String) -> Int64? { (registry[key] as? NSNumber)?.int64Value }
        guard let now = number("CurrentCapacity"), let max = number("MaxCapacity"), max > 0 else { return nil }
        charge = min(1, Double(now) / Double(max))
        state = registry["IsCharging"] as? Bool == true ? .charging
            : registry["ExternalConnected"] as? Bool != true ? .discharging
            // A full battery goes a few milliamps up and down.
            : (number("Amperage") ?? 0) < -100 ? .pluggedInDraining : .pluggedIn
        if let full = number("NominalChargeCapacity") ?? number("AppleRawMaxCapacity"), let design = number("DesignCapacity"), design > 0 {
            health = min(1, Double(full) / Double(design))
        }
        cycles = number("CycleCount").map(Int.init)
        celsius = (number("VirtualTemperature") ?? number("Temperature")).map { Double($0) / 100 }
        if let volts = number("Voltage"), let amps = number("Amperage") { watts = abs(Double(volts) * Double(amps)) / 1_000_000 }
        // 65535 means macOS is still working it out.
        minutesLeft = number("TimeRemaining").flatMap { $0 > 0 && $0 < 65535 ? Int($0) : nil }
    }
}

/// How much one app is using, with its helper processes added up.
struct AppUse: Equatable, Identifiable, Sendable {
    /// Path of the app, or of the program when it isn't part of one.
    let id: String
    let value: Double
    var name: String { Self.name(of: id) }

    static func owner(of path: String) -> String {
        guard let end = path.range(of: ".app/") else { return path }
        return String(path[..<path.index(before: end.upperBound)])
    }

    static func name(of path: String) -> String {
        if path.hasSuffix(".app") {
            // In the Mac's language, as Finder shows it.
            let name = FileManager.default.displayName(atPath: path)
            return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        }
        // Some tools are a file named after their version: the folder above says what they are.
        let parts = path.split(separator: "/").map(String.init)
        return parts.last { $0 != "versions" && !$0.allSatisfy { $0.isNumber || $0 == "." } } ?? path
    }

    static func top(_ uses: [(owner: String, value: Double)], limit: Int) -> [AppUse] {
        Dictionary(uses.map { ($0.owner, $0.value) }, uniquingKeysWith: +)
            .filter { $0.value > 0 }
            .map { AppUse(id: $0.key, value: $0.value) }
            .sorted { ($0.value, $1.id) > ($1.value, $0.id) }
            .prefix(limit).map { $0 }
    }

    /// What each process used between two readings. New ones have nothing to compare with yet, and a
    /// counter that went back is another process reusing the number.
    static func change(from old: [pid_t: UInt64], to new: [pid_t: UInt64]) -> [pid_t: UInt64] {
        new.reduce(into: [:]) { result, entry in
            if let before = old[entry.key], entry.value >= before { result[entry.key] = entry.value - before }
        }
    }
}

struct NetworkUse: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let rate: TrafficRate
}

/// Output of macOS's `nettop`.
enum Nettop {
    struct Row: Equatable {
        let name: String
        let pid: pid_t
        let traffic: Traffic
    }

    /// Two blocks: totals first, then what moved since. Only the second one matters here.
    static func parse(_ output: String) -> [Row] {
        let lines = output.split(whereSeparator: \.isNewline)
        let headers = lines.indices.filter { lines[$0].contains("bytes_in,") }
        guard headers.count > 1 else { return [] }
        return lines[(headers[1] + 1)...].compactMap { line in
            // "name.pid,in,out," where the name may have dots and commas.
            var fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count >= 4, fields.removeLast().isEmpty, let up = UInt64(fields.removeLast()),
                  let down = UInt64(fields.removeLast()) else { return nil }
            let process = fields.joined(separator: ",")
            guard up + down > 0, let dot = process.lastIndex(of: "."), let pid = pid_t(process[process.index(after: dot)...]) else { return nil }
            return Row(name: String(process[..<dot]), pid: pid, traffic: Traffic(down: down, up: up))
        }
    }
}

/// Result of macOS's `networkQuality`, in bits per second and milliseconds.
struct SpeedResult: Equatable, Sendable {
    var down: Double
    var up: Double
    var latency: Double?
}

extension SpeedResult {
    init?(json: Data) {
        guard let values = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let down = values["dl_throughput"] as? Double, let up = values["ul_throughput"] as? Double, down + up > 0 else { return nil }
        self.init(down: down, up: up, latency: values["base_rtt"] as? Double)
    }
}

enum Rate {
    /// A speed given in bytes per second, written in bytes or bits.
    static func text(_ bytes: Double, bits: Bool, locale: Locale = .current) -> String {
        var value = bits ? bytes * 8 : bytes
        var unit = 0
        // Rounds first, so 999.96 becomes the next unit instead of "1000".
        while unit < 3, rounded(value) >= 1000 {
            value /= 1000
            unit += 1
        }
        let number = (unit == 0 ? value.rounded() : rounded(value)).formatted(.number.precision(.fractionLength(0...1)).locale(locale))
        return "\(number) \(["", "k", "M", "G"][unit])\(bits ? "b" : "B")/s"
    }

    private static func rounded(_ value: Double) -> Double {
        value < 100 ? (value * 10).rounded() / 10 : value.rounded()
    }

    /// Top of a chart, in bytes: a round number in the unit being shown.
    static func scale(for values: [Double], bits: Bool) -> Double {
        let factor: Double = bits ? 8 : 1
        return roundUp(max(1000, (values.max() ?? 0) * factor)) / factor
    }

    static func wattScale(for values: [Double]) -> Double { roundUp(max(5, values.max() ?? 0)) }

    /// The next 1, 2 or 5 followed by zeros.
    private static func roundUp(_ value: Double) -> Double {
        let power = pow(10, floor(log10(value)))
        return [1, 2, 5, 10].map { $0 * power }.first { $0 >= value } ?? value
    }
}
