import XCTest

final class ReadingsTests: XCTestCase {
    func testCPUUseComesFromTheChangeBetweenTwoReadings() {
        let first = CPUTicks(busy: 100, idle: 900)
        XCTAssertEqual(CPUTicks(busy: 125, idle: 975).use(since: first), 0.25)
        XCTAssertNil(first.use(since: first))
        // The kernel's counters are 32 bits wide and wrap around.
        XCTAssertEqual(CPUTicks(busy: 25, idle: 75).use(since: CPUTicks(busy: .max - 24, idle: .max - 24)), 1 / 3)
    }

    func testTrafficIgnoresAnInterfaceThatRestarted() {
        let old = ["en0": Traffic(down: 1000, up: 500), "en5": Traffic(down: 900, up: 900)]
        let new = ["en0": Traffic(down: 1600, up: 700), "en5": Traffic(down: 10, up: 20), "en7": Traffic(down: 5, up: 5)]
        XCTAssertEqual(Traffic.change(from: old, to: new), Traffic(down: 615, up: 225))
    }

    func testEachDirectionRestartsOnItsOwn() {
        let old = ["en0": Traffic(down: 4_000_000, up: 2_000_000)], new = ["en0": Traffic(down: 1000, up: 2_000_300)]
        XCTAssertEqual(Traffic.change(from: old, to: new), Traffic(down: 1000, up: 300))
    }

    func testUsesOnlySensorsItKnows() {
        let m5 = SMC.sensors(in: ["Tp00", "Te04", "Tg0G", "TB0T"], appleSilicon: true)
        XCTAssertEqual(m5.cpu, ["Tp00", "Te04"])
        XCTAssertEqual(m5.gpu, ["Tg0G"])
        // Without Tg sensors the chip names them differently, and Tp and Te may be only part of the processor.
        let m3 = SMC.sensors(in: ["Te05", "Tf04", "Tf14"], appleSilicon: true)
        XCTAssertEqual(m3.cpu + m3.gpu, [])
        // On Intel, Tp is the power supply.
        let intel = SMC.sensors(in: ["Tp0C", "TC0P", "TG0D"], appleSilicon: false)
        XCTAssertEqual(intel.cpu, ["TC0P"])
        XCTAssertEqual(intel.gpu, ["TG0D"])
    }

    func testAWeakChargerStillDrainsTheBattery() {
        let values: [String: Any] = ["CurrentCapacity": 60, "MaxCapacity": 100, "ExternalConnected": true, "IsCharging": false, "Voltage": 12000]
        XCTAssertEqual(BatteryReading(registry: values.merging(["Amperage": -1000]) { $1 })?.state, .pluggedInDraining)
        XCTAssertEqual(BatteryReading(registry: values.merging(["Amperage": -5]) { $1 })?.state, .pluggedIn)
    }

    func testHistoryKeepsTheLastReadings() {
        var history = History()
        for value in 0..<100 { history.add(Double(value)) }
        XCTAssertEqual(history.values.count, History.length)
        XCTAssertEqual(history.values.last, 99)
    }

    func testBatteryOnBattery() throws {
        let battery = try XCTUnwrap(BatteryReading(registry: [
            "CurrentCapacity": 80, "MaxCapacity": 100, "DesignCapacity": 4629, "NominalChargeCapacity": 4434, "CycleCount": 118,
            "VirtualTemperature": 3119, "Voltage": 13000, "Amperage": NSNumber(value: UInt64(bitPattern: -800)), "TimeRemaining": 344,
            "IsCharging": false, "ExternalConnected": false,
        ]))
        XCTAssertEqual(battery.charge, 0.8)
        XCTAssertEqual(try XCTUnwrap(battery.health), 0.958, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(battery.celsius), 31.19, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(battery.watts), 10.4, accuracy: 0.001)
        XCTAssertEqual(battery.minutesLeft, 344)
        XCTAssertEqual(battery.state, .discharging)
    }

    func testBatteryWithoutAnEstimateOrPluggedIn() throws {
        var values: [String: Any] = ["CurrentCapacity": 100, "MaxCapacity": 100, "TimeRemaining": 65535, "ExternalConnected": true]
        XCTAssertNil(try XCTUnwrap(BatteryReading(registry: values)).minutesLeft)
        XCTAssertEqual(BatteryReading(registry: values)?.state, .pluggedIn)
        XCTAssertNil(BatteryReading(registry: values)?.health)
        values["IsCharging"] = true
        XCTAssertEqual(BatteryReading(registry: values)?.state, .charging)
        XCTAssertNil(BatteryReading(registry: [:]))
    }

    func testReadsTheSecondBlockOfNettop() {
        let output = """
        ,bytes_in,bytes_out,
        apsd.390,34950,64400,
        ,bytes_in,bytes_out,
        Google Chrome H.812,1000,200,
        com.apple.WebKi.99,0,30,
        a,b.7,5,6,
        idle.55,0,0,
        """
        XCTAssertEqual(Nettop.parse(output), [
            Nettop.Row(name: "Google Chrome H", pid: 812, traffic: Traffic(down: 1000, up: 200)),
            Nettop.Row(name: "com.apple.WebKi", pid: 99, traffic: Traffic(down: 0, up: 30)),
            Nettop.Row(name: "a,b", pid: 7, traffic: Traffic(down: 5, up: 6)),
        ])
        XCTAssertEqual(Nettop.parse(",bytes_in,bytes_out,\napsd.390,34950,64400,\n"), [])
    }

