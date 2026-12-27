import CitrusKit
import Combine
import Foundation

struct PowerSample: Identifiable, Equatable {
    let date: Date
    let systemWatts: Double

    var id: Date { date }
}

/// Polls the Mac's battery and SMC and publishes the latest readings.
@MainActor
final class BatteryMonitor: ObservableObject {
    @Published private(set) var battery: MacBatterySnapshot?
    @Published private(set) var power = PowerReadings()
    @Published private(set) var macInfo: MacInfo
    @Published private(set) var marketingName: String?
    /// System power over the last two minutes, for the chart.
    @Published private(set) var powerHistory: [PowerSample] = []
    @Published private(set) var chargeLimit: ChargeLimitStatus?
    @Published private(set) var isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// Share of all CPU cores in use since the previous refresh (0–1).
    @Published private(set) var cpuUsage: Double?
    /// Fan speed and CPU temperature, as of the last refresh.
    @Published private(set) var thermal = ThermalSnapshot()
    /// How long the battery will last or take to charge: the one figure every
    /// page, the menu bar and the alerts show. Nil when nothing's counting down.
    @Published private(set) var batteryTime: BatteryTime?
    private var timeEstimator = BatteryTimeEstimator()
    private var batteryTimeUpdated = Date.distantPast
    /// The gauge refreshes about once a minute; more often would only be noise.
    private static let batteryTimeInterval: TimeInterval = 60
    private var lastCPUTicks: CPUTicks?

    private var timer: Timer?
    private var chargeLimitTimer: Timer?
    private var interval: UpdateInterval
    private var defaultsObserver: AnyCancellable?
    private var powerStateObserver: AnyCancellable?

    /// How far back "Delayed" mode averages power values.
    private static let smoothingWindow: TimeInterval = 30
    private static let historyWindow: TimeInterval = 120

    init() {
        macInfo = MacInfo.read()
        interval = UserDefaults.standard.updateInterval
        refresh()
        schedule()

        defaultsObserver = NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateIntervalIfChanged() }
        powerStateObserver = NotificationCenter.default
            .publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled }
        #if DEBUG
        if ProcessInfo.processInfo.environment["CITRUS_DEBUG_ICON_COLOUR"] == "lowpower" { isLowPowerModeEnabled = true }
        #endif

        Task.detached(priority: .utility) {
            let name = MacInfo.marketingName()
            await MainActor.run { [weak self] in self?.marketingName = name }
        }

        refreshChargeLimit()
        chargeLimitTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshChargeLimit() }
        }
        chargeLimitTimer?.tolerance = 3
    }

    #if DEBUG
    /// Static readings for documentation captures; no hardware reads or timers.
    init(sampleBattery: MacBatterySnapshot, info: MacInfo, name: String,
         power: PowerReadings, history: [PowerSample], limit: ChargeLimitStatus, time: BatteryTime? = nil) {
        self.macInfo = info
        self.battery = sampleBattery
        self.marketingName = name
        self.power = power
        self.powerHistory = history
        self.chargeLimit = limit
        self.interval = .delayed
        self.isLowPowerModeEnabled = false
        self.batteryTime = time ?? BatteryTime(macOS: sampleBattery)
    }
    #endif

    /// Charging policy changes rarely and reading it involves XPC, so it is
    /// polled separately from the live readings, off the main thread.
    func refreshChargeLimit() {
        Task.detached(priority: .utility) {
            let status = ChargeLimitReader.read()
            await MainActor.run { [weak self] in self?.chargeLimit = status }
        }
    }

    /// Highest system power in the last minute.
    var maxSystemWattsLastMinute: Double? {
        let cutoff = Date().addingTimeInterval(-60)
        return powerHistory.filter { $0.date >= cutoff }.map(\.systemWatts).max()
    }

    /// System power to display: averaged in Delayed mode, latest in Fast mode.
    var displayedSystemWatts: Double? {
        guard interval == .delayed else { return power.systemWatts }
        let cutoff = Date().addingTimeInterval(-Self.smoothingWindow)
        let recent = powerHistory.filter { $0.date >= cutoff }.map(\.systemWatts)
        guard !recent.isEmpty else { return power.systemWatts }
        return recent.reduce(0, +) / Double(recent.count)
    }

    func refresh() {
        let battery = MacBatteryReader.read()
        let power = PowerReadings.read()
        // Before `battery` is published: the alerts read it as that arrives.
        updateBatteryTime(battery, systemWatts: power.systemWatts)
        self.battery = battery
        self.power = power
        thermal = ThermalReader.shared.read()
        if let ticks = CPUTicks.read() {
            if let lastCPUTicks { cpuUsage = ticks.usage(since: lastCPUTicks) }
            lastCPUTicks = ticks
        }

        let now = Date()
        if let watts = power.systemWatts {
            powerHistory.append(PowerSample(date: now, systemWatts: watts))
        }
        powerHistory.removeAll { $0.date < now.addingTimeInterval(-Self.historyWindow) }
    }

    /// Set between going to sleep and waking. macOS wakes the Mac briefly in
    /// between, and those readings say nothing about how it's used.
    var isAsleep = false

    /// Teaches the time estimate from the saved power minutes.
    func learnHabits(from minutes: [PowerMinute], sleeps: [DateInterval]) {
        let now = Date()
        timeEstimator.habits = BatteryHabits(minutes: minutes, sleeps: sleeps, now: now)
        timeEstimator.resume(from: minutes, sleeps: sleeps, now: now)
        batteryTimeUpdated = .distantPast
    }

    private func updateBatteryTime(_ battery: MacBatterySnapshot?, systemWatts: Double?) {
        guard !isAsleep else {
            // The figure from before is out of date by now, and the charger may
            // have changed since. Left in place, it could set off an alert.
            if batteryTime != nil { batteryTime = nil }
            return
        }
        let now = Date()
        var estimate: BatteryTime?
        // Just unplugged, the battery can still report itself full.
        if let battery, !(battery.isFullyCharged && battery.isExternalPowerConnected) {
            if let reading = BatteryTimeEstimator.Reading(battery: battery, systemWatts: systemWatts, date: now) {
                timeEstimator.add(reading)
                estimate = timeEstimator.estimate(limitPercent: chargeLimit?.fixedLimitPercent)
            } else {
                estimate = BatteryTime(macOS: battery)
            }
        }
        let isSameCountdown = estimate.map { new in batteryTime.map(new.continues) ?? false } ?? (batteryTime == nil)
        guard !isSameCountdown || now.timeIntervalSince(batteryTimeUpdated) >= Self.batteryTimeInterval else { return }
        batteryTimeUpdated = now
        if batteryTime != estimate { batteryTime = estimate }
    }

    private func schedule() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval.seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        // Lets macOS fire it alongside other wakeups rather than on its own.
        timer?.tolerance = interval.seconds / 10
    }

    private func updateIntervalIfChanged() {
        let latest = UserDefaults.standard.updateInterval
        guard latest != interval else { return }
        interval = latest
        schedule()
    }
}
