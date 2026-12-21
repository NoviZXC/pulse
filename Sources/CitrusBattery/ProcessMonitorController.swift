import AppKit
import CitrusKit
import Foundation
import os
import UserNotifications

/// Pulse's process monitor: every 10 seconds reads what each app used, saves it,
/// applies the rules and notifies about what breaks them. The reading, rules and
/// saving run on a utility queue; settings are read on the main actor each time.
@MainActor
final class ProcessMonitorController: ObservableObject {
    nonisolated static let interval: TimeInterval = 10
    /// How often to look for new macOS CPU limit reports.
    nonisolated static let reportScanInterval: TimeInterval = 600

    /// Bumped after each reading is saved, so open views know to reload.
    @Published private(set) var revision = 0
    let store: ProcessStore?

    private let worker: Worker?
    private weak var battery: BatteryMonitor?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var scanningReports = false
    private var lastReportScan = Date.distantPast
    private var throttle = NotificationThrottle()
    private let center: UNUserNotificationCenter? =
        Bundle.main.bundleIdentifier != nil ? UNUserNotificationCenter.current() : nil
    private static let log = Logger(subsystem: "io.github.novizxc.Pulse", category: "Processes")

    init(battery: BatteryMonitor, store: ProcessStore? = ProcessMonitorController.openStore()) {
        self.battery = battery
        self.store = store
        worker = store.map(Worker.init)
    }

    /// The store on disk, or one in memory if that can't be opened (the monitor
    /// still works, it just forgets on quit).
    static func openStore() -> ProcessStore? {
        do {
            return try ProcessStore()
        } catch {
            log.error("Couldn't open the process store: \(error.localizedDescription, privacy: .public)")
            return try? ProcessStore(url: nil)
        }
    }

