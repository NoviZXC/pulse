import CitrusKit
import Foundation
import Testing
@testable import CitrusBattery

@Suite @MainActor struct BatteryMonitorTests {
    /// The charger can be unplugged while the Mac sleeps. Minutes left until
    /// charged must not still be there for the alerts to read.
    @Test func aReadingWhileAsleepClearsTheTime() {
        let monitor = BatteryMonitor(sampleBattery: MacBatterySnapshot(registry: [:], smc: nil, powerSource: nil),
                                     info: MacInfo(modelIdentifier: "Mac", serialNumber: "M", osVersion: "13.0"),
                                     name: "Mac", power: PowerReadings(systemWatts: 8), history: [],
                                     limit: ChargeLimitStatus(), time: .untilCharged(minutes: 20, percent: 80))
        monitor.isAsleep = true
        monitor.refresh()
        #expect(monitor.batteryTime == nil)
    }
}
