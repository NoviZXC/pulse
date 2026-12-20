import CitrusKit
import SwiftUI

// Building blocks shared by the window's pages and the menu bar panel. System
// components first (Gauge, LabeledContent, ContentUnavailableView); these wrap
// them only to keep one look and one set of formats across Pulse.

// MARK: - Levels

/// How good a reading is, with the colour Pulse uses for it everywhere.
enum Level {
    case good, warning, critical, neutral

    var colour: Color {
        switch self {
        case .good: .green
        case .warning: .orange
        case .critical: .red
        case .neutral: .secondary
        }
    }

    /// Battery health: 80% and up is good, under 60% critical.
    static func health(_ fraction: Double?) -> Level {
        switch fraction ?? 1 {
        case 0.8...: .good
        case 0.6..<0.8: .warning
        default: .critical
        }
    }

    /// A fan's place in its range: quiet, working, or near its maximum.
    static func fan(_ fractionOfRange: Double) -> Level {
        switch fractionOfRange {
        case ..<0.4: .good
        case ..<0.75: .warning
        default: .critical
        }
    }
}

// MARK: - Formats

/// The one place numbers become text, so every page writes them the same way.
enum Format {
    static func watts(_ value: Double?) -> String? {
        value.map { String(format: "%.1f W", $0) }
    }

    /// Signed, for power into (+) or out of (−) the battery.
    static func signedWatts(_ value: Double) -> String {
        String(format: "%@%.1f W", value >= 0 ? "+" : "−", abs(value))
    }

    static func cores(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    static func rpm(_ value: Double) -> String {
        value.rounded().formatted(.number.precision(.fractionLength(0)))
    }

    /// "1.2 Wh", "350 mWh" or "4.5 mWh".
    static func energy(joules: Double) -> String {
        let wattHours = joules / 3600
        switch wattHours {
        case 1...: return String(format: "%.1f Wh", wattHours)
        case 0.01...: return String(format: "%.0f mWh", wattHours * 1000)
        default: return String(format: "%.1f mWh", wattHours * 1000)
        }
    }

    static func percent(_ fraction: Double, decimals: Bool = false) -> String {
        String(format: decimals ? "%.1f%%" : "%.0f%%", fraction * 100)
    }
}

// MARK: - Meters

/// A percentage on a slim capacity gauge, with an optional detail line.
struct MeterRow: View {
    let title: String
    let fraction: Double?
    var detail: String?
    var tint: Color = .accentColor
    /// Off for whole-number percentages such as macOS's, which would read "89.0%".
    var decimals = true
    /// The panel's smaller type, or the window's.
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 4) {
            HStack {
                Text(title)
                Spacer(minLength: 12)
                Text(fraction.map { Format.percent($0, decimals: decimals) } ?? "—")
                    .monospacedDigit()
                    .fontWeight(compact ? .regular : .semibold)
                    .foregroundStyle(compact ? .secondary : .primary)
                    .contentTransition(.numericText())
            }
            CapacityBar(fraction: fraction ?? 0, tint: tint)
            if let detail {
                Text(detail)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .animation(.snappy, value: fraction)
    }
}

/// The system's linear capacity gauge, without labels.
struct CapacityBar: View {
    let fraction: Double
    var tint: Color = .accentColor

    var body: some View {
        Gauge(value: min(max(fraction, 0), 1)) { EmptyView() }
            .gaugeStyle(.accessoryLinearCapacity)
            .labelsHidden()
            .tint(tint)
    }
}

// MARK: - Rows and boxes

/// A labelled value in a two-column Grid. Use inside `Grid`; in a `Form`, use
/// `LabeledContent` directly.
struct InfoRow: View {
    let title: String
    let value: String?
    /// Omit the row entirely when there is no value (for fields many Macs lack).
    let hidesWhenEmpty: Bool

    init(_ title: String, _ value: String?, hidesWhenEmpty: Bool = false) {
        self.title = title
        self.value = value
        self.hidesWhenEmpty = hidesWhenEmpty
    }

    var body: some View {
        if value != nil || !hidesWhenEmpty {
            GridRow {
                Text(title)
                    .foregroundStyle(.secondary)
                Text(value ?? "—")
                    .monospacedDigit()
                    .textSelection(.enabled)
            }
        }
    }
}

/// A row of a `Form`: hidden when it has no value and `hidesWhenEmpty`.
struct FormRow: View {
    let title: String
    let value: String?
    var hidesWhenEmpty = false

    init(_ title: String, _ value: String?, hidesWhenEmpty: Bool = false) {
        self.title = title
        self.value = value
        self.hidesWhenEmpty = hidesWhenEmpty
    }

    var body: some View {
        if value != nil || !hidesWhenEmpty {
            LabeledContent(title) {
                Text(value ?? "—")
                    .monospacedDigit()
                    .textSelection(.enabled)
            }
        }
    }
}

/// A titled group on the dashboards; the system's GroupBox for its fill and corners.
struct Card<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                content
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct AdviceBox: View {
    let advice: BatteryAdvice
    /// Off where the page doesn't scroll: text that insists on its full wrapped
    /// height makes the minimum height depend on the width, and a split view
    /// measuring a narrow column then can't lay the window out at all.
    var insistsOnHeight = true

    var body: some View {
        Label {
            if insistsOnHeight {
                Text(advice.message)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(advice.message)
                    .lineLimit(3)
            }
        } icon: {
            Image(systemName: advice.level == .caution ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(advice.level == .caution ? Color.orange : Color.secondary)
        }
        .font(.callout)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((advice.level == .caution ? Color.orange : Color.primary).opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Empty states

/// What a page shows before it has anything: the system's unavailable view.
struct EmptyState<Actions: View>: View {
    let title: String
    let systemImage: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(message)
        } actions: {
            actions
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyState where Actions == EmptyView {
    init(title: String, systemImage: String, message: String) {
        self.init(title: title, systemImage: systemImage, message: message) { EmptyView() }
    }
}

// MARK: - Time range

/// The window's time range, for a page's toolbar. Shared by every page: the
/// choice is one preference, and a page that can't show it shows the nearest
/// range it supports without changing the choice.
struct TimeRangeControl: View {
    let supported: [TimeRange]
    /// False while the page shows something else (Sleep's All or Custom): no
    /// segment is highlighted, and choosing one calls `onChoose`.
    var active = true
    var onChoose: () -> Void = {}
    @AppStorage(PreferenceKey.timeRange) private var chosen = TimeRange.day

    var body: some View {
        Picker("Time Range", selection: Binding<TimeRange?>(
            get: { active ? chosen.nearest(in: supported) : nil },
            set: { if let range = $0 { chosen = range; onChoose() } })) {
            ForEach(supported) { Text($0.label).tag(Optional($0)) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Time range, shared by every page")
    }
}
