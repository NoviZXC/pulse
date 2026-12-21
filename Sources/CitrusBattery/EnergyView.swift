import Charts
import CitrusKit
import SwiftUI

/// Power, charge, temperature and fan speed over the window's time range, in
/// stacked charts that share one time axis and one pointer.
struct EnergyView: View {
    @EnvironmentObject private var history: HistoryController
    @EnvironmentObject private var processes: ProcessMonitorController

    var body: some View {
        ScrollView {
            EnergyContent(powerMinutes: history.powerMinutes, sleepPeriods: history.sleepPeriods,
                          thermalStore: processes.store, revision: processes.revision)
                .frame(maxWidth: .infinity)
        }
        .navigationTitle("Energy")
        .toolbar {
            ToolbarItem(placement: .principal) { TimeRangeControl(supported: EnergyContent.ranges) }
            ToolbarItem { AdvancedViewerButton(target: AdvancedTarget.mac) }
        }
    }
}

/// The page's content, apart from its scroll view so it can be rendered offscreen.
struct EnergyContent: View {
    static let ranges: [TimeRange] = [.hour, .day, .week, .month]

    var powerMinutes: [PowerMinute]
    var sleepPeriods: [DateInterval]
    var thermalStore: ProcessStore?
    var revision = 0
    @EnvironmentObject private var monitor: BatteryMonitor
    @AppStorage(PreferenceKey.timeRange) private var chosenRange = TimeRange.day
    @AppStorage(PreferenceKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius
    @State private var thermal: [ThermalPoint]

    init(powerMinutes: [PowerMinute], sleepPeriods: [DateInterval], thermalStore: ProcessStore?,
         revision: Int = 0, preloadedThermal: [ThermalPoint] = []) {
        self.powerMinutes = powerMinutes
        self.sleepPeriods = sleepPeriods
        self.thermalStore = thermalStore
        self.revision = revision
        _thermal = State(initialValue: preloadedThermal)
    }

    private var range: TimeRange { chosenRange.nearest(in: Self.ranges) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            stats
            GroupBox {
                PowerChart(live: monitor.powerHistory, minutes: powerMinutes, sleeps: sleepPeriods) { domain, selection in
                    ThermalCharts(points: thermal, domain: domain, selection: selection)
                }
                .padding(6)
            }
        }
        .padding(20)
        .frame(maxWidth: 900, alignment: .leading)
        .task(id: [range.rawValue, String(revision / 6)]) { await loadThermal() }
    }

    private var stats: some View {
        let battery = monitor.battery.map(BatteryFlow.describe)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
            StatTile(title: "System", value: Format.watts(monitor.displayedSystemWatts) ?? "—", detail: "now")
            StatTile(title: "Maximum", value: Format.watts(monitor.maxSystemWattsLastMinute) ?? "—",
                     detail: "last minute")
            if let battery {
                StatTile(title: "Battery", value: battery.value ?? "—", detail: battery.title.lowercased())
            }
            StatTile(title: "CPU", value: monitor.cpuUsage.map { String(format: "%.0f%%", $0 * 100) } ?? "—",
                     detail: "of all cores")
            StatTile(title: "CPU Temperature",
                     value: (monitor.thermal.cpuCelsius ?? monitor.power.cpuTemperatureCelsius)
                         .map(temperatureUnit.format(celsius:)) ?? "—",
                     detail: "hottest sensor")
            if let fan = monitor.thermal.fan {
                StatTile(title: "Fan", value: "\(Format.rpm(fan.rpm)) rpm",
                         detail: "\(Format.rpm(fan.minimumRPM))–\(Format.rpm(fan.maximumRPM)) rpm")
            }
        }
        .contentTransition(.numericText())
        .animation(.snappy, value: monitor.displayedSystemWatts)
    }

    private func loadThermal() async {
        guard let store = thermalStore else { return }
        let since = Date().addingTimeInterval(-range.duration)
        let bucket = range.bucket
        let points = await Task.detached(priority: .utility) {
            (try? store.thermalSeries(since: since, bucket: bucket)) ?? []
        }.value
        guard !Task.isCancelled else { return }
        thermal = points
    }
}

