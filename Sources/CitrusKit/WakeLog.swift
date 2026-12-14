import Foundation

/// Why macOS woke the Mac briefly with the screen off.
public enum WakeReason: String, CaseIterable, Sendable, Codable {
    /// A timer set by macOS's background task scheduler (dasd) or another process.
    case scheduledTask
    /// mDNSResponder renewing the Mac's network presence (Bonjour, Wake for network access).
    case networkUpkeep
    /// Wi-Fi or Bluetooth traffic, such as a network packet or a Bluetooth device.
    case wireless
    /// A push notification arriving over Wi-Fi, found in the system log (see `SystemLog`).
    case pushNotification
    /// A power adapter connected or disconnected.
    case power
    case other

    public var label: String {
        switch self {
        case .scheduledTask: "Scheduled tasks"
        case .networkUpkeep: "Network upkeep"
        case .wireless: "Wi-Fi or Bluetooth"
        case .pushNotification: "Push notifications"
        case .power: "Power adapter"
        case .other: "Other"
        }
    }

    /// What it means, for help text.
    public var explanation: String {
        switch self {
        case .scheduledTask: "macOS woke the Mac to run background work an app or macOS scheduled."
        case .networkUpkeep: "macOS renewed the Mac's network presence so it stays reachable, for "
            + "example for Wake for network access."
        case .wireless: "Wi-Fi or Bluetooth activity woke the Mac, such as network traffic or a Bluetooth device."
        case .pushNotification: "A push notification for an app or macOS service arrived over Wi-Fi. macOS "
            + "doesn't record which app it was for."
        case .power: "A power adapter was connected or disconnected."
        case .other: "Another hardware or system event woke the Mac."
        }
    }
}

/// A brief wake from macOS's power log.
public struct DarkWake: Sendable, Equatable, Codable, Identifiable {
    public var date: Date
    public var reason: WakeReason
    /// What scheduled it, for scheduled wakes: the task's identifier, such as
    /// "com.apple.intelligenceflow.toolbox.update.fastpass", or the process.
    public var detail: String?
    /// How long the Mac stayed awake; `nil` for wakes saved before this was read.
    public var seconds: Int?
    /// Processes that kept the Mac awake during the wake (power assertions), such as "cloudd".
    public var holders: [String]
    /// Apps that iCloud or background downloads worked for during the wake, by
    /// bundle identifier, from the system log.
    public var apps: [String]
    /// The Mac it was on, by serial number; nil if saved before this was recorded.
    public var mac: String?

    public init(date: Date, reason: WakeReason, detail: String? = nil, seconds: Int? = nil,
                holders: [String] = [], apps: [String] = [], mac: String? = nil) {
        self.date = date
        self.reason = reason
        self.detail = detail
        self.seconds = seconds
        self.holders = holders
        self.apps = apps
        self.mac = mac
    }

    public struct ID: Hashable, Sendable {
        public var mac: String
        public var date: Date
    }

    public var id: ID { ID(mac: mac ?? "", date: date) }

    private enum CodingKeys: String, CodingKey { case date, reason, detail, seconds, holders, apps, mac }

    // Backups from before durations and holders were saved lack them.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(Date.self, forKey: .date)
        reason = try container.decode(WakeReason.self, forKey: .reason)
        detail = try container.decodeIfPresent(String.self, forKey: .detail)
        seconds = try container.decodeIfPresent(Int.self, forKey: .seconds)
        holders = try container.decodeIfPresent([String].self, forKey: .holders) ?? []
        apps = try container.decodeIfPresent([String].self, forKey: .apps) ?? []
        mac = try container.decodeIfPresent(String.self, forKey: .mac)
    }
}

/// Reads brief wakes from `pmset -g log`, which macOS keeps for about a week
/// and which needs no administrator rights.
public enum WakeLog {
    /// The log's text, or `nil` if pmset couldn't run.
    /// Reads macOS's power log (`pmset -g log`) and parses it as it streams in,
    /// a line at a time: the log runs to several megabytes, so it is never held
    /// whole. Nil if it can't be read.
    public static func readParsed() -> (wakes: [DarkWake], since: Date?)? {
        streamLog { parse(chunks: $0) }
    }

    /// The power log's lines from an hour before `start` on (it can be slightly out
    /// of order), for `onBattery`: read as it streams in, keeping only that stretch.
    /// Nil if it can't be read.
    public static func read(from start: Date) -> String? {
        streamLog { lines(from: start, in: $0) }
    }

    /// The lines of a log given in pieces of UTF-8 text split anywhere, from an hour
    /// before `start` on.
    static func lines<Chunks: Sequence<Data>>(from start: Date, in chunks: Chunks) -> String {
        let earliest = start.addingTimeInterval(-3600)
        var kept = ""
        forEachLine(in: chunks) { line in
            guard line.count > 26, let date = timestamp.date(from: String(line.prefix(25))),
                  date >= earliest else { return }
            kept += line
            kept += "\n"
        }
        return kept
    }

