import Charts
import CitrusKit
import SwiftUI

/// Every app's CPU and energy over the window's time range, in a table that
/// sorts and filters, with the selected app's chart and events in the inspector.
struct ActivityView: View {
    @EnvironmentObject private var processes: ProcessMonitorController
    @EnvironmentObject private var navigator: Navigator
    @AppStorage(PreferenceKey.timeRange) private var chosenRange = TimeRange.day
    @AppStorage("activityBatteryOnly") private var batteryOnly = false
    @AppStorage("activityInspector") private var showsInspector = true
    static let ranges: [TimeRange] = TimeRange.allCases
    @State private var totals: [ProcessTotal] = []
    @State private var events: [ProcessEvent] = []
    @State private var selected: String?
    @State private var points: [ProcessPoint] = []
    @State private var ignored: Set<String> = Set(UserDefaults.standard.processIgnoredApps)
    @State private var search = ""
    @State private var sortOrder = [KeyPathComparator(\ActivityRow.cores, order: .reverse)]
    @State private var loaded = false

    private var period: TimeRange { chosenRange.nearest(in: Self.ranges) }
    /// Minute readings cover a week; longer ranges read the hourly totals,
    /// which don't record whether the Mac was on battery.
    private var source: ProcessStore.Source { period.duration <= TimeRange.week.duration ? .readings : .hours }
    private var filtersBattery: Bool { batteryOnly && source == .readings }

    private var rows: [ActivityRow] {
        let alerts = Dictionary(grouping: events.filter { $0.kind != .spike }, by: \.app).mapValues(\.count)
        let all = totals.map { total in
            ActivityRow(id: total.app, name: AppIdentity.name(total.app), cores: total.cpuSeconds / period.duration,
                        joules: total.joules, alerts: alerts[total.app] ?? 0, alertsOff: ignored.contains(total.app))
        }
        let matching = search.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(search) }
        return matching.sorted(using: sortOrder)
    }

    var body: some View {
        Group {
            if totals.isEmpty && loaded && !filtersBattery {
                EmptyState(title: "No Readings Yet", systemImage: "cpu",
                           message: "Pulse reads every app's CPU and energy every 10 seconds and saves them "
                               + "each minute. Check back in a minute.")
            } else {
                table
            }
        }
        .navigationTitle("Activity")
        .navigationSubtitle(filtersBattery ? "On battery" : "")
        .searchable(text: $search, placement: .toolbar, prompt: "Search Apps")
        .toolbar {
            ToolbarItem(placement: .principal) { TimeRangeControl(supported: Self.ranges) }
            ToolbarItem {
                Toggle(isOn: Binding(get: { filtersBattery }, set: { batteryOnly = $0 })) {
                    Label("On Battery Only", systemImage: "battery.50percent")
                }
                    .disabled(source == .hours)
                    .help(source == .hours ? "Readings on battery are kept for 7 days"
                                           : "Count only what apps used while on battery")
            }
            ToolbarItem {
                Button { showsInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.right") }
                    .help("Show or hide the app's details (⌥⌘I)")
            }
        }
        .inspector(isPresented: $showsInspector) {
            ActivityInspector(app: selected, points: points, events: selected.map { app in events.filter { $0.app == app } } ?? events,
                              period: period, ignored: ignored.contains(selected ?? ""), toggleIgnored: toggleIgnored)
                .inspectorColumnWidth(min: 240, ideal: 280, max: 400)
        }
        .onAppear(perform: takeFocusedApp)
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            let saved = Set(UserDefaults.standard.processIgnoredApps)
            if saved != ignored { ignored = saved }
        }
        .onChange(of: navigator.focusedApp) { _, _ in takeFocusedApp() }
        .task(id: TaskKey(period: period, selected: selected, batteryOnly: filtersBattery,
                          revision: processes.revision / 3)) { await reload() }
    }

    private struct TaskKey: Equatable {
        var period: TimeRange
        var selected: String?
        var batteryOnly: Bool
        /// Reloading every 30 seconds rather than every reading is plenty.
        var revision: Int
    }

    private var table: some View {
        Table(rows, selection: $selected, sortOrder: $sortOrder) {
            TableColumn("App", value: \.name) { row in
                HStack(spacing: 8) {
                    Image(nsImage: AppIdentity.icon(row.id)).resizable().frame(width: 16, height: 16)
                    Text(row.name).lineLimit(1)
                }
            }
            .width(min: 120, ideal: 200, max: 280)
            TableColumn("CPU", value: \.cores) { row in
                Text(String(format: "%.2f cores", row.cores)).monospacedDigit()
            }
            .width(84)
            TableColumn("Energy", value: \.joules) { row in
                Text(Format.energy(joules: row.joules)).monospacedDigit()
            }
            .width(84)
            TableColumn("Alerts", value: \.alerts) { row in
                if row.alertsOff {
                    Text("Off").foregroundStyle(.secondary)
                } else if row.alerts > 0 {
                    Label("\(row.alerts)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .monospacedDigit()
                }
            }
            .width(56)
        }
        .contextMenu(forSelectionType: String.self) { apps in
            if let app = apps.first {
                Button(ignored.contains(app) ? "Turn Alerts On for This App" : "Turn Alerts Off for This App") {
                    toggleIgnored(app)
                }
            }
        }
        .overlay {
            if rows.isEmpty && loaded {
                EmptyState(title: search.isEmpty ? "Nothing on Battery" : "No Results", systemImage: "magnifyingglass",
                           message: search.isEmpty ? "No app used energy on battery in this time range." : "")
            }
        }
    }

    private func takeFocusedApp() {
        guard let app = navigator.focusedApp else { return }
        selected = app
        search = ""
        showsInspector = true
        navigator.focusedApp = nil
    }

    private func reload() async {
        guard let store = processes.store else { return }
        let since = Date().addingTimeInterval(-period.duration)
        let app = selected
        let source = source
        let bucket = max(period.bucket, source == .hours ? 3600 : 60)
        let batteryOnly = filtersBattery
        let (totals, events, points) = await Task.detached(priority: .userInitiated) {
            let totals = (try? store.totals(since: since, from: source, onBatteryOnly: batteryOnly)) ?? []
            let events = (try? store.events(since: since)) ?? []
            let points = app.flatMap {
                try? store.series(app: $0, since: since, bucket: bucket, from: source, onBatteryOnly: batteryOnly)
            } ?? []
            return (totals, events, points)
        }.value
        // A newer reload (another range or app) may have started meanwhile.
        guard !Task.isCancelled else { return }
        withAnimation(.snappy) {
            self.totals = totals
            self.events = events
            self.points = points
        }
        loaded = true
    }

    /// From the saved list, not this view's copy: Settings may have changed it.
    private func toggleIgnored(_ app: String) {
        var saved = Set(UserDefaults.standard.processIgnoredApps)
        if saved.contains(app) { saved.remove(app) } else { saved.insert(app) }
        UserDefaults.standard.processIgnoredApps = saved.sorted()
        ignored = saved
    }

}

