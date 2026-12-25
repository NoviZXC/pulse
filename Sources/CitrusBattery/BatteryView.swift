import CitrusKit
import SwiftUI

/// This Mac's battery as a grouped form, as in System Settings: charge, health,
/// the charger while one is connected, and the details folded away.
struct BatteryView: View {
    @EnvironmentObject private var monitor: BatteryMonitor
    @EnvironmentObject private var history: HistoryController
    @AppStorage(PreferenceKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius
    @AppStorage(PreferenceKey.capacityUnit) private var capacityUnit = CapacityUnit.milliampHours
    @AppStorage(PreferenceKey.capacityStyle) private var capacityStyle = CapacityStyle.defaultStyle
    @AppStorage("batteryDetailsExpanded") private var detailsExpanded = false
    @AppStorage("batteryMacExpanded") private var macExpanded = false

    var body: some View {
        Group {
            if let battery = monitor.battery {
                form(battery)
            } else {
                EmptyState(title: "No Battery", systemImage: "battery.0percent",
                           message: "This Mac runs on mains power only. Power use, temperature and fan speed "
                               + "are on the Energy page.")
            }
        }
        .navigationTitle("Battery")
        .navigationSubtitle(monitor.battery.map(MacBatteryText.status) ?? "")
        .toolbar { ToolbarItem { AdvancedViewerButton(target: AdvancedTarget.mac) } }
    }

    private func form(_ battery: MacBatterySnapshot) -> some View {
        Form {
            Section {
                MacHeader()
            }
            Section("Charge") {
                MeterRow(title: "Current charge", fraction: battery.chargeFraction(style: capacityStyle),
                         detail: capacity(battery.currentCapacity, battery),
                         decimals: capacityStyle == .raw || battery.powerSource?.chargePercent == nil)
                FormRow("Status", MacBatteryText.status(battery))
                FormRow(MacBatteryText.timeTitle(monitor.batteryTime, battery: battery),
                        monitor.batteryTime.map { $0.minutes.map(DurationFormat.readable) ?? "Calculating…" })
                if let limit = monitor.chargeLimit {
                    FormRow("Charge Limit", MacBatteryText.chargeLimit(limit), hidesWhenEmpty: true)
                    FormRow("Optimized Battery Charging", MacBatteryText.optimizedCharging(limit), hidesWhenEmpty: true)
                }
                FormRow("Low Power Mode", monitor.isLowPowerModeEnabled ? "On" : "Off")
                if let advice = monitor.chargeLimit?.advice(cyclesSinceCalibration: battery.cyclesSinceCalibration) {
                    AdviceBox(advice: advice)
                }
            }
            Section("Health") {
                MeterRow(title: "Maximum capacity", fraction: battery.healthFraction,
                         detail: capacity(battery.fullChargeCapacity, battery).map {
                             "\($0) of \(capacity(battery.designCapacity, battery) ?? "—")"
                         },
                         tint: Level.health(battery.healthFraction).colour)
                FormRow("Charge cycles", battery.cycleCount.map(String.init))
                FormRow("Trend", history.thisMacSerial.flatMap { history.trends[$0] }?.summary, hidesWhenEmpty: true)
                FormRow("macOS health", battery.powerSource?.healthDescription, hidesWhenEmpty: true)
                FormRow("Temperature", battery.temperatureCelsius.map(temperatureUnit.format(celsius:)))
                LowHealthNotice(healthFraction: battery.healthFraction,
                                model: monitor.marketingName ?? monitor.macInfo.modelIdentifier,
                                batteryKey: battery.serialNumber ?? "mac")
                if battery.lifetime != nil {
                    LabeledContent("Lifetime data") { LifetimeDetailsButton(target: AdvancedTarget.mac) }
                }
            }
            if !battery.failures.messages.isEmpty {
                Section("Battery Failures") {
                    ForEach(battery.failures.messages, id: \.self) { message in
                        Label(message, systemImage: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            if battery.isExternalPowerConnected, let adapter = battery.adapter {
                let input = MacBatteryText.chargerInputWatts(battery, monitor: monitor)
                Section("Charger") {
                    ChargerRows(adapter: adapter, inputWatts: input,
                                advice: ChargerCheck.advice(battery: battery, inputWatts: input,
                                                            systemWatts: monitor.displayedSystemWatts))
                }
            }
            Section {
                DisclosureGroup("Battery Details", isExpanded: $detailsExpanded) {
                    FormRow("Full charge capacity", capacity(battery.fullChargeCapacity, battery))
                    FormRow("Design capacity", capacity(battery.designCapacity, battery))
                    FormRow("Nominal capacity", capacity(battery.nominalChargeCapacity, battery))
                    FormRow("Voltage", battery.voltageMillivolts.map { String(format: "%.2f V", Double($0) / 1000) })
                    FormRow("Cell voltages", CellBalance.text(battery.cellVoltagesMillivolts), hidesWhenEmpty: true)
                    FormRow("Amperage", battery.amperageMilliamps.map { "\($0) mA" })
                    FormRow("Battery serial", battery.serialNumber)
                    FormRow("Manufacturer", battery.manufacturer, hidesWhenEmpty: true)
                    FormRow("Manufacture date", MacBatteryText.manufacture(battery), hidesWhenEmpty: true)
                    FormRow("Battery age", MacBatteryText.age(battery), hidesWhenEmpty: true)
                    FormRow("First used", battery.firstUseDate?.formatted(date: .abbreviated, time: .omitted),
                            hidesWhenEmpty: true)
                    FormRow("Gas gauge", battery.gasGaugeName)
                    if let advice = CellBalance.advice(battery.cellVoltagesMillivolts) {
                        AdviceBox(advice: advice)
                    }
                }
                DisclosureGroup("This Mac", isExpanded: $macExpanded) {
                    FormRow("Model", monitor.macInfo.modelIdentifier)
                    FormRow("Model number", monitor.macInfo.modelNumber, hidesWhenEmpty: true)
                    FormRow("Chip", monitor.macInfo.chip, hidesWhenEmpty: true)
                    FormRow("macOS", monitor.macInfo.osVersion)
                    FormRow("Serial number", monitor.macInfo.serialNumber)
                    FormRow("Manufactured", monitor.macInfo.manufactureDate.flatMap(MacBatteryText.date),
                            hidesWhenEmpty: true)
                    FormRow("Up since", monitor.macInfo.bootDate.map { $0.formatted(date: .abbreviated, time: .shortened) })
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
    }

    private func capacity(_ mAh: Int?, _ battery: MacBatterySnapshot) -> String? {
        mAh.map { capacityUnit.format(milliampHours: $0, voltageMillivolts: battery.voltageMillivolts) }
    }
}

/// The Mac's icon and name, at the top of the Battery and Overview pages.
struct MacHeader: View {
    @EnvironmentObject private var monitor: BatteryMonitor

    var body: some View {
        HStack(spacing: 14) {
            DeviceIcon(modelIdentifier: monitor.macInfo.modelIdentifier, fallbackSymbol: "laptopcomputer")
            VStack(alignment: .leading, spacing: 2) {
                Text(monitor.marketingName ?? "Mac")
                    .font(.title3.weight(.semibold))
                Text([monitor.macInfo.chip, monitor.macInfo.osVersion].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The charger's rows, for the Battery form; the device pages use ChargerCard.
struct ChargerRows: View {
    let adapter: PowerAdapter
    let inputWatts: Double?
    let advice: [BatteryAdvice]

    var body: some View {
        FormRow("Charger", adapter.name ?? (adapter.isWireless ? "Wireless charger" : "Unknown"))
        FormRow("Made by", adapter.manufacturer, hidesWhenEmpty: true)
        FormRow("Agreed power", ChargerCard.agreedText(adapter))
        FormRow("Charger offers", ChargerCheck.profilesText(adapter), hidesWhenEmpty: true)
        FormRow("Drawing now", ChargerCard.drawingText(adapter, inputWatts: inputWatts), hidesWhenEmpty: true)
        ForEach(advice, id: \.message) { AdviceBox(advice: $0) }
    }
}

/// Wording for the Mac's battery, shared by its pages and the panel.
@MainActor
enum MacBatteryText {
    static func status(_ battery: MacBatterySnapshot) -> String {
        if battery.isFullyCharged { return "Fully charged" }
        if battery.isCharging { return "Charging" }
        if battery.isExternalPowerConnected { return "Plugged in, not charging" }
        return "On battery"
    }

    /// The time left with what it's counting to, or the status when nothing is.
    static func timeOrStatus(_ time: BatteryTime?, battery: MacBatterySnapshot) -> String {
        time?.summary ?? status(battery)
    }

    static func timeTitle(_ time: BatteryTime?, battery: MacBatterySnapshot) -> String {
        if case let .untilCharged(_, percent) = time, percent < 100 { return "Time until \(percent)%" }
        if time == .calculating(charging: true) { return "Time until charged" }
        return battery.isCharging ? "Time until full" : "Time until empty"
    }

    static func chargeLimit(_ limit: ChargeLimitStatus) -> String? {
        var parts: [String] = []
        if let percent = limit.macOSLimitPercent { parts.append("\(percent)%") }
        if let level = limit.smcChargeLevelLimit { parts.append("\(level)% (set in firmware)") }
        parts += limit.thirdPartyLimiters.map { "set by \($0)" }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    static func optimizedCharging(_ limit: ChargeLimitStatus) -> String? {
        guard limit.optimizedChargingEnabled else { return nil }
        return limit.optimizedChargingEngaged ? "On (holding charge)" : "On"
    }

    /// The power controller's measurement, else the SMC's.
    static func chargerInputWatts(_ battery: MacBatterySnapshot, monitor: BatteryMonitor) -> Double? {
        battery.chargerInputMilliwatts.map { Double($0) / 1000 } ?? monitor.power.adapterWatts
    }

    static func manufacture(_ battery: MacBatterySnapshot) -> String? {
        if let best = battery.bestManufactureDate { return ManufactureDateText.format(best) }
        guard let week = battery.manufactureWeek else { return nil }
        let month = Calendar.current.monthSymbols[week.month - 1]
        return "Week \(week.week) (\(month)), year not recorded"
    }

    static func age(_ battery: MacBatterySnapshot) -> String? {
        guard let start = battery.bestManufactureDate?.date else { return nil }
        let days = Calendar.current.dateComponents([.day], from: start, to: battery.date).day ?? 0
        return "\(days) days"
    }

    static func date(_ components: DateComponents) -> String? {
        Calendar.current.date(from: components)?.formatted(date: .abbreviated, time: .omitted)
    }
}