    /// Runs `pmset -g log` and hands its output to `read` in pieces as it streams in.
    private static func streamLog<Result>(_ read: (AnyIterator<Data>) -> Result) -> Result? {
        let pmset = Process()
        pmset.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        pmset.arguments = ["-g", "log"]
        // Efficiency cores and throttled disk reads: nothing waits on it.
        pmset.qualityOfService = .background
        let output = Pipe()
        pmset.standardOutput = output
        pmset.standardError = FileHandle.nullDevice
        guard (try? pmset.run()) != nil else { return nil }
        let handle = output.fileHandleForReading
        let result = read(AnyIterator {
            guard let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty else { return nil }
            return chunk
        })
        pmset.waitUntilExit()
        return pmset.terminationStatus == 0 ? result : nil
    }

    /// Calls `body` with each non-empty line of UTF-8 text given in pieces split anywhere.
    private static func forEachLine<Chunks: Sequence<Data>>(in chunks: Chunks, _ body: (Substring) -> Void) {
        var pending = Data()
        let newline = UInt8(ascii: "\n")
        for chunk in chunks {
            pending.append(chunk)
            var start = pending.startIndex
            while let end = pending[start...].firstIndex(of: newline) {
                if end > start { body(String(decoding: pending[start..<end], as: UTF8.self)[...]) }
                start = pending.index(after: end)
            }
            pending = Data(pending[start...])
        }
        if !pending.isEmpty { body(String(decoding: pending, as: UTF8.self)[...]) }
    }

    /// Parses the log from pieces of UTF-8 text split anywhere, a line at a time.
    public static func parse<Chunks: Sequence<Data>>(chunks: Chunks) -> (wakes: [DarkWake], since: Date?) {
        var parser = Parser()
        forEachLine(in: chunks) { parser.consume($0) }
        return parser.result
    }

    public static func parse(_ log: String) -> (wakes: [DarkWake], since: Date?) {
        var parser = Parser()
        for line in log.split(separator: "\n", omittingEmptySubsequences: true) {
            parser.consume(line)
        }
        return parser.result
    }

    /// Reads the log a line at a time, so it can be parsed as it streams in.
    struct Parser {
        private var wakes: [DarkWake] = []
        private var since: Date?
        // The wake macOS last scheduled: the request it marks with "*" as sleep begins.
        private var scheduled: (request: String, detail: String)?
        // The latest wake and when it ended, to credit power assertions made during it.
        private var awakeUntil: Date?
        // Assertions since the latest wake: ones made as a wake begins are logged
        // just before it, in the same second.
        private var recent: [(date: Date, holder: String)] = []

        var result: (wakes: [DarkWake], since: Date?) { (wakes, since) }

        mutating func consume(_ line: Substring) {
            guard line.count > 26, let date = timestamp.date(from: String(line.prefix(25))) else { return }
            since = since ?? date
            let rest = line.dropFirst(26)
            guard let tab = rest.firstIndex(of: "\t") else { return }
            let domain = rest[..<tab].trimmingCharacters(in: .whitespaces)
            let message = rest[rest.index(after: tab)...]
            switch domain {
            case "Wake Requests":
                scheduled = starredRequest(in: message)
            case "DarkWake":
                var wake = darkWake(at: date, message: message, scheduled: scheduled)
                for item in recent where item.date >= date.addingTimeInterval(-1)
                    && !wake.holders.contains(item.holder) {
                    wake.holders.append(item.holder)
                }
                recent = []
                wakes.append(wake)
                // Logged seconds are rounded down, and assertions can trail by a moment.
                awakeUntil = date.addingTimeInterval((TimeInterval(wake.seconds ?? 0) + 2))
            case "Assertions":
                guard let holder = assertionHolder(in: message) else { break }
                guard let until = awakeUntil, date <= until else {
                    recent.append((date, holder))
                    break
                }
                if !wakes[wakes.count - 1].holders.contains(holder) {
                    wakes[wakes.count - 1].holders.append(holder)
                }
            default:
                break
            }
        }
    }

    /// Whether the log shows the Mac on battery within `SleepSession.pluggedInAllowance`
    /// of `wokeAt`: a charger found connected on waking was then plugged in just
    /// before, waking the Mac, rather than charging it through the sleep. Plugging
    /// in wakes the Mac, and that wake is logged as still on battery.
    public static func onBattery(_ log: String, until wokeAt: Date) -> Bool {
        let earliest = wokeAt.addingTimeInterval(-SleepSession.pluggedInAllowance)
        // Newest first: the lines that matter are at the end of a week's log. Lines
        // can be slightly out of order, so stop only well before the window.
        for line in log.split(separator: "\n", omittingEmptySubsequences: true).reversed() {
            guard line.count > 26, let date = timestamp.date(from: String(line.prefix(25))) else { continue }
            if date < earliest.addingTimeInterval(-3600) { break }
            guard date >= earliest, date <= wokeAt else { continue }
            // "Using Batt (Charge:80%)", "Using BATT (…)", "Using Batt(Charge: 80)"
            if line.range(of: "Using Batt", options: .caseInsensitive) != nil { return true }
        }
        return false
    }