/// A row of the Activity table.
struct ActivityRow: Identifiable {
    let id: String
    let name: String
    let cores: Double
    let joules: Double
    let alerts: Int
    let alertsOff: Bool
}

/// Wording, symbols and colours for the monitor's events.
enum EventText {
    static func describe(_ event: ProcessEvent) -> String {
        switch event.kind {
        case .sustainedCPU: String(format: "%.1f cores sustained", event.value)
        case .batteryEnergy: String(format: "%.1f W on battery", event.value)
        case .sleepBlock: "kept the Mac awake for \(Int(event.value)) min" + (event.detail.map { " (\($0))" } ?? "")
        case .spike: String(format: "spike of %.1f cores", event.value)
        case .systemReport: String(format: "macOS CPU report, %.0f%% average", event.value * 100)
        }
    }

    static func symbol(_ kind: ProcessEvent.Kind) -> String { Attention.symbol(kind) }

    static func colour(_ kind: ProcessEvent.Kind) -> Color {
        switch kind {
        case .sustainedCPU, .batteryEnergy: .orange
        case .sleepBlock: .purple
        case .spike: .secondary
        case .systemReport: .red
        }
    }
}

/// The selected app's CPU over time, its events and its alert switch; with no
/// app selected, every event in the range.
struct ActivityInspector: View {
    let app: String?
    let points: [ProcessPoint]
    let events: [ProcessEvent]
    let period: TimeRange
    let ignored: Bool
    let toggleIgnored: (String) -> Void

    var body: some View {
        Form {
            if let app {
                Section {
                    HStack(spacing: 10) {
                        Image(nsImage: AppIdentity.icon(app)).resizable().frame(width: 32, height: 32)
                        Text(AppIdentity.name(app)).font(.headline)
                    }
                    Toggle("Alerts for this app", isOn: Binding(get: { !ignored }, set: { _ in toggleIgnored(app) }))
                }
                Section("CPU") {
                    Chart(points, id: \.start) { point in
                        AreaMark(x: .value("Time", point.start), y: .value("Cores", point.cores))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(Color.accentColor.opacity(0.2).gradient)
                        LineMark(x: .value("Time", point.start), y: .value("Cores", point.cores))
                            .interpolationMethod(.stepEnd)
                    }
                    .chartXScale(domain: Date().addingTimeInterval(-period.duration)...Date())
                    .chartYAxisLabel("cores")
                    .frame(height: 140)
                }
            }
            Section(app == nil ? "All Events" : "Events") {
                if events.isEmpty {
                    Text("Nothing in this time range.").foregroundStyle(.secondary)
                } else {
                    ForEach(events.prefix(100)) { event in
                        Label {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(app == nil ? "\(AppIdentity.name(event.app)): \(EventText.describe(event))"
                                                : EventText.describe(event))
                                    .lineLimit(2)
                                Text(event.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: EventText.symbol(event.kind)).foregroundStyle(EventText.colour(event.kind))
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
