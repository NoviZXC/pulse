import Charts
import CitrusKit
import SwiftUI

/// Fan speed against CPU temperature over time, from the minute averages the
/// process monitor saves. Speed uses the left axis; temperature is drawn on the
/// same plot, scaled, with its own labels on the right.
struct ThermalCard: View {
    let store: ProcessStore
    /// Bumped by the process monitor after each reading.
    let revision: Int
    @EnvironmentObject private var monitor: BatteryMonitor
    @AppStorage(PreferenceKey.thermalPeriod) private var period = ProcessPeriod.hour
    @AppStorage(PreferenceKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius
    @State private var points: [ThermalPoint]

    /// `preloaded` fills the chart before the first load (offscreen snapshots).
    init(store: ProcessStore, revision: Int, preloaded: [ThermalPoint] = []) {
        self.store = store
        self.revision = revision
        _points = State(initialValue: preloaded)
    }

    /// The temperature range mapped onto the fan's speed range.
    static let celsiusRange = 20.0...110.0
    static let fanColour = Color.blue
    static let cpuColour = Color.orange

    var body: some View {
        Card(title: "Fan & Temperature", systemImage: "fan.fill") {
            VStack(alignment: .leading, spacing: 10) {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                    if let fan = monitor.thermal.fan {
                        InfoRow("Fan speed", "\(Self.rpm(fan.rpm)) rpm")
                        InfoRow("Fan range", "\(Self.rpm(fan.minimumRPM))–\(Self.rpm(fan.maximumRPM)) rpm")
                    }
                    InfoRow("CPU temperature", monitor.thermal.cpuCelsius.map(temperatureUnit.format(celsius:)))
                }
                Picker("Period", selection: $period) {
                    ForEach(ProcessPeriod.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 300)
                if points.count > 1 {
                    chart
                    legend
                } else {
                    Text("Collecting readings… The chart fills in a minute at a time.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
            }
        }
        .task(id: TaskKey(period: period, revision: revision / 6)) { await reload() }
    }

    private struct TaskKey: Equatable {
        var period: ProcessPeriod
        /// Every minute, when a new average is saved.
        var revision: Int
    }

    private func reload() async {
        let store = store
        let since = Date().addingTimeInterval(-period.duration)
        let bucket = period.bucket
        let points = await Task.detached(priority: .utility) {
            (try? store.thermalSeries(since: since, bucket: bucket)) ?? []
        }.value
        guard !Task.isCancelled else { return }
        self.points = points
    }

    // MARK: Chart

    /// The top of the speed axis: the fan's maximum, or the fastest reading on
    /// a Mac that reports none.
    private var fanTop: Double {
        let fastest = points.compactMap(\.fanRPM).max() ?? 0
        return max(monitor.thermal.fan?.maximumRPM ?? 0, fastest, 1)
    }

    private var hasFan: Bool { points.contains { $0.fanRPM != nil } }

    /// Where a temperature sits on the plot: on the speed scale with a fan,
    /// otherwise in degrees.
    private func plotted(_ celsius: Double) -> Double {
        guard hasFan else { return celsius }
        let range = Self.celsiusRange
        return (celsius - range.lowerBound) / (range.upperBound - range.lowerBound) * fanTop
    }

    private func celsius(atPlotted value: Double) -> Double {
        guard hasFan else { return value }
        let range = Self.celsiusRange
        return range.lowerBound + value / fanTop * (range.upperBound - range.lowerBound)
    }

    /// Readings more than two buckets apart start a new line, so sleep shows as
    /// a gap rather than a straight line across it.
    private var segments: [(point: ThermalPoint, segment: Int)] {
        var segment = 0
        var previous: Date?
        return points.map { point in
            if let previous, point.start.timeIntervalSince(previous) > period.bucket * 2 { segment += 1 }
            previous = point.start
            return (point, segment)
        }
    }

    private var chart: some View {
        let domainStart = max(points.first?.start ?? Date(), Date().addingTimeInterval(-period.duration))
        return Chart {
            if hasFan, let fan = monitor.thermal.fan, fan.minimumRPM > 0 {
                RuleMark(y: .value("Minimum", fan.minimumRPM))
                    .foregroundStyle(Self.fanColour.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            ForEach(segments, id: \.point.start) { entry in
                if let rpm = entry.point.fanRPM {
                    LineMark(x: .value("Time", entry.point.start), y: .value("Value", rpm),
                             series: .value("Line", "fan\(entry.segment)"))
                        .foregroundStyle(Self.fanColour)
                        .interpolationMethod(.monotone)
                }
                if let celsius = entry.point.cpuCelsius {
                    LineMark(x: .value("Time", entry.point.start), y: .value("Value", plotted(celsius)),
                             series: .value("Line", "cpu\(entry.segment)"))
                        .foregroundStyle(Self.cpuColour)
                        .interpolationMethod(.monotone)
                }
            }
        }
        .chartXScale(domain: domainStart...Date())
        // The first bucket can start before the period; keep its line inside.
        .chartPlotStyle { $0.clipped() }
        .chartYScale(domain: hasFan ? 0...fanTop : Self.celsiusRange.lowerBound...Self.celsiusRange.upperBound)
        .chartYAxis {
            if hasFan {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let rpm = value.as(Double.self) { Text(Self.rpm(rpm)).foregroundStyle(Self.fanColour) }
                    }
                }
            }
            AxisMarks(position: .trailing, values: [30.0, 50, 70, 90, 110].map(plotted)) { value in
                if !hasFan { AxisGridLine() }
                AxisValueLabel {
                    if let plottedValue = value.as(Double.self) {
                        Text(temperatureUnit.format(celsius: celsius(atPlotted: plottedValue)))
                            .foregroundStyle(Self.cpuColour)
                    }
                }
            }
        }
        .frame(height: 160)
    }

    private var legend: some View {
        HStack(spacing: 16) {
            if hasFan { swatch(Self.fanColour, "Fan speed (rpm)") }
            swatch(Self.cpuColour, "CPU temperature, hottest sensor")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func swatch(_ colour: Color, _ title: String) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(colour).frame(width: 14, height: 3)
            Text(title)
        }
    }

    static func rpm(_ value: Double) -> String {
        value.rounded().formatted(.number.precision(.fractionLength(0)))
    }
}
