import Foundation
import SQLite3

// Pulse's process monitor: what each app used every few seconds, rules that
// flag heavy use, and a store that keeps the readings.

// MARK: Events

/// Something worth knowing about an app's use.
public struct ProcessEvent: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
        /// Averaged more than the core threshold over the CPU window.
        case sustainedCPU
        /// Averaged more than the power threshold over the energy window, on battery.
        case batteryEnergy
        /// Kept the Mac from sleeping for longer than the threshold.
        case sleepBlock
        /// A short burst above the spike threshold. Recorded, never notified.
        case spike
        /// macOS's own CPU limit report (a .cpu_resource.diag file).
        case systemReport

        /// Whether the event can raise a notification.
        public var notifies: Bool { self != .spike && self != .systemReport }
    }

    public var date: Date
    /// The app, by path (see `AppEnergyMeter.owner(of:)`), or the executable path for system reports.
    public var app: String
    public var kind: Kind
    /// Cores for CPU events and spikes, watts for energy, minutes for sleep blocks.
    public var value: Double
    public var detail: String?

    public var id: String { "\(date.timeIntervalSince1970)|\(app)|\(kind.rawValue)" }

    public init(date: Date, app: String, kind: Kind, value: Double, detail: String? = nil) {
        self.date = date
        self.app = app
        self.kind = kind
        self.value = value
        self.detail = detail
    }
}

// MARK: Rules

public struct ProcessRuleSettings: Sendable, Equatable {
    /// Average cores over `cpuWindow` that counts as sustained use.
    public var cpuCores: Double = 1
    public var cpuWindow: TimeInterval = 5 * 60
    /// Average watts over `energyWindow`, on battery.
    public var batteryWatts: Double = 3
    public var energyWindow: TimeInterval = 15 * 60
    /// How long an app may keep the Mac awake.
    public var sleepBlockMinutes: Double = 30
    /// Cores averaged over one reading that count as a spike.
    public var spikeCores: Double = 2

    public init() {}
}

/// Applies the rules to each reading. An app that breaks a rule is flagged once,
/// then not again until its use falls back below the threshold (to 80% of it, so
/// hovering at the limit doesn't flag it over and over).
public struct ProcessRuleEngine {
    private struct Reading {
        var end: Date
        var interval: TimeInterval
        var onBattery: Bool
        var usage: [String: AppUsage]
    }

    public var settings: ProcessRuleSettings
    private var readings: [Reading] = []
    /// Apps flagged for a rule and not yet back below its threshold. Kept across
    /// sleep, so an app still busy after waking isn't flagged a second time.
    private var flagged: Set<String> = []
    /// When each app last had a spike recorded.
    private var lastSpike: [String: Date] = [:]
    /// Apps whose sleep assertion was reported and which still hold one.
    public private(set) var reportedBlockers: Set<String>
    /// Longest gap between readings that still counts as continuous. Longer means
    /// the Mac slept or Pulse was held back, and the windows start over.
    public static let maximumGap: TimeInterval = 120
    /// At most one spike per app in this long, so use hovering around the
    /// threshold doesn't fill the history.
    static let spikeCooldown: TimeInterval = 300

    /// `reportedBlockers`: apps already reported for keeping the Mac awake, as
    /// saved before Pulse last quit, so they aren't reported again on launch.
    public init(settings: ProcessRuleSettings = ProcessRuleSettings(), reportedBlockers: Set<String> = []) {
        self.settings = settings
        self.reportedBlockers = reportedBlockers
    }

    /// Forgets readings, as after sleep: windows only cover time the Mac was awake
    /// and watched. Flags stay, and clear once a full window shows the app below
    /// its threshold.
    public mutating func reset() {
        readings = []
    }

