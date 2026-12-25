import AppKit
import CitrusKit
import Combine
import Foundation
import os

/// Owns the history database: Auto-Record, manual saves, and the viewer's data.
@MainActor
final class HistoryController: ObservableObject {
    private static let log = Logger(subsystem: "org.citrusbattery.CitrusBattery", category: "History")

    @Published private(set) var devices: [HistoryDevice] = []
    @Published private(set) var entries: [HistoryEntry] = []
    @Published private(set) var entriesLoaded = false
    @Published var selectedDeviceSerial: String? {
        didSet {
            guard oldValue != selectedDeviceSerial else { return }
            entries = []
            reloadEntries()
        }
    }
    private var entriesLoadID = 0
    @Published private var pendingAutoRecord: [String: (id: UUID, enabled: Bool)] = [:]
    @Published private(set) var lastError: String?
    /// Health trend per device serial.
    @Published private(set) var trends: [String: HealthTrend] = [:]
    /// This Mac's sleeps on battery, newest first.
    @Published private(set) var sleepSessions: [SleepSession] = []
    /// Brief wakes during those sleeps, with macOS's reasons, oldest first.
    @Published private(set) var darkWakes: [DarkWake] = []
    /// The last 30 days of power readings and sleeps, for the power chart.
    @Published private(set) var powerMinutes: [PowerMinute] = []
    @Published private(set) var sleepPeriods: [DateInterval] = []

    private let store: HistoryStore?
    private var isTerminating = false
    private weak var monitor: BatteryMonitor?
    private weak var iosDevices: IOSDeviceMonitor?
    private var observers: [AnyCancellable] = []
    /// Last Auto-Record attempt per device serial.
    private var lastAutoRecordAttempt: [String: Date] = [:]
    private let launchDate = Date()
    /// The reading taken as the Mac went to sleep.
    private var sleepReading: (date: Date, battery: MacBatterySnapshot)?
    private var sleepStarted: Date?
    /// The last sleep, waiting for the gauge to refresh after waking.
    private var pendingMeasurement: (sleep: (date: Date, battery: MacBatterySnapshot), wokeAt: Date,
                                     task: Task<Void, Never>)?
    private var powerAggregator = PowerMinuteAggregator()
    /// Set while the system log is being read, so reads never overlap.
    private var readingSystemLog = false
    private var lastSystemLogCheck = Date.distantPast
    private var lastHabitsUpdate = Date()
    private var energyMeter = AppEnergyMeter()
    /// The last hour's readings. Saved totals are by the hour, so an hour from
    /// them could span nearly two; this keeps "the last hour" exact.
    private var recentAppUsage: [(date: Date, usage: [String: AppUsage], onBattery: Bool)] = []
    private var lastEnergyReading = Date.distantPast
    private var energyPowerSource = BatteryUsageInterval()

