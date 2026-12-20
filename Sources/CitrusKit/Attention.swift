import Foundation

/// Something worth a look, gathered from the battery, sleep and app rules for
/// the Overview page and the menu bar panel.
public struct AttentionItem: Sendable, Equatable, Identifiable {
    public enum Severity: Int, Sendable, Comparable {
        case info, warning, critical

        public static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// The page that explains it.
    public enum Destination: Sendable, Equatable {
        case battery, energy, sleep
        /// Activity, with the app selected.
        case activity(app: String?)
    }

    public var id: String
    public var severity: Severity
    public var symbol: String
    public var title: String
    public var detail: String?
    public var date: Date?
    public var destination: Destination

    public init(id: String, severity: Severity, symbol: String, title: String, detail: String? = nil,
                date: Date? = nil, destination: Destination) {
        self.id = id
        self.severity = severity
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.date = date
        self.destination = destination
    }
}

public enum Attention {
    /// How far back app events count.
    public static let eventWindow: TimeInterval = 86_400

    /// The items, most severe first and then newest first, at most `limit`.
    /// - Parameters:
    ///   - failures: the battery's failure messages.
    ///   - advice: charge limit, charger and cell advice.
    ///   - blockers: apps keeping the Mac awake now, with their names and a detail line.
    ///   - events: app events; only those that notify, from apps with alerts on,
    ///     in the last day count, one per app and kind.
    ///   - name: an app's name from its path.
    ///   - sleepAdvice: advice about the last sleep's drain, which the Sleep page explains.
    public static func items(failures: [String], advice: [BatteryAdvice], sleepAdvice: BatteryAdvice? = nil,
                             blockers: [(blocker: SleepBlocker, detail: String)],
                             events: [ProcessEvent], ignoredApps: Set<String>,
                             name: (String) -> String, now: Date, limit: Int = 5) -> [AttentionItem] {
        var items: [AttentionItem] = []
        for message in failures {
            items.append(AttentionItem(id: "failure:\(message)", severity: .critical,
                                       symbol: "exclamationmark.octagon.fill", title: message, destination: .battery))
        }
        for entry in advice where entry.level == .caution {
            items.append(AttentionItem(id: "advice:\(entry.message)", severity: .warning,
                                       symbol: "exclamationmark.triangle.fill", title: entry.message,
                                       destination: .battery))
        }
        if let sleepAdvice {
            items.append(AttentionItem(id: "sleep:\(sleepAdvice.message)",
                                       severity: sleepAdvice.level == .caution ? .warning : .info,
                                       symbol: "moon.zzz.fill", title: sleepAdvice.message, destination: .sleep))
        }
        for (blocker, detail) in blockers {
            items.append(AttentionItem(id: "blocker:\(blocker.owner)", severity: .info, symbol: "moon.zzz",
                                       title: "\(name(blocker.owner)) is preventing sleep", detail: detail,
                                       date: blocker.since, destination: .activity(app: blocker.owner)))
        }
        // An app keeping the Mac awake now is listed once, as such, not again
        // for the event it caused.
        var seen = Set(blockers.map { "\($0.blocker.owner)|\(ProcessEvent.Kind.sleepBlock.rawValue)" })
        for event in events.sorted(by: { $0.date > $1.date })
        where event.kind.notifies && !ignoredApps.contains(event.app) && now.timeIntervalSince(event.date) <= eventWindow {
            let key = "\(event.app)|\(event.kind.rawValue)"
            guard seen.insert(key).inserted else { continue }
            items.append(AttentionItem(id: "event:\(key)", severity: .warning, symbol: symbol(event.kind),
                                       title: "\(name(event.app)) \(summary(event))", date: event.date,
                                       destination: .activity(app: event.app)))
        }
        let sorted = items.enumerated().sorted { lhs, rhs in
            if lhs.element.severity != rhs.element.severity { return lhs.element.severity > rhs.element.severity }
            let left = lhs.element.date ?? .distantFuture, right = rhs.element.date ?? .distantFuture
            if left != right { return left > right }
            return lhs.offset < rhs.offset
        }
        return sorted.prefix(limit).map(\.element)
    }

    public static func symbol(_ kind: ProcessEvent.Kind) -> String {
        switch kind {
        case .sustainedCPU: "cpu"
        case .batteryEnergy: "battery.25percent"
        case .sleepBlock: "moon.zzz"
        case .spike: "waveform.path.ecg"
        case .systemReport: "doc.text.magnifyingglass"
        }
    }

    static func summary(_ event: ProcessEvent) -> String {
        switch event.kind {
        case .sustainedCPU: String(format: "used %.1f cores for a while", event.value)
        case .batteryEnergy: String(format: "drew %.1f W on battery", event.value)
        case .sleepBlock: "kept the Mac awake for \(Int(event.value)) min"
        case .spike: String(format: "spiked to %.1f cores", event.value)
        case .systemReport: "was reported by macOS for CPU use"
        }
    }
}
