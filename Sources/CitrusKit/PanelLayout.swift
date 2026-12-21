import Foundation

/// A block of the menu bar panel, which can be hidden or moved.
public enum PanelBlock: String, CaseIterable, Sendable, Identifiable {
    case charge, health, battery, system, fan, attention, significantEnergy, devices

    public var id: String { rawValue }

    /// Charge and Health are bars drawn as one group.
    var isMeter: Bool { self == .charge || self == .health }
}

/// Which panel blocks show, in what order. Saved as one string, such as
/// `"charge,health,-battery,system"`: a leading `-` marks a hidden block.
public struct PanelLayout: Equatable, Sendable {
    public var order: [PanelBlock]
    public var hidden: Set<PanelBlock>

    public static let standard = PanelLayout(order: PanelBlock.allCases, hidden: [])

    public init(order: [PanelBlock], hidden: Set<PanelBlock>) {
        self.order = order
        self.hidden = hidden
    }

    /// Reads a saved layout. Unknown or repeated names are skipped, and blocks
    /// it doesn't mention (added in a later version) go at their default place
    /// relative to the blocks before them, shown.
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
    /// Charge and Health bars, and before the first block unless that's a bar,
    /// which sits under the panel's title as macOS's battery menu does.
    public static func separatorBefore(_ index: Int, in blocks: [PanelBlock]) -> Bool {
        guard index > 0 else { return !blocks[index].isMeter }
        return !(blocks[index - 1].isMeter && blocks[index].isMeter)
    }
}
