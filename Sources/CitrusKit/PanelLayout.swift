import Foundation

/// A block of the menu bar panel, which can be hidden or moved.
public enum PanelBlock: String, CaseIterable, Sendable, Identifiable {
    case ring, charge, health, doubleBar, circles, battery, system, fan, attention, significantEnergy, devices

    public var id: String { rawValue }

    /// The ring and the bars are drawn as one group.
    var isMeter: Bool { [.ring, .charge, .health, .doubleBar].contains(self) }

    /// Blocks that show other blocks' readings another way: hidden until turned on.
    static let hiddenByDefault: Set<PanelBlock> = [.doubleBar, .circles]
}

/// Which panel blocks show, in what order. Saved as one string, such as
/// `"charge,health,-battery,system"`: a leading `-` marks a hidden block.
public struct PanelLayout: Equatable, Sendable {
    public var order: [PanelBlock]
    public var hidden: Set<PanelBlock>

    public static let standard = PanelLayout(order: PanelBlock.allCases, hidden: PanelBlock.hiddenByDefault)

    public init(order: [PanelBlock], hidden: Set<PanelBlock>) {
        self.order = order
        self.hidden = hidden
    }

    /// Reads a saved layout. Unknown or repeated names are skipped, and blocks
    /// it doesn't mention (added in a later version) go at their default place
    /// relative to the blocks before them, shown unless they're hidden by default.
    public init(stored: String?) {
        var order: [PanelBlock] = []
        var hidden = Set<PanelBlock>()
        for part in (stored ?? "").split(separator: ",") {
            let name = part.trimmingCharacters(in: .whitespaces)
            let isHidden = name.hasPrefix("-")
            guard let block = PanelBlock(rawValue: isHidden ? String(name.dropFirst()) : name),
                  !order.contains(block) else { continue }
            order.append(block)
            if isHidden { hidden.insert(block) }
        }
        for (index, block) in PanelBlock.allCases.enumerated() where !order.contains(block) {
            let before = PanelBlock.allCases[..<index].last { order.contains($0) }
            let position = before.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            order.insert(block, at: position)
            if PanelBlock.hiddenByDefault.contains(block) { hidden.insert(block) }
        }
        self.init(order: order, hidden: hidden)
    }

    public var stored: String {
        order.map { (hidden.contains($0) ? "-" : "") + $0.rawValue }.joined(separator: ",")
    }

    /// The shown blocks, in order, keeping those that have something to show.
    public func visible(where hasContent: (PanelBlock) -> Bool) -> [PanelBlock] {
        order.filter { !hidden.contains($0) && hasContent($0) }
    }

    /// Whether a separator goes before the block at `index` of `blocks`, a
    /// list from `visible(where:)`. One goes between blocks, except inside the
    /// ring and bars, and before the first block unless that's a bar,
    /// which sits under the panel's title as macOS's battery menu does.
    public static func separatorBefore(_ index: Int, in blocks: [PanelBlock]) -> Bool {
        guard index > 0 else { return !blocks[index].isMeter }
        return !(blocks[index - 1].isMeter && blocks[index].isMeter)
    }
}

/// How the double bar shows charge and health.
public enum DoubleBarStyle: String, CaseIterable, Sendable, Identifiable {
    /// Two halves side by side, each from 0 to 100%.
    case split
    /// One bar as wide as the battery when new: charge, room left and wear.
    case single

    public var id: String { rawValue }
}

/// The parts of the double bar's single style, as shares of its width.
public struct BatteryScale: Equatable, Sendable {
    public var charge: Double
    public var room: Double
    public var wear: Double

    /// - Parameters:
    ///   - chargeFraction: charge as a share of what the battery holds now.
    ///   - healthFraction: what it holds now as a share of its design; new
    ///     batteries can hold more, which leaves no wear to show.
    public init(chargeFraction: Double, healthFraction: Double) {
        let capacity = min(max(healthFraction, 0), 1)
        charge = min(max(chargeFraction, 0), 1) * capacity
        room = capacity - charge
        wear = 1 - capacity
    }
}

/// A reading one of the panel's circles can show.
public enum CircleReading: String, CaseIterable, Sendable, Identifiable {
    case source, charge, health, cycles, time, temperature, power

    public var id: String { rawValue }
}

/// What the panel's four circles show. Saved as one string: `"source,health,cycles,time"`.
public struct PanelCircles: Equatable, Sendable {
    public private(set) var readings: [CircleReading]

    public static let standard = PanelCircles(readings: [.source, .health, .cycles, .time])

    private init(readings: [CircleReading]) { self.readings = readings }

    /// Reads a saved choice. Unknown or repeated names give way to unused readings.
    public init(stored: String?) {
        var readings: [CircleReading] = []
        for part in (stored ?? "").split(separator: ",") {
            guard let reading = CircleReading(rawValue: part.trimmingCharacters(in: .whitespaces)),
                  !readings.contains(reading) else { continue }
            readings.append(reading)
        }
        for reading in Self.standard.readings + CircleReading.allCases where !readings.contains(reading) {
            readings.append(reading)
        }
        self.readings = Array(readings.prefix(Self.standard.readings.count))
    }

    public var stored: String { readings.map(\.rawValue).joined(separator: ",") }

    /// Shows `reading` in the circle at `index`. If another circle had it, they swap.
    public mutating func set(_ reading: CircleReading, at index: Int) {
        if let other = readings.firstIndex(of: reading) { readings[other] = readings[index] }
        readings[index] = reading
    }
}
