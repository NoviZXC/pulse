import Foundation

/// The span of time the window's pages show, shared by all of them: choosing
/// 7 days on one page shows 7 days on the others.
public enum TimeRange: String, CaseIterable, Sendable, Identifiable {
    case hour, day, week, month, quarter

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .hour: "1 Hour"
        case .day: "24 Hours"
        case .week: "7 Days"
        case .month: "30 Days"
        case .quarter: "90 Days"
        }
    }

    public var duration: TimeInterval {
        switch self {
        case .hour: 3600
        case .day: 86_400
        case .week: 7 * 86_400
        case .month: 30 * 86_400
        case .quarter: 90 * 86_400
        }
    }

    /// Chart buckets, so each chart has under about 200 points:
    /// 1 minute, 10 minutes, 1 hour, 6 hours and 1 day.
    public var bucket: TimeInterval {
        switch self {
        case .hour: 60
        case .day: 600
        case .week: 3600
        case .month: 21_600
        case .quarter: 86_400
        }
    }

    /// The range nearest `duration` among `supported`, to map a page's own
    /// periods onto the shared one.
    public static func nearest<T>(to duration: TimeInterval, in supported: [T], length: (T) -> TimeInterval) -> T? {
        supported.min { abs(log(length($0) / duration)) < abs(log(length($1) / duration)) }
    }

    /// This range if `supported` has it, otherwise the supported one closest in
    /// length. A page that can't show the chosen range shows the nearest one,
    /// without changing the choice for the other pages.
    public func nearest(in supported: [TimeRange]) -> TimeRange {
        if supported.contains(self) { return self }
        return supported.min { abs(log($0.duration / duration)) < abs(log($1.duration / duration)) } ?? self
    }
}