    /// The events `usage` (what each app used in the `interval` ending at `now`)
    /// and the current sleep blockers bring about.
    public mutating func observe(_ usage: [String: AppUsage], interval: TimeInterval, at now: Date,
                                 onBattery: Bool, blockers: [SleepBlocker] = []) -> [ProcessEvent] {
        var events: [ProcessEvent] = []
        let continuous = interval > 0 && interval <= Self.maximumGap
        if continuous {
            readings.append(Reading(end: now, interval: interval, onBattery: onBattery, usage: usage))
        } else {
            reset()
        }
        let keep = max(settings.cpuWindow, settings.energyWindow)
        readings.removeAll { now.timeIntervalSince($0.end) >= keep }

        // Spikes: one reading's average, at most one per app per cooldown.
        if continuous {
            for (app, used) in usage where used.cpuSeconds / interval > settings.spikeCores {
                if let last = lastSpike[app], now.timeIntervalSince(last) < Self.spikeCooldown { continue }
                lastSpike[app] = now
                events.append(ProcessEvent(date: now, app: app, kind: .spike, value: used.cpuSeconds / interval))
            }
            lastSpike = lastSpike.filter { now.timeIntervalSince($0.value) < Self.spikeCooldown }
        }

        // Sustained CPU and battery energy: averages over full windows.
        if let (apps, span) = totals(over: settings.cpuWindow, now: now, batteryOnly: false) {
            for (app, used) in apps {
                check(.sustainedCPU, app: app, value: used.cpuSeconds / span, threshold: settings.cpuCores,
                      now: now, into: &events)
            }
            for app in flaggedApps(.sustainedCPU) where apps[app] == nil { flagged.remove(key(.sustainedCPU, app)) }
        }
        if let (apps, span) = totals(over: settings.energyWindow, now: now, batteryOnly: true) {
            for (app, used) in apps {
                check(.batteryEnergy, app: app, value: used.joules / span, threshold: settings.batteryWatts,
                      now: now, into: &events)
            }
            for app in flaggedApps(.batteryEnergy) where apps[app] == nil { flagged.remove(key(.batteryEnergy, app)) }
        } else if !onBattery {
            // Plugged in: battery energy starts over.
            for app in flaggedApps(.batteryEnergy) { flagged.remove(key(.batteryEnergy, app)) }
        }

        // Sleep blockers: each app once while it keeps holding an assertion.
        // Keeping only the display on (video) is what watching something needs, not a problem.
        let holding = blockers.filter { !$0.keepsDisplayOn }
        reportedBlockers.formIntersection(holding.map(\.owner))
        for blocker in holding where !reportedBlockers.contains(blocker.owner) {
            let minutes = now.timeIntervalSince(blocker.since) / 60
            guard minutes >= settings.sleepBlockMinutes else { continue }
            reportedBlockers.insert(blocker.owner)
            events.append(ProcessEvent(date: now, app: blocker.owner, kind: .sleepBlock, value: minutes,
                                       detail: blocker.reason ?? blocker.process))
        }
        return events
    }

    /// Each app's use over the last `window`, and the span the readings cover,
    /// or nil unless they cover nearly all of it (and, `batteryOnly`, all on battery).
    private func totals(over window: TimeInterval, now: Date, batteryOnly: Bool)
        -> ([String: AppUsage], TimeInterval)? {
        let recent = readings.filter { now.timeIntervalSince($0.end) < window }
        let span = recent.reduce(0) { $0 + $1.interval }
        guard span >= window * 0.95, !batteryOnly || recent.allSatisfy(\.onBattery) else { return nil }
        var apps: [String: AppUsage] = [:]
        for reading in recent {
            for (app, used) in reading.usage { apps[app, default: AppUsage()] = apps[app, default: AppUsage()] + used }
        }
        return (apps, span)
    }

    private func key(_ kind: ProcessEvent.Kind, _ app: String) -> String { "\(kind.rawValue)|\(app)" }

    private func flaggedApps(_ kind: ProcessEvent.Kind) -> [String] {
        let prefix = kind.rawValue + "|"
        return flagged.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }

