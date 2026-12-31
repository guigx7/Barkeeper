import Foundation
import IOKit

/// The lists of apps the arrows open.
enum AppList: Sendable { case cpu, gpu, memory, energy }

protocol AppReading: Sendable {
    /// The apps using the most. Nil when there is nothing to compare with yet: ask again in a moment.
    func top(_ list: AppList) async -> [AppUse]?
    /// Nil when macOS couldn't measure.
    func network() async -> [NetworkUse]?
}

/// Adds up what each app's processes use. macOS only tells about the processes of the user's own
/// account, except for the GPU and the network.
actor AppProbe: AppReading {
    private static let limit = 5
    /// Readings further apart than this belong to another time the list was open.
    private let longestGap: Duration
    private var last: (list: AppList, values: [pid_t: UInt64], time: ContinuousClock.Instant)?

    init(longestGap: Duration = .seconds(5)) { self.longestGap = longestGap }

    func top(_ list: AppList) -> [AppUse]? {
        let values = Self.read(list), time = ContinuousClock.now
        if list == .memory { return Self.rank(values.mapValues(Double.init)) }
        let last = self.last?.list == list && time - self.last!.time <= longestGap ? self.last : nil
        // Too close together the numbers are mostly noise: keep the older reading and wait.
        if let last, time - last.time < .milliseconds(250) { return nil }
        self.last = (list, values, time)
        guard let last else { return nil }
        let seconds = (time - last.time) / .seconds(1)
        // Counters are in nanoseconds or nanojoules, so per second they give busy cores or watts.
        let cores = list == .cpu ? Double(ProcessInfo.processInfo.activeProcessorCount) : 1
        return Self.rank(AppUse.change(from: last.values, to: values).mapValues { Double($0) / 1e9 / seconds / cores })
    }

    func network() async -> [NetworkUse]? {
        guard let data = await CommandLineTool.run("/usr/bin/nettop", ["-P", "-x", "-n", "-d", "-t", "external", "-L", "2", "-s", "2", "-J", "bytes_in,bytes_out"],
                                                   timeout: 10) else { return nil }
        var uses: [String: (name: String, traffic: Traffic)] = [:]
        for row in Nettop.parse(String(decoding: data, as: UTF8.self)) {
            let owner = Self.path(row.pid).map(AppUse.owner)
            let id = owner ?? row.name
            var use = uses[id] ?? (owner.map(AppUse.name) ?? row.name, Traffic())
            use.traffic.down += row.traffic.down
            use.traffic.up += row.traffic.up
            uses[id] = use
        }
        return uses.map { NetworkUse(id: $0.key, name: $0.value.name, rate: TrafficRate(down: Double($0.value.traffic.down) / 2, up: Double($0.value.traffic.up) / 2)) }
            .sorted { ($0.rate.down + $0.rate.up, $1.id) > ($1.rate.down + $1.rate.up, $0.id) }
            .prefix(Self.limit).map { $0 }
    }

    private static func rank(_ values: [pid_t: Double]) -> [AppUse] {
        AppUse.top(values.compactMap { pid, value in value > 0 ? path(pid).map { (AppUse.owner(of: $0), value) } : nil }, limit: limit)
    }

    private static func read(_ list: AppList) -> [pid_t: UInt64] {
        if list == .gpu { return gpuTime() }
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard count > 0 else { return [:] }
        var timebase = mach_timebase_info()
        mach_timebase_info(&timebase)
        var result: [pid_t: UInt64] = [:]
        for pid in pids.prefix(Int(count)) where pid > 0 {
            var info = rusage_info_v6()
            let status = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
            }
            guard status == 0 else { continue }
            result[pid] = switch list {
            case .memory: info.ri_phys_footprint
            case .energy: info.ri_energy_nj
            default: UInt64(Double(info.ri_user_time + info.ri_system_time) * Double(timebase.numer) / Double(timebase.denom))
            }
        }
        return result
    }

    /// GPU time of each process, from the driver's list of clients.
    private static func gpuTime() -> [pid_t: UInt64] {
        var result: [pid_t: UInt64] = [:]
        var gpus: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &gpus) == kIOReturnSuccess else { return [:] }
        defer { IOObjectRelease(gpus) }
        while case let gpu = IOIteratorNext(gpus), gpu != 0 {
            defer { IOObjectRelease(gpu) }
            var clients: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(gpu, kIOServicePlane, &clients) == kIOReturnSuccess else { continue }
            defer { IOObjectRelease(clients) }
            while case let client = IOIteratorNext(clients), client != 0 {
                defer { IOObjectRelease(client) }
                func property(_ name: String) -> Any? { IORegistryEntryCreateCFProperty(client, name as CFString, nil, 0)?.takeRetainedValue() }
                // "pid 421, WindowServer"
                guard let creator = property("IOUserClientCreator") as? String, let usage = property("AppUsage") as? [[String: Any]],
                      let pid = pid_t(creator.dropFirst(4).prefix { $0.isNumber }) else { continue }
                result[pid, default: 0] += usage.reduce(0) { $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0) }
            }
        }
        return result
    }

    private static func path(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? text(buffer) : nil
    }
}

/// The text in a C buffer, up to its null.
func text(_ buffer: [CChar]) -> String {
    String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
}

/// Runs one of macOS's own command line tools without blocking the app.
enum CommandLineTool {
    /// The running tool, so a cancelled task can stop it.
    private final class Run: @unchecked Sendable {
        private let lock = NSLock()
        private let process = Process()
        private var stopped = false

        func start(_ setUp: (Process) -> Void) throws {
            try lock.withLock {
                if stopped { throw CancellationError() }
                setUp(process)
                try process.run()
            }
        }

        func stop() {
            lock.withLock {
                stopped = true
                if process.isRunning { process.terminate() }
            }
        }

        func succeeded() -> Bool {
            process.waitUntilExit()
            return process.terminationStatus == 0
        }
    }

    /// Its output, or nil when it can't run, fails, takes too long or the task is cancelled.
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval) async -> Data? {
        let run = Run()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    let output = Pipe(), input = Pipe()
                    do {
                        try run.start {
                            $0.executableURL = URL(fileURLWithPath: path)
                            $0.arguments = arguments
                            $0.standardOutput = output
                            $0.standardError = FileHandle.nullDevice
                            // Stays open and silent: nettop spins on a whole core when its input ends.
                            $0.standardInput = input
                        }
                    } catch { return continuation.resume(returning: nil) }
                    let limit = DispatchWorkItem { run.stop() }
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: limit)
                    let data = try? output.fileHandleForReading.readToEnd()
                    let succeeded = run.succeeded()
                    limit.cancel()
                    try? input.fileHandleForWriting.close()
                    continuation.resume(returning: succeeded ? data ?? Data() : nil)
                }
            }
        } onCancel: {
            run.stop()
        }
    }
}
