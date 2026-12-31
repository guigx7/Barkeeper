import SwiftUI

/// Processor, graphics, memory, uptime and connected devices.
struct SystemTab: View {
    @ObservedObject var monitor: Monitor
    @State private var showsDevices = false

    var body: some View {
        SettingsCard {
            if let sample = monitor.sample {
                temperatures(sample)
                if let cpu = sample.cpu { use("CPU", cpu, monitor.cpu, .cpu) }
                if let gpu = sample.gpu { use("GPU", gpu, monitor.gpu, .gpu) }
                if let memory = sample.memory {
                    self.memory(memory)
                }
                MonitorRow(label: "Time since startup", symbol: "clock", value: MonitorFormat.time(minutes: Int(sample.uptime / 60)))
                devices(sample.devices)
            } else {
                MonitorNote(text: "Measuring…")
            }
        }
    }

    @ViewBuilder private func temperatures(_ sample: SystemSample) -> some View {
        if sample.cpuCelsius != nil || sample.gpuCelsius != nil {
            HStack(spacing: 8) {
                if let celsius = sample.cpuCelsius { temperature("CPU", "cpu", celsius) }
                if let celsius = sample.gpuCelsius { temperature("GPU", "memorychip", celsius) }
            }
            .padding(.horizontal, Metrics.inset)
            .padding(.top, 10)
            .padding(.bottom, 6)
        }
    }

