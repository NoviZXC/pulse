import Foundation

/// How long the battery will last, or take to charge.
public enum BatteryTime: Sendable, Equatable {
    /// Not enough readings yet, and no history to go on.
    case calculating(charging: Bool)
    case untilEmpty(minutes: Int)
    /// Until the charge reaches `percent`: the charge limit, or 100.
    case untilCharged(minutes: Int, percent: Int)

    /// macOS's own estimate, for Macs that report too little to make one. Nil
    /// when there's nothing to count down: full, or charging paused.
    public init?(macOS battery: MacBatterySnapshot) {
        if battery.isCalculatingTimeRemaining {
            self = .calculating(charging: battery.isCharging)
        } else if let minutes = battery.timeRemainingMinutes {
            self = battery.isCharging ? .untilCharged(minutes: minutes, percent: 100) : .untilEmpty(minutes: minutes)
        } else {
            return nil
        }
    }

    public var minutes: Int? {
        switch self {
        case .calculating: nil
        case let .untilEmpty(minutes), let .untilCharged(minutes, _): minutes
        }
    }

    /// Minutes of use left. Nil while charging: those count towards something else.
    public var minutesToEmpty: Int? {
        if case let .untilEmpty(minutes) = self { minutes } else { nil }
    }

    public var isCalculating: Bool { minutes == nil }

    /// Whether this is `other` with, at most, a different number of minutes.
    public func continues(_ other: BatteryTime) -> Bool {
        switch (self, other) {
        case let (.calculating(a), .calculating(b)): a == b
        case (.untilEmpty, .untilEmpty): true
        case let (.untilCharged(_, a), .untilCharged(_, b)): a == b
        default: false
        }
    }

    /// A name for the countdown: "Remaining", "Until Full" or "Until 80%".
    public var title: String {
        switch self {
        case .calculating(charging: true): "Until Charged"
        case .calculating, .untilEmpty: "Remaining"
        case let .untilCharged(_, percent): "Until \(percent >= 100 ? "Full" : "\(percent)%")"
        }
    }

    /// "4 h 12 min left", "48 min until 80%", "1 h 2 min until full".
    public var summary: String {
        switch self {
        case let .calculating(charging): charging ? "Calculating time until charged…" : "Calculating time left…"
        case let .untilEmpty(minutes): "\(DurationFormat.readable(minutes)) left"
        case let .untilCharged(minutes, percent): "\(DurationFormat.readable(minutes)) until \(Self.target(percent))"
        }
    }

    /// The end of the countdown: "full", or a limit such as "80%".
    static func target(_ percent: Int) -> String { percent >= 100 ? "full" : "\(percent)%" }
}

/// What the Mac usually does on battery, from the saved power minutes.
public struct BatteryHabits: Sendable, Equatable {
    /// Average system power on battery while awake (W), recent days counting most.
    public var averageWatts: Double?
    /// Minutes that average comes from.
    public var minutes = 0
    /// Energy measured over whole discharges (Wh), and the share of the battery
    /// they used (1 = a full charge). Together they show how much use this
    /// battery really gives, which its rated capacity only approximates.
    public var measuredWattHours = 0.0
    public var measuredShare = 0.0

    /// An hour of use is the least that says anything about habits.
    static let minimumMinutes = 60
    static let halfLife: TimeInterval = 7 * 86_400
    /// Charge is saved in whole percents, so short discharges measure little.
    static let minimumDrop = 5
    /// Below this the reading failed or the Mac was going to sleep.
    static let minimumWatts = 0.3

    public init() {}

