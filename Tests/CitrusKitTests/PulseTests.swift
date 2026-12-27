import Foundation
import Testing
@testable import CitrusKit

/// Tests for what Pulse adds to Citrus Battery.
@Suite struct ChargeRelativeToLimitTests {
    @Test func scalesToTheMacOSLimit() {
        let status = ChargeLimitStatus(macOSLimitPercent: 80)
        #expect(status.fractionOfLimit(0.80) == 1)
        #expect(status.fractionOfLimit(0.40) == 0.5)
        #expect(status.fractionOfLimit(0) == 0)
    }

    @Test func calibrationChargeAboveTheLimitStaysAtFull() {
        #expect(ChargeLimitStatus(macOSLimitPercent: 80).fractionOfLimit(1.0) == 1)
    }

    @Test func noFixedLimitLeavesTheChargeAlone() {
        #expect(ChargeLimitStatus().fractionOfLimit(0.8) == 0.8)
        // Optimized Charging's hold is temporary.
        #expect(ChargeLimitStatus(optimizedChargingEnabled: true, optimizedChargingEngaged: true)
            .fractionOfLimit(0.8) == 0.8)
        // 100 means no limit; implausibly low limits aren't trusted.
        #expect(ChargeLimitStatus(smcChargeLevelLimit: 100).fractionOfLimit(0.8) == 0.8)
        #expect(ChargeLimitStatus(macOSLimitPercent: 20).fractionOfLimit(0.1) == 0.1)
    }

    @Test func intelSMCLimitCounts() {
        #expect(ChargeLimitStatus(smcChargeLevelLimit: 60).fractionOfLimit(0.6) == 1)
    }
}

@Suite struct ProcessRuleEngineTests {
    let start = Date(timeIntervalSince1970: 1_000_000)
    let app = "/Applications/Busy.app"

    /// Feeds 10-second readings of `cores` (and `watts`) for `seconds`, returning all events.
    func run(_ engine: inout ProcessRuleEngine, cores: Double, watts: Double = 0, seconds: Int,
             from offset: Int = 0, onBattery: Bool = false, app: String? = nil) -> [ProcessEvent] {
        var events: [ProcessEvent] = []
        for second in stride(from: offset + 10, through: offset + seconds, by: 10) {
            let usage = [app ?? self.app: AppUsage(joules: watts * 10, cpuSeconds: cores * 10)]
            events += engine.observe(usage, interval: 10, at: start.addingTimeInterval(TimeInterval(second)),
                                     onBattery: onBattery)
        }
        return events
    }

    @Test func oneFullCoreForFiveMinutesFlagsOnce() {
        var engine = ProcessRuleEngine()
        let early = run(&engine, cores: 1.2, seconds: 280)
        #expect(early.filter { $0.kind == .sustainedCPU }.isEmpty)   // window not yet covered
        let events = run(&engine, cores: 1.2, seconds: 600, from: 280)
        let cpu = events.filter { $0.kind == .sustainedCPU }
        #expect(cpu.count == 1)
        #expect(abs((cpu.first?.value ?? 0) - 1.2) < 0.01)
    }

    @Test func aVideoCallBelowOneCoreIsNotFlagged() {
        var engine = ProcessRuleEngine()
        #expect(run(&engine, cores: 0.4, seconds: 1200).isEmpty)
    }

    @Test func flagsAgainAfterFallingBelowTheThreshold() {
        var engine = ProcessRuleEngine()
        var events = run(&engine, cores: 1.5, seconds: 400)
        events += run(&engine, cores: 0.1, seconds: 400, from: 400)
        events += run(&engine, cores: 1.5, seconds: 400, from: 800)
        #expect(events.filter { $0.kind == .sustainedCPU }.count == 2)
    }

    @Test func spikesAreRecordedAtMostOncePerFiveMinutes() {
        var engine = ProcessRuleEngine()
        var events = run(&engine, cores: 3, seconds: 30)
        events += run(&engine, cores: 0, seconds: 30, from: 30, app: "/other")
        events += run(&engine, cores: 3, seconds: 10, from: 60)     // within the cooldown
        events += run(&engine, cores: 3, seconds: 10, from: 400)    // after it
        let spikes = events.filter { $0.kind == .spike }
        #expect(spikes.count == 2)
        #expect(!ProcessEvent.Kind.spike.notifies)
    }

