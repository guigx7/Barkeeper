import Foundation

/// What the monitoring tabs show. Measures only while the panel is open on one of them.
@MainActor
final class Monitor: ObservableObject {
    enum SpeedTest: Equatable { case idle, running, done(SpeedResult), failed }
    enum NetworkApps: Equatable { case measuring, unavailable, apps([NetworkUse]) }

    @Published private(set) var sample: SystemSample?
    @Published private(set) var cpu = History()
    @Published private(set) var gpu = History()
    @Published private(set) var memory = History()
    @Published private(set) var down = History()
    @Published private(set) var up = History()
    @Published private(set) var watts = History()
    /// The open list of apps, if any, and its content: nil while the first measure runs.
    @Published private(set) var list: AppList?
    @Published private(set) var apps: [AppUse]?
    @Published private(set) var networkApps = NetworkApps.measuring
    /// Stays until the next test, so the result is there when the panel opens again.
    @Published private(set) var speedTest = SpeedTest.idle

    let interval: Duration
    private let probe: any SystemReading
    private let appProbe: any AppReading
    private var measuring: Task<Void, Never>?
    private var listing: Task<Void, Never>?
    private var networking: Task<Void, Never>?
    private var testing: Task<Void, Never>?

    init(probe: any SystemReading = SystemProbe(), appProbe: any AppReading = AppProbe(), interval: Duration = .seconds(2)) {
        self.probe = probe
        self.appProbe = appProbe
        self.interval = interval
    }

    func show(_ tab: IconPanelTab) {
        closeList()
        networking?.cancel()
        networking = nil
        networkApps = .measuring
        guard tab.isMonitoring else { return }
        if measuring == nil { measure() }
        if tab == .network { measureNetworkApps() }
    }

    /// The panel closed: stop everything and start fresh next time.
    func close() {
        closeList()
        measuring?.cancel()
        measuring = nil
        networking?.cancel()
        networking = nil
        networkApps = .measuring
        sample = nil
        (cpu, gpu, memory, down, up, watts) = (History(), History(), History(), History(), History(), History())
    }

    func toggle(_ list: AppList) {
        let opening = self.list != list
        closeList()
        guard opening else { return }
        self.list = list
        listing = Task { [weak self, appProbe] in
            while !Task.isCancelled {
                let apps = await appProbe.top(list)
                guard !Task.isCancelled, let self else { return }
                if let apps { self.apps = apps }
                try? await Task.sleep(for: apps == nil ? .seconds(1) : self.interval)
            }
        }
    }

    func testSpeed() {
        guard speedTest != .running else { return }
        speedTest = .running
        testing = Task {
            let output = await CommandLineTool.run("/usr/bin/networkQuality", ["-c"], timeout: 60)
            speedTest = output.flatMap(SpeedResult.init(json:)).map(SpeedTest.done) ?? .failed
        }
    }

    /// Barkeeper is quitting: a speed test would go on by itself, using data.
    func stopSpeedTest() { testing?.cancel() }

    private func closeList() {
        listing?.cancel()
        listing = nil
        list = nil
        apps = nil
    }

    private func measure() {
        measuring = Task { [weak self, probe, interval] in
            // Speeds and processor use compare two readings: the first one only starts the count.
            _ = await probe.sample()
            try? await Task.sleep(for: min(interval, .milliseconds(500)))
            while !Task.isCancelled {
                let sample = await probe.sample()
                guard !Task.isCancelled, let self else { return }
                self.add(sample)
                try? await Task.sleep(for: interval)
            }
        }
    }

    private func measureNetworkApps() {
        networking = Task { [weak self, appProbe] in
            while !Task.isCancelled {
                let apps = await appProbe.network()
                guard !Task.isCancelled, let self else { return }
                self.networkApps = apps.map(NetworkApps.apps) ?? .unavailable
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func add(_ sample: SystemSample) {
        self.sample = sample
        if let value = sample.cpu { cpu.add(value) }
        if let value = sample.gpu { gpu.add(value) }
        if let value = sample.memory { memory.add(Double(value.used) / Double(value.total)) }
        if let value = sample.network {
            down.add(value.down)
            up.add(value.up)
        }
        if let value = sample.systemWatts { watts.add(value) }
    }
}
