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