    public init(minutes saved: [PowerMinute], sleeps: [DateInterval], now: Date) {
        // Brief wakes during sleep aren't use.
        let awake = Self.awake(PowerTimeline.sortedByStart(saved), sleeps: sleeps.sorted { $0.start < $1.start })
            .filter { !$0.onAdapter && $0.averageWatts > Self.minimumWatts && $0.start <= now }
        minutes = awake.count
        var watts = 0.0, weights = 0.0
        for minute in awake {
            let weight = pow(0.5, now.timeIntervalSince(minute.start) / Self.halfLife)
            watts += minute.averageWatts * weight
            weights += weight
        }
        if minutes >= Self.minimumMinutes, weights > 0 { averageWatts = watts / weights }

        var from = 0
        for index in awake.indices {
            let isLast = index == awake.count - 1
            guard isLast || awake[index + 1].start.timeIntervalSince(awake[index].start) > 150 else { continue }
            // The charge is as of each minute's end, so the first minute's use came before.
            if let first = awake[from].chargePercent, let last = awake[index].chargePercent,
               first - last >= Self.minimumDrop {
                measuredWattHours += awake[(from + 1)...index].map(\.averageWatts).reduce(0, +) / 60
                measuredShare += Double(first - last) / 100
            }
            from = index + 1
        }
    }

    /// Energy a full charge gives (Wh): the rated figure, corrected by what
    /// discharges measured. The rating counts as much as 30% of a charge.
    func wattHours(rated: Double) -> Double {
        let measured = (measuredWattHours + rated * 0.3) / (measuredShare + 0.3)
        return min(max(measured, rated * 0.8), rated * 1.3)
    }

    /// Both in order, so each minute is checked against the sleeps around it only.
    static func awake(_ minutes: [PowerMinute], sleeps: [DateInterval]) -> [PowerMinute] {
        var sleep = 0
        return minutes.filter { minute in
            let end = minute.start.addingTimeInterval(60)
            while sleep < sleeps.count, sleeps[sleep].end < end { sleep += 1 }
            return !(sleep < sleeps.count && sleeps[sleep].start <= minute.start)
        }
    }
}

/// Estimates the time left from the energy left and the power being used:
/// what the Mac draws now, drifting back over time to what it usually draws.
/// While charging, from the charging current, which falls as the battery fills.
public struct BatteryTimeEstimator: Sendable {
    public struct Reading: Sendable, Equatable {
        public var date: Date
        /// Charge as a share of what the battery holds now (0–1).
        public var charge: Double
        /// Energy a full charge should hold (Wh).
        public var ratedWattHours: Double
        /// Power the Mac is using (W).
        public var watts: Double?
        /// Share of the battery charged per minute; negative while discharging.
        public var chargePerMinute: Double?
        public var isPluggedIn: Bool
        public var isCharging: Bool

        public init(date: Date, charge: Double, ratedWattHours: Double, watts: Double?,
                    chargePerMinute: Double?, isPluggedIn: Bool, isCharging: Bool) {
            self.date = date
            self.charge = charge
            self.ratedWattHours = ratedWattHours
            self.watts = watts
            self.chargePerMinute = chargePerMinute
            self.isPluggedIn = isPluggedIn
            self.isCharging = isCharging
        }

        /// Nil when the Mac doesn't report what an estimate needs: charge and
        /// voltage, with power on battery or current while charging.
        public init?(battery: MacBatterySnapshot, systemWatts: Double?, date: Date) {
            guard var charge = battery.rawChargeFraction, let full = battery.fullChargeCapacity, full > 0,
                  let millivolts = battery.voltageMillivolts, millivolts > 0 else { return nil }
            // macOS's percentage is what the limit and the saved minutes go by, and it
            // can differ by a point or two; the gauge's own is finer within it.
            if let shown = battery.powerSource?.chargePercent.map({ Double($0) / 100 }) {
                charge = min(max(charge, shown - 0.005), shown + 0.005)
            }
            let watts = systemWatts.flatMap { $0 > BatteryHabits.minimumWatts ? $0 : nil }
                ?? battery.batteryPowerWatts.map { max(-$0, 0) }
            if battery.isCharging ? battery.amperageMilliamps == nil : !battery.isExternalPowerConnected && watts == nil {
                return nil
            }
            let cells = battery.cellVoltagesMillivolts.count > 1
                ? battery.cellVoltagesMillivolts.count : max(Int((Double(millivolts) / 3850).rounded()), 1)
            self.init(date: date, charge: min(max(charge, 0), 1),
                      ratedWattHours: Double(full) / 1000 * Double(cells) * Self.averageCellVolts,
                      watts: watts,
                      chargePerMinute: battery.amperageMilliamps.map { Double($0) / Double(full) / 60 },
                      isPluggedIn: battery.isExternalPowerConnected, isCharging: battery.isCharging)
        }

