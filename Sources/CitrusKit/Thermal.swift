import Foundation

/// One fan's speed and the range the SMC allows it.
public struct FanReading: Sendable, Equatable {
    public var rpm: Double
    public var minimumRPM: Double
    public var maximumRPM: Double

    public init(rpm: Double, minimumRPM: Double, maximumRPM: Double) {
        self.rpm = rpm
        self.minimumRPM = minimumRPM
        self.maximumRPM = maximumRPM
    }

    /// Where the speed sits between minimum (0) and maximum (1). A fan that has
    /// stopped below its minimum reads 0.
    public var fractionOfRange: Double {
        guard maximumRPM > minimumRPM else { return 0 }
        return min(max((rpm - minimumRPM) / (maximumRPM - minimumRPM), 0), 1)
    }
}

/// Fans and the hottest CPU sensor at one moment.
public struct ThermalSnapshot: Sendable, Equatable {
    public var fans: [FanReading]
    public var cpuCelsius: Double?

    public init(fans: [FanReading] = [], cpuCelsius: Double? = nil) {
        self.fans = fans
        self.cpuCelsius = cpuCelsius
    }

    /// The fastest fan: on Macs with two it's the one doing the work.
    public var fan: FanReading? { fans.max { $0.rpm < $1.rpm } }
}

/// Reads fan speeds and CPU temperature from the SMC. Apple doesn't document the
/// temperature keys; the CPU ones are `Tp…` (performance cores) and `Te…`
/// (efficiency cores) on Apple silicon and `TC…` on Intel. Which exist varies by
/// chip, so they're found once and then only those are read.
public final class ThermalReader: @unchecked Sendable {
    public static let shared = ThermalReader()

    private let smc: SMCReading
    private let lock = NSLock()
    private var cpuKeys: [String]?

    public init(smc: SMCReading = SMC.shared) {
        self.smc = smc
    }

    static let candidateCPUKeys: [String] = {
        let suffixes = Array("0123456789ABCDEFabcdef").map(String.init)
        let appleSilicon = ["Tp0", "Tp1", "Te0", "Te1"].flatMap { prefix in suffixes.map { prefix + $0 } }
        return appleSilicon + ["TC0P", "TC0D", "TC0E", "TC0F", "TCXC"]
    }()

    /// Readings outside this range are unused or broken sensors.
    static let plausibleCelsius = 1.0...130.0

    public func read() -> ThermalSnapshot {
        let count = Int(smc.double("FNum") ?? 0)
        let fans: [FanReading] = (0..<min(count, 4)).compactMap { index in
            guard let rpm = smc.double("F\(index)Ac") else { return nil }
            return FanReading(rpm: max(rpm, 0), minimumRPM: smc.double("F\(index)Mn") ?? 0,
                              maximumRPM: smc.double("F\(index)Mx") ?? 0)
        }
        return ThermalSnapshot(fans: fans, cpuCelsius: hottestCPU())
    }

    private func hottestCPU() -> Double? {
        lock.lock()
        let known = cpuKeys
        lock.unlock()
        let keys = known ?? Self.candidateCPUKeys
        var found: [String] = []
        var hottest: Double?
        for key in keys {
            guard let celsius = smc.double(key), Self.plausibleCelsius.contains(celsius) else { continue }
            found.append(key)
            hottest = max(hottest ?? celsius, celsius)
        }
        if known == nil, !found.isEmpty {
            lock.lock()
            cpuKeys = found
            lock.unlock()
        }
        return hottest
    }
}