    @Test func stillBusyAfterSleepIsNotFlaggedAgain() {
        var engine = ProcessRuleEngine()
        var events = run(&engine, cores: 1.5, seconds: 400)
        _ = engine.observe([app: AppUsage(cpuSeconds: 1)], interval: 3600, at: start.addingTimeInterval(4000),
                           onBattery: false)
        events += run(&engine, cores: 1.5, seconds: 400, from: 4000)
        #expect(events.filter { $0.kind == .sustainedCPU }.count == 1)
    }

    @Test func batteryEnergyNeedsTheWholeWindowOnBattery() {
        var engine = ProcessRuleEngine()
        #expect(run(&engine, cores: 0.2, watts: 4, seconds: 1200, onBattery: false)
            .filter { $0.kind == .batteryEnergy }.isEmpty)
        var onBattery = ProcessRuleEngine()
        let events = run(&onBattery, cores: 0.2, watts: 4, seconds: 1000, onBattery: true)
        #expect(events.filter { $0.kind == .batteryEnergy }.count == 1)
    }

    @Test func aGapStartsTheWindowsOver() {
        var engine = ProcessRuleEngine()
        _ = run(&engine, cores: 1.5, seconds: 200)
        // The Mac slept: the next reading covers far more than 10 seconds.
        _ = engine.observe([app: AppUsage(cpuSeconds: 1)], interval: 600, at: start.addingTimeInterval(800),
                           onBattery: false)
        let events = run(&engine, cores: 1.5, seconds: 200, from: 800)
        #expect(events.filter { $0.kind == .sustainedCPU }.isEmpty)
    }

    @Test func sleepBlockerReportedOnceAfterThreshold() {
        var engine = ProcessRuleEngine()
        let blocker = SleepBlocker(owner: "/usr/bin/caffeinate", since: start)
        let before = engine.observe([:], interval: 10, at: start.addingTimeInterval(29 * 60), onBattery: false,
                                    blockers: [blocker])
        let after = engine.observe([:], interval: 10, at: start.addingTimeInterval(31 * 60), onBattery: false,
                                   blockers: [blocker])
        // Its oldest assertion ends but a newer, also long, one remains: still the same episode.
        let newer = SleepBlocker(owner: "/usr/bin/caffeinate", since: start.addingTimeInterval(60))
        let again = engine.observe([:], interval: 10, at: start.addingTimeInterval(45 * 60), onBattery: false,
                                   blockers: [newer])
        #expect(before.isEmpty)
        #expect(after.map(\.kind) == [.sleepBlock])
        #expect(again.isEmpty)
        #expect(engine.reportedBlockers == ["/usr/bin/caffeinate"])
    }

    @Test func blockerReportedBeforeQuittingIsNotReportedOnLaunch() {
        var engine = ProcessRuleEngine(reportedBlockers: ["/Applications/Vorssaint.app"])
        let events = engine.observe([:], interval: 10, at: start.addingTimeInterval(3 * 3600), onBattery: false,
                                    blockers: [SleepBlocker(owner: "/Applications/Vorssaint.app", since: start)])
        #expect(events.isEmpty)
    }

    @Test func keepingOnlyTheDisplayOnIsNotABlocker() {
        var engine = ProcessRuleEngine()
        let video = SleepBlocker(owner: "/Applications/Safari.app", keepsDisplayOn: true, since: start)
        #expect(engine.observe([:], interval: 10, at: start.addingTimeInterval(3600), onBattery: false,
                               blockers: [video]).isEmpty)
    }
}

@Suite struct NotificationThrottleTests {
    let date = Date(timeIntervalSince1970: 1_000_000)

    @Test func atMostOncePerAppPerHour() {
        var throttle = NotificationThrottle()
        let event = ProcessEvent(date: date, app: "/a", kind: .sustainedCPU, value: 2)
        let first = throttle.shouldNotify(event, ignored: [])
        var later = event
        later.date = date.addingTimeInterval(1800)
        later.kind = .batteryEnergy
        let withinTheHour = throttle.shouldNotify(later, ignored: [])
        later.date = date.addingTimeInterval(3601)
        let afterTheHour = throttle.shouldNotify(later, ignored: [])
        #expect(first)
        #expect(!withinTheHour)
        #expect(afterTheHour)
    }