        /// A lithium-ion cell's voltage averaged over a discharge.
        static let averageCellVolts = 3.8
    }

    /// An average in which readings count less as they age.
    struct Average: Sendable {
        let minutes: Double
        private(set) var sum = 0.0
        private(set) var weight = 0.0

        init(minutes: Double) { self.minutes = minutes }

        /// Adds a value that held for `duration` minutes, `elapsed` after the last.
        mutating func add(_ value: Double, for duration: Double, elapsed: Double) {
            let kept = exp(-elapsed / minutes)
            sum = sum * kept + value * duration
            weight = weight * kept + duration
        }
    }

    // Chosen on recorded discharges, among values around which the error barely changes.
    static let recentMinutes = 8.0
    static let sessionMinutes = 60.0
    /// How much the usual power counts beside this session's, in minutes of use.
    static let habitMinutes = 30.0
    /// How slowly today's use drifts back to the usual.
    static let driftMinutes = 120.0
    /// Minutes of the usual counted with the recent ones, so the first few
    /// readings, often busy ones after waking, don't swing the estimate.
    static let anchorMinutes = 3.0
    static let chargingMinutes = 3.0
    /// Readings needed before estimating without history, or while charging.
    static let settlingMinutes = 3.0
    static let chargingSettlingMinutes = 0.5
    /// The current climbs for about this long after charging starts.
    static let chargingRampMinutes = 1.0
    /// After a longer gap (sleep, usually) a reading says nothing about the time before it.
    static let longestReading = 1.5
    static let longestEstimate = 48 * 60.0

    public var habits = BatteryHabits()
    private var last: Reading?
    /// When charging was seen to start; nil if it was already under way.
    private var chargingSince: Date?
    private var recent = Average(minutes: recentMinutes)
    private var session = Average(minutes: sessionMinutes)
    private var charging = Average(minutes: chargingMinutes)

    public init(habits: BatteryHabits = BatteryHabits()) { self.habits = habits }

    public mutating func add(_ reading: Reading) {
        if let last, last.isPluggedIn != reading.isPluggedIn || last.isCharging != reading.isCharging
            || reading.date < last.date {
            reset()
            chargingSince = reading.date
        }
        let elapsed = last.map { reading.date.timeIntervalSince($0.date) / 60 } ?? 0
        let duration = elapsed <= Self.longestReading ? elapsed : 0
        last = reading
        if reading.isCharging {
            guard let rate = reading.chargePerMinute,
                  reading.date.timeIntervalSince(chargingSince ?? .distantPast) / 60 >= Self.chargingRampMinutes
            else { return }
            charging.add(rate, for: duration, elapsed: elapsed)
        } else if !reading.isPluggedIn, let watts = reading.watts, watts > BatteryHabits.minimumWatts {
            recent.add(watts, for: duration, elapsed: elapsed)
            session.add(watts, for: duration, elapsed: elapsed)
        }
    }

    /// Picks up a discharge already under way when the app starts, from its
    /// saved minutes. Does nothing once live readings say more.
    public mutating func resume(from minutes: [PowerMinute], sleeps: [DateInterval], now: Date) {
        guard let last, !last.isPluggedIn, session.weight < Self.settlingMinutes else { return }
        let from = now.addingTimeInterval(-2 * Self.sessionMinutes * 60)
        let recentMinutes = PowerTimeline.sortedByStart(minutes.filter { $0.start >= from && $0.start < now })
        let discharge = BatteryHabits.awake(Array(recentMinutes.reversed().prefix { !$0.onAdapter }.reversed()),
                                            sleeps: sleeps.sorted { $0.start < $1.start })
        guard !discharge.isEmpty else { return }
        recent = Average(minutes: Self.recentMinutes)
        session = Average(minutes: Self.sessionMinutes)
        var previous: Date?
        for minute in discharge where minute.averageWatts > BatteryHabits.minimumWatts {
            let elapsed = previous.map { minute.start.timeIntervalSince($0) / 60 } ?? 0
            previous = minute.start
            recent.add(minute.averageWatts, for: 1, elapsed: elapsed)
            session.add(minute.averageWatts, for: 1, elapsed: elapsed)
        }
        // Up to now, in case the Mac has slept since the last of them.
        if let previous {
            let elapsed = max(now.timeIntervalSince(previous) / 60 - 1, 0)
            recent.add(0, for: 0, elapsed: elapsed)
            session.add(0, for: 0, elapsed: elapsed)
        }
    }