    func start() {
        guard timer == nil, worker != nil else { return }
        if UserDefaults.standard.processAlertsEnabled { requestAuthorization() }
        tick()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Save the minute in progress before sleeping or quitting; readings after
        // waking start a new one.
        let flush: @Sendable (Notification) -> Void = { [worker] _ in worker?.flush() }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: nil, using: flush))
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil, using: flush))
    }

    /// Clears saved app activity (Settings → Data), then refreshes the pages.
    func clearActivity() {
        guard let store else { return }
        Task.detached(priority: .userInitiated) {
            try? store.clearActivity()
            await MainActor.run { self.revision &+= 6 }
        }
    }

    func requestAuthorization() {
        guard let center else { return }
        Task { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
    }

    private func tick() {
        guard let worker else { return }
        let defaults = UserDefaults.standard
        let settings = defaults.processRuleSettings
        let onBattery = battery?.battery.map { !$0.isExternalPowerConnected } ?? false
        Task.detached(priority: .utility) {
            let events = worker.read(settings: settings, onBattery: onBattery)
            await MainActor.run { [weak self] in self?.handle(events) }
        }
        // Reading the reports can take a while the first time; it runs apart from
        // the readings so it can't delay them.
        if !scanningReports, Date().timeIntervalSince(lastReportScan) >= Self.reportScanInterval {
            scanningReports = true
            lastReportScan = Date()
            Task.detached(priority: .background) {
                worker.scanReports()
                await MainActor.run { [weak self] in self?.scanningReports = false }
            }
        }
    }

    private func handle(_ events: [ProcessEvent]) {
        revision &+= 1
        let defaults = UserDefaults.standard
        guard defaults.processAlertsEnabled else { return }
        let ignored = Set(defaults.processIgnoredApps)
        for event in events where throttle.shouldNotify(event, ignored: ignored) {
            post(event)
        }
    }

    private func post(_ event: ProcessEvent) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        let name = AppIdentity.name(event.app)
        switch event.kind {
        case .sustainedCPU:
            content.title = "\(name) is using a lot of CPU"
            content.body = String(format: "%.1f cores on average for the last %d minutes.", event.value,
                                  Int(UserDefaults.standard.processRuleSettings.cpuWindow / 60))
        case .batteryEnergy:
            content.title = "\(name) is draining the battery"
            content.body = String(format: "%.1f W on average for the last %d minutes on battery.", event.value,
                                  Int(UserDefaults.standard.processRuleSettings.energyWindow / 60))
        case .sleepBlock:
            content.title = "\(name) is keeping the Mac awake"
            content.body = "For \(Int(event.value)) minutes" + (event.detail.map { ": \($0)" } ?? ".")
        case .spike, .systemReport:
            return
        }
        content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// Reading state, guarded by a lock: readings come from detached tasks, and
    /// `flush` from sleep and quit notifications.
    private final class Worker: @unchecked Sendable {
        private let store: ProcessStore
        private let lock = NSLock()
        private var meter = AppEnergyMeter()
        private var engine: ProcessRuleEngine
        private var lastReading: Date?
        /// Readings in the current clock minute: the rules see every 10-second
        /// reading, the store one row per app per minute.
        private var pending: [String: AppUsage] = [:]
        private var pendingInterval: TimeInterval = 0
        private var pendingOnBattery = true
        private var pendingMinute: Int64?
        /// Sums of this minute's fan and CPU temperature readings, and how many.
        private var pendingFan: (sum: Double, count: Int) = (0, 0)
        private var pendingCPU: (sum: Double, count: Int) = (0, 0)

        init(store: ProcessStore) {
            self.store = store
            engine = ProcessRuleEngine(reportedBlockers: (try? store.reportedBlockers()) ?? [])
        }

        func read(settings: ProcessRuleSettings, onBattery: Bool) -> [ProcessEvent] {
            lock.lock()
            defer { lock.unlock() }
            let now = Date()
            engine.settings = settings
            let usage = meter.measure()
            let interval = lastReading.map { now.timeIntervalSince($0) } ?? 0
            lastReading = now
            // The first reading has nothing to compare with.
            guard interval > 0 else { return [] }
            let blockers = SleepBlockers.current(now: now)
            let reported = engine.reportedBlockers
            let events = engine.observe(usage, interval: interval, at: now, onBattery: onBattery, blockers: blockers)
            if engine.reportedBlockers != reported { try? store.setReportedBlockers(engine.reportedBlockers) }

            let minute = Int64(now.timeIntervalSince1970) / 60
            if interval > ProcessRuleEngine.maximumGap {
                // After sleep: what was pending belongs before it, and this
                // reading spans the gap, so it isn't saved.
                flushLocked()
            } else {
                if let pendingMinute, pendingMinute != minute { flushLocked() }
                for (app, used) in usage { pending[app, default: AppUsage()] = pending[app, default: AppUsage()] + used }
                pendingInterval += interval
                pendingOnBattery = pendingOnBattery && onBattery
                pendingMinute = minute
                let thermal = ThermalReader.shared.read()
                if let rpm = thermal.fan?.rpm { pendingFan = (pendingFan.sum + rpm, pendingFan.count + 1) }
                if let celsius = thermal.cpuCelsius { pendingCPU = (pendingCPU.sum + celsius, pendingCPU.count + 1) }
            }
            try? store.insert(events)
            return events
        }

        /// Saves the minute in progress.
        func flush() {
            lock.lock()
            defer { lock.unlock() }
            flushLocked()
        }

        private func flushLocked() {
            if let pendingMinute, pendingInterval > 0 {
                let start = Date(timeIntervalSince1970: Double(pendingMinute * 60))
                try? store.record(pending, interval: pendingInterval, at: start, onBattery: pendingOnBattery)
                try? store.recordThermal(at: start, fan: pendingFan, cpu: pendingCPU)
            }
            pendingFan = (0, 0)
            pendingCPU = (0, 0)
            pending = [:]
            pendingInterval = 0
            pendingOnBattery = true
            pendingMinute = nil
        }

        func scanReports() {
            guard let seen = try? store.seenReports() else { return }
            try? store.recordReports(CPUResourceReport.newReports(seen: seen))
        }
    }
}

extension UserDefaults {
    var processAlertsEnabled: Bool {
        object(forKey: PreferenceKey.processAlertsEnabled) as? Bool ?? true
    }

    var processIgnoredApps: [String] {
        get { stringArray(forKey: PreferenceKey.processIgnoredApps) ?? [] }
        set { set(newValue, forKey: PreferenceKey.processIgnoredApps) }
    }

    var processRuleSettings: ProcessRuleSettings {
        var settings = ProcessRuleSettings()
        if let cores = object(forKey: PreferenceKey.processCPUCores) as? Double { settings.cpuCores = cores }
        if let minutes = object(forKey: PreferenceKey.processCPUMinutes) as? Double { settings.cpuWindow = minutes * 60 }
        if let watts = object(forKey: PreferenceKey.processBatteryWatts) as? Double { settings.batteryWatts = watts }
        if let minutes = object(forKey: PreferenceKey.processSleepMinutes) as? Double { settings.sleepBlockMinutes = minutes }
        if let cores = object(forKey: PreferenceKey.processSpikeCores) as? Double { settings.spikeCores = cores }
        return settings
    }
}