    /// Whether the log shows the Mac on power at any time from `start` to `end`.
    public static func onPower(_ log: String, from start: Date, to end: Date) -> Bool {
        for line in log.split(separator: "\n", omittingEmptySubsequences: true).reversed() {
            guard line.count > 26, let date = timestamp.date(from: String(line.prefix(25))) else { continue }
            if date < start.addingTimeInterval(-3600) { break }
            guard date >= start, date <= end, let using = line.range(of: "Using ") else { continue }
            if line[using.upperBound...].range(of: "Batt", options: [.caseInsensitive, .anchored]) == nil {
                return true
            }
        }
        return false
    }

    /// Whether the log shows the Mac on battery all through a sleep: it reaches
    /// back to the sleep's start (allowing a minute for the sleep's own entry), some
    /// line says it was on battery and none says it was on power. A battery can't
    /// charge then, so a rise in the remaining charge is the gauge revising its estimate.
    public static func onBattery(_ log: String, from sleptAt: Date, to wokeAt: Date) -> Bool {
        var onBattery = false
        var reachesStart = false
        for line in log.split(separator: "\n", omittingEmptySubsequences: true).reversed() {
            guard line.count > 26, let date = timestamp.date(from: String(line.prefix(25))) else { continue }
            if date < sleptAt.addingTimeInterval(-3600) { break }
            if date <= sleptAt.addingTimeInterval(60) { reachesStart = true }
            guard date >= sleptAt, date <= wokeAt, let using = line.range(of: "Using ") else { continue }
            let source = line[using.upperBound...]
            if source.range(of: "Batt", options: [.caseInsensitive, .anchored]) != nil {
                onBattery = true
            } else {
                return false
            }
        }
        return onBattery && reachesStart
    }

    private static func darkWake(at date: Date, message: Substring,
                                 scheduled: (request: String, detail: String)?) -> DarkWake {
        var wake = darkWakeReason(at: date, message: message, scheduled: scheduled)
        // "… Using BATT (Charge:80%) 7 secs"
        let words = message.split(separator: " ")
        if words.last == "secs", words.count > 1 { wake.seconds = Int(words[words.count - 2]) }
        return wake
    }

    /// `PID 624(cloudd) Created SystemIsActive "…"` → "cloudd". Only assertions
    /// created then: ones released or timed out were made before the wake.
    private static func assertionHolder(in message: Substring) -> String? {
        guard message.hasPrefix("PID "), let open = message.firstIndex(of: "("),
              let close = message[open...].firstIndex(of: ")"),
              message[close...].hasPrefix(") Created ") else { return nil }
        return String(message[message.index(after: open)..<close])
    }

    private static func darkWakeReason(at date: Date, message: Substring,
                                       scheduled: (request: String, detail: String)?) -> DarkWake {
        let cause = message.range(of: "due to ").map { message[$0.upperBound...] } ?? message
        let words = cause.split(separator: " ")
        if words.contains(where: { $0.hasSuffix("rtc/Maintenance") }) {
            return DarkWake(date: date, reason: .networkUpkeep,
                            detail: scheduled?.request == "Maintenance" ? scheduled?.detail : nil)
        }
        if words.contains(where: { $0.contains("rtc/") }) {
            return DarkWake(date: date, reason: .scheduledTask, detail: scheduled?.detail)
        }
        if words.contains("wifibt") {
            return DarkWake(date: date, reason: .wireless)
        }
        if words.contains(where: { $0.contains("plug") || $0.lowercased().contains("acattach") }) {
            return DarkWake(date: date, reason: .power)
        }
        return DarkWake(date: date, reason: .other)
    }

    /// `[*process=dasd request=SleepService … info="com.apple.dasd:501:com.apple.x"]`
    /// → ("SleepService", "com.apple.x").
    private static func starredRequest(in message: Substring) -> (request: String, detail: String)? {
        guard let start = message.range(of: "[*process=") else { return nil }
        let entry = message[start.upperBound...].prefix { $0 != "]" }
        let process = String(entry.prefix { $0 != " " })
        let request = value(of: "request=", in: entry, until: " ") ?? ""
        let info = value(of: "info=\"", in: entry, until: "\"")
        return (request, info.map(taskName) ?? process)
    }