    private mutating func reset() {
        chargingSince = nil
        last = nil
        recent = Average(minutes: Self.recentMinutes)
        session = Average(minutes: Self.sessionMinutes)
        charging = Average(minutes: Self.chargingMinutes)
    }

    /// The estimate as of the last reading. Nil when there's nothing to count
    /// down: no readings, or plugged in and not charging.
    /// - Parameter limitPercent: where charging stops, if below full.
    public func estimate(limitPercent: Int? = nil) -> BatteryTime? {
        guard let last else { return nil }
        if last.isCharging {
            // Well past the limit, macOS is charging to full to calibrate the gauge.
            let limit = limitPercent.flatMap { Double($0) / 100 + 0.01 > last.charge ? $0 : nil } ?? 100
            guard charging.weight >= Self.chargingSettlingMinutes, charging.sum > 0 else {
                return .calculating(charging: true)
            }
            let minutes = Self.minutesToCharge(from: last.charge, to: Double(limit) / 100,
                                               rate: charging.sum / charging.weight)
            return .untilCharged(minutes: Self.rounded(minutes), percent: limit)
        }
        if last.isPluggedIn { return nil }
        guard let minutes = minutesToUse(share: last.charge) else { return .calculating(charging: false) }
        return .untilEmpty(minutes: Self.rounded(minutes))
    }

    /// Minutes until `share` of a full charge is used; nil without enough to go on.
    func minutesToUse(share: Double) -> Double? {
        guard let last else { return nil }
        let habit = habits.averageWatts.map { (watts: $0, weight: min(Self.habitMinutes, Double(habits.minutes) / 4)) }
        guard habit != nil || session.weight >= Self.settlingMinutes else { return nil }
        let usual = (session.sum + (habit.map { $0.watts * $0.weight } ?? 0)) / (session.weight + (habit?.weight ?? 0))
        let now = (recent.sum + usual * Self.anchorMinutes) / (recent.weight + Self.anchorMinutes)
        guard usual > 0 else { return nil }
        let energy = share * habits.wattHours(rated: last.ratedWattHours) * 60
        // Energy used after `t` minutes, with power drifting from `now` to `usual`.
        func used(_ t: Double) -> Double {
            usual * t + (now - usual) * Self.driftMinutes * (1 - exp(-t / Self.driftMinutes))
        }
        guard used(Self.longestEstimate) > energy else { return Self.longestEstimate }
        var low = 0.0, high = Self.longestEstimate
        for _ in 0..<30 {
            let middle = (low + high) / 2
            if used(middle) < energy { low = middle } else { high = middle }
        }
        return high
    }

    /// The fastest a battery takes charge at a given level (share per minute):
    /// about 1% a minute up to 80%, then less and less.
    static func chargeCeiling(at charge: Double) -> Double {
        charge <= 0.8 ? 0.01 : 0.01 - 0.008 * min((charge - 0.8) / 0.2, 1)
    }

    static func minutesToCharge(from start: Double, to end: Double, rate: Double) -> Double {
        // Faster than the ceiling at this level means this battery's is higher.
        let scale = max(rate / chargeCeiling(at: start), 1)
        var minutes = 0.0
        var charge = start
        while charge < end {
            let step = min(0.005, end - charge)
            minutes += step / min(rate, chargeCeiling(at: charge + step / 2) * scale)
            charge += step
        }
        return min(minutes, longestEstimate)
    }

    private static func rounded(_ minutes: Double) -> Int { max(Int(minutes.rounded()), 1) }
}
