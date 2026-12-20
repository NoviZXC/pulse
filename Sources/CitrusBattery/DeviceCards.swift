import Charts
import CitrusKit
import SwiftUI

// MARK: - Building blocks

/// The product icon macOS has for a model identifier (e.g. "iPhone19,7"), falling
/// back to an SF Symbol.
struct DeviceIcon: View {
    let modelIdentifier: String?
    let fallbackSymbol: String
    var size: CGFloat = 56

    var body: some View {
        if let type = modelIdentifier.flatMap(DeviceModels.type(for:)) {
            Image(nsImage: NSWorkspace.shared.icon(for: type))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            Image(systemName: fallbackSymbol)
                .font(.system(size: size * 0.7, weight: .light))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
    }
}

enum ManufactureDateText {
    /// "11 Aug 2025", marked "(estimated)" when it comes from operating time.
    static func format(_ best: (date: Date, source: MacBatterySnapshot.ManufactureDateSource)) -> String {
        let date = best.date.formatted(date: .abbreviated, time: .omitted)
        return best.source == .operatingTime ? "\(date) (estimated)" : date
    }
}

/// Gas-gauge lifetime statistics; shared by the Mac and iPhone/iPad pages.
struct LifetimeCard: View {
    let lifetime: BatteryLifetime
    let cyclesSinceCalibration: Int?
    /// Device for the "Lifetime Details…" button.
    let target: String
    @AppStorage(PreferenceKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius

    var body: some View {
        Card(title: "Lifetime", systemImage: "heart.text.square.fill") {
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                InfoRow("Operating time", lifetime.totalOperatingHours.map {
                    "\($0.formatted()) h (\($0 / 24) days)"
                })
                InfoRow("Temperature range", range(lifetime.minimumTemperatureCelsius,
                                                   lifetime.maximumTemperatureCelsius,
                                                   temperatureUnit.format(celsius:)))
                InfoRow("Average temperature", lifetime.averageTemperatureCelsius.map(temperatureUnit.format(celsius:)))
                InfoRow("Pack voltage range", range(lifetime.minimumPackVoltageMillivolts.map(Double.init),
                                                    lifetime.maximumPackVoltageMillivolts.map(Double.init)) {
                    String(format: "%.2f V", $0 / 1000)
                })
                InfoRow("Max charge current", lifetime.maximumChargeCurrentMilliamps.map { "\($0) mA" })
                InfoRow("Max discharge current", lifetime.maximumDischargeCurrentMilliamps.map { "\(abs($0)) mA" })
                InfoRow("Gauge last calibrated", cyclesSinceCalibration.map {
                    $0 == 0 ? "This cycle" : "\($0) cycle\($0 == 1 ? "" : "s") ago"
                }, hidesWhenEmpty: true)
            }
            LifetimeDetailsButton(target: target)
                .controlSize(.small)
        }
    }

    private func range(_ low: Double?, _ high: Double?, _ format: (Double) -> String) -> String? {
        guard let low, let high else { return nil }
        return "\(format(low)) – \(format(high))"
    }
}

/// The connected charger and what it means for charging; shared by the Mac and iPhone/iPad pages.
struct ChargerCard: View {
    let adapter: PowerAdapter
    let inputWatts: Double?
    let advice: [BatteryAdvice]

    var body: some View {
        Card(title: "Charger", systemImage: "powerplug.fill") {
            VStack(alignment: .leading, spacing: 10) {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                    InfoRow("Charger", adapter.name ?? (adapter.isWireless ? "Wireless charger" : "Unknown"))
                    InfoRow("Made by", adapter.manufacturer, hidesWhenEmpty: true)
                    InfoRow("Agreed power", Self.agreedText(adapter))
                    InfoRow("Charger offers", ChargerCheck.profilesText(adapter), hidesWhenEmpty: true)
                    InfoRow("Drawing now", Self.drawingText(adapter, inputWatts: inputWatts), hidesWhenEmpty: true)
                }
                ForEach(advice, id: \.message) { AdviceBox(advice: $0) }
            }
        }
    }

    /// "30 W (20 V × 1.49 A)".
    static func agreedText(_ adapter: PowerAdapter) -> String? {
        let watts = adapter.watts.flatMap { $0 > 0 ? "\($0) W" : nil }
        let detail = ChargerCheck.agreedText(adapter)
        guard let watts else { return detail }
        return detail.map { "\(watts) (\($0))" } ?? watts
    }

    /// "28.2 W (94% of agreed)".
    static func drawingText(_ adapter: PowerAdapter, inputWatts: Double?) -> String? {
        guard let inputWatts, inputWatts > 0 else { return nil }
        let text = String(format: "%.1f W", inputWatts)
        guard let agreed = ChargerCheck.agreedWatts(adapter), agreed > 0 else { return text }
        return "\(text) (\(Int((inputWatts / agreed * 100).rounded()))% of agreed)"
    }
}
