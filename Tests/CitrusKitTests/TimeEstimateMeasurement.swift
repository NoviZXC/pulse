import Foundation
import Testing
@testable import CitrusKit

/// Measures the time estimate's error on recorded discharges. Not part of the
/// normal run: set CITRUS_MEASURE_HISTORY to copies of history.sqlite (never the
/// originals: opening one can migrate it), separated by colons.
///
/// At each minute of a discharge it asks how long the energy used over the next
/// `h` minutes would last, and compares that with `h`. macOS's figure isn't
/// saved, so an average over 10 minutes, which matched it within 11%, stands in.
struct TimeEstimateMeasurement {
    static let paths = ProcessInfo.processInfo.environment["CITRUS_MEASURE_HISTORY"]

    @Test(.enabled(if: paths != nil)) func errorOnRecordedDischarges() throws {
        var saved: [Date: PowerMinute] = [:]
        var sleeps: [DateInterval] = []
        for path in Self.paths!.split(separator: ":") {
            let store = try HistoryStore(url: URL(fileURLWithPath: String(path)))
            for minute in try store.powerMinutes(since: .distantPast) { saved[minute.start] = minute }
            sleeps += try store.sleepPeriods(since: .distantPast)
        }
        let minutes = saved.values.sorted { $0.start < $1.start }
        var runs: [[PowerMinute]] = [[]]
        for minute in minutes {
            if minute.onAdapter || runs.last!.last.map({ minute.start.timeIntervalSince($0.start) > 150 }) ?? false {
                runs.append([])
            }
            if !minute.onAdapter, minute.averageWatts > BatteryHabits.minimumWatts { runs[runs.count - 1].append(minute) }
        }
        runs.removeAll { $0.count < 25 }

        for horizon in [15, 30, 60, 120] {
            var pulse: [Double] = [], macOS: [Double] = []
            for run in runs {
                // Only what was known when the discharge began.
                let habits = BatteryHabits(minutes: minutes.filter { $0.start < run[0].start }, sleeps: sleeps,
                                           now: run[0].start)
                var estimator = BatteryTimeEstimator(habits: habits)
                var average = BatteryTimeEstimator.Average(minutes: 10)
                for index in run.indices.dropLast(horizon) {
                    estimator.add(.init(date: run[index].start.addingTimeInterval(60), charge: 0.5, ratedWattHours: 72,
                                        watts: run[index].averageWatts, chargePerMinute: nil,
                                        isPluggedIn: false, isCharging: false))
                    average.add(run[index].averageWatts, for: 1, elapsed: 1)
                    let used = run[(index + 1)...(index + horizon)].map(\.averageWatts).reduce(0, +) / 60
                    let share = used / habits.wattHours(rated: 72)
                    guard index >= 3, let minutes = estimator.minutesToUse(share: share) else { continue }
                    pulse.append(abs(log(minutes / Double(horizon))))
                    macOS.append(abs(log(used * 60 / (average.sum / average.weight) / Double(horizon))))
                }
            }
            func error(_ values: [Double]) -> String {
                guard !values.isEmpty else { return "-" }
                let mean = exp(values.reduce(0, +) / Double(values.count)) - 1
                let worst = exp(values.sorted()[values.count * 9 / 10]) - 1
                return String(format: "%.0f%% (1 in 10 over %.0f%%)", mean * 100, worst * 100)
            }
            print("\(horizon) min, \(pulse.count) estimates: Pulse \(error(pulse)), macOS stand-in \(error(macOS))")
        }
        let all = BatteryHabits(minutes: minutes, sleeps: sleeps, now: minutes.last!.start)
        print("Usual power \(all.averageWatts ?? 0) W over \(all.minutes) min; "
            + "a full charge gives \(all.wattHours(rated: 72)) Wh against 72 rated")
    }
}
