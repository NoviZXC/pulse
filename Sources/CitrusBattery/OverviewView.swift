import Charts
import CitrusKit
import SwiftUI

/// The Mac at a glance: four tiles that open their pages, what needs a look,
/// and the busiest apps of the last hour. Fits the default window unscrolled.
struct OverviewView: View {
    @EnvironmentObject private var monitor: BatteryMonitor
    @EnvironmentObject private var history: HistoryController
    @EnvironmentObject private var processes: ProcessMonitorController
    @EnvironmentObject private var navigator: Navigator
    @StateObject private var sleepBlockers = SleepBlockerMonitor()
    @AppStorage(PreferenceKey.capacityStyle) private var capacityStyle = CapacityStyle.defaultStyle
    @AppStorage(PreferenceKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius
    @State private var events: [ProcessEvent] = []
    @State private var topApps: [ProcessTotal] = []
    @State private var thermal: [ThermalPoint] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                MacHeader()
                tiles
                attention
                apps
            }
            .padding(20)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Overview")
        .navigationSubtitle(monitor.battery.map(MacBatteryText.status) ?? "")
        .onAppear { sleepBlockers.start() }
        .onDisappear { sleepBlockers.stop() }
        .task(id: processes.revision / 6) { await load() }
    }

    // MARK: Tiles

    private var tiles: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                if let battery = monitor.battery {
                    chargeTile(battery)
                    healthTile(battery)
                }
                powerTile
                thermalTile
            }
            .frame(minWidth: 720)
            // Two a row in narrow windows.
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                if let battery = monitor.battery {
                    GridRow {
                        chargeTile(battery)
                        healthTile(battery)
                    }
                }
                GridRow {
                    powerTile
                    thermalTile
                }
            }
        }
    }

    private func chargeTile(_ battery: MacBatterySnapshot) -> some View {
        OverviewTile(title: "Charge", destination: .battery) {
            RingGauge(fraction: battery.chargeFraction(style: capacityStyle), tint: .green)
        } detail: { MacBatteryText.timeOrStatus(monitor.batteryTime, battery: battery) }
    }

    private func healthTile(_ battery: MacBatterySnapshot) -> some View {
        OverviewTile(title: "Health", destination: .battery) {
            RingGauge(fraction: battery.healthFraction, tint: Level.health(battery.healthFraction).colour)
        } detail: { battery.cycleCount.map { "\($0) cycles" } ?? "Maximum capacity" }
    }

    private var powerTile: some View {
        OverviewTile(title: "Power", destination: .energy) {
            Sparkline(values: powerValues, tint: .accentColor, value: Format.watts(monitor.displayedSystemWatts) ?? "—")
        } detail: { "System, last hour" }
    }

    private var thermalTile: some View {
        OverviewTile(title: "Thermal", destination: .energy) {
            Sparkline(values: thermal.compactMap(\.cpuCelsius), tint: .orange,
                      value: (monitor.thermal.cpuCelsius ?? monitor.power.cpuTemperatureCelsius)
                          .map(temperatureUnit.format(celsius:)) ?? "—")
        } detail: { monitor.thermal.fan.map { "Fan \(Format.rpm($0.rpm)) rpm" } ?? "CPU, last hour" }
    }

    private var powerValues: [Double] {
        let since = Date().addingTimeInterval(-3600)
        return history.powerMinutes.filter { $0.start >= since }.map(\.averageWatts)
    }

    // MARK: Needs attention

    private var attentionItems: [AttentionItem] {
        MacAttention.items(monitor: monitor, sleeps: history.sleepSessions, blockers: sleepBlockers.blockers,
                           events: events)
    }

    private var attention: some View {
        let items = attentionItems
        return VStack(alignment: .leading, spacing: 6) {
            Text("Needs Attention").font(.headline)
            GroupBox {
                if items.isEmpty {
                    Label("Everything looks good", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                } else {
                    VStack(spacing: 0) {
                        ForEach(items) { item in
                            AttentionRow(item: item) { open(item.destination) }
                            if item.id != items.last?.id { Divider().padding(.leading, 30) }
                        }
                    }
                }
            }
        }
        .animation(.snappy, value: items.map(\.id))
    }

    // MARK: Top apps

    private var apps: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Busiest Apps").font(.headline)
                Text("last hour").foregroundStyle(.secondary)
                Spacer()
                Button("Show All") { navigator.selection = .activity }
                    .buttonStyle(.link)
            }
            GroupBox {
                if topApps.isEmpty {
                    Text("Collecting readings…")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                } else {
                    VStack(spacing: 0) {
                        ForEach(topApps.prefix(3), id: \.app) { total in
                            Button { open(.activity(app: total.app)) } label: {
                                HStack(spacing: 10) {
                                    Image(nsImage: AppIdentity.icon(total.app)).resizable().frame(width: 20, height: 20)
                                    Text(AppIdentity.name(total.app))
                                    Spacer()
                                    Text(String(format: "%.2f cores", total.cpuSeconds / 3600))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 6)
                                .padding(.horizontal, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if total.app != topApps.prefix(3).last?.app { Divider().padding(.leading, 36) }
                        }
                    }
                }
            }
        }
    }

    private func open(_ destination: AttentionItem.Destination) {
        if case let .activity(app) = destination { navigator.focusedApp = app }
        navigator.selection = MacAttention.sidebarItem(destination)
    }

    private func load() async {
        guard let store = processes.store else { return }
        let now = Date()
        let (events, apps, thermal) = await Task.detached(priority: .utility) {
            ((try? store.events(since: now.addingTimeInterval(-Attention.eventWindow))) ?? [],
             (try? store.totals(since: now.addingTimeInterval(-3600))) ?? [],
             (try? store.thermalSeries(since: now.addingTimeInterval(-3600), bucket: 60)) ?? [])
        }.value
        guard !Task.isCancelled else { return }
        withAnimation(.snappy) {
            self.events = events
            self.topApps = apps
            self.thermal = thermal
        }
    }
}

