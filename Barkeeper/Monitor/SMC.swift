import Foundation
import IOKit

/// Reads temperature and power sensors from the Mac's system management controller. Reading needs no
/// permission. Apple doesn't document the sensors, so anything missing is simply not shown.
final class SMC {
    /// Layout the `AppleSMC` driver expects: 80 bytes.
    private struct Message {
        struct Version { var a: UInt8 = 0, b: UInt8 = 0, c: UInt8 = 0, d: UInt8 = 0, e: UInt16 = 0 }
        struct Limits { var a: UInt16 = 0, b: UInt16 = 0, c: UInt32 = 0, d: UInt32 = 0, e: UInt32 = 0 }
        struct Info { var size: UInt32 = 0, type: UInt32 = 0, flags: UInt8 = 0, pad: (UInt8, UInt8, UInt8) = (0, 0, 0) }
        var key: UInt32 = 0
        var version = Version()
        var limits = Limits()
        var info = Info()
        var result: UInt8 = 0
        var status: UInt8 = 0
        var command: UInt8 = 0
        var index: UInt32 = 0
        var bytes: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }

    private struct Sensor {
        let key: UInt32
        let info: Message.Info
    }

    private let connection: io_connect_t
    private var cpu: [Sensor] = []
    private var gpu: [Sensor] = []
    private var power: Sensor?

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard MemoryLayout<Message>.stride == 80, IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
        self.connection = connection
        findSensors()
    }

    deinit { IOServiceClose(connection) }

    var cpuCelsius: Double? { Self.average(cpu.compactMap(value)) }
    var gpuCelsius: Double? { Self.average(gpu.compactMap(value)) }
    /// Everything the Mac is using, in watts.
    var systemWatts: Double? { power.flatMap(value).flatMap { $0 > 0 ? $0 : nil } }

    static func decode(type: String, bytes: [UInt8]) -> Double? {
        switch type {
        case "flt " where bytes.count == 4:
            let value = Float(bitPattern: bytes.reversed().reduce(0) { $0 << 8 | UInt32($1) })
            return value.isFinite ? Double(value) : nil
        case "sp78" where bytes.count == 2: return Double(Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))) / 256
        default: return nil
        }
    }

    /// Sensors that are off report zero or nonsense.
    static func average(_ celsius: [Double]) -> Double? {
        let valid = celsius.filter { $0 > 5 && $0 < 130 }
        return valid.isEmpty ? nil : valid.reduce(0, +) / Double(valid.count)
    }

    /// Which sensors to show. Their names aren't documented: on the Apple chips checked, Tp and Te are
    /// processor cores and Tg is the GPU. A chip without Tg names them another way, so it shows nothing
    /// rather than part of the processor. On Intel, the same names mean other things.
    static func sensors(in names: [String], appleSilicon: Bool) -> (cpu: [String], gpu: [String]) {
        guard appleSilicon else {
            return (["TC0P", "TC0D"].filter(names.contains), ["TG0P", "TG0D"].filter(names.contains))
        }
        let gpu = names.filter { $0.hasPrefix("Tg") }
        return (gpu.isEmpty ? [] : names.filter { $0.hasPrefix("Tp") || $0.hasPrefix("Te") }, gpu)
    }

    private func findSensors() {
        guard let count = sensor("#KEY").flatMap(bytes)?.reduce(0, { $0 << 8 | UInt32($1) }), count < 20_000 else { return }
        let names = (0..<count).compactMap { index in
            send { $0.command = 8; $0.index = index }.map { Self.text($0.key) }
        }
        #if arch(arm64)
        let found = Self.sensors(in: names, appleSilicon: true)
        #else
        let found = Self.sensors(in: names, appleSilicon: false)
        #endif
        cpu = found.cpu.compactMap(sensor)
        gpu = found.gpu.compactMap(sensor)
        power = sensor("PSTR")
    }

    private func sensor(_ name: String) -> Sensor? {
        let key = name.utf8.reduce(0) { $0 << 8 | UInt32($1) }
        return send { $0.key = key; $0.command = 9 }.map { Sensor(key: key, info: $0.info) }
    }

    private func bytes(_ sensor: Sensor) -> [UInt8]? {
        guard sensor.info.size <= 32, var reply = send({
            $0.key = sensor.key
            $0.info.size = sensor.info.size
            $0.command = 5
        }) else { return nil }
        return withUnsafeBytes(of: &reply.bytes) { Array($0.prefix(Int(sensor.info.size))) }
    }

    private func value(_ sensor: Sensor) -> Double? {
        bytes(sensor).flatMap { Self.decode(type: Self.text(sensor.info.type), bytes: $0) }
    }

    private func send(_ fill: (inout Message) -> Void) -> Message? {
        var input = Message(), output = Message()
        fill(&input)
        var size = MemoryLayout<Message>.stride
        let status = IOConnectCallStructMethod(connection, 2, &input, size, &output, &size)
        return status == kIOReturnSuccess && output.result == 0 ? output : nil
    }

    private static func text(_ code: UInt32) -> String {
        String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self)
    }
}