    private static func value(of key: String, in text: Substring, until end: Character) -> String? {
        guard let range = text.range(of: key) else { return nil }
        return String(text[range.upperBound...].prefix { $0 != end })
    }

    /// Strips the scheduler's prefixes and suffixes from a task identifier:
    /// "com.apple.dasd:501:com.apple.x" → "com.apple.x";
    /// "com.apple.alarm.user-invisible-com.apple.acmd.alarm,532" → "com.apple.acmd.alarm".
    static func taskName(_ info: String) -> String {
        var name = Substring(info)
        if let colon = name.lastIndex(of: ":") { name = name[name.index(after: colon)...] }
        for prefix in ["com.apple.alarm.user-invisible-", "com.apple.alarm.user-visible-"] where name.hasPrefix(prefix) {
            name = name.dropFirst(prefix.count)
        }
        if let comma = name.lastIndex(of: ","), name[name.index(after: comma)...].allSatisfy(\.isNumber) {
            name = name[..<comma]
        }
        return String(name)
    }

    private static let timestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return formatter
    }()
}

/// Brief wakes during a set of sleeps, by reason and by scheduled task.
public struct WakeBreakdown: Sendable, Equatable {
    public var total: Int
    /// Most frequent first.
    public var reasons: [(reason: WakeReason, count: Int)]
    /// Scheduled tasks, most frequent first.
    public var tasks: [(name: String, count: Int)]
    /// Time spent awake, over the wakes whose duration is known.
    public var secondsAwake: Int
    /// How many wakes have a known duration.
    public var timedWakes: Int
    /// Processes that kept the Mac awake, by the number of wakes they did so in.
    public var holders: [(name: String, count: Int)]
    /// Apps iCloud or background downloads worked for, by bundle identifier and wakes.
    public var apps: [(name: String, count: Int)]

    public init(_ wakes: [DarkWake]) {
        total = wakes.count
        reasons = Dictionary(grouping: wakes, by: \.reason)
            .map { (reason: $0.key, count: $0.value.count) }
            .sorted { ($0.count, $1.reason.rawValue) > ($1.count, $0.reason.rawValue) }
        tasks = Self.ranked(wakes.filter { $0.reason == .scheduledTask }.compactMap(\.detail))
        let timed = wakes.compactMap(\.seconds)
        secondsAwake = timed.reduce(0) { total, seconds in
            let (sum, overflow) = total.addingReportingOverflow(max(seconds, 0))
            return overflow ? Int.max : sum
        }
        timedWakes = timed.count
        holders = Self.ranked(wakes.flatMap(\.holders))
        apps = Self.ranked(wakes.flatMap(\.apps))
    }

    /// Most frequent first, then by name.
    private static func ranked(_ names: [String]) -> [(name: String, count: Int)] {
        Dictionary(grouping: names, by: { $0 })
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { ($0.count, $1.name) > ($1.count, $0.name) }
    }

    /// The wakes that fall within the sessions, in one pass over both sorted by time.
    public static func wakes(_ wakes: [DarkWake], during sessions: [SleepSession]) -> [DarkWake] {
        let intervals = sessions.map(\.interval).sorted { $0.start < $1.start }
        var result: [DarkWake] = []
        var index = 0
        for wake in wakes {
            while index < intervals.count, intervals[index].end < wake.date { index += 1 }
            guard index < intervals.count else { break }
            if intervals[index].contains(wake.date) { result.append(wake) }
        }
        return result
    }

    /// How many of the wakes (sorted by time) fall within each session, in the
    /// sessions' order, in one pass over both.
    public static func counts(_ wakes: [DarkWake], during sessions: [SleepSession]) -> [Int] {
        let order = sessions.indices.sorted { sessions[$0].start < sessions[$1].start }
        var counts = [Int](repeating: 0, count: sessions.count)
        var position = 0
        for wake in wakes {
            while position < order.count, sessions[order[position]].interval.end < wake.date { position += 1 }
            guard position < order.count else { break }
            // Sessions can overlap (sleeps from a backup); count the wake in each.
            var next = position
            while next < order.count, sessions[order[next]].start <= wake.date {
                if sessions[order[next]].interval.contains(wake.date) { counts[order[next]] += 1 }
                next += 1
            }
        }
        return counts
    }

    public static func == (lhs: WakeBreakdown, rhs: WakeBreakdown) -> Bool {
        lhs.total == rhs.total && lhs.reasons.elementsEqual(rhs.reasons) { $0 == $1 }
            && lhs.tasks.elementsEqual(rhs.tasks) { $0 == $1 }
            && lhs.secondsAwake == rhs.secondsAwake && lhs.timedWakes == rhs.timedWakes
            && lhs.holders.elementsEqual(rhs.holders) { $0 == $1 }
            && lhs.apps.elementsEqual(rhs.apps) { $0 == $1 }
    }
}