/// The Mac's Needs Attention list, for Overview and the menu bar panel.
@MainActor
enum MacAttention {
    static func items(monitor: BatteryMonitor, sleeps: [SleepSession], blockers: [SleepBlocker],
                      events: [ProcessEvent], limit: Int = 5) -> [AttentionItem] {
        let battery = monitor.battery
        var advice: [BatteryAdvice] = []
        if let battery {
            if let limit = monitor.chargeLimit?.advice(cyclesSinceCalibration: battery.cyclesSinceCalibration) {
                advice.append(limit)
            }
            if let cells = CellBalance.advice(battery.cellVoltagesMillivolts) { advice.append(cells) }
            if battery.isExternalPowerConnected {
                advice += ChargerCheck.advice(battery: battery,
                                              inputWatts: MacBatteryText.chargerInputWatts(battery, monitor: monitor),
                                              systemWatts: monitor.displayedSystemWatts)
            }
        }
        return Attention.items(failures: battery?.failures.messages ?? [], advice: advice,
                               sleepAdvice: SleepDrain.advice(sleeps),
                               blockers: blockers.map { ($0, SleepBlockerText.detail($0)) },
                               events: events, ignoredApps: Set(UserDefaults.standard.processIgnoredApps),
                               name: AppIdentity.name, now: Date(), limit: limit)
    }

    static func sidebarItem(_ destination: AttentionItem.Destination) -> SidebarItem {
        switch destination {
        case .battery: .battery
        case .energy: .energy
        case .sleep: .sleep
        case .activity: .activity
        }
    }
}

/// A tile that opens a page: a title, a picture and a line under it.
private struct OverviewTile<Picture: View>: View {
    let title: String
    let destination: SidebarItem
    @ViewBuilder var picture: Picture
    var detail: () -> String
    @EnvironmentObject private var navigator: Navigator

    var body: some View {
        Button { navigator.selection = destination } label: {
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    picture.frame(maxWidth: .infinity, minHeight: 64)
                    Text(detail()).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(destination == .battery ? "Battery" : "Energy")")
    }
}

/// A percentage in a ring, as in the system's battery widgets.
struct RingGauge: View {
    let fraction: Double?
    let tint: Color

    var body: some View {
        Gauge(value: min(max(fraction ?? 0, 0), 1)) {
            EmptyView()
        } currentValueLabel: {
            Text(fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                .contentTransition(.numericText())
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(tint)
        .scaleEffect(1.15)
        .animation(.snappy, value: fraction)
    }
}

/// The current value over a small line of the last hour.
private struct Sparkline: View {
    let values: [Double]
    let tint: Color
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
            Chart(Array(values.enumerated()), id: \.offset) { entry in
                LineMark(x: .value("Minute", entry.offset), y: .value("Value", entry.element))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(tint)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 26)
            .opacity(values.count > 1 ? 1 : 0)
        }
    }
}

/// One item of the Needs Attention list; clicking it opens its page.
struct AttentionRow: View {
    let item: AttentionItem
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: item.symbol)
                    .foregroundStyle(colour)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).lineLimit(2)
                    if let detail = item.detail {
                        Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if let date = item.date {
                    Text(date, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var colour: Color {
        switch item.severity {
        case .critical: .red
        case .warning: .orange
        case .info: .secondary
        }
    }
}