    func testHelpersBelongToTheirApp() {
        let helper = "/Applications/Google Chrome.app/Contents/Frameworks/F.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"
        XCTAssertEqual(AppUse.owner(of: helper), "/Applications/Google Chrome.app")
        XCTAssertEqual(AppUse.owner(of: "/usr/bin/yes"), "/usr/bin/yes")
        XCTAssertEqual(AppUse.name(of: "/Applications/Google Chrome.app"), "Google Chrome")
        // Some command line tools are installed as a file named after the version.
        XCTAssertEqual(AppUse.name(of: "/Users/me/.local/share/claude/versions/2.1.358"), "claude")
    }

    func testRanksAppsBySum() {
        let top = AppUse.top([("/A.app", 1), ("/B.app", 5), ("/A.app", 6), ("/C", 0)], limit: 5)
        XCTAssertEqual(top.map(\.id), ["/A.app", "/B.app"])
        XCTAssertEqual(top.first?.value, 7)
        XCTAssertEqual(AppUse.top((1...9).map { ("/\($0)", Double($0)) }, limit: 5).count, 5)
    }

    func testAProcessCountsOnlyWhatItUsedBetweenReadings() {
        // pid 1 worked, pid 2 is new, and pid 3 now belongs to another process.
        let change = AppUse.change(from: [1: 100, 3: 500], to: [1: 160, 2: 900, 3: 20])
        XCTAssertEqual(change, [1: 60])
    }