    private mutating func check(_ kind: ProcessEvent.Kind, app: String, value: Double, threshold: Double,
                                now: Date, into events: inout [ProcessEvent]) {
        let key = key(kind, app)
        if flagged.contains(key) {
            if value < threshold * 0.8 { flagged.remove(key) }
        } else if value > threshold {
            flagged.insert(key)
            events.append(ProcessEvent(date: now, app: app, kind: kind, value: value))
        }
    }
}

/// Which events become notifications: at most one per app per `interval`, and
/// none for ignored apps or kinds that only get recorded.
public struct NotificationThrottle: Sendable {
    public var interval: TimeInterval
    private var lastNotified: [String: Date] = [:]

    public init(interval: TimeInterval = 3600) {
        self.interval = interval
    }

    public mutating func shouldNotify(_ event: ProcessEvent, ignored: Set<String>) -> Bool {
        guard event.kind.notifies, !ignored.contains(event.app) else { return false }
        if let last = lastNotified[event.app], event.date.timeIntervalSince(last) < interval { return false }
        lastNotified[event.app] = event.date
        return true
    }
}

// MARK: System reports

/// A CPU limit report macOS wrote to /Library/Logs/DiagnosticReports.
public enum CPUResourceReport {
    public static let directories = [
        URL(fileURLWithPath: "/Library/Logs/DiagnosticReports"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports"),
    ]

    /// The report's event: when it began, the executable, and its average CPU in cores.
    public static func parse(_ text: String) -> ProcessEvent? {
        var fields: [String: String] = [:]
        // The header is short; the stack samples after it can run to thousands of lines.
        for line in text.split(separator: "\n", maxSplits: 60, omittingEmptySubsequences: false).prefix(60) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            if fields[name] == nil {
                fields[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        guard fields["Event"] == "cpu usage", let path = fields["Path"],
              let dateText = fields["Date/Time"], let date = dateFormatter.date(from: dateText) else { return nil }
        // "90 seconds cpu time over 101 seconds (89% cpu average), exceeding limit of 50% cpu over 180 seconds"
        let cpu = fields["CPU"] ?? ""
        var cores = 0.0
        if let open = cpu.range(of: "("), let percent = cpu.range(of: "% cpu average"),
           open.upperBound <= percent.lowerBound, let value = Double(cpu[open.upperBound..<percent.lowerBound]) {
            cores = value / 100
        }
        // A widget or helper inside an app counts as the app, as in the readings.
        return ProcessEvent(date: date, app: AppEnergyMeter.appPath(containing: path), kind: .systemReport,
                            value: cores, detail: cpu.isEmpty ? nil : cpu)
    }

    /// Reports in `directories` not in `seen`, by file name, with their event or
    /// nil when the file isn't a CPU report Pulse can read (so it's still marked seen).
    public static func newReports(seen: Set<String>, in directories: [URL] = directories)
        -> [(file: String, event: ProcessEvent?)] {
        var result: [(file: String, event: ProcessEvent?)] = []
        for directory in directories {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            for file in files where file.hasSuffix(".cpu_resource.diag") && !seen.contains(file) {
                // The header is in the first few kilobytes; the rest is stack samples.
                let handle = FileHandle(forReadingAtPath: directory.appendingPathComponent(file).path)
                let data = (try? handle?.read(upToCount: 16_384)) ?? nil
                try? handle?.close()
                result.append((file, data.flatMap { parse(String(decoding: $0, as: UTF8.self)) }))
            }
        }
        return result
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS Z"
        return formatter
    }()
}

// MARK: Store

public enum ProcessStoreError: Error, LocalizedError, Equatable {
    case sqlite(String)
    public var errorDescription: String? {
        if case let .sqlite(message) = self { return "Process history: \(message)" }
        return nil
    }
}

/// An app's use over a period.
public struct ProcessTotal: Sendable, Equatable {
    public var app: String
    public var cpuSeconds: Double
    public var joules: Double
}

/// One point of an app's chart.
public struct ProcessPoint: Sendable, Equatable {
    public var start: Date
    public var cores: Double
    public var watts: Double
}

/// Fan speed and CPU temperature averaged over a chart bucket; nil where the
/// Mac has no fan or the sensor gave nothing.
public struct ThermalPoint: Sendable, Equatable {
    public var start: Date
    public var fanRPM: Double?
    public var cpuCelsius: Double?

    public init(start: Date, fanRPM: Double?, cpuCelsius: Double?) {
        self.start = start
        self.fanRPM = fanRPM
        self.cpuCelsius = cpuCelsius
    }
}

/// SQLite store for the process monitor, separate from the battery history:
/// readings (a minute each, as Pulse saves them) for `detailRetention`, hourly
/// totals for `hourlyRetention`, events, and which system reports were read.
public final class ProcessStore: @unchecked Sendable {
    public static let detailRetention: TimeInterval = 7 * 86_400
    public static let hourlyRetention: TimeInterval = 90 * 86_400
    /// Readings of apps using less than this (1% of a core, 50 mW) aren't kept,
    /// so the dozens of idle processes don't fill the store. Hourly totals
    /// still count everything.
    public static let minimumCores = 0.01
    public static let minimumWatts = 0.05

    private var db: OpaquePointer?
    private let lock = NSLock()
    private var appIDs: [String: Int64] = [:]

    /// `~/Library/Application Support/Pulse/processes.sqlite`.
    public static var defaultURL: URL {
        HistoryStore.defaultURL.deletingLastPathComponent().appendingPathComponent("processes.sqlite")
    }

    /// Opens (creating if needed) the store at `url`, or in memory when nil.
    public init(url: URL? = ProcessStore.defaultURL) throws {
        if let url {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        let path = url?.path ?? ":memory:"
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
            == SQLITE_OK else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open \(path)"
            sqlite3_close(db)
            throw ProcessStoreError.sqlite(message)
        }
        try execute("""
            PRAGMA journal_mode = WAL;
            CREATE TABLE IF NOT EXISTS apps (id INTEGER PRIMARY KEY, path TEXT NOT NULL UNIQUE);
            CREATE TABLE IF NOT EXISTS samples (
                time INTEGER NOT NULL, app INTEGER NOT NULL, interval REAL NOT NULL,
                cpu_seconds REAL NOT NULL, joules REAL NOT NULL, on_battery INTEGER NOT NULL,
                PRIMARY KEY (time, app)) WITHOUT ROWID;
            CREATE INDEX IF NOT EXISTS samples_app ON samples (app, time);
            CREATE TABLE IF NOT EXISTS hours (
                hour INTEGER NOT NULL, app INTEGER NOT NULL,
                cpu_seconds REAL NOT NULL, joules REAL NOT NULL,
                PRIMARY KEY (hour, app)) WITHOUT ROWID;
            CREATE TABLE IF NOT EXISTS events (
                time REAL NOT NULL, app TEXT NOT NULL, kind TEXT NOT NULL, value REAL NOT NULL, detail TEXT);
            CREATE INDEX IF NOT EXISTS events_time ON events (time);
            CREATE TABLE IF NOT EXISTS seen_reports (file TEXT PRIMARY KEY);
            CREATE TABLE IF NOT EXISTS reported_blockers (app TEXT PRIMARY KEY);
            DROP TABLE IF EXISTS thermal;
            CREATE TABLE IF NOT EXISTS thermal_minutes (
                time INTEGER PRIMARY KEY, fan_sum REAL NOT NULL DEFAULT 0, fan_count INTEGER NOT NULL DEFAULT 0,
                cpu_sum REAL NOT NULL DEFAULT 0, cpu_count INTEGER NOT NULL DEFAULT 0);
            """)
    }

    deinit { sqlite3_close(db) }

    // MARK: Writing

    /// Saves what each app used in the `interval` ending at `date`, adds it to the
    /// hourly totals, and drops readings past their retention.
    public func record(_ usage: [String: AppUsage], interval: TimeInterval, at date: Date, onBattery: Bool) throws {
        guard interval > 0 else { return }
        let kept = Set(usage.filter {
            $0.value.cpuSeconds / interval >= Self.minimumCores || $0.value.joules / interval >= Self.minimumWatts
        }.keys)
        let time = Int64(date.timeIntervalSince1970.rounded())
        let hour = time / 3600 * 3600
        try locked {
            try execute("BEGIN")
            do {
                let sample = try prepare("""
                    INSERT OR REPLACE INTO samples (time, app, interval, cpu_seconds, joules, on_battery)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """)
                defer { sqlite3_finalize(sample) }
                let total = try prepare("""
                    INSERT INTO hours (hour, app, cpu_seconds, joules) VALUES (?, ?, ?, ?)
                    ON CONFLICT(hour, app) DO UPDATE SET
                        cpu_seconds = cpu_seconds + excluded.cpu_seconds, joules = joules + excluded.joules
                    """)
                defer { sqlite3_finalize(total) }
                for (app, used) in usage {
                    let id = try appID(app)
                    sqlite3_reset(total)
                    sqlite3_bind_int64(total, 1, hour)
                    sqlite3_bind_int64(total, 2, id)
                    sqlite3_bind_double(total, 3, used.cpuSeconds)
                    sqlite3_bind_double(total, 4, used.joules)
                    try step(total)
                    guard kept.contains(app) else { continue }
                    sqlite3_reset(sample)
                    sqlite3_bind_int64(sample, 1, time)
                    sqlite3_bind_int64(sample, 2, id)
                    sqlite3_bind_double(sample, 3, interval)
                    sqlite3_bind_double(sample, 4, used.cpuSeconds)
                    sqlite3_bind_double(sample, 5, used.joules)
                    sqlite3_bind_int(sample, 6, onBattery ? 1 : 0)
                    try step(sample)
                }
                try pruneLocked(before: date)
                try execute("COMMIT")
            } catch {
                try? execute("ROLLBACK")
                // Apps inserted in the rolled-back transaction don't exist any more.
                appIDs.removeAll()
                throw error
            }
        }
    }

    /// Drops readings older than `detailRetention`, and hourly totals and events
    /// older than `hourlyRetention`, before `date`.
    /// Deletes every reading, total, event and fan reading; keeps which system
    /// reports were read and which blockers were reported, so neither comes back.
    public func clearActivity() throws {
        try locked {
            try execute("BEGIN")
            do {
                try execute("DELETE FROM samples; DELETE FROM hours; DELETE FROM events; DELETE FROM thermal_minutes;")
                try execute("COMMIT")
            } catch {
                try? execute("ROLLBACK")
                throw error
            }
        }
    }

    public func prune(before date: Date) throws {
        try locked { try pruneLocked(before: date) }
    }

    private var lastAppPrune: Date?

    private func pruneLocked(before date: Date) throws {
        try withStatement("DELETE FROM samples WHERE time < ?") {
            sqlite3_bind_int64($0, 1, Int64(date.timeIntervalSince1970 - Self.detailRetention))
        }
        try withStatement("DELETE FROM thermal_minutes WHERE time < ?") {
            sqlite3_bind_int64($0, 1, Int64(date.timeIntervalSince1970 - Self.detailRetention))
        }
        try withStatement("DELETE FROM hours WHERE hour < ?") {
            sqlite3_bind_int64($0, 1, Int64(date.timeIntervalSince1970 - Self.hourlyRetention))
        }
        try withStatement("DELETE FROM events WHERE time < ?") {
            sqlite3_bind_double($0, 1, date.timeIntervalSince1970 - Self.hourlyRetention)
        }
        // Apps with nothing left (short-lived tools, build products): once an hour.
        if lastAppPrune.map({ date.timeIntervalSince($0) >= 3600 || date < $0 }) ?? true {
            lastAppPrune = date
            try execute("""
                DELETE FROM apps WHERE NOT EXISTS (SELECT 1 FROM hours WHERE hours.app = apps.id)
                    AND NOT EXISTS (SELECT 1 FROM samples WHERE samples.app = apps.id)
                """)
            appIDs.removeAll()
        }
    }

    public func insert(_ events: [ProcessEvent]) throws {
        guard !events.isEmpty else { return }
        try locked {
            for event in events { try insertLocked(event) }
        }
    }

    private func insertLocked(_ event: ProcessEvent) throws {
        try withStatement("INSERT INTO events (time, app, kind, value, detail) VALUES (?, ?, ?, ?, ?)") {
            sqlite3_bind_double($0, 1, event.date.timeIntervalSince1970)
            bindText($0, 2, event.app)
            bindText($0, 3, event.kind.rawValue)
            sqlite3_bind_double($0, 4, event.value)
            if let detail = event.detail { bindText($0, 5, detail) } else { sqlite3_bind_null($0, 5) }
        }
    }

    public func seenReports() throws -> Set<String> {
        try locked {
            var files: Set<String> = []
            try query("SELECT file FROM seen_reports") { files.insert(Self.text($0, 0) ?? "") }
            return files
        }
    }

    /// Saves report events and marks their files seen, together, so a failure
    /// can't leave events that are read again next time.
    public func recordReports(_ reports: [(file: String, event: ProcessEvent?)]) throws {
        guard !reports.isEmpty else { return }
        try locked {
            try execute("BEGIN")
            do {
                for report in reports {
                    if let event = report.event { try insertLocked(event) }
                    try withStatement("INSERT OR IGNORE INTO seen_reports (file) VALUES (?)") { bindText($0, 1, report.file) }
                }
                try execute("COMMIT")
            } catch {
                try? execute("ROLLBACK")
                throw error
            }
        }
    }

    /// Adds readings to a minute: `fan` and `cpu` are sums and how many
    /// readings they hold. A minute saved in two parts (around a short sleep)
    /// adds up rather than the second part replacing the first.
    public func recordThermal(at date: Date, fan: (sum: Double, count: Int), cpu: (sum: Double, count: Int)) throws {
        guard fan.count > 0 || cpu.count > 0 else { return }
        try locked {
            try withStatement("""
                INSERT INTO thermal_minutes (time, fan_sum, fan_count, cpu_sum, cpu_count) VALUES (?1, ?2, ?3, ?4, ?5)
                ON CONFLICT(time) DO UPDATE SET fan_sum = fan_sum + ?2, fan_count = fan_count + ?3,
                    cpu_sum = cpu_sum + ?4, cpu_count = cpu_count + ?5
                """) {
                sqlite3_bind_int64($0, 1, Int64(date.timeIntervalSince1970))
                sqlite3_bind_double($0, 2, fan.sum)
                sqlite3_bind_int64($0, 3, Int64(fan.count))
                sqlite3_bind_double($0, 4, cpu.sum)
                sqlite3_bind_int64($0, 5, Int64(cpu.count))
            }
        }
    }

    /// Average fan speed and CPU temperature per `bucket` seconds since `date`,
    /// only for buckets with readings, oldest first.
    public func thermalSeries(since date: Date, bucket: TimeInterval) throws -> [ThermalPoint] {
        let size = max(Int64(bucket), 1)
        return try locked {
            var points: [ThermalPoint] = []
            try query("""
                SELECT time / ?1 * ?1, SUM(fan_sum) / NULLIF(SUM(fan_count), 0), SUM(cpu_sum) / NULLIF(SUM(cpu_count), 0)
                FROM thermal_minutes WHERE time >= ?2 GROUP BY 1 ORDER BY 1
                """,
                      bind: {
                          sqlite3_bind_int64($0, 1, size)
                          sqlite3_bind_int64($0, 2, Int64(date.timeIntervalSince1970) / size * size)
                      }) { row in
                points.append(ThermalPoint(
                    start: Date(timeIntervalSince1970: Double(sqlite3_column_int64(row, 0))),
                    fanRPM: sqlite3_column_type(row, 1) == SQLITE_NULL ? nil : sqlite3_column_double(row, 1),
                    cpuCelsius: sqlite3_column_type(row, 2) == SQLITE_NULL ? nil : sqlite3_column_double(row, 2)))
            }
            return points
        }
    }

    /// Apps already reported for keeping the Mac awake (see `ProcessRuleEngine.reportedBlockers`).
    public func reportedBlockers() throws -> Set<String> {
        try locked {
            var apps: Set<String> = []
            try query("SELECT app FROM reported_blockers") { apps.insert(Self.text($0, 0) ?? "") }
            return apps
        }
    }

    public func setReportedBlockers(_ apps: Set<String>) throws {
        try locked {
            try execute("BEGIN")
            do {
                try execute("DELETE FROM reported_blockers")
                for app in apps {
                    try withStatement("INSERT INTO reported_blockers (app) VALUES (?)") { bindText($0, 1, app) }
                }
                try execute("COMMIT")
            } catch {
                try? execute("ROLLBACK")
                throw error
            }
        }
    }

    // MARK: Reading

    /// Which table a query reads: minute readings (the last 7 days) or hourly totals.
    public enum Source: Sendable {
        case readings, hours
    }

    /// Each app's use since `date`, most CPU first. `onBatteryOnly` counts only
    /// readings taken on battery; the hourly totals don't record that, so it
    /// applies to minute readings only.
    public func totals(since date: Date, from source: Source = .readings,
                       onBatteryOnly: Bool = false) throws -> [ProcessTotal] {
        let sql = switch source {
        case .readings: "SELECT path, SUM(cpu_seconds), SUM(joules) FROM samples JOIN apps ON apps.id = samples.app "
            + "WHERE time >= ?1 AND (?2 = 0 OR on_battery = 1) GROUP BY app ORDER BY 2 DESC"
        case .hours: "SELECT path, SUM(cpu_seconds), SUM(joules) FROM hours JOIN apps ON apps.id = hours.app "
            + "WHERE hour >= ? GROUP BY app ORDER BY 2 DESC"
        }
        return try locked {
            var result: [ProcessTotal] = []
            try query(sql, bind: {
                sqlite3_bind_int64($0, 1, Int64(date.timeIntervalSince1970.rounded(.up)))
                if source == .readings { sqlite3_bind_int($0, 2, onBatteryOnly ? 1 : 0) }
            }) { row in
                result.append(ProcessTotal(app: Self.text(row, 0) ?? "", cpuSeconds: sqlite3_column_double(row, 1),
                                           joules: sqlite3_column_double(row, 2)))
            }
            return result
        }
    }

    /// `app`'s average cores and watts in each `bucket`-second bucket from the
    /// one containing `date` to the one containing `now`; buckets with no
    /// readings are zero.
    public func series(app: String, since date: Date, bucket: TimeInterval, now: Date = Date(),
                       from source: Source = .readings, onBatteryOnly: Bool = false) throws -> [ProcessPoint] {
        let size = max(Int64(bucket), 1)
        let first = Int64(date.timeIntervalSince1970) / size * size
        let last = Int64(now.timeIntervalSince1970) / size * size
        let sql = switch source {
        case .readings: "SELECT time / ?1 * ?1, SUM(cpu_seconds), SUM(joules) FROM samples "
            + "WHERE app = ?2 AND time >= ?3 AND (?4 = 0 OR on_battery = 1) GROUP BY 1"
        case .hours: "SELECT hour / ?1 * ?1, SUM(cpu_seconds), SUM(joules) FROM hours WHERE app = ?2 AND hour >= ?3 GROUP BY 1"
        }
        let used: [Int64: (cpu: Double, joules: Double)] = try locked {
            guard let id = try existingAppID(app) else { return [:] }
            var used: [Int64: (cpu: Double, joules: Double)] = [:]
            try query(sql, bind: {
                sqlite3_bind_int64($0, 1, size)
                sqlite3_bind_int64($0, 2, id)
                sqlite3_bind_int64($0, 3, first)
                if source == .readings { sqlite3_bind_int($0, 4, onBatteryOnly ? 1 : 0) }
            }) { row in
                used[sqlite3_column_int64(row, 0)] = (sqlite3_column_double(row, 1), sqlite3_column_double(row, 2))
            }
            return used
        }
        guard last >= first, !used.isEmpty else { return [] }
        let seconds = Double(size)
        return stride(from: first, through: last, by: Int(size)).map { start in
            let value = used[start] ?? (0, 0)
            return ProcessPoint(start: Date(timeIntervalSince1970: Double(start)), cores: value.cpu / seconds,
                                watts: value.joules / seconds)
        }
    }

    /// Events since `date`, newest first; only `app`'s when given.
    public func events(since date: Date, app: String? = nil, limit: Int = 500) throws -> [ProcessEvent] {
        try locked {
            var result: [ProcessEvent] = []
            try query("""
                SELECT time, app, kind, value, detail FROM events
                WHERE time >= ?1 AND (?2 IS NULL OR app = ?2) ORDER BY time DESC LIMIT ?3
                """, bind: {
                    sqlite3_bind_double($0, 1, date.timeIntervalSince1970)
                    if let app { bindText($0, 2, app) } else { sqlite3_bind_null($0, 2) }
                    sqlite3_bind_int($0, 3, Int32(limit))
                }) { row in
                guard let app = Self.text(row, 1), let kind = Self.text(row, 2).flatMap(ProcessEvent.Kind.init)
                else { return }
                result.append(ProcessEvent(date: Date(timeIntervalSince1970: sqlite3_column_double(row, 0)), app: app,
                                           kind: kind, value: sqlite3_column_double(row, 3), detail: Self.text(row, 4)))
            }
            return result
        }
    }

    // MARK: SQLite

    private func locked<T>(_ work: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        return try work()
    }

    private func appID(_ path: String) throws -> Int64 {
        if let id = try existingAppID(path) { return id }
        try withStatement("INSERT INTO apps (path) VALUES (?)") { bindText($0, 1, path) }
        let id = sqlite3_last_insert_rowid(db)
        appIDs[path] = id
        return id
    }

    private func existingAppID(_ path: String) throws -> Int64? {
        if let id = appIDs[path] { return id }
        var found: Int64?
        try query("SELECT id FROM apps WHERE path = ?", bind: { bindText($0, 1, path) }) {
            found = sqlite3_column_int64($0, 0)
        }
        if let found { appIDs[path] = found }
        return found
    }

    private func execute(_ sql: String) throws {
        var message: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &message) == SQLITE_OK else {
            let text = message.map { String(cString: $0) } ?? "error"
            sqlite3_free(message)
            throw ProcessStoreError.sqlite(text)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw ProcessStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        return statement
    }

    private func step(_ statement: OpaquePointer?) throws {
        let result = sqlite3_step(statement)
        guard result == SQLITE_DONE || result == SQLITE_ROW else {
            throw ProcessStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func withStatement(_ sql: String, bind: (OpaquePointer?) -> Void) throws {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        bind(statement)
        try step(statement)
    }

    private func query(_ sql: String, bind: (OpaquePointer?) -> Void = { _ in }, row: (OpaquePointer?) -> Void) throws {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        bind(statement)
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { return }
            guard result == SQLITE_ROW else { throw ProcessStoreError.sqlite(String(cString: sqlite3_errmsg(db))) }
            row(statement)
        }
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func bindText(_ statement: OpaquePointer?, _ index: Int32, _ value: String) {
        sqlite3_bind_text(statement, index, value, -1, Self.transient)
    }

    private static func text(_ statement: OpaquePointer?, _ column: Int32) -> String? {
        sqlite3_column_text(statement, column).map { String(cString: $0) }
    }
}