    private func temperature(_ label: String, _ symbol: String, _ celsius: Double) -> some View {
        VStack(spacing: 2) {
            Label(L(label), systemImage: symbol).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(MonitorFormat.temperature(celsius)).font(.system(size: 17, weight: .semibold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(Color.tileBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func use(_ label: String, _ share: Double, _ history: History, _ list: AppList) -> some View {
        AppListHeader(label: label, list: list, monitor: monitor) {
            Meter(share: share).padding(.leading, 12)
            Text(MonitorFormat.percent(share)).font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 40, alignment: .trailing)
        }
        if monitor.list == list { AppUseList(apps: monitor.apps, format: share1) }
        chart(history)
    }

    @ViewBuilder private func memory(_ memory: MemoryReading) -> some View {
        AppListHeader(label: "Memory", list: .memory, monitor: monitor) {
            PressureBadge(pressure: memory.pressure)
            Spacer(minLength: 4)
            Text("\(MonitorFormat.memory(memory.used)) / \(MonitorFormat.memory(memory.total))")
                .font(.system(size: 12, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
        if monitor.list == .memory {
            AppUseList(apps: monitor.apps) { MonitorFormat.memory(UInt64($0)) }
        }
        MonitorRow(label: "Compressed", value: MonitorFormat.memory(memory.compressed))
        MonitorRow(label: "Cached files", value: MonitorFormat.memory(memory.cached))
        MonitorRow(label: "Swap used", value: MonitorFormat.memory(memory.swap))
        chart(monitor.memory)
    }

    @ViewBuilder private func devices(_ names: [String]) -> some View {
        if names.isEmpty {
            MonitorRow(label: "Connected USB devices", symbol: "cable.connector", value: "0")
        } else {
            Button { showsDevices.toggle() } label: {
                HStack(spacing: 0) {
                    MonitorRow(label: "Connected USB devices", symbol: "cable.connector", value: "\(names.count)")
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showsDevices ? 90 : 0)).padding(.trailing, Metrics.inset)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(L(showsDevices ? "Expanded" : "Collapsed"))
            if showsDevices {
                ForEach(names.indices, id: \.self) { index in
                    Text(names[index]).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                        .padding(.leading, Metrics.inset + 28).padding(.vertical, 2)
                }
            }
        }
    }

    private func chart(_ history: History) -> some View {
        Sparkline(lines: [.init(values: history.values)], top: 1, interval: monitor.interval, format: MonitorFormat.percent)
            .padding(.horizontal, Metrics.inset).padding(.bottom, 8)
    }

    private func share1(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(share < 0.1 ? 1 : 0))) }
}

private struct PressureBadge: View {
    let pressure: MemoryReading.Pressure

    var body: some View {
        let (title, symbol, color): (String, String, Color) = switch pressure {
        case .normal: ("Normal", "checkmark.circle.fill", .green)
        case .high: ("High pressure", "exclamationmark.triangle.fill", .yellow)
        case .critical: ("Critical", "exclamationmark.octagon.fill", .red)
        }
        HStack(spacing: 3) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(L(title))
        }
        .font(.system(size: 10.5, weight: .medium))
        .fixedSize()
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(color.opacity(0.15), in: Capsule())
    }
}

/// Speeds, the apps behind them, and a speed test.
struct NetworkTab: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var prefs: Preferences

    var body: some View {
        SettingsCard {
            if let sample = monitor.sample {
                speeds(sample.network ?? TrafficRate(down: 0, up: 0))
                Sparkline(lines: [.init(values: monitor.down.values), .init(values: monitor.up.values, color: .chartOrange)],
                          top: Rate.scale(for: monitor.down.values + monitor.up.values, bits: prefs.networkInBits),
                          interval: monitor.interval, format: rate)
                    .padding(.horizontal, Metrics.inset).padding(.bottom, 8)
                Text(L("Apps using the network")).font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(.horizontal, Metrics.inset).padding(.vertical, 3)
                apps
                MonitorDivider()
                MonitorRow(label: "Since Barkeeper opened", value: "↓ \(MonitorFormat.file(sample.session.down))  ↑ \(MonitorFormat.file(sample.session.up))")
                MonitorRow(label: "Local IPv4", value: sample.address ?? L("Not connected"))
                    .textSelection(.enabled)
                MonitorDivider()
                speedTest
            } else {
                MonitorNote(text: "Measuring…")
            }
        }
    }

    private func rate(_ bytes: Double) -> String { Rate.text(bytes, bits: prefs.networkInBits) }

    private func speeds(_ now: TrafficRate) -> some View {
        HStack(spacing: 10) {
            speed("Download", "arrow.down", .chartBlue, now.down)
            speed("Upload", "arrow.up", .chartOrange, now.up)
            Button { prefs.networkInBits.toggle() } label: {
                Text(prefs.networkInBits ? "b/s" : "B/s").font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Color.tileBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Switch between bytes and bits"))
            .accessibilityLabel(L("Switch between bytes and bits"))
        }
        .padding(.horizontal, Metrics.inset)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func speed(_ label: String, _ symbol: String, _ color: Color, _ bytes: Double) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(rate(bytes)).font(.system(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                Text(L(label)).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var apps: some View {
        switch monitor.networkApps {
        case .measuring: MonitorNote(text: "Measuring…")
        case .unavailable: MonitorNote(text: "macOS couldn't measure the apps.")
        case .apps(let apps) where apps.isEmpty: MonitorNote(text: "No app is using the network.")
        case .apps(let apps):
            ForEach(apps) { app in
                AppRow(id: app.id, name: app.name) { Text("↓ \(rate(app.rate.down))  ↑ \(rate(app.rate.up))") }
            }
        }
    }

    private var speedTest: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { monitor.testSpeed() } label: {
                Label(L(monitor.speedTest == .running ? "Testing…" : "Test speed"), systemImage: "gauge.with.dots.needle.50percent")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.tileBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(monitor.speedTest == .running)
            switch monitor.speedTest {
            case .idle: caption(L("Uses macOS's own test, with Apple's servers."))
            case .running: caption(L("Takes about 20 seconds and uses data."))
            case .failed: caption(L("The test didn't finish. Check your connection and try again."))
            case .done(let result):
                // Internet plans are sold in bits, so the result always is too.
                Text("↓ \(Rate.text(result.down / 8, bits: true))  ↑ \(Rate.text(result.up / 8, bits: true))")
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                if let latency = result.latency { caption(L("%lld ms latency", Int(latency.rounded()))) }
            }
        }
        .padding(.horizontal, Metrics.inset)
        .padding(.vertical, 6)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Battery and power.
struct EnergyTab: View {
    @ObservedObject var monitor: Monitor

    var body: some View {
        SettingsCard {
            if let sample = monitor.sample {
                if let battery = sample.battery { charge(battery) }
                #if arch(arm64) // Intel processors don't tell.
                AppListHeader(label: "Processor energy by app", list: .energy, monitor: monitor) { Spacer() }
                if monitor.list == .energy { AppUseList(apps: monitor.apps, format: MonitorFormat.watts) }
                #endif
                if let watts = sample.systemWatts {
                    MonitorDivider()
                    MonitorRow(label: "Whole Mac", symbol: "bolt", value: MonitorFormat.watts(watts))
                    Sparkline(lines: [.init(values: monitor.watts.values)], top: Rate.wattScale(for: monitor.watts.values),
                              interval: monitor.interval, format: MonitorFormat.watts)
                        .padding(.horizontal, Metrics.inset).padding(.bottom, 8)
                }
                if let battery = sample.battery {
                    details(battery)
                }
            } else {
                MonitorNote(text: "Measuring…")
            }
        }
    }

    private func charge(_ battery: BatteryReading) -> some View {
        HStack(spacing: 10) {
            Image(systemName: battery.state == .discharging ? "battery.100percent" : "battery.100percent.bolt")
                .font(.system(size: 13)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(L("Battery")).font(.system(size: 12))
            Meter(share: battery.charge)
            Text(MonitorFormat.percent(battery.charge)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
        }
        .padding(.horizontal, Metrics.inset)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func details(_ battery: BatteryReading) -> some View {
        if let watts = battery.watts {
            MonitorRow(label: "Battery power", detail: L(state(battery.state)), symbol: "battery.50percent", value: MonitorFormat.watts(watts))
        }
        if battery.state != .pluggedIn, let minutes = battery.minutesLeft {
            MonitorRow(label: battery.state == .charging ? "Time until full" : "Time left", detail: L("Estimated by macOS"),
                       symbol: "clock", value: MonitorFormat.time(minutes: minutes))
        }
        if let celsius = battery.celsius {
            MonitorRow(label: "Battery temperature", symbol: "thermometer.medium", value: MonitorFormat.temperature(celsius))
        }
        if let health = battery.health {
            MonitorRow(label: "Battery health", detail: battery.cycles.map { L("%lld cycles", $0) }, symbol: "heart", value: MonitorFormat.percent(health))
        }
    }

    private func state(_ state: BatteryReading.State) -> String {
        switch state {
        case .discharging: "On battery"
        case .charging: "Charging"
        case .pluggedIn: "Plugged in"
        case .pluggedInDraining: "Plugged in, but using the battery"
        }
    }
}