/// Temperature and fan speed, drawn on the power chart's time axis. Macs
/// without a fan get no fan chart.
struct ThermalCharts: View {
    let points: [ThermalPoint]
    let domain: ClosedRange<Date>
    @Binding var selection: Date?
    @EnvironmentObject private var monitor: BatteryMonitor
    @AppStorage(PreferenceKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius

    static let fanColour = Color.teal
    static let cpuColour = Color.orange

    private var shown: [(point: ThermalPoint, segment: Int)] {
        let inDomain = points.filter { domain.contains($0.start) }
        let gap = max(domain.upperBound.timeIntervalSince(domain.lowerBound) / 60, 120)
        var segment = 0
        var previous: Date?
        return inDomain.map { point in
            if let previous, point.start.timeIntervalSince(previous) > gap { segment += 1 }
            previous = point.start
            return (point, segment)
        }
    }

    var body: some View {
        let shown = shown
        if shown.contains(where: { $0.point.cpuCelsius != nil }) {
            if domain.upperBound.timeIntervalSince(domain.lowerBound) > 7.5 * 86_400 {
                Text("Temperature and fan speed are kept for 7 days.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
            title("CPU Temperature")
            Chart {
                ForEach(shown, id: \.point.start) { entry in
                    if let celsius = entry.point.cpuCelsius {
                        LineMark(x: .value("Time", entry.point.start), y: .value("°C", celsius),
                                 series: .value("Segment", entry.segment))
                            .foregroundStyle(Self.cpuColour)
                            .interpolationMethod(.monotone)
                    }
                }
                rule
            }
            .chartXScale(domain: domain)
            .chartXAxis { AxisMarks(values: PowerTimeline.ticks(domain: domain)) { _ in AxisGridLine() } }
            .chartYScale(domain: 20...110)
            .chartYAxis { axis(values: [40, 70, 100]) { String(format: "%.0f°", temperatureUnit.convert(celsius: $0)) } }
            .chartPlotStyle { $0.clipped() }
            .selectable($selection)
            .frame(height: 80)
        }
        if monitor.thermal.fan != nil || shown.contains(where: { $0.point.fanRPM != nil }) {
            let top = max(monitor.thermal.fan?.maximumRPM ?? 0, shown.compactMap(\.point.fanRPM).max() ?? 0, 1000)
            title("Fan Speed")
            Chart {
                if let minimum = monitor.thermal.fan?.minimumRPM, minimum > 0 {
                    RuleMark(y: .value("Minimum", minimum))
                        .foregroundStyle(Self.fanColour.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                ForEach(shown, id: \.point.start) { entry in
                    if let rpm = entry.point.fanRPM {
                        AreaMark(x: .value("Time", entry.point.start), y: .value("rpm", rpm),
                                 series: .value("Segment", entry.segment))
                            .foregroundStyle(Self.fanColour.opacity(0.25).gradient)
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Time", entry.point.start), y: .value("rpm", rpm),
                                 series: .value("Segment", entry.segment))
                            .foregroundStyle(Self.fanColour)
                            .interpolationMethod(.monotone)
                    }
                }
                rule
            }
            .chartXScale(domain: domain)
            .chartXAxis { AxisMarks(values: PowerTimeline.ticks(domain: domain)) { _ in AxisGridLine() } }
            .chartYScale(domain: 0...top)
            .chartYAxis { axis(values: [0, top / 2, top]) { $0 >= 1000 ? String(format: "%.1fk", $0 / 1000) : "\(Int($0))" } }
            .chartPlotStyle { $0.clipped() }
            .selectable($selection)
            .frame(height: 80)
        }
    }

    @ChartContentBuilder
    private var rule: some ChartContent {
        if let selection {
            RuleMark(x: .value("Selected", selection))
                .foregroundStyle(.secondary)
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 4)
    }

    /// The same fixed label width as the power chart, so the plot areas line up.
    private func axis(values: [Double], label: @escaping (Double) -> String) -> some AxisContent {
        AxisMarks(position: .trailing, values: values) { value in
            AxisGridLine()
            AxisValueLabel(horizontalSpacing: 8) {
                Text(label(value.as(Double.self) ?? 0))
                    .frame(width: 34, alignment: .leading)
            }
        }
    }
}
