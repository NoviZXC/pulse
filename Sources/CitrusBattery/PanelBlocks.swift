import CitrusKit
import SwiftUI

// The menu bar panel's ring, double bar and circles.

/// The charge in a ring, with the time left or until charged beside it.
struct ChargeRingRow: View {
    let battery: MacBatterySnapshot
    let time: BatteryTime?
    let limit: ChargeLimitStatus?
    let watts: Double?
    let style: CapacityStyle

    var body: some View {
        HStack(spacing: 14) {
            RingGauge(fraction: battery.chargeFraction(style: style), tint: .green)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.numericText())
                Text(detail)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.leading, 4)
        .menuRowPadding(vertical: 8)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch time {
        case .calculating: "Calculating…"
        case let time?: time.summary
        case nil: battery.isChargingOnHold(limit: limit) ? "Charging on hold" : MacBatteryText.status(battery)
        }
    }

    /// What's under way, when the title is a time, and the power it takes.
    private var detail: String {
        let flow = BatteryFlow.describe(battery)
        let charging = flow.value.map { "\(flow.title) \($0)" }
        let parts = [time == nil ? nil : MacBatteryText.status(battery),
                     battery.isCharging ? charging.map { $0.replacingOccurrences(of: "Charging with ", with: "") }
                        : Format.watts(watts).map { "Using \($0)" }]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}

/// Charge and health in one wide bar.
struct DoubleBarRow: View {
    let battery: MacBatterySnapshot
    let style: DoubleBarStyle
    let capacityStyle: CapacityStyle
    @AppStorage(PreferenceKey.capacityUnit) private var capacityUnit = CapacityUnit.milliampHours

    private static let height: CGFloat = 36
    private static let radius: CGFloat = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Charge")
                Spacer()
                Text(style == .split ? "Health" : "Health \(percent(health))")
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(.secondary)
            switch style {
            case .split: split
            case .single: single
            }
        }
        .menuRowPadding(vertical: 6)
        .animation(.snappy, value: charge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Charge \(percent(charge)), health \(percent(health))")
    }

    private var charge: Double? { battery.chargeFraction(style: capacityStyle) }
    private var health: Double? { battery.healthFraction }

    private func percent(_ fraction: Double?) -> String { fraction.map { Format.percent($0) } ?? "—" }

    private var split: some View {
        HStack(spacing: 3) {
            FilledBar(fraction: charge ?? 0, tint: .green, text: percent(charge))
            FilledBar(fraction: health ?? 0, tint: Level.health(health).colour, text: percent(health))
        }
        .frame(height: Self.height)
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
    }

    @ViewBuilder
    private var single: some View {
        let scale = BatteryScale(chargeFraction: charge ?? 0, healthFraction: health ?? 1)
        FilledBar(fraction: scale.charge, tint: .green, text: percent(charge))
            .overlay {
                GeometryReader { geometry in
                    Hatching()
                        .stroke(.secondary, lineWidth: 1)
                        .frame(width: geometry.size.width * scale.wear)
                        .clipped()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(height: Self.height)
            .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        HStack {
            if let current = battery.currentCapacity, let design = battery.designCapacity {
                Text("\(capacity(current)) of \(capacity(design)) when new")
            }
            Spacer()
            if health != nil { Text(scale.wear < 0.005 ? "No wear" : "\(percent(scale.wear)) worn") }
        }
        .font(.system(size: 10).monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private func capacity(_ mAh: Int) -> String {
        capacityUnit.format(milliampHours: mAh, voltageMillivolts: battery.voltageMillivolts)
    }
}

/// A bar filled from the left, with its percentage over it: dark over the fill
/// and the text colour past it, so it reads at any level.
private struct FilledBar: View {
    let fraction: Double
    let tint: Color
    let text: String

    var body: some View {
        GeometryReader { geometry in
            let filled = geometry.size.width * min(max(fraction, 0), 1)
            ZStack(alignment: .leading) {
                Rectangle().fill(.quaternary)
                Rectangle().fill(tint).frame(width: filled)
                label.foregroundStyle(.primary)
                    .mask(alignment: .leading) { Rectangle().padding(.leading, filled) }
                label.foregroundStyle(.black.opacity(0.8))
                    .mask(alignment: .leading) { Rectangle().frame(width: filled) }
            }
        }
    }

    private var label: some View {
        Text(text)
            .font(.system(size: 16, weight: .semibold).monospacedDigit())
            .padding(.leading, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Diagonal lines across the whole rectangle.
private struct Hatching: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += 5
        }
        return path
    }
}

/// Four readings in circles, as chosen in Settings.
struct CirclesRow: View {
    let circles: PanelCircles
    let battery: MacBatterySnapshot
    let time: BatteryTime?
    let watts: Double?
    let capacityStyle: CapacityStyle
    let temperatureUnit: TemperatureUnit

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(circles.readings) { reading in
                VStack(spacing: 4) {
                    picture(reading)
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 4)
                        .frame(width: 46, height: 46)
                        .overlay(Circle().strokeBorder(tint(reading), lineWidth: 2))
                    Text(reading == .time ? time?.title ?? reading.title : reading.title)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .menuRowPadding(vertical: 8)
    }

    @ViewBuilder
    private func picture(_ reading: CircleReading) -> some View {
        switch reading {
        case .source:
            Image(systemName: battery.isCharging ? "bolt.fill" : battery.isExternalPowerConnected ? "powerplug.fill" : "battery.75percent")
                .accessibilityLabel(battery.isExternalPowerConnected ? "Power Adapter" : "Battery")
        case .charge: Text(battery.chargeFraction(style: capacityStyle).map { Format.percent($0) } ?? "—")
        case .health: Text(battery.healthFraction.map { Format.percent($0) } ?? "—")
        case .cycles: Text(battery.cycleCount.map(String.init) ?? "—")
        case .time: Text(time.map { $0.minutes.map(DurationFormat.hoursMinutes) ?? "–:––" } ?? "—")
        case .temperature: Text(battery.temperatureCelsius.map(temperatureUnit.format(celsius:)) ?? "—")
        case .power: Text(Format.watts(watts) ?? "—")
        }
    }

    private func tint(_ reading: CircleReading) -> Color {
        switch reading {
        case .charge: .green
        case .health: Level.health(battery.healthFraction).colour
        default: .secondary.opacity(0.5)
        }
    }
}

extension CircleReading {
    var title: String {
        switch self {
        case .source: "Source"
        case .charge: "Charge"
        case .health: "Health"
        case .cycles: "Cycles"
        case .time: "Time"
        case .temperature: "Temperature"
        case .power: "Power"
        }
    }
}