    @Test func ignoredAppsAndRecordOnlyKindsStayQuiet() {
        var throttle = NotificationThrottle()
        let ignored = throttle.shouldNotify(ProcessEvent(date: date, app: "/a", kind: .sustainedCPU, value: 2),
                                            ignored: ["/a"])
        let spike = throttle.shouldNotify(ProcessEvent(date: date, app: "/b", kind: .spike, value: 3), ignored: [])
        let report = throttle.shouldNotify(ProcessEvent(date: date, app: "/c", kind: .systemReport, value: 1),
                                           ignored: [])
        #expect(!ignored)
        #expect(!spike)
        #expect(!report)
    }
}

@Suite struct CPUResourceReportTests {
    static let sample = """
        Date/Time:        2026-12-19 19:32:21.819 -0500
        End time:         2026-12-19 19:34:03.207 -0500
        Command:          siriactionsd
        Path:             /System/Library/PrivateFrameworks/VoiceShortcuts.framework/Versions/A/Support/siriactionsd
        Event:            cpu usage
        Action taken:     none
        CPU:              90 seconds cpu time over 101 seconds (89% cpu average), exceeding limit of 50% cpu over 180 seconds
        """

    @Test func readsPathDateAndAverage() throws {
        let event = try #require(CPUResourceReport.parse(Self.sample))
        #expect(event.app.hasSuffix("/siriactionsd"))
        #expect(event.kind == .systemReport)
        #expect(abs(event.value - 0.89) < 0.001)
        #expect(event.date == Date(timeIntervalSince1970: 1_797_726_741.819))
    }

    @Test func extensionsCountAsTheirApp() throws {
        let widget = Self.sample.replacingOccurrences(
            of: "/System/Library/PrivateFrameworks/VoiceShortcuts.framework/Versions/A/Support/siriactionsd",
            with: "/Applications/Claude Duet.app/Contents/PlugIns/Widget.appex/Contents/MacOS/Widget")
        #expect(try #require(CPUResourceReport.parse(widget)).app == "/Applications/Claude Duet.app")
    }

    @Test func ignoresOtherReports() {
        #expect(CPUResourceReport.parse(Self.sample.replacingOccurrences(of: "cpu usage", with: "disk writes")) == nil)
        #expect(CPUResourceReport.parse("not a report") == nil)
    }
}

@Suite struct ProcessStoreTests {
    let now = Date(timeIntervalSince1970: 2_000_000_000)

