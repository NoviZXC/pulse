import Foundation
import Testing
@testable import CitrusKit

struct TimeEstimateTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func reading(_ minute: Double, charge: Double = 0.5, watts: Double? = 10, rate: Double? = nil,
                        pluggedIn: Bool = false, charging: Bool = false) -> BatteryTimeEstimator.Reading {
        BatteryTimeEstimator.Reading(date: start.addingTimeInterval(minute * 60), charge: charge, ratedWattHours: 60,
                                     watts: watts, chargePerMinute: rate, isPluggedIn: pluggedIn, isCharging: charging)
    }

    /// `count` saved minutes on battery ending at `start`, at a steady power and drain.
    static func history(watts: Double, count: Int, percentPerMinute: Double = 0) -> [PowerMinute] {
        (0..<count).map {
            PowerMinute(start: start.addingTimeInterval(Double($0 - count) * 60), averageWatts: watts, peakWatts: watts,
                        chargePercent: 90 - Int(Double($0) * percentPerMinute), onAdapter: false)
        }
    }

    static func habits(watts: Double, count: Int = 300) -> BatteryHabits {
        BatteryHabits(minutes: history(watts: watts, count: count), sleeps: [], now: start)
    }

    @Test func steadyUseGivesEnergyOverPower() {
        var estimator = BatteryTimeEstimator()
        for minute in 0...30 { estimator.add(Self.reading(Double(minute))) }
        // Half of 60 Wh at 10 W.
        #expect(estimator.estimate() == .untilEmpty(minutes: 180))
    }

    @Test func calculatesWithoutHistoryUntilItHasReadings() {
        var estimator = BatteryTimeEstimator()
        #expect(estimator.estimate() == nil)
        estimator.add(Self.reading(0))
        estimator.add(Self.reading(1))
        #expect(estimator.estimate() == .calculating(charging: false))
        for minute in 2...4 { estimator.add(Self.reading(Double(minute))) }
        #expect(estimator.estimate()?.isCalculating == false)
    }

    @Test func historyGivesAnEstimateFromTheFirstReading() {
        var estimator = BatteryTimeEstimator(habits: Self.habits(watts: 10))
        estimator.add(Self.reading(0))
        #expect(estimator.estimate() == .untilEmpty(minutes: 180))
        // Too little history says nothing.
        #expect(Self.habits(watts: 10, count: 59).averageWatts == nil)
    }

    @Test func aSuddenChangeMovesTheEstimateSteadily() {
        var estimator = BatteryTimeEstimator(habits: Self.habits(watts: 10))
        for minute in 0...30 { estimator.add(Self.reading(Double(minute))) }
        var previous = estimator.estimate()!.minutes!
        for minute in 31...60 {
            estimator.add(Self.reading(Double(minute), watts: 40))
            let minutes = estimator.estimate()!.minutes!
            #expect(minutes <= previous)
            #expect(Double(minutes) > Double(previous) * 0.75)
            previous = minutes
        }
        // Heavy use for half an hour counts, without being taken to last for good.
        #expect((45..<100).contains(previous))
    }

    @Test func pluggingInStartsAgain() {
        var estimator = BatteryTimeEstimator()
        for minute in 0...30 { estimator.add(Self.reading(Double(minute), watts: 40)) }
        estimator.add(Self.reading(31, pluggedIn: true))
        #expect(estimator.estimate() == nil)
        estimator.add(Self.reading(32))
        #expect(estimator.estimate() == .calculating(charging: false))
        for minute in 33...60 { estimator.add(Self.reading(Double(minute), watts: 10)) }
        #expect(estimator.estimate() == .untilEmpty(minutes: 180))
    }

    @Test func wakingAtHighPowerDoesNotMakeTheEstimateJump() {
        for asleep in [10.0, 480] {
            var estimator = BatteryTimeEstimator(habits: Self.habits(watts: 10))
            for minute in 0...30 { estimator.add(Self.reading(Double(minute))) }
            // One reading as the Mac wakes, busy, then five-second ones.
            estimator.add(Self.reading(30 + asleep, watts: 40))
            #expect(estimator.estimate() == .untilEmpty(minutes: 180))
            estimator.add(Self.reading(30 + asleep + 5.0 / 60, watts: 40))
            #expect(estimator.estimate()!.minutes! > 160)
        }
    }

    @Test func aBusySecondBeforeSleepIsForgottenOvernight() {
        var estimator = BatteryTimeEstimator(habits: Self.habits(watts: 10))
        for minute in 0...30 { estimator.add(Self.reading(Double(minute), watts: 40)) }
        #expect(estimator.estimate()!.minutes! < 90)
        estimator.add(Self.reading(510))
        #expect(estimator.estimate() == .untilEmpty(minutes: 180))
    }

    @Test func habitsLeaveOutTheAdapterSleepAndFailedReadings() {
        var minutes = Self.history(watts: 8, count: 120)
        for index in 0..<30 { minutes[index].onAdapter = true; minutes[index].averageWatts = 50 }
        for index in 30..<40 { minutes[index].averageWatts = 30 }
        minutes[50].averageWatts = 0
        let sleep = DateInterval(start: minutes[30].start, end: minutes[40].start)
        let habits = BatteryHabits(minutes: minutes, sleeps: [sleep], now: Self.start)
        #expect(habits.minutes == 79)
        #expect(abs(habits.averageWatts! - 8) < 0.001)
    }

    @Test func dischargesCorrectTheRatedCapacity() {
        // 12 W for 200 minutes is 40 Wh, over 50% of the battery: 80 Wh a charge.
        let habits = BatteryHabits(minutes: Self.history(watts: 12, count: 201, percentPerMinute: 0.25),
                                   sleeps: [], now: Self.start)
        #expect(abs(habits.measuredShare - 0.5) < 0.001)
        #expect(abs(habits.measuredWattHours - 40) < 0.001)
        #expect((72...73).contains(habits.wattHours(rated: 60)))
        // Never far from the rating, whatever a bad gauge reports.
        #expect(habits.wattHours(rated: 30) == 39)
        #expect(BatteryHabits().wattHours(rated: 60) == 60)
    }

    @Test func resumesTheDischargeUnderWayAtLaunch() {
        var minutes = Self.history(watts: 20, count: 40)
        minutes[9].onAdapter = true
        for index in 0..<9 { minutes[index].averageWatts = 60 }
        var estimator = BatteryTimeEstimator()
        estimator.add(Self.reading(0, watts: 20))
        estimator.resume(from: minutes, sleeps: [], now: Self.start)
        #expect(estimator.estimate() == .untilEmpty(minutes: 90))
        // Plugged in, saved minutes on battery say nothing about now.
        var plugged = BatteryTimeEstimator()
        plugged.add(Self.reading(0, pluggedIn: true))
        plugged.resume(from: minutes, sleeps: [], now: Self.start)
        #expect(plugged.estimate() == nil)
    }

    @Test func resumingLeavesOutBriefWakes() {
        var minutes = Self.history(watts: 20, count: 60)
        for index in 40..<55 { minutes[index].averageWatts = 1 }
        let sleep = DateInterval(start: minutes[40].start, end: minutes[55].start)
        var estimator = BatteryTimeEstimator()
        estimator.add(Self.reading(0, watts: 20))
        estimator.resume(from: minutes, sleeps: [sleep], now: Self.start)
        #expect(estimator.estimate() == .untilEmpty(minutes: 90))
    }

    private static func snapshot(_ changes: [String: Any] = [:], percent: Int? = 50) -> MacBatterySnapshot {
        let registry: [String: Any] = [
            "AppleRawCurrentCapacity": 2500, "AppleRawMaxCapacity": 5000, "Voltage": 11400, "Amperage": -1000,
            "IsCharging": false, "ExternalConnected": false, "FullyCharged": false,
        ]
        return MacBatterySnapshot(registry: registry.merging(changes) { $1 }, smc: nil,
                                  powerSource: PowerSourceInfo(chargePercent: percent))
    }

    @Test func readingsComeFromTheBattery() throws {
        let reading = try #require(BatteryTimeEstimator.Reading(battery: Self.snapshot(), systemWatts: 9, date: Self.start))
        // 5 Ah in three cells.
        #expect(abs(reading.ratedWattHours - 57) < 0.001)
        #expect(reading.watts == 9)
        #expect(reading.charge == 0.5)
        // A failed power sensor leaves the battery's own output.
        let sensorless = BatteryTimeEstimator.Reading(battery: Self.snapshot(), systemWatts: 0, date: Self.start)
        #expect(abs((sensorless?.watts ?? 0) - 11.4) < 0.001)
        // macOS's percentage wins where the gauge's differs.
        let shown = BatteryTimeEstimator.Reading(battery: Self.snapshot(percent: 52), systemWatts: 9, date: Self.start)
        #expect(abs((shown?.charge ?? 0) - 0.515) < 0.001)
    }

    @Test func missingReadingsLeaveMacOSsEstimate() {
        let noVoltage = MacBatterySnapshot(registry: ["AppleRawCurrentCapacity": 2500, "AppleRawMaxCapacity": 5000],
                                           smc: nil, powerSource: nil)
        #expect(BatteryTimeEstimator.Reading(battery: noVoltage, systemWatts: 9, date: Self.start) == nil)
        let noCurrent = MacBatterySnapshot(registry: [
            "AppleRawCurrentCapacity": 2500, "AppleRawMaxCapacity": 5000, "Voltage": 11400,
            "IsCharging": true, "ExternalConnected": true,
        ], smc: nil, powerSource: PowerSourceInfo(timeToFullMinutes: 80))
        #expect(BatteryTimeEstimator.Reading(battery: noCurrent, systemWatts: 9, date: Self.start) == nil)
        #expect(BatteryTime(macOS: noCurrent) == .untilCharged(minutes: 80, percent: 100))
    }

    @Test func chargingCountsToTheLimitOrFull() {
        var estimator = BatteryTimeEstimator()
        // Plugging in: the climbing current of the first minute doesn't count.
        estimator.add(Self.reading(-1))
        for minute in [0, 0.5, 0.9] {
            estimator.add(Self.reading(minute, rate: 0.001, pluggedIn: true, charging: true))
        }
        #expect(estimator.estimate(limitPercent: 80) == .calculating(charging: true))
        for minute in 1...5 {
            estimator.add(Self.reading(Double(minute), rate: 0.005, pluggedIn: true, charging: true))
        }
        #expect(estimator.estimate(limitPercent: 80) == .untilCharged(minutes: 60, percent: 80))
        // Slows down near full: longer than at a constant rate.
        guard case let .untilCharged(minutes, 100) = estimator.estimate() else { Issue.record("not to full"); return }
        #expect((101...130).contains(minutes))
        // At the limit the countdown ends; it doesn't start again to full.
        estimator.add(Self.reading(5.5, charge: 0.803, rate: 0.005, pluggedIn: true, charging: true))
        #expect(estimator.estimate(limitPercent: 80) == .untilCharged(minutes: 1, percent: 80))
        // Charging well past the limit is macOS calibrating the gauge.
        estimator.add(Self.reading(6, charge: 0.85, rate: 0.005, pluggedIn: true, charging: true))
        guard case .untilCharged(_, 100) = estimator.estimate(limitPercent: 80) else { Issue.record("not to full"); return }
    }

    @Test func alreadyChargingAtLaunchEstimatesWithinAMinute() {
        var estimator = BatteryTimeEstimator()
        for second in stride(from: 0.0, through: 35, by: 5) {
            estimator.add(Self.reading(second / 60, rate: 0.01, pluggedIn: true, charging: true))
        }
        #expect(estimator.estimate(limitPercent: 80) == .untilCharged(minutes: 30, percent: 80))
    }

    @Test func aChargerTooWeakToChargeKeepsCalculating() {
        var estimator = BatteryTimeEstimator()
        for minute in 0...10 {
            estimator.add(Self.reading(Double(minute), rate: -0.001, pluggedIn: true, charging: true))
        }
        #expect(estimator.estimate() == .calculating(charging: true))
    }

    @Test func nearlyIdleIsCappedAndNeverZero() {
        var estimator = BatteryTimeEstimator()
        for minute in 0...30 { estimator.add(Self.reading(Double(minute), charge: 1, watts: 0.5)) }
        #expect(estimator.estimate() == .untilEmpty(minutes: 48 * 60))
        estimator.add(Self.reading(31, charge: 0))
        #expect(estimator.estimate() == .untilEmpty(minutes: 1))
    }

    @Test func onlyADischargeCountsAsTimeLeft() {
        #expect(BatteryTime.untilEmpty(minutes: 20).minutesToEmpty == 20)
        #expect(BatteryTime.untilCharged(minutes: 20, percent: 80).minutesToEmpty == nil)
        #expect(BatteryTime.calculating(charging: false).minutesToEmpty == nil)
    }

    @Test func summaries() {
        #expect(BatteryTime.untilEmpty(minutes: 252).summary == "4 h 12 min left")
        #expect(BatteryTime.untilCharged(minutes: 48, percent: 80).summary == "48 min until 80%")
        #expect(BatteryTime.untilCharged(minutes: 62, percent: 100).summary == "1 h 2 min until full")
    }
}
