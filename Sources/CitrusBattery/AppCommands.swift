import AppKit
import CitrusKit
import SwiftUI

/// View and Help menu items. The objects are only read when an item is chosen,
/// so they aren't observed: that rebuilt every menu on each battery reading.
struct AppCommands: Commands {
    let monitor: BatteryMonitor
    let navigator: Navigator
    let iosDevices: IOSDeviceMonitor
    let updater: AppUpdater
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Pulse") { AboutCitrusBattery.show(checksForUpdates: updater.isPackaged) }
            CheckForUpdatesButton(updater: updater)
        }
        CommandGroup(before: .toolbar) {
            Button("Overview") { show(.overview) }
                .keyboardShortcut("1")
            Button("Battery") { show(.battery) }
                .keyboardShortcut("2")
            Button("Energy") { show(.energy) }
                .keyboardShortcut("3")
            Button("Activity") { show(.activity) }
                .keyboardShortcut("4")
            Button("Sleep") { show(.sleep) }
                .keyboardShortcut("5")
            Button("History") { show(.history) }
                .keyboardShortcut("6")
            Divider()
        }
        CommandGroup(after: .toolbar) {
            Button("Refresh") { monitor.refresh() }
                .keyboardShortcut("r")
            Button("Refresh iPhone/iPad") { iosDevices.refresh() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Divider()
            Button("Show or Hide Inspector") {
                // Shown unless turned off, as on the Activity page.
                let shown = UserDefaults.standard.object(forKey: "activityInspector") as? Bool ?? true
                UserDefaults.standard.set(!shown, forKey: "activityInspector")
                show(.activity)
            }
                .keyboardShortcut("i", modifiers: [.command, .option])
            Divider()
            Button("Advanced Viewer") {
                LaunchState.shared.windowRequested()
                openWindow(id: "advanced", value: advancedTarget)
            }
                .keyboardShortcut("a", modifiers: [.command, .option])
            Button("Battery Lifetime Data") {
                navigator.lifetimeTarget = advancedTarget
                LaunchState.shared.windowRequested()
                openWindow(id: "lifetime")
            }
                .keyboardShortcut("l", modifiers: [.command, .option])
        }
        CommandGroup(replacing: .help) {
            Button("Find Replacement Battery…") {
                ReplacementSearch.open(model: replacementModel)
            }
            Button("Copy Diagnostic Report") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(DiagnosticDump.report(), forType: .string)
            }
        }
    }

    private var advancedTarget: String {
        if case let .device(udid) = navigator.selection { return udid }
        return AdvancedTarget.mac
    }

    private var replacementModel: String {
        if case let .device(udid) = navigator.selection, let name = iosDevices.device(udid: udid)?.snapshot?.marketingName {
            return name
        }
        return monitor.marketingName ?? monitor.macInfo.modelIdentifier
    }

    private func show(_ item: SidebarItem) {
        navigator.selection = item
        LaunchState.shared.windowRequested()
        openWindow(id: "main")
    }
}

/// Keep the native macOS About panel, with clickable author and source links.
@MainActor
enum AboutCitrusBattery {
    static func show(checksForUpdates: Bool) {
        let text = "By NoviZXC · github.com/NoviZXC/pulse\n\nBased on Citrus Battery by Citrus Apps\n\n"
            + Privacy.summary(checksForUpdates: checksForUpdates)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let credits = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ])
        let links = [
            ("github.com/NoviZXC/pulse", "https://github.com/NoviZXC/pulse"),
            ("Citrus Battery", "https://github.com/citrus-apps/citrus-battery"),
            ("Citrus Apps", "https://github.com/citrus-apps"),
        ]
        for (label, address) in links {
            credits.addAttribute(.link, value: URL(string: address)!, range: (text as NSString).range(of: label))
        }
        NSApp.activate(ignoringOtherApps: true)
        // The build number matches the version (the updater compares it), so an
        // empty value hides the repeated "(1.2)" after "Version 1.2".
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .version: ""])
    }
}

/// What Pulse says about its network use, in About and in Settings. Keep it
/// true: Pulse opens no connection of its own except the updater's, which
/// stays off unless the app was packaged with an update feed.
enum Privacy {
    static func summary(checksForUpdates: Bool) -> String {
        checksForUpdates
            ? "Pulse connects to the internet only to check GitHub for updates. Your data stays on this Mac."
            : "Pulse doesn't connect to the internet. Your data stays on this Mac."
    }

    static func details(checksForUpdates: Bool) -> String {
        (checksForUpdates
            ? "The only connection Pulse makes is to github.com/NoviZXC/pulse, to check for updates. "
            : "Pulse makes no internet connections, not even to check for updates. ")
            + "Your battery, power and app history are read and stored on this Mac, and iPhones and iPads "
            + "are read over USB or your own Wi-Fi network. Nothing is sent anywhere. "
            + "Links you click, such as GitHub or a battery search, open in your browser."
    }
}

/// pulse://mac, //history, //sleep, //settings, //device/<udid>, //advanced[/<udid>], //lifetime[/<udid>]
enum CitrusURL {
    enum Route: Equatable {
        case select(SidebarItem)
        case settings
        case advanced(String)
        case lifetime(String)
    }

    static func route(_ url: URL) -> Route? {
        guard url.scheme?.lowercased() == "pulse" else { return nil }
        let id = url.pathComponents.dropFirst().first
        switch url.host?.lowercased() {
        case "mac", "overview", nil: return .select(.overview)
        case "battery": return .select(.battery)
        case "energy": return .select(.energy)
        case "activity": return .select(.activity)
        case "history": return .select(.history)
        case "sleep": return .select(.sleep)
        case "processes": return .select(.activity)
        case "settings": return .settings
        case "device": return id.map { .select(.device($0)) }
        case "advanced": return .advanced(id ?? AdvancedTarget.mac)
        case "lifetime": return .lifetime(id ?? AdvancedTarget.mac)
        default: return nil
        }
    }
}