    @Test func idleProcessesAreNotKeptInReadingsButCountHourly() throws {
        let store = try ProcessStore(url: nil)
        try store.record(["/busy": AppUsage(joules: 5, cpuSeconds: 4), "/idle": AppUsage(joules: 0.01, cpuSeconds: 0.01)],
                         interval: 10, at: now, onBattery: false)
        #expect(try store.totals(since: now.addingTimeInterval(-60), from: .readings).map(\.app) == ["/busy"])
        #expect(try store.totals(since: now.addingTimeInterval(-3600), from: .hours).map(\.app).sorted()
            == ["/busy", "/idle"])
    }

    @Test func batteryOnlyCountsReadingsTakenOnBattery() throws {
        let store = try ProcessStore(url: nil)
        try store.record(["/app": AppUsage(joules: 10, cpuSeconds: 6)], interval: 60, at: now.addingTimeInterval(-120),
                         onBattery: false)
        try store.record(["/app": AppUsage(joules: 4, cpuSeconds: 3)], interval: 60, at: now, onBattery: true)
        let since = now.addingTimeInterval(-3600)
        #expect(try store.totals(since: since).first?.cpuSeconds == 9)
        #expect(try store.totals(since: since, onBatteryOnly: true).first?.cpuSeconds == 3)
        let series = try store.series(app: "/app", since: since, bucket: 3600, now: now, onBatteryOnly: true)
        #expect(series.map(\.cores).reduce(0, +) * 3600 == 3)
        // Hourly totals don't record the power source, so the filter doesn't apply.
        #expect(try store.totals(since: since, from: .hours, onBatteryOnly: true).first?.cpuSeconds == 9)
        do {
            try store.clearActivity()
            #expect(try store.totals(since: .distantPast).isEmpty)
            #expect(try store.totals(since: .distantPast, from: .hours).isEmpty)
        }
    }

    @Test func detailForSevenDaysHourlyForNinety() throws {
        let store = try ProcessStore(url: nil)
        let old = now.addingTimeInterval(-8 * 86_400)
        try store.record(["/app": AppUsage(joules: 10, cpuSeconds: 10)], interval: 60, at: old, onBattery: false)
        try store.record(["/app": AppUsage(joules: 10, cpuSeconds: 10)], interval: 60, at: now, onBattery: false)
        // The 8-day-old reading is gone; its hour remains.
        #expect(try store.totals(since: now.addingTimeInterval(-30 * 86_400), from: .readings).first?.cpuSeconds == 10)
        #expect(try store.totals(since: now.addingTimeInterval(-30 * 86_400), from: .hours).first?.cpuSeconds == 20)
        try store.prune(before: now.addingTimeInterval(91 * 86_400))
        #expect(try store.totals(since: .distantPast, from: .hours).isEmpty)
    }

    @Test func seriesHasEveryBucketWithZerosForGaps() throws {
        let store = try ProcessStore(url: nil)
        let base = Date(timeIntervalSince1970: 1_800_000_000) // a whole minute
        try store.record(["/app": AppUsage(joules: 180, cpuSeconds: 90)], interval: 60, at: base, onBattery: false)
        try store.record(["/app": AppUsage(joules: 60, cpuSeconds: 30)], interval: 60,
                         at: base.addingTimeInterval(120), onBattery: false)
        let points = try store.series(app: "/app", since: base, bucket: 60, now: base.addingTimeInterval(150))
        #expect(points.map(\.cores) == [1.5, 0, 0.5])
        #expect(points.first?.watts == 3)
        #expect(try store.series(app: "/unknown", since: base, bucket: 60, now: base).isEmpty)
    }

    @Test func eventsFilterByAppInTheQuery() throws {
        let store = try ProcessStore(url: nil)
        let mine = ProcessEvent(date: now, app: "/a", kind: .sleepBlock, value: 31, detail: "caffeinate")
        let other = ProcessEvent(date: now.addingTimeInterval(1), app: "/b", kind: .spike, value: 3)
        try store.insert([mine, other])
        #expect(try store.events(since: now.addingTimeInterval(-1)) == [other, mine])
        #expect(try store.events(since: now.addingTimeInterval(-1), app: "/a") == [mine])
    }

    @Test func reportsAreRecordedOnceIncludingUnreadableOnes() throws {
        let store = try ProcessStore(url: nil)
        let event = ProcessEvent(date: now, app: "/x", kind: .systemReport, value: 0.9)
        try store.recordReports([("x.cpu_resource.diag", event), ("bad.cpu_resource.diag", nil)])
        #expect(try store.seenReports() == ["x.cpu_resource.diag", "bad.cpu_resource.diag"])
        #expect(try store.events(since: now.addingTimeInterval(-1)) == [event])
    }

    @Test func reportedBlockersPersist() throws {
        let store = try ProcessStore(url: nil)
        try store.setReportedBlockers(["/a", "/b"])
        try store.setReportedBlockers(["/b"])
        #expect(try store.reportedBlockers() == ["/b"])
    }
}

@Suite struct ChargingOnHoldTests {
    /// Plugged in at 80%, not charging, as with macOS's Charge Limit at 80%.
    static func heldAt80(notChargingReason: Int? = nil) -> MacBatterySnapshot {
        var registry: [String: Any] = [
            "CurrentCapacity": 80, "MaxCapacity": 100, "IsCharging": false, "ExternalConnected": true,
            "FullyCharged": false, "InstantAmperage": 0, "Voltage": 12500,
        ]
        if let notChargingReason { registry["ChargerData"] = ["NotChargingReason": notChargingReason] }
        return MacBatterySnapshot(registry: registry, smc: nil, powerSource: nil)
    }

    @Test func heldByTheMacOSLimitIsOnHold() {
        #expect(Self.heldAt80().isChargingOnHold(limit: ChargeLimitStatus(macOSLimitPercent: 80)))
    }

    @Test func pausedBySystemSettingsIsOnHoldWithoutAKnownLimit() {
        let paused = Self.heldAt80(notChargingReason: MacBatterySnapshot.pausedBySystemChargingSettings)
        #expect(paused.isChargingOnHold(limit: nil))
    }

