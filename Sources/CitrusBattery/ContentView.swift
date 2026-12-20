import SwiftUI

enum SidebarItem: Hashable {
    case overview, battery, energy, activity, sleep
    case device(String)
    case history
}

struct ContentView: View {
    @EnvironmentObject private var monitor: BatteryMonitor
    @EnvironmentObject private var navigator: Navigator
    @EnvironmentObject private var iosDevices: IOSDeviceMonitor
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        NavigationSplitView {
            List(selection: $navigator.selection) {
                Section(shortModelName) {
                    Label("Overview", systemImage: "square.grid.2x2").tag(SidebarItem.overview)
                    Label("Battery", systemImage: "battery.75percent").tag(SidebarItem.battery)
                    Label("Energy", systemImage: "bolt").tag(SidebarItem.energy)
                    Label("Activity", systemImage: "cpu").tag(SidebarItem.activity)
                    Label("Sleep", systemImage: "moon.zzz").tag(SidebarItem.sleep)
                }
                if !iosDevices.devices.isEmpty {
                    Section("Devices") {
                        ForEach(iosDevices.devices) { device in
                            Label {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(device.displayName)
                                    Text(subtitle(for: device))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: device.symbolName)
                            }
                            .tag(SidebarItem.device(device.udid))
                        }
                    }
                }
                Section("Records") {
                    Label("History", systemImage: "clock.arrow.circlepath").tag(SidebarItem.history)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } detail: {
            detail
        }
        .onOpenURL { handle($0, openWindow: openWindow) }
    }

    @ViewBuilder
    private var detail: some View {
            switch navigator.selection {
            case .overview, nil:
                OverviewView()
            case .battery:
                BatteryView()
            case .energy:
                EnergyView()
            case let .device(udid):
                IOSDetailView(udid: udid)
            case .history:
                HistoryView()
            case .sleep:
                SleepView()
            case .activity:
                ActivityView()
            }
    }

    /// citrusbattery:// links (see CitrusURL).
    func handle(_ url: URL, openWindow: OpenWindowAction) {
        switch CitrusURL.route(url) {
        case let .select(item): navigator.selection = item
        case .settings: openSettings()
        case let .advanced(target): openWindow(id: "advanced", value: target)
        case let .lifetime(target):
            navigator.lifetimeTarget = target
            openWindow(id: "lifetime")
        case nil: break
        }
    }

    /// "MacBook Air (13-inch, M4, 2025)" → "MacBook Air"; the page shows the full name.
    private var shortModelName: String {
        guard let name = monitor.marketingName else { return monitor.macInfo.modelIdentifier }
        return name.components(separatedBy: " (").first ?? name
    }

    private func subtitle(for device: TrackedDevice) -> String {
        switch device.state {
        case .ready:
            let battery = device.snapshot?.battery
            let charge = battery?.chargeFraction(style: .apple).map { "\(Int(($0 * 100).rounded()))%" }
            let paused = battery?.isChargingPausedBySettings == true ? " ⏸︎" : ""
            return [device.snapshot?.marketingName, charge.map { $0 + paused }].compactMap { $0 }.joined(separator: " · ")
        case .notTrusted: return "Tap Trust on the device"
        case .locked: return "Unlock the device"
        case .unavailable: return "Can't read"
        case .disconnected: return "Disconnected"
        }
    }
}