    init(monitor: BatteryMonitor, iosDevices: IOSDeviceMonitor, store: HistoryStore? = nil) {
        self.monitor = monitor
        self.iosDevices = iosDevices
        do {
            self.store = try store ?? HistoryStore()
        } catch {
            self.store = nil
            lastError = error.localizedDescription
        }
        // Sleeps and wakes saved before Macs were recorded are this Mac's.
        if let serial = thisMacSerial { perform { try $0.claimSleepData(for: serial) } }
        reload()
        observers.append(monitor.$battery
            .compactMap { $0 }
            .sink { [weak self] battery in
                self?.energyPowerSource.observe(onBattery: !battery.isExternalPowerConnected)
                self?.considerAutoRecord(mac: battery)
            })
        // `$power` publishes after `battery` has been updated for the same reading.
        observers.append(monitor.$power
            .sink { [weak self] power in self?.recordPower(power) })
        loadPowerTimeline()
        observers.append(iosDevices.$devices
            .sink { [weak self] devices in
                for device in devices where device.state == .ready {
                    self?.considerAutoRecord(device: device)
                }
            })
        // Posted on the main thread; handled synchronously so the reading is
        // taken before the Mac actually sleeps.
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.publisher(for: NSWorkspace.willSleepNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.willSleep() } })
        observers.append(workspace.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.didWake() } })
    }

    var autoRecordNewDevices: Bool {
        UserDefaults.standard.object(forKey: PreferenceKey.autosaveNewDevices) as? Bool ?? true
    }

    /// This Mac's history key (its serial number).
    var thisMacSerial: String? {
        guard let monitor else { return nil }
        return monitor.macInfo.serialNumber ?? monitor.macInfo.modelIdentifier
    }

    /// Flush the partial power minute before the barrier, then stop live and
    /// deferred callbacks from adding work behind it. No database lock is taken
    /// on the main thread, even if an import is still running.
    func prepareForTermination(then completion: @escaping @MainActor () -> Void) {
        guard !isTerminating else { return }
        if let minute = powerAggregator.flush() { savePowerMinute(minute) }
        isTerminating = true
        observers.removeAll()
        pendingMeasurement?.task.cancel()
        pendingMeasurement = nil
        // Back on the main thread through the run loop, not the main queue,
        // which is busy if quitting began in a main-queue block (see AppDelegate).
        let finish: @Sendable () -> Void = {
            RunLoop.main.perform(inModes: [.common, .modalPanel]) {
                MainActor.assumeIsolated { completion() }
            }
        }
        guard let store else {
            finish()
            return
        }
        store.drain(completion: finish)
    }

    // MARK: Saving

    private func considerAutoRecord(mac battery: MacBatterySnapshot) {
        guard let monitor else { return }
        // Give the marketing name a moment to load so the first entry is labelled well.
        if monitor.marketingName == nil, Date().timeIntervalSince(launchDate) < 30 { return }
        considerAutoRecord(macEntry(battery))
    }

    private func considerAutoRecord(device: TrackedDevice) {
        guard let snapshot = device.snapshot, let battery = snapshot.battery else { return }
        considerAutoRecord(HistoryEntry(device: snapshot, battery: battery))
    }

    /// Auto-Record: at most one attempt an hour per device, skipping same-day duplicates.
    private func considerAutoRecord(_ entry: HistoryEntry) {
        guard store != nil else { return }
        let serial = entry.deviceSerial
        if let last = lastAutoRecordAttempt[serial], Date().timeIntervalSince(last) < AutoRecordPolicy.minimumInterval {
            return
        }
        lastAutoRecordAttempt[serial] = Date()

        let defaultAutoRecord = autoRecordNewDevices
        perform { store in
            let enabled = try store.autoRecord(deviceSerial: serial) ?? defaultAutoRecord
            guard enabled,
                  !AutoRecordPolicy.isDuplicate(entry, of: try store.entries(deviceSerial: serial)) else { return false }
            try store.insertReading(entry)
            return true
        } then: { saved in
            if saved { self.reload() }
        }
    }

    /// Saves the selected device's current reading now (the "Save Now" button),
    /// unless that exact reading was saved already. Falls back to this Mac when
    /// the selected device isn't connected.
    func saveNow() {
        if let serial = selectedDeviceSerial,
           let device = iosDevices?.devices.first(where: { $0.snapshot?.serialNumber == serial || $0.udid == serial }),
           device.state == .ready, let snapshot = device.snapshot, let battery = snapshot.battery {
            save(HistoryEntry(device: snapshot, battery: battery))
            return
        }
        guard let battery = monitor?.battery else { return }
        save(macEntry(battery))
    }

    private func macEntry(_ battery: MacBatterySnapshot) -> HistoryEntry {
        let name = monitor?.marketingName ?? monitor?.macInfo.modelIdentifier ?? "Mac"
        return HistoryEntry(mac: monitor?.macInfo ?? MacInfo.read(), name: name, battery: battery)
    }

    private func save(_ entry: HistoryEntry) {
        perform { try $0.insertReadingIfChanged(entry) } then: { saved in
            guard saved else { return }
            if self.selectedDeviceSerial == nil { self.selectedDeviceSerial = entry.deviceSerial }
            self.reload()
        }
    }

    // MARK: Sleep

    private func willSleep() {
        energyMeter.reset()
        energyPowerSource = BatteryUsageInterval()
        sleepStarted = Date()
        monitor?.isAsleep = true
        let reading = MacBatteryReader.read()
        // A sleep still waiting for the gauge to refresh after the last wake ends
        // here: it takes this reading if the gauge has refreshed since that wake,
        // and otherwise goes unmeasured. Left waiting, it would take a reading
        // from after this sleep too and count this sleep's drain as its own.
        if let pending = pendingMeasurement {
            pending.task.cancel()
            pendingMeasurement = nil
            if let reading, SleepSession.isFresh(reading, before: pending.sleep.battery, wokeAt: pending.wokeAt) {
                finishMeasurement(sleep: pending.sleep, wokeAt: pending.wokeAt, after: reading)
            } else {
                let slept = Self.describe(pending.sleep.date, pending.wokeAt)
                Self.log.notice("Sleep \(slept, privacy: .public) not measured: slept again before the gauge refreshed")
            }
        }
        sleepReading = reading.map { (Date(), $0) }
        if let minute = powerAggregator.flush() { savePowerMinute(minute) }
    }

    /// Measures the sleep once the gauge has refreshed after waking (about once a
    /// minute); until then it still reports the values from before sleep.
    private func didWake() {
        energyMeter.reset()
        energyPowerSource = BatteryUsageInterval()
        lastEnergyReading = .distantPast
        if let start = sleepStarted, Date().timeIntervalSince(start) >= 60 {
            let period = DateInterval(start: start, end: Date())
            perform { try $0.insertSleepPeriod(period) }
            sleepPeriods.append(period)
            // Also pruned with the power minutes, but a Mac that reports no system
            // power never saves any.
            let cutoff = Date().addingTimeInterval(-PowerTimeline.retention)
            sleepPeriods.removeAll { $0.end < cutoff }
        }
        sleepStarted = nil
        monitor?.isAsleep = false
        learnHabits()
        guard let sleep = sleepReading else { return }
        sleepReading = nil
        let wokeAt = Date()
        guard wokeAt.timeIntervalSince(sleep.date) >= SleepSession.minimumDuration else { return }
        let task = Task { [weak self] in
            // The gauge refreshes about once a minute; allow for a slow first refresh.
            var after = MacBatteryReader.read()
            for _ in 0..<60 where !(after.map { SleepSession.isFresh($0, before: sleep.battery, wokeAt: wokeAt) } ?? false) {
                try? await Task.sleep(for: .seconds(5))
                // Cancelled when the Mac sleeps again first (see `willSleep`).
                if Task.isCancelled { return }
                after = MacBatteryReader.read()
            }
            guard let self, !Task.isCancelled else { return }
            self.pendingMeasurement = nil
            guard let after, SleepSession.isFresh(after, before: sleep.battery, wokeAt: wokeAt) else {
                let slept = Self.describe(sleep.date, wokeAt)
                Self.log.notice("Sleep \(slept, privacy: .public) not measured: no fresh reading after waking")
                return
            }
            self.finishMeasurement(sleep: sleep, wokeAt: wokeAt, after: after)
        }
        pendingMeasurement = (sleep, wokeAt, task)
    }

    /// Saves a sleep measured from the readings either side of it.
    private func finishMeasurement(sleep: (date: Date, battery: MacBatterySnapshot), wokeAt: Date,
                                   after: MacBatterySnapshot,
                                   powerLog: (pluggedInOnWaking: Bool, onBatteryThroughout: Bool)? = nil) {
        guard store != nil else { return }
        // On power after sleeping on battery, plugging in may be what woke the Mac;
        // with more charge, the gauge may have revised its estimate rather than
        // charged. macOS's power log tells (reading it takes a second or two).
        if powerLog == nil, !sleep.battery.isExternalPowerConnected,
           after.isExternalPowerConnected || SleepSession.rose(from: sleep.battery, to: after) {
            Task.detached(priority: .utility) {
                let log = WakeLog.read(from: min(sleep.date, wokeAt - SleepSession.pluggedInAllowance))
                // Plugged in just before waking, and not on power earlier in the sleep.
                let plugged = log.map {
                    WakeLog.onBattery($0, until: wokeAt)
                        && !WakeLog.onPower($0, from: sleep.date, to: wokeAt - SleepSession.pluggedInAllowance)
                } ?? false
                // Through to the reading, which can come minutes after waking.
                let throughout = log.map {
                    WakeLog.onBattery($0, from: sleep.date, to: max(wokeAt, after.date))
                } ?? false
                let found = (pluggedInOnWaking: plugged, onBatteryThroughout: throughout)
                await MainActor.run { [weak self] in
                    guard let self, !self.isTerminating else { return }
                    self.finishMeasurement(sleep: sleep, wokeAt: wokeAt, after: after, powerLog: found)
                }
            }
            return
        }
        guard var session = SleepSession(before: sleep.battery, after: after, sleptAt: sleep.date, wokeAt: wokeAt,
                                         pluggedInOnWaking: powerLog?.pluggedInOnWaking ?? false,
                                         onBatteryThroughout: powerLog?.onBatteryThroughout ?? false) else {
            var detail = "power \(sleep.battery.isExternalPowerConnected)/\(after.isExternalPowerConnected), "
                + "capacity \(sleep.battery.currentCapacity ?? -1)→\(after.currentCapacity ?? -1)"
            if let powerLog, after.isExternalPowerConnected, !powerLog.pluggedInOnWaking {
                detail += ", not plugged in just before waking"
            }
            if let powerLog, SleepSession.rose(from: sleep.battery, to: after), !powerLog.onBatteryThroughout {
                detail += ", not on battery all through"
            }
            let slept = Self.describe(sleep.date, wokeAt)
            Self.log.notice("Sleep \(slept, privacy: .public) not measured: \(detail, privacy: .public)")
            return
        }
        session.briefWakes = SleepDrain.briefWakes(during: session, minutes: powerMinutes)
        session.mac = thisMacSerial
        let measured = session
        perform { try $0.insert(measured) } then: { _ in
            self.reloadSleepSessions { self.importWakeLog() }
        }
    }

    private static func describe(_ slept: Date, _ woke: Date) -> String {
        "\(slept.formatted(date: .omitted, time: .standard))–\(woke.formatted(date: .omitted, time: .standard))"
    }

    private func reloadSleepSessions(finally cleanup: @escaping @MainActor () -> Void = {},
                                     then completion: @escaping @MainActor () -> Void = {}) {
        let mac = thisMacSerial
        perform({ store in
            // Only this Mac's: a backup from another Mac may hold its sleeps too.
            let wakes = try store.darkWakes(mac: mac)
            var sessions = try store.sleepSessions(mac: mac)
            let counts = WakeBreakdown.counts(wakes, during: sessions)
            for index in sessions.indices where sessions[index].wakesLogged {
                sessions[index].briefWakes = counts[index]
            }
            return (sessions, wakes)
        }, finally: cleanup) { sessions, wakes in
            self.sleepSessions = sessions
            self.darkWakes = self.sleepPagesOpen > 0 ? wakes : Self.residentWakes(wakes)
            completion()
        }
    }

    /// Every wake ever saved is only needed by the Sleep page; the rest of the
    /// time only recent ones are, for the log imports, which look back about a week.
    private static let residentWakeSpan: TimeInterval = 9 * 86_400
    private var sleepPagesOpen = 0

    private static func residentWakes(_ wakes: [DarkWake]) -> [DarkWake] {
        let cutoff = Date().addingTimeInterval(-residentWakeSpan)
        return wakes.filter { $0.date >= cutoff }
    }

    /// Loads every wake while a Sleep page is showing.
    func sleepPageAppeared() {
        sleepPagesOpen += 1
        if sleepPagesOpen == 1 { reloadSleepSessions() }
    }

    /// Lets go of older wakes once no Sleep page is showing.
    func sleepPageDisappeared() {
        sleepPagesOpen = max(0, sleepPagesOpen - 1)
        if sleepPagesOpen == 0 { darkWakes = Self.residentWakes(darkWakes) }
    }

    /// Saves the reasons for brief wakes during sleeps that macOS's power log
    /// still covers (about a week), since the log itself doesn't last. Sleeps
    /// whose wakes were saved before durations were read are read again.
    private func importWakeLog() {
        let logKept = Date().addingTimeInterval(-8 * 86_400)
        let pending = sleepSessions.filter { session in
            // Older sleeps are beyond the log, so reading it again can't help.
            guard session.end > logKept else { return false }
            guard session.wakesLogged else { return true }
            let wakes = WakeBreakdown.wakes(darkWakes, during: [session])
            return !wakes.isEmpty && wakes.allSatisfy { $0.seconds == nil }
        }
        guard !pending.isEmpty, store != nil else {
            importSystemLogIfDue()
            return
        }
        Task.detached(priority: .background) {
            guard let (wakes, since) = WakeLog.readParsed() else { return }
            // Sessions the log covers from the start.
            guard let since else { return }
            let covered = pending.filter { since <= $0.start }
            guard !covered.isEmpty else { return }
            let inSleeps = WakeBreakdown.wakes(wakes, during: covered)
            await MainActor.run { [weak self] in
                guard let self else { return }
                let mac = self.thisMacSerial
                let tagged = inSleeps.map { wake in
                    var wake = wake
                    wake.mac = mac
                    return wake
                }
                self.perform { try $0.insert(tagged, loggedSessions: covered.map(\.id)) } then: {
                    self.reloadSleepSessions { self.importSystemLogIfDue() }
                }
            }
        }
    }

    /// The system log is read for sleeps that ended this long ago at most; it
    /// usually keeps a few days, depending on how busy the Mac is.
    private static let systemLogReach: TimeInterval = 3 * 86_400
    /// Waiting after waking keeps the read clear of the work macOS does then.
    private static let systemLogDelay: TimeInterval = 3 * 60
    /// On battery the read waits for the charger until a sleep is this old.
    private static let systemLogBatteryGrace: TimeInterval = 12 * 3600

    /// Reads the system log for recent sleeps not yet read, one sleep at a time
    /// at background priority. On battery it waits for the charger, unless a
    /// sleep would otherwise soon fall out of the log.
    private func importSystemLogIfDue() {
        guard !readingSystemLog, store != nil else { return }
        let now = Date()
        let pending = sleepSessions.filter { session in
            session.wakesLogged && !session.appsLogged
                && now.timeIntervalSince(session.end) < Self.systemLogReach
                && now.timeIntervalSince(session.end) > Self.systemLogDelay
                && !WakeBreakdown.wakes(darkWakes, during: [session]).isEmpty
        }
        guard let oldest = pending.map(\.end).min() else { return }
        let charging = monitor?.battery?.isExternalPowerConnected ?? false
        guard charging || now.timeIntervalSince(oldest) > Self.systemLogBatteryGrace else { return }
        readingSystemLog = true
        let wakes = darkWakes
        Task.detached(priority: .background) {
            for session in pending {
                let during = WakeBreakdown.wakes(wakes, during: [session])
                guard let first = during.first, let last = during.last else { continue }
                // Only the span from the first wake to the end of the last, so
                // `log` searches as little as possible. A read that fails or
                // times out isn't retried, so it can't repeat its cost.
                let text = SystemLog.read(from: first.date.addingTimeInterval(-5),
                                          to: last.date.addingTimeInterval((TimeInterval(last.seconds ?? 0) + 10)))
                let annotated = text.map { SystemLog.annotate(during, with: SystemLog.parse($0)) } ?? []
                await MainActor.run { [weak self] in
                    self?.perform { try $0.annotate(annotated, loggedSessions: [session.id], failed: text == nil) }
                }
            }
            await MainActor.run { [weak self] in
                self?.reloadSleepSessions(finally: { self?.readingSystemLog = false })
            }
        }
    }

    /// Counts brief wakes for sessions saved without them while the power readings
    /// still cover them (they're kept for 30 days), so the count outlives them.
    private func fillBriefWakes() {
        var filled = false
        for session in sleepSessions where session.briefWakes == nil {
            guard let count = SleepDrain.briefWakes(during: session, minutes: powerMinutes) else { continue }
            perform { try $0.setBriefWakes(count, forSleepSession: session.id) }
            filled = true
        }
        if filled { reloadSleepSessions() }
    }

    // MARK: Power timeline

    private func recordPower(_ power: PowerReadings) {
        // Readings arrive every few seconds; checking whether the system log is
        // due is cheap, but there's no need to do it more than every 10 minutes.
        if Date().timeIntervalSince(lastSystemLogCheck) > 600 {
            lastSystemLogCheck = Date()
            importSystemLogIfDue()
        }
        // Per-app energy is recorded by the process monitor (processes.sqlite);
        // the history's own app totals fed the retired Energy by App card.
        guard let watts = power.systemWatts else { return }
        let battery = monitor?.battery
        let charge = battery?.powerSource?.chargePercent
            ?? battery?.rawChargeFraction.map { Int(($0 * 100).rounded()) }
        if let minute = powerAggregator.add(watts: watts, at: Date(), chargePercent: charge,
                                            onAdapter: battery?.isExternalPowerConnected ?? true) {
            savePowerMinute(minute)
            if sleepStarted == nil, Date().timeIntervalSince(lastHabitsUpdate) > 3600 { learnHabits() }
        }
    }

    /// Adds each app's energy since the last reading to its hourly total. Reading
    /// every process takes a few milliseconds, once a minute.
    private func recordAppEnergy() {
        let usage = energyMeter.measure().filter { $0.value.joules >= 0.01 || $0.value.cpuSeconds >= 0.01 }
        // A reading covers the minute before it. If the power source changed in
        // that minute, how much was on battery isn't known, so none of it counts
        // as battery use: an undercount rather than a guess.
        let onBattery = energyPowerSource.finish()
        let now = Date()
        perform { try $0.addAppUsage(usage, at: now, onBattery: onBattery) }
        recentAppUsage.append((now, usage, onBattery))
        recentAppUsage.removeAll { now.timeIntervalSince($0.date) > 3600 }
    }

    /// Each app's energy over the period, most first, and when recording began.
    /// Up to an hour comes from the readings in memory, exactly; longer from the
    /// saved hourly totals, from the start of the hour containing `date`.
    func appEnergy(period: AppEnergyPeriod, onBatteryOnly: Bool) async -> (apps: [(app: String, usage: AppUsage)], since: Date?) {
        let date = Date().addingTimeInterval(-period.duration)
        if period.usesRecentReadings {
            var totals: [String: AppUsage] = [:]
            let readings = recentAppUsage.filter { $0.date > date && (!onBatteryOnly || $0.onBattery) }
            for reading in readings {
                for (app, usage) in reading.usage { totals[app, default: AppUsage()] = totals[app, default: AppUsage()] + usage }
            }
            // Each reading covers the minute before it.
            let since = recentAppUsage.first.map { $0.date.addingTimeInterval(-60) }
            return (totals.map { (app: $0.key, usage: $0.value) }, since)
        }
        return await read { store in
            let rows = try store.appUsage(since: date)
            let apps = rows.map { (app: $0.app, usage: onBatteryOnly ? $0.onBattery : $0.total) }
            return (apps: apps, since: try store.appUsageStart())
        } ?? (apps: [], since: nil)
    }

    private func savePowerMinute(_ minute: PowerMinute) {
        perform { try $0.insert(minute) }
        PowerTimeline.record(minute, in: &powerMinutes)
        let cutoff = Date().addingTimeInterval(-PowerTimeline.retention)
        if let first = powerMinutes.first, first.start < cutoff {
            powerMinutes.removeAll { $0.start < cutoff }
            sleepPeriods.removeAll { $0.end < cutoff }
        }
    }

    private func loadPowerTimeline() {
        let since = Date().addingTimeInterval(-PowerTimeline.retention)
        perform { store in
            try (store.powerMinutes(since: since), store.sleepPeriods(since: since))
        } then: { minutes, periods in
            // Readings may have arrived while the initial load was queued.
            let liveMinutes = self.powerMinutes.filter { $0.start >= (minutes.last?.start ?? .distantPast) }
            let livePeriods = self.sleepPeriods.filter { $0.start > (periods.last?.start ?? .distantPast) }
            self.powerMinutes = minutes
            for minute in liveMinutes {
                PowerTimeline.record(minute, in: &self.powerMinutes)
            }
            self.sleepPeriods = periods + livePeriods
            self.learnHabits()
            self.reloadSleepSessions {
                self.fillBriefWakes()
                self.importWakeLog()
            }
        }
    }

    /// Keeps the time estimate up to date with how the Mac is used.
    private func learnHabits() {
        lastHabitsUpdate = Date()
        monitor?.learnHabits(from: powerMinutes, sleeps: sleepPeriods)
    }

    // MARK: Editing

    func delete(ids: Set<Int64>) {
        guard entriesLoaded, !ids.isEmpty, ids.isSubset(of: Set(entries.map(\.id))) else { return }
        perform { try $0.delete(ids: ids) } then: { self.reload() }
    }

    func deleteAllForSelectedDevice() {
        guard entriesLoaded, let serial = selectedDeviceSerial else { return }
        perform { try $0.deleteAll(deviceSerial: serial) } then: {
            if self.selectedDeviceSerial == serial { self.selectedDeviceSerial = nil }
            self.reload()
        }
    }

    func setAutoRecord(_ enabled: Bool, for serial: String) {
        let id = UUID()
        pendingAutoRecord[serial] = (id, enabled)
        perform({ try $0.setAutoRecord(enabled, deviceSerial: serial) }, finally: {
            if self.pendingAutoRecord[serial]?.id == id { self.pendingAutoRecord[serial] = nil }
        }) {
            if let index = self.devices.firstIndex(where: { $0.serial == serial }) {
                self.devices[index].autoRecord = enabled
            }
        }
    }

    /// Auto-Record state for a device, falling back to the default for new devices.
    func autoRecord(for serial: String) -> Bool {
        pendingAutoRecord[serial]?.enabled ?? devices.first { $0.serial == serial }?.autoRecord ?? autoRecordNewDevices
    }

    // MARK: Backup

    func exportBackup() async -> Data? {
        await read { try $0.exportBackup() }
    }

    /// File access and the whole import run on the database queue, so periodic
    /// saves and UI actions wait there without taking the lock on the main thread.
    func importBackup(from url: URL) async -> HistoryStore.BackupImport? {
        let mac = thisMacSerial
        let result = await read { store in
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            return try store.importBackup(Data(contentsOf: url), mac: mac)
        }
        reload()
        return result
    }

    func importCoconutBatteryBackup(from url: URL) async -> Int? {
        let result = await read { store in
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            return try store.importEntries(CoconutBatteryBackup.entries(from: Data(contentsOf: url)))
        }
        reload()
        return result
    }

    private func finish<T>(_ result: Result<T, Error>) -> T? {
        switch result {
        case let .success(value): return value
        case let .failure(error):
            lastError = error.localizedDescription
            return nil
        }
    }

    func reportError(_ message: String) {
        lastError = message
    }

    func clearError() {
        lastError = nil
    }

    // MARK: Loading

    func reload() {
        reloadSleepSessions()
        let defaultAutoRecord = autoRecordNewDevices
        perform { store in
            let devices = try store.devices(defaultAutoRecord: defaultAutoRecord)
            var trends: [String: HealthTrend] = [:]
            for device in devices {
                trends[device.serial] = HealthForecast.trend(entries: try store.entries(deviceSerial: device.serial))
            }
            return (devices, trends)
        } then: { devices, trends in
            self.devices = devices
            self.trends = trends
            if self.selectedDeviceSerial == nil || !devices.contains(where: { $0.serial == self.selectedDeviceSerial }) {
                self.selectedDeviceSerial = devices.first(where: { $0.serial == self.thisMacSerial })?.serial ?? devices.first?.serial
            } else {
                self.reloadEntries()
            }
        }
    }

    private func reloadEntries() {
        entriesLoadID += 1
        let loadID = entriesLoadID
        entriesLoaded = false
        guard let serial = selectedDeviceSerial else {
            entries = []
            return
        }
        perform { try $0.entries(deviceSerial: serial) } then: { entries in
            guard self.selectedDeviceSerial == serial, self.entriesLoadID == loadID else { return }
            self.entries = entries
            self.entriesLoaded = true
        }
    }

    private func perform<T: Sendable>(_ body: @escaping @Sendable (HistoryStore) throws -> T,
                                     finally cleanup: @escaping @MainActor () -> Void = {},
                                     then completion: @escaping @MainActor (T) -> Void = { _ in }) {
        guard let store, !isTerminating else { cleanup(); return }
        store.enqueue(body) { [weak self] result in
            // The main queue runs these strictly in the order the work finished,
            // which separate tasks don't promise.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    defer { cleanup() }
                    guard let value = self.finish(result) else { return }
                    completion(value)
                }
            }
        }
    }

    private func read<T: Sendable>(_ body: @escaping @Sendable (HistoryStore) throws -> T) async -> T? {
        guard let store, !isTerminating else { return nil }
        let result = await withCheckedContinuation { continuation in
            store.enqueue(body) { continuation.resume(returning: $0) }
        }
        return finish(result)
    }
}
