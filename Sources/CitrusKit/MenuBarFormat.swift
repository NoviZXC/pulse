import Foundation

/// Placeholders for the menu bar status text.
public enum MenuBarToken: String, CaseIterable, Identifiable, Sendable {
    case charge = "%CHARGE%"
    case cycles = "%CC%"
    case temperature = "%CUSTEMP%"
    case health = "%HEALTH%"
    case timeRemaining = "%TIMEREM%"
    case status = "%STATUS%"
    case systemPower = "%SYSWATT%"
    case batteryPower = "%BATWATT%"
    case charger = "%CHARGER%"
    case day = "%DAY%"
    case date = "%DATE%"
    case weekday = "%WEEKDAY%"
    case dayMonth = "%DAYMONTH%"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .charge: "Charge %"
        case .cycles: "Cycles"
        case .temperature: "Temperature"
        case .health: "Health"
        case .timeRemaining: "Time Remaining"
        case .status: "Charge Status"
        case .systemPower: "System Usage"
        case .batteryPower: "Battery In/Out"
        case .charger: "Charger"
        case .day: "Day"
        case .date: "Date"
        case .weekday: "Weekday"
        case .dayMonth: "Day and Month"
        }
    }

    public static let defaultFormat = MenuBarToken.charge.rawValue

    public var isDate: Bool { [.day, .date, .weekday, .dayMonth].contains(self) }

    /// The tokens in `format`, in order of first appearance; other text is ignored.
    public static func tokens(in format: String) -> [MenuBarToken] {
        allCases
            .compactMap { token in format.range(of: token.rawValue).map { (token, $0.lowerBound) } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    /// The format string showing `tokens`, separated by spaces.
    public static func format(_ tokens: [MenuBarToken]) -> String {
        tokens.map(\.rawValue).joined(separator: " ")
    }
}

/// When the menu bar shows the charge percentage.
public enum ChargeVisibility: String, CaseIterable, Sendable {
    case always, pluggedIn, onBattery

    public func shows(pluggedIn: Bool) -> Bool {
        switch self {
        case .always: true
        case .pluggedIn: pluggedIn
        case .onBattery: !pluggedIn
        }
    }
}

/// Values available to the menu bar text.
public struct MenuBarValues: Sendable, Equatable {
    public var chargeFraction: Double?
    /// The charge is shown as a share of the charge limit, marked "100·%".
    public var chargeIsRelative: Bool = false
    /// False hides the charge token, as chosen with `ChargeVisibility`.
    public var showsCharge: Bool = true
    public var cycleCount: Int?
    public var temperatureText: String?
    public var healthFraction: Double?
    public var timeRemainingMinutes: Int?
    public var isCalculatingTimeRemaining: Bool
    public var isCharging: Bool
    public var isExternalPowerConnected: Bool
    public var isFullyCharged: Bool
    public var systemWatts: Double?
    public var batteryWatts: Double?
    public var chargerWatts: Int?
    /// The date for the date tokens, written for `locale` and `timeZone` as
    /// macOS's own menu bar clock writes it.
    public var date: Date = Date()
    public var locale: Locale = .autoupdatingCurrent
    public var timeZone: TimeZone = .autoupdatingCurrent
    /// Asks for a calendar: with Day shown, the day is marked with
    /// `MenuBarFormatter.dayCalendarMarker` and drawn inside a calendar;
    /// otherwise the first date token gets `dateIconMarker`, a small calendar before it.
    public var showsDateIcon = false

    public init(chargeFraction: Double? = nil, cycleCount: Int? = nil, temperatureText: String? = nil,
                healthFraction: Double? = nil, timeRemainingMinutes: Int? = nil, isCalculatingTimeRemaining: Bool = false, isCharging: Bool = false,
                isExternalPowerConnected: Bool = false, isFullyCharged: Bool = false,
                systemWatts: Double? = nil, batteryWatts: Double? = nil, chargerWatts: Int? = nil) {
        self.chargeFraction = chargeFraction
        self.cycleCount = cycleCount
        self.temperatureText = temperatureText
        self.healthFraction = healthFraction
        self.timeRemainingMinutes = timeRemainingMinutes
        self.isCalculatingTimeRemaining = isCalculatingTimeRemaining
        self.isCharging = isCharging
        self.isExternalPowerConnected = isExternalPowerConnected
        self.isFullyCharged = isFullyCharged
        self.systemWatts = systemWatts
        self.batteryWatts = batteryWatts
        self.chargerWatts = chargerWatts
    }
}

public enum MenuBarFormatter {
    /// Replaces every token in `format`; unavailable values render as "–", and a
    /// token with nothing to show is left out along with a space beside it.
    public static func render(_ format: String, values v: MenuBarValues) -> String {
        var text = format
        var removed = false
        let shown = MenuBarToken.tokens(in: format)
        let dayCalendar = v.showsDateIcon && shown.contains(.day)
        let iconToken = v.showsDateIcon && !dayCalendar ? shown.first(where: \.isDate) : nil
        for token in MenuBarToken.allCases where text.contains(token.rawValue) {
            var value = value(for: token, in: v) ?? "–"
            if token == iconToken, !value.isEmpty { value = dateIconMarker + value }
            if dayCalendar, token == .day, !value.isEmpty { value = dayCalendarMarker + value }
            if value.isEmpty {
                removed = true
                for spaced in [" " + token.rawValue, token.rawValue + " ", token.rawValue] {
                    text = text.replacingOccurrences(of: spaced, with: "")
                }
            } else {
                text = text.replacingOccurrences(of: token.rawValue, with: value)
            }
        }
        if removed { text = dropStraySeparators(text) }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Stands in the text for the calendar the label draws before the date.
    public static let dateIconMarker = "\u{E000}"
    /// Starts the day ("\u{E001}21") that the label draws inside a calendar.
    public static let dayCalendarMarker = "\u{E001}"

    static let separators: Set<String> = ["·", "•", "|", "/", "-", "–", "—"]

    /// After a token is left out, a separator that was beside it can end up at
    /// either end or next to another ("· 6.4 W"): those go.
    static func dropStraySeparators(_ text: String) -> String {
        var words: [String] = []
        for word in text.split(separator: " ").map(String.init) {
            if separators.contains(word), words.last.map(separators.contains) ?? true { continue }
            words.append(word)
        }
        while let last = words.last, separators.contains(last) { words.removeLast() }
        return words.joined(separator: " ")
    }

    static func value(for token: MenuBarToken, in v: MenuBarValues) -> String? {
        switch token {
        case .charge:
            guard v.showsCharge else { return "" }
            return v.chargeFraction.map { "\(Int(($0 * 100).rounded()))\(v.chargeIsRelative ? "·" : "")%" }
        case .cycles:
            return v.cycleCount.map(String.init)
        case .temperature:
            return v.temperatureText
        case .health:
            return v.healthFraction.map { "\(Int(($0 * 100).rounded()))%" }
        case .timeRemaining:
            // Nothing to count down when full or when charging is paused on the
            // adapter; "Full" and "Not charging" are the status token's to show.
            if v.isFullyCharged || (v.isExternalPowerConnected && !v.isCharging) { return "" }
            if v.isCalculatingTimeRemaining { return "--:--" }
            return v.timeRemainingMinutes.map(DurationFormat.hoursMinutes)
        case .status:
            if v.isFullyCharged { return "Full" }
            if v.isCharging { return "Charging" }
            return v.isExternalPowerConnected ? "Not charging" : "Battery"
        case .systemPower:
            return v.systemWatts.map { String(format: "%.1f W", $0) }
        case .batteryPower:
            return v.batteryWatts.map { String(format: "%@%.1f W", $0 >= 0 ? "+" : "−", abs($0)) }
        case .charger:
            return v.chargerWatts.flatMap { $0 > 0 ? "\($0) W" : nil }
        case .day, .date, .weekday, .dayMonth:
            return dateText(for: token, in: v)
        }
    }

    /// The date pieces, each in the region's own order and words: "21",
    /// "21/12", "lun", "21 dic" in Spanish (Spain); "21", "12/21", "Mon", "Dec 21" in US English.
    static func dateText(for token: MenuBarToken, in v: MenuBarValues) -> String? {
        var style = Date.FormatStyle(date: .omitted, time: .omitted, locale: v.locale,
                                     calendar: v.locale.calendar, timeZone: v.timeZone)
        switch token {
        case .day: style = style.day()
        case .date: style = style.day().month(.defaultDigits)
        case .weekday: style = style.weekday(.abbreviated)
        case .dayMonth: style = style.day().month(.abbreviated)
        default: return nil
        }
        return v.date.formatted(style)
    }
}
