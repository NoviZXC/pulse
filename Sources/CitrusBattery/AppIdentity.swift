import AppKit
import Combine
import CitrusKit
import SwiftUI

/// Names and icons for apps identified by path (see `AppEnergyMeter.owner(of:)`),
/// looked up once each.
@MainActor
enum AppIdentity {
    private static var names: [String: String] = [:]
    private static var icons: [String: NSImage] = [:]

    /// "Google Chrome" for "/Applications/Google Chrome.app"; a plain name for
    /// processes outside apps, such as "Spotlight" for mdworker_shared.
    static func name(_ path: String) -> String {
        if let name = names[path] { return name }
        let name: String
        if path.hasSuffix(".app") {
            let bundle = Bundle(path: path)
            name = bundle?.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                ?? bundle?.infoDictionary?["CFBundleDisplayName"] as? String
                ?? FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
        } else {
            name = WakeNames.process((path as NSString).lastPathComponent)
        }
        names[path] = name
        return name
    }

    static func icon(_ path: String) -> NSImage {
        if let icon = icons[path] { return icon }
        let icon = FileManager.default.fileExists(atPath: path)
            ? NSWorkspace.shared.icon(forFile: path) : NSWorkspace.shared.icon(for: .unixExecutable)
        icons[path] = icon
        return icon
    }
}

/// Polls which apps are preventing sleep while something showing them is open.
@MainActor
final class SleepBlockerMonitor: ObservableObject {
    @Published private(set) var blockers: [SleepBlocker] = []
    private var timer: Timer?

    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = 2
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    #if DEBUG
    /// Fictional apps for the README screenshots, in place of this Mac's own.
    static var sample: [SleepBlocker]?
    #endif

    private func refresh() {
        #if DEBUG
        if let sample = Self.sample {
            blockers = sample
            return
        }
        #endif
        Task.detached(priority: .utility) {
            let blockers = SleepBlockers.current()
            await MainActor.run { [weak self] in
                if self?.blockers != blockers { self?.blockers = blockers }
            }
        }
    }
}

enum SleepBlockerText {
    /// "Keeping your Mac awake · Playing audio · 12 min".
    static func detail(_ blocker: SleepBlocker, now: Date = Date()) -> String {
        let minutes = Int(now.timeIntervalSince(blocker.since) / 60)
        return [blocker.keepsDisplayOn ? "Keeping the display on" : "Keeping your Mac awake",
                blocker.process, blocker.reason, minutes >= 1 ? DurationFormat.readable(minutes) : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// Apps preventing sleep right now.
struct PreventingSleepCard: View {
    let blockers: [SleepBlocker]

    var body: some View {
        Card(title: "Preventing Sleep", systemImage: "cup.and.saucer.fill") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(blockers) { blocker in
                    HStack(spacing: 8) {
                        Image(nsImage: AppIdentity.icon(blocker.owner))
                            .resizable()
                            .frame(width: 20, height: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(AppIdentity.name(blocker.owner))
                            Text(SleepBlockerText.detail(blocker))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Text("While an app does this, the Mac won't go to sleep on its own, which uses more battery.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