    @Test func farBelowTheLimitIsNotOnHold() {
        // Plugged into an adapter too weak for the load at 45%, with an 80% limit set.
        var registry: [String: Any] = ["CurrentCapacity": 45, "MaxCapacity": 100, "IsCharging": false,
                                       "ExternalConnected": true, "FullyCharged": false]
        registry["Voltage"] = 11800
        let battery = MacBatterySnapshot(registry: registry, smc: nil, powerSource: nil)
        #expect(!battery.isChargingOnHold(limit: ChargeLimitStatus(macOSLimitPercent: 80)))
    }

    @Test func pluggedInWithoutALimitIsNot() {
        #expect(!Self.heldAt80().isChargingOnHold(limit: ChargeLimitStatus()))
        #expect(!Self.heldAt80().isChargingOnHold(limit: nil))
    }
}

@Suite struct RelativeChargeMarkTests {
    @Test func relativeChargeIsMarkedWithADot() {
        var values = MenuBarValues(chargeFraction: 1)
        #expect(MenuBarFormatter.render("%CHARGE%", values: values) == "100%")
        values.chargeIsRelative = true
        #expect(MenuBarFormatter.render("%CHARGE%", values: values) == "100·%")
    }
}

@Suite struct ThermalTests {
    static func flt(_ value: Float) -> SMCValue {
        SMCValue(type: "flt ", bytes: withUnsafeBytes(of: value.bitPattern.littleEndian, Array.init))
    }

    @Test func readsFanRangeAndHottestCPUSensor() {
        let smc = FakeSMC(values: [
            "FNum": SMCValue(type: "ui8 ", bytes: [1]),
            "F0Ac": Self.flt(2501), "F0Mn": Self.flt(2000), "F0Mx": Self.flt(8250),
            "Tp05": Self.flt(59.8), "Tp07": Self.flt(66.9), "Te07": Self.flt(56.3),
            "Tp0a": Self.flt(0),          // unused sensor
        ])
        let thermal = ThermalReader(smc: smc).read()
        #expect(thermal.fan == FanReading(rpm: 2501, minimumRPM: 2000, maximumRPM: 8250))
        #expect(abs((thermal.cpuCelsius ?? 0) - 66.9) < 0.01)
        #expect(abs((thermal.fan?.fractionOfRange ?? 0) - 501.0 / 6250) < 0.0001)
    }

    @Test func fanlessMacHasTemperatureOnly() {
        let thermal = ThermalReader(smc: FakeSMC(values: ["Tp01": Self.flt(45)])).read()
        #expect(thermal.fan == nil)
        #expect(thermal.cpuCelsius == 45)
    }

    @Test func aMinuteSavedInTwoPartsAddsUp() throws {
        let store = try ProcessStore(url: nil)
        let minute = Date(timeIntervalSince1970: 1_800_000_000)
        try store.recordThermal(at: minute, fan: (6000, 2), cpu: (100, 2))   // before a short sleep
        try store.recordThermal(at: minute, fan: (6000, 1), cpu: (80, 1))    // after it
        let point = try #require(try store.thermalSeries(since: minute, bucket: 60).first)
        #expect(point.fanRPM == 4000)
        #expect(point.cpuCelsius == 60)
    }

    @Test func sensorsMissedAtFirstAreFoundLater() {
        final class Sensors: SMCReading, @unchecked Sendable {
            var values: [String: SMCValue] = [:]
            func read(_ key: String) -> SMCValue? { values[key] }
        }
        let sensors = Sensors()
        sensors.values = ["Tp05": ThermalTests.flt(50), "Tp0g": ThermalTests.flt(0)]
        let reader = ThermalReader(smc: sensors)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(reader.read(now: start).cpuCelsius == 50)
        sensors.values["Tp0g"] = ThermalTests.flt(70)
        #expect(reader.read(now: start.addingTimeInterval(10)).cpuCelsius == 50)
        #expect(reader.read(now: start.addingTimeInterval(ThermalReader.rediscoveryInterval)).cpuCelsius == 70)
    }

    @Test func stoppedFanSitsAtTheBottomOfItsRange() {
        #expect(FanReading(rpm: 0, minimumRPM: 2000, maximumRPM: 8000).fractionOfRange == 0)
    }