    func testSpeedTestResult() throws {
        let result = try XCTUnwrap(SpeedResult(json: Data(#"{"dl_throughput": 95172000, "ul_throughput": 19626722.5, "base_rtt": 90.7}"#.utf8)))
        XCTAssertEqual(result, SpeedResult(down: 95_172_000, up: 19_626_722.5, latency: 90.7))
        XCTAssertNil(SpeedResult(json: Data(#"{"error_code": -1009}"#.utf8)))
        XCTAssertNil(SpeedResult(json: Data(#"{"dl_throughput": 0, "ul_throughput": 0}"#.utf8)))
        XCTAssertNil(SpeedResult(json: Data()))
    }

    func testDecodesSensorValues() {
        XCTAssertEqual(SMC.decode(type: "flt ", bytes: [0, 0, 0x2E, 0x42]), 43.5)
        XCTAssertEqual(SMC.decode(type: "sp78", bytes: [0x2B, 0x80]), 43.5)
        XCTAssertNil(SMC.decode(type: "ui8 ", bytes: [1]))
        // Sensors of a sleeping core read zero.
        XCTAssertEqual(SMC.average([40, 44, 0, -22]), 42)
        XCTAssertNil(SMC.average([0]))
    }

    func testRates() {
        let pt = Locale(identifier: "pt_BR")
        XCTAssertEqual(Rate.text(586, bits: false, locale: pt), "586 B/s")
        XCTAssertEqual(Rate.text(1100, bits: false, locale: pt), "1,1 kB/s")
        XCTAssertEqual(Rate.text(1_250_000, bits: true, locale: pt), "10 Mb/s")
        XCTAssertEqual(Rate.text(0, bits: true, locale: pt), "0 b/s")
        XCTAssertEqual(Rate.text(999_960, bits: false, locale: pt), "1 MB/s")
    }

    func testChartScaleIsARoundNumberAboveTheData() {
        XCTAssertEqual(Rate.scale(for: [1200, 4100], bits: false), 5000)
        XCTAssertEqual(Rate.scale(for: [], bits: false), 1000)
        // 1.2 Mb/s fits under 2 Mb/s, which is 250 kB/s.
        XCTAssertEqual(Rate.scale(for: [150_000], bits: true), 250_000)
        XCTAssertEqual(Rate.wattScale(for: [11]), 20)
    }
}

/// Reads this Mac, without needing any permission.
final class ProbeTests: XCTestCase {
    func testReadsThisMac() async throws {
        let probe = SystemProbe()
        _ = await probe.sample()
        try await Task.sleep(for: .milliseconds(300))
        let sample = await probe.sample()
        XCTAssertTrue((0...1).contains(try XCTUnwrap(sample.cpu)))
        let memory = try XCTUnwrap(sample.memory)
        XCTAssertGreaterThan(memory.used, 0)
        XCTAssertLessThan(memory.used, memory.total)
        XCTAssertGreaterThan(sample.uptime, 0)
        if let celsius = sample.cpuCelsius { XCTAssertTrue((10...120).contains(celsius)) }
    }

    /// macOS repeats some counters when asked again too soon, which would leave the processor out.
    func testReadsTheProcessorEveryTime() async throws {
        let probe = SystemProbe()
        _ = await probe.sample()
        for _ in 0..<15 {
            try await Task.sleep(for: .milliseconds(100))
            let sample = await probe.sample()
            XCTAssertNotNil(sample.cpu)
        }
    }

    /// `nettop` spins on a whole core when its input is closed.
    func testMeasuringTheNetworkIsCheap() async throws {
        func childrenCPU() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_CHILDREN, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        let before = childrenCPU()
        let apps = await AppProbe().network()
        XCTAssertNotNil(apps)
        XCTAssertLessThan(childrenCPU() - before, 0.5)
    }

    /// macOS cuts some of its network counters to 32 bits.
    func testNetworkCountersMatchNetstat() async throws {
        let output = await CommandLineTool.run("/usr/sbin/netstat", ["-ibn"], timeout: 5)
        let mine = SystemProbe.readTraffic()
        for line in String(decoding: try XCTUnwrap(output), as: UTF8.self).split(separator: "\n") {
            let fields = line.split(separator: " ")
            guard let name = fields.first, name.hasPrefix("en"), line.contains("<Link#"), fields.count == 11, let down = Double(fields[6]) else { continue }
            XCTAssertEqual(Double(try XCTUnwrap(mine[String(name)]).down), down, accuracy: 50_000_000, String(name))
        }
        XCTAssertFalse(mine.isEmpty)
    }

    func testAListStartsFreshAfterAPause() async throws {
        let probe = AppProbe(longestGap: .milliseconds(700))
        _ = await probe.top(.cpu)
        let tooSoon = await probe.top(.cpu)
        XCTAssertNil(tooSoon)
        try await Task.sleep(for: .milliseconds(900))
        let tooLate = await probe.top(.cpu)
        XCTAssertNil(tooLate)
        try await Task.sleep(for: .milliseconds(550))
        let current = await probe.top(.cpu)
        XCTAssertNotNil(current)
    }

    func testCancellingStopsTheTool() async throws {
        let start = ContinuousClock.now
        let task = Task { await CommandLineTool.run("/bin/sleep", ["8"], timeout: 20) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        let output = await task.value
        XCTAssertNil(output)
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(3))
    }

    func testFindsABusyProcess() async throws {
        let busy = Process()
        busy.executableURL = URL(fileURLWithPath: "/usr/bin/yes")
        busy.standardOutput = FileHandle.nullDevice
        try busy.run()
        defer { busy.terminate() }
        let probe = AppProbe()
        _ = await probe.top(.cpu)
        try await Task.sleep(for: .seconds(1))
        let top = await probe.top(.cpu)
        let use = try XCTUnwrap(top?.first { $0.id == "/usr/bin/yes" }?.value)
        // One busy core, as a share of the whole processor.
        let share = use * Double(ProcessInfo.processInfo.activeProcessorCount)
        XCTAssertTrue((0.3...1.2).contains(share), "\(share)")
    }
}

private actor FakeProbe: SystemReading {
    var count = 0
    func sample() async -> SystemSample {
        count += 1
        var sample = SystemSample()
        sample.cpu = 0.5
        return sample
    }
}

private actor FakeApps: AppReading {
    private var calls = 0
    func top(_ list: AppList) async -> [AppUse]? { [] }
    /// Answers once; later calls wait, like `nettop` does.
    func network() async -> [NetworkUse]? {
        calls += 1
        if calls > 1 { try? await Task.sleep(for: .seconds(5)) }
        return []
    }
}

@MainActor
final class MonitorTests: XCTestCase {
    func testComingBackToTheNetworkTabMeasuresAgain() async throws {
        let monitor = Monitor(probe: FakeProbe(), appProbe: FakeApps(), interval: .milliseconds(20))
        monitor.show(.network)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(monitor.networkApps, .apps([]))
        monitor.show(.system)
        monitor.show(.network)
        XCTAssertEqual(monitor.networkApps, .measuring)
        monitor.close()
    }

    private func make(_ probe: FakeProbe) -> Monitor { Monitor(probe: probe, interval: .milliseconds(20)) }

    func testMeasuresOnlyWhileThePanelIsOpen() async throws {
        let probe = FakeProbe()
        let monitor = make(probe)
        monitor.show(.awake)
        try await Task.sleep(for: .milliseconds(80))
        let before = await probe.count
        XCTAssertEqual(before, 0)
        monitor.show(.system)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertGreaterThan(monitor.cpu.values.count, 1)
        monitor.close()
        let atClose = await probe.count
        try await Task.sleep(for: .milliseconds(100))
        let after = await probe.count
        XCTAssertLessThanOrEqual(after, atClose + 1)
        XCTAssertTrue(monitor.cpu.values.isEmpty)
        XCTAssertNil(monitor.sample)
    }

    func testOpensOneListAtATimeAndClosesItWithItsTab() {
        let monitor = make(FakeProbe())
        monitor.show(.system)
        monitor.toggle(.cpu)
        monitor.toggle(.memory)
        XCTAssertEqual(monitor.list, .memory)
        monitor.toggle(.memory)
        XCTAssertNil(monitor.list)
        monitor.toggle(.cpu)
        monitor.show(.energy)
        XCTAssertNil(monitor.list)
        monitor.close()
    }
}
