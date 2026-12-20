import Charts
import CitrusKit
import SwiftUI

/// The periods the Processes page covers. Minute readings are kept for 7 days,
/// so every period is drawn from them.
enum ProcessPeriod: String, CaseIterable, Identifiable {
    case hour, day, week

    var id: String { rawValue }
    var label: String {
        switch self {
        case .hour: "1 hour"
        case .day: "24 hours"
        case .week: "7 days"
        }
    }

    var duration: TimeInterval {
        switch self {
        case .hour: 3600
        case .day: 86_400
        case .week: 7 * 86_400
        }
    }

    /// Chart buckets: 1 min, 10 min and 1 hour, so each chart has under 200 points.
    var bucket: TimeInterval {
        switch self {
        case .hour: 60
        case .day: 600
        case .week: 3600
        }
    }
}

/// Which apps used the most CPU and energy, a chart of the selected one, and
/// the events the rules recorded.
struct ProcessesView: View {
    @EnvironmentObject private var processes: ProcessMonitorController
    @AppStorage(PreferenceKey.processPeriod) private var period = ProcessPeriod.hour
    @State private var totals: [ProcessTotal] = []
    @State private var events: [ProcessEvent] = []
    @State private var selected: String?
    @State private var points: [ProcessPoint] = []
    @State private var ignored: Set<String> = Set(UserDefaults.standard.processIgnoredApps)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(16)
            Divider()
            if totals.isEmpty {
                VStack(spacing: 6) {
                    Text("No readings yet").font(.title3)
                    Text("Pulse reads every app's CPU and energy every 10 seconds and saves them each minute. Check back in a minute.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    ranking.frame(minWidth: 300, idealWidth: 360)
                    VStack(alignment: .leading, spacing: 12) {
                        chart.frame(height: 200)
                        Divider()
                        eventList
                    }
                    .padding(16)
                    .frame(minWidth: 320)
                }
            }
        }
        .navigationTitle("Processes")
        .task(id: TaskKey(period: period, selected: selected, revision: processes.revision / 3)) { await reload() }
    }

    private struct TaskKey: Equatable {
        var period: ProcessPeriod
        var selected: String?
        /// Reloading every 30 seconds rather than every reading is plenty.
        var revision: Int
    }

    private var header: some View {
        HStack {
            Picker("Period", selection: $period) {
                ForEach(ProcessPeriod.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Spacer()
            Text("Average cores: 1.0 = one core fully busy")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var ranking: some View {
        List(selection: $selected) {
            ForEach(totals.prefix(40), id: \.app) { total in
                HStack(spacing: 8) {
                    Image(nsImage: AppIdentity.icon(total.app)).resizable().frame(width: 18, height: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(AppIdentity.name(total.app)).lineLimit(1)
                        if ignored.contains(total.app) {
                            Text("Alerts off").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(String(format: "%.2f cores", total.cpuSeconds / period.duration)).monospacedDigit()
                        Text(energyText(total.joules)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .tag(total.app)
                .contextMenu {
                    Button(ignored.contains(total.app) ? "Turn Alerts On for This App" : "Turn Alerts Off for This App") {
                        toggleIgnored(total.app)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var chart: some View {
        if let selected {
            VStack(alignment: .leading, spacing: 6) {
                Text(AppIdentity.name(selected)).font(.headline)
                Chart(points, id: \.start) { point in
                    LineMark(x: .value("Time", point.start), y: .value("Cores", point.cores))
                        .interpolationMethod(.stepEnd)
                    AreaMark(x: .value("Time", point.start), y: .value("Cores", point.cores))
                        .interpolationMethod(.stepEnd)
                        .opacity(0.15)
                }
                .chartXScale(domain: (points.first?.start ?? Date().addingTimeInterval(-period.duration))...Date())
                .chartYAxisLabel("cores")
            }
        } else {
            Text("Select an app to see its CPU over time.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var eventList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Events").font(.headline)
            if events.isEmpty {
                Text("Nothing in this period.").foregroundStyle(.secondary)
            } else {
                List(events) { event in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: symbol(event.kind)).foregroundStyle(colour(event.kind)).frame(width: 16)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(AppIdentity.name(event.app)): \(describe(event))").lineLimit(2)
                            Text(event.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private func reload() async {
        guard let store = processes.store else { return }
        let since = Date().addingTimeInterval(-period.duration)
        let app = selected
        let bucket = period.bucket
        // Every period fits in the 7 days of minute readings.
        let (totals, events, points) = await Task.detached(priority: .userInitiated) {
            let totals = (try? store.totals(since: since, from: .readings)) ?? []
            let events = (try? store.events(since: since, app: app)) ?? []
            let points = app.flatMap { try? store.series(app: $0, since: since, bucket: bucket, from: .readings) } ?? []
            return (totals, events, points)
        }.value
        // A newer reload (another period or app) may have started meanwhile.
        guard !Task.isCancelled else { return }
        self.totals = totals
        self.events = events
        self.points = points
    }

    private func toggleIgnored(_ app: String) {
        if ignored.contains(app) { ignored.remove(app) } else { ignored.insert(app) }
        UserDefaults.standard.processIgnoredApps = ignored.sorted()
    }

    private func energyText(_ joules: Double) -> String {
        let wattHours = joules / 3600
        return wattHours >= 1 ? String(format: "%.1f Wh", wattHours) : String(format: "%.0f mWh", wattHours * 1000)
    }

    private func describe(_ event: ProcessEvent) -> String {
        switch event.kind {
        case .sustainedCPU: String(format: "%.1f cores sustained", event.value)
        case .batteryEnergy: String(format: "%.1f W on battery", event.value)
        case .sleepBlock: "kept the Mac awake for \(Int(event.value)) min" + (event.detail.map { " (\($0))" } ?? "")
        case .spike: String(format: "spike of %.1f cores", event.value)
        case .systemReport: String(format: "macOS CPU report, %.0f%% average", event.value * 100)
        }
    }

    private func symbol(_ kind: ProcessEvent.Kind) -> String {
        switch kind {
        case .sustainedCPU: "cpu"
        case .batteryEnergy: "battery.25percent"
        case .sleepBlock: "moon.zzz"
        case .spike: "waveform.path.ecg"
        case .systemReport: "doc.text.magnifyingglass"
        }
    }

    private func colour(_ kind: ProcessEvent.Kind) -> Color {
        switch kind {
        case .sustainedCPU, .batteryEnergy: .orange
        case .sleepBlock: .purple
        case .spike: .secondary
        case .systemReport: .red
        }
    }
}

/// Thresholds and alerts for the process monitor, a section of Settings.
struct ProcessSettings: View {
    @EnvironmentObject private var processes: ProcessMonitorController
    @AppStorage(PreferenceKey.processAlertsEnabled) private var alertsEnabled = true
    @AppStorage(PreferenceKey.processCPUCores) private var cpuCores = 1.0
    @AppStorage(PreferenceKey.processCPUMinutes) private var cpuMinutes = 5.0
    @AppStorage(PreferenceKey.processBatteryWatts) private var batteryWatts = 3.0
    @AppStorage(PreferenceKey.processSleepMinutes) private var sleepMinutes = 30.0
    @AppStorage(PreferenceKey.processSpikeCores) private var spikeCores = 2.0
    @State private var ignored: [String] = UserDefaults.standard.processIgnoredApps

    var body: some View {
        Form {
            Section {
                Toggle("Notify when an app breaks a rule", isOn: $alertsEnabled)
                    .onChange(of: alertsEnabled) { if $0 { processes.requestAuthorization() } }
            } footer: {
                Text("At most one notification per app per hour. Spikes and macOS reports are only recorded.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Rules") {
                Stepper(String(format: "Sustained CPU: above %.1f cores", cpuCores), value: $cpuCores, in: 0.5...8, step: 0.5)
                Stepper("… averaged over \(Int(cpuMinutes)) minutes", value: $cpuMinutes, in: 1...30, step: 1)
                Stepper(String(format: "On battery: above %.1f W for 15 minutes", batteryWatts),
                        value: $batteryWatts, in: 0.5...20, step: 0.5)
                Stepper("Keeping the Mac awake: over \(Int(sleepMinutes)) minutes", value: $sleepMinutes,
                        in: 5...240, step: 5)
                Stepper(String(format: "Record spikes above %.1f cores", spikeCores), value: $spikeCores,
                        in: 1...16, step: 0.5)
            }
            Section {
                if ignored.isEmpty {
                    Text("None").foregroundStyle(.secondary)
                }
                ForEach(ignored, id: \.self) { app in
                    HStack {
                        Image(nsImage: AppIdentity.icon(app)).resizable().frame(width: 16, height: 16)
                        Text(AppIdentity.name(app))
                        Spacer()
                        Button("Remove") {
                            ignored.removeAll { $0 == app }
                            UserDefaults.standard.processIgnoredApps = ignored
                        }
                    }
                }
            } header: {
                Text("Apps without alerts")
            } footer: {
                Text("Right-click an app on the Processes page to add it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { ignored = UserDefaults.standard.processIgnoredApps }
    }
}