    @Test func minuteAveragesAreBucketedAndKeptSevenDays() throws {
        let store = try ProcessStore(url: nil)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        try store.recordThermal(at: base, fan: (4000, 2), cpu: (100, 2))
        try store.recordThermal(at: base.addingTimeInterval(60), fan: (4000, 1), cpu: (70, 1))
        try store.recordThermal(at: base.addingTimeInterval(120), fan: (0, 0), cpu: (60, 1))
        let hourly = try store.thermalSeries(since: base, bucket: 3600)
        #expect(hourly.count == 1)
        // Weighted by readings: 3 fan readings totalling 8000, 4 CPU readings totalling 230.
        #expect(abs((hourly.first?.fanRPM ?? 0) - 8000.0 / 3) < 0.001)
        #expect(hourly.first?.cpuCelsius == 57.5)
        #expect(try store.thermalSeries(since: base, bucket: 60).map(\.fanRPM) == [2000, 4000, nil])
        try store.prune(before: base.addingTimeInterval(8 * 86_400))
        #expect(try store.thermalSeries(since: .distantPast, bucket: 60).isEmpty)
    }
}

@Suite struct ChargeVisibilityTests {
    @Test func chargeShowsOnlyWhenChosen() {
        #expect(ChargeVisibility.always.shows(pluggedIn: true) && ChargeVisibility.always.shows(pluggedIn: false))
        #expect(ChargeVisibility.pluggedIn.shows(pluggedIn: true) && !ChargeVisibility.pluggedIn.shows(pluggedIn: false))
        #expect(!ChargeVisibility.onBattery.shows(pluggedIn: true) && ChargeVisibility.onBattery.shows(pluggedIn: false))
    }

    @Test func hiddenChargeLeavesTheRestOfTheText() {
        var values = MenuBarValues(chargeFraction: 0.8, systemWatts: 5)
        values.showsCharge = false
        #expect(MenuBarFormatter.render("%CHARGE% %SYSWATT%", values: values) == "5.0 W")
        #expect(MenuBarFormatter.render("%CHARGE% · %SYSWATT%", values: values) == "5.0 W")
        #expect(MenuBarFormatter.render("%SYSWATT% · %CHARGE%", values: values) == "5.0 W")
        values.showsCharge = true
        #expect(MenuBarFormatter.render("%CHARGE% · %SYSWATT%", values: values) == "80% · 5.0 W")
    }
}

@Suite struct TimeRangeTests {
    @Test func unsupportedRangesFallBackToTheNearest() {
        #expect(TimeRange.week.nearest(in: [.hour, .day, .week]) == .week)
        #expect(TimeRange.quarter.nearest(in: [.hour, .day, .week]) == .week)
        #expect(TimeRange.hour.nearest(in: [.week, .month, .quarter]) == .week)
        // Closest by ratio: a week is 7 days, an hour is 1/24 of one.
        #expect(TimeRange.day.nearest(in: [.hour, .week]) == .week)
    }

    @Test func bucketsKeepChartsSmall() {
        for range in TimeRange.allCases {
            #expect(range.duration / range.bucket <= 200)
        }
    }
}

@Suite struct AttentionTests {
    let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func items(failures: [String] = [], advice: [BatteryAdvice] = [],
                       blockers: [SleepBlocker] = [], events: [ProcessEvent] = [],
                       ignored: Set<String> = [], limit: Int = 5) -> [AttentionItem] {
        Attention.items(failures: failures, advice: advice, blockers: blockers.map { ($0, "detail") },
                        events: events, ignoredApps: ignored, name: { ($0 as NSString).lastPathComponent },
                        now: now, limit: limit)
    }

    @Test func mostSevereFirstThenNewest() {
        let result = items(failures: ["Permanent failure"],
                           advice: [BatteryAdvice(level: .info, message: "fyi"),
                                    BatteryAdvice(level: .caution, message: "Charger too weak")],
                           blockers: [SleepBlocker(owner: "/Music", since: now.addingTimeInterval(-60))],
                           events: [ProcessEvent(date: now.addingTimeInterval(-600), app: "/Xcode",
                                                 kind: .sustainedCPU, value: 2),
                                    ProcessEvent(date: now.addingTimeInterval(-60), app: "/Safari",
                                                 kind: .batteryEnergy, value: 4)])
        #expect(result.map(\.title) == ["Permanent failure", "Charger too weak", "Safari drew 4.0 W on battery",
                                         "Xcode used 2.0 cores for a while", "Music is preventing sleep"])
        #expect(result.last?.destination == .activity(app: "/Music"))
    }

    @Test func leavesOutQuietOldIgnoredAndRepeatedEvents() {
        let result = items(events: [
            ProcessEvent(date: now.addingTimeInterval(-60), app: "/A", kind: .spike, value: 3),
            ProcessEvent(date: now.addingTimeInterval(-60), app: "/A", kind: .systemReport, value: 0.5),
            ProcessEvent(date: now.addingTimeInterval(-2 * 86_400), app: "/B", kind: .sustainedCPU, value: 2),
            ProcessEvent(date: now.addingTimeInterval(-60), app: "/C", kind: .sustainedCPU, value: 2),
            ProcessEvent(date: now.addingTimeInterval(-60), app: "/D", kind: .sustainedCPU, value: 3),
            ProcessEvent(date: now.addingTimeInterval(-120), app: "/D", kind: .sustainedCPU, value: 2),
        ], ignored: ["/C"])
        #expect(result.map(\.title) == ["D used 3.0 cores for a while"])
    }

    @Test func appKeepingTheMacAwakeIsListedOnce() {
        let result = items(blockers: [SleepBlocker(owner: "/Music", since: now.addingTimeInterval(-3600))],
                           events: [ProcessEvent(date: now.addingTimeInterval(-60), app: "/Music",
                                                 kind: .sleepBlock, value: 45)])
        #expect(result.map(\.title) == ["Music is preventing sleep"])
    }

    @Test func sleepAdviceOpensTheSleepPage() {
        let result = Attention.items(failures: [], advice: [],
                                     sleepAdvice: BatteryAdvice(level: .caution, message: "High drain asleep"),
                                     blockers: [], events: [], ignoredApps: [], name: { $0 }, now: now)
        #expect(result.map(\.destination) == [.sleep])
        #expect(result.first?.severity == .warning)
    }

    @Test func keepsToTheLimit() {
        let failures = (1...8).map { "Failure \($0)" }
        #expect(items(failures: failures, limit: 4).count == 4)
        #expect(items().isEmpty)
    }
}

struct PanelLayoutTests {
    @Test func savedLayoutRoundTrips() {
        let layout = PanelLayout(stored: "fan,-charge,health,battery,system,attention,-devices,significantEnergy,ring,doubleBar,circles")
        #expect(layout.order.first == .fan)
        #expect(layout.hidden == [.charge, .devices])
        #expect(PanelLayout(stored: layout.stored) == layout)
    }

    @Test func missingAndUnknownBlocksAreRepaired() {
        #expect(PanelLayout(stored: nil) == .standard)
        let layout = PanelLayout(stored: "system,bogus,system,charge")
        // Every block once; new ones after their default neighbour.
        #expect(Set(layout.order) == Set(PanelBlock.allCases))
        #expect(layout.order.count == PanelBlock.allCases.count)
        #expect(Array(layout.order.prefix(4)) == [.ring, .system, .fan, .attention])
        #expect(layout.order.firstIndex(of: .health)! == layout.order.firstIndex(of: .charge)! + 1)
    }

    @Test func onlyTheRingOfTheNewBlocksStartsShown() {
        // A new installation, and one that saved its order before they existed.
        for stored in [nil, "charge,health,battery,-system,fan,attention,significantEnergy,devices"] {
            let layout = PanelLayout(stored: stored)
            #expect(layout.hidden.isSuperset(of: [.doubleBar, .circles]))
            #expect(!layout.hidden.contains(.ring))
            #expect(layout.order.first == .ring)
        }
        #expect(PanelLayout(stored: "-system").hidden == [.system, .doubleBar, .circles])
        // Once turned on, they stay on.
        var layout = PanelLayout.standard
        layout.hidden.remove(.doubleBar)
        #expect(PanelLayout(stored: layout.stored).hidden == [.circles])
    }

    @Test func circlesRoundTripRepairAndSwap() {
        #expect(PanelCircles(stored: nil) == .standard)
        #expect(PanelCircles(stored: "power,bogus,power").readings == [.power, .source, .health, .cycles])
        var circles = PanelCircles.standard
        circles.set(.temperature, at: 0)
        circles.set(.time, at: 1)
        #expect(circles.readings == [.temperature, .time, .cycles, .health])
        #expect(PanelCircles(stored: circles.stored) == circles)
    }

    @Test func theSingleScaleAddsUpToANewBattery() {
        let worn = BatteryScale(chargeFraction: 0.5, healthFraction: 0.8)
        #expect(abs(worn.charge - 0.4) < 1e-9 && abs(worn.room - 0.4) < 1e-9 && abs(worn.wear - 0.2) < 1e-9)
        #expect(BatteryScale(chargeFraction: 1, healthFraction: 1.02) == BatteryScale(chargeFraction: 1, healthFraction: 1))
    }

    @Test func separatorsSkipBetweenBars() {
        let blocks: [PanelBlock] = [.charge, .health, .battery, .fan]
        #expect((0..<blocks.count).map { PanelLayout.separatorBefore($0, in: blocks) } == [false, false, true, true])
        #expect(PanelLayout.separatorBefore(0, in: [.system]))
    }

    @Test func visibleSkipsHiddenAndEmptyBlocks() {
        let layout = PanelLayout(stored: "-charge")
        #expect(layout.visible { $0 != .devices }.contains(.charge) == false)
        #expect(layout.visible { $0 != .devices }.contains(.devices) == false)
    }
}

struct MenuBarDateTests {
    /// Monday 21 December 2026, mid-afternoon in UTC.
    static func values(_ locale: String) -> MenuBarValues {
        var values = MenuBarValues(chargeFraction: 0.82)
        values.date = ISO8601DateFormatter().date(from: "2026-12-21T15:00:00Z")!
        values.locale = Locale(identifier: locale)
        values.timeZone = TimeZone(identifier: "UTC")!
        return values
    }

    @Test func followsTheRegion() {
        let es = Self.values("es_ES")
        #expect(MenuBarFormatter.render("%DAY%", values: es) == "21")
        #expect(MenuBarFormatter.render("%DATE%", values: es) == "21/12")
        #expect(MenuBarFormatter.render("%WEEKDAY%", values: es) == "lun")
        #expect(MenuBarFormatter.render("%DAYMONTH%", values: es) == "21 dic")
        let us = Self.values("en_US")
        #expect(MenuBarFormatter.render("%DATE%", values: us) == "12/21")
        #expect(MenuBarFormatter.render("%WEEKDAY% %DAYMONTH%", values: us) == "Mon Dec 21")
    }

    @Test func usesTheTimeZone() {
        var values = Self.values("en_GB")
        values.timeZone = TimeZone(identifier: "Pacific/Kiritimati")!  // UTC+14: already the 22nd
        #expect(MenuBarFormatter.render("%DAY%", values: values) == "22")
    }

    @Test func marksOnlyTheFirstDateForTheIcon() {
        var values = Self.values("en_GB")
        let m = MenuBarFormatter.dateIconMarker
        #expect(MenuBarFormatter.render("%CHARGE% %WEEKDAY% %DATE%", values: values) == "82% Mon 21/12")
        values.showsDateIcon = true
        #expect(MenuBarFormatter.render("%CHARGE% %WEEKDAY% %DATE%", values: values) == "82% \(m)Mon 21/12")
        #expect(MenuBarFormatter.render("%CHARGE%", values: values) == "82%")
    }

    @Test func putsTheDayInsideTheCalendar() {
        var values = Self.values("en_GB")
        values.showsDateIcon = true
        let d = MenuBarFormatter.dayCalendarMarker
        #expect(MenuBarFormatter.render("%WEEKDAY% %DAY%", values: values) == "Mon \(d)21")
        values.showsDateIcon = false
        #expect(MenuBarFormatter.render("%WEEKDAY% %DAY%", values: values) == "Mon 21")
    }

    @Test func sitsBesideTheCharge() {
        #expect(MenuBarFormatter.render("%CHARGE% %DATE%", values: Self.values("en_GB")) == "82% 21/12")
        #expect(MenuBarToken.tokens(in: "%DATE% %CHARGE%") == [.date, .charge])
    }
}
