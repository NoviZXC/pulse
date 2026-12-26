import CitrusKit
import SwiftUI

/// The tabs of the Settings window.
enum SettingsSection: String, CaseIterable, Identifiable {
    case general, menuBar, panel, alerts, data

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .menuBar: "Menu Bar"
        case .panel: "Panel"
        case .alerts: "Alerts"
        case .data: "Data"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .menuBar: "menubar.rectangle"
        case .panel: "rectangle.grid.1x2"
        case .alerts: "bell.badge"
        case .data: "externaldrive"
        }
    }
}

/// The Settings window (⌘,): a tab per area, each a grouped form, as in the
/// system's own apps.
struct SettingsWindow: View {
    @EnvironmentObject private var navigator: Navigator

    var body: some View {
        TabView(selection: $navigator.settingsSection) {
            ForEach(SettingsSection.allCases) { section in
                tab(section)
                    .tabItem { Label(section.title, systemImage: section.systemImage) }
                    .tag(section)
            }
        }
    }

    @ViewBuilder
    private func tab(_ section: SettingsSection) -> some View {
        if section == .panel {
            PanelSettings()
        } else {
            form(section).frame(width: 580)
        }
    }

    private func form(_ section: SettingsSection) -> some View {
        Form {
            switch section {
            case .general:
                StartupSettings()
                GeneralSettings()
                BatterySettings()
            case .menuBar:
                MenuBarSettings()
            case .panel:
                EmptyView()
            case .alerts:
                NotificationSettings()
                AppAlertSettings()
            case .data:
                HistorySettings()
                DataSettings()
                PrivacySettings()
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .frame(height: section == .menuBar ? 640 : 520)
    }
}

private struct StartupSettings: View {
    @AppStorage(PreferenceKey.showInMenuBar) private var showInMenuBar = true
    @AppStorage(PreferenceKey.showDockIcon) private var showDockIcon = true
    @AppStorage(PreferenceKey.startHiddenAtLogin) private var startHiddenAtLogin = true
    @ViewState private var openAtLogin = LaunchAtLogin.isEnabled
    @ViewState private var loginError: String?

    var body: some View {
        Group {
            Section {
                Toggle("Show Dock icon", isOn: $showDockIcon)
                    .disabled(!showInMenuBar)
                    .help("Hide the Dock icon to run Pulse from the menu bar only.")
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, enabled in
                        do {
                            try LaunchAtLogin.set(enabled)
                            loginError = LaunchAtLogin.needsApproval
                                ? "Allow Pulse in System Settings → General → Login Items." : nil
                        } catch {
                            loginError = "Couldn't change the login item: \(error.localizedDescription)"
                        }
                    }
                if openAtLogin {
                    Toggle(showInMenuBar ? "Start in the menu bar, without opening the window"
                                         : "Start with the window minimised", isOn: $startHiddenAtLogin)
                        .help("Applies when Pulse opens at login, such as after a restart.")
                }
            } header: {
                Text("Startup")
            } footer: {
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear { openAtLogin = LaunchAtLogin.isEnabled }
    }
}

private struct GeneralSettings: View {
    @AppStorage(PreferenceKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius

    var body: some View {
        Group {
            Section {
                Picker("Temperature unit", selection: $temperatureUnit) {
                    ForEach(TemperatureUnit.allCases) { unit in
                        Text("\(unit.name) (\(unit.symbol))").tag(unit)
                    }
                }
            } header: {
                Text("Units")
            } footer: {
                SettingsNote("Used everywhere Pulse shows a temperature.")
            }
        }
    }
}

private struct BatterySettings: View {
    @AppStorage(PreferenceKey.capacityStyle) private var capacityStyle = CapacityStyle.defaultStyle
    @AppStorage(PreferenceKey.capacityUnit) private var capacityUnit = CapacityUnit.milliampHours
    @AppStorage(PreferenceKey.updateInterval) private var updateInterval = UpdateInterval.delayed

    var body: some View {
        Group {
            Section {
                Picker("Charge percentage", selection: $capacityStyle) {
                    ForEach(CapacityStyle.allCases) { Text($0.name).tag($0) }
                }
                Picker("Capacity units", selection: $capacityUnit) {
                    ForEach(CapacityUnit.allCases) { Text($0.name).tag($0) }
                }
            } header: {
                Text("Display")
            } footer: {
                SettingsNote("Raw values come straight from the battery; macOS style matches the menu bar. Affects the live view only.")
            }
            Section {
                Picker("Update interval", selection: $updateInterval) {
                    ForEach(UpdateInterval.allCases) { Text($0.name).tag($0) }
                }
            } header: {
                Text("Refresh")
            } footer: {
                SettingsNote("Delayed refreshes every 5 seconds and averages power over 30 seconds.")
            }
        }
    }
}

private struct MenuBarSettings: View {
    @EnvironmentObject private var monitor: BatteryMonitor
    @AppStorage(PreferenceKey.showInMenuBar) private var showInMenuBar = true
    @AppStorage(PreferenceKey.menuBarFormat) private var format = MenuBarToken.defaultFormat
    @AppStorage(PreferenceKey.batterySymbol) private var symbolPosition = BatterySymbolPosition.left
    @AppStorage(PreferenceKey.batteryPercentInIcon) private var percentInIcon = false
    @AppStorage(PreferenceKey.lowPowerIndicator) private var lowPowerIndicator = LowPowerIndicator.yellow
    @AppStorage(PreferenceKey.batteryColouring) private var colouring = BatteryColouring.macOS
    @AppStorage(PreferenceKey.leafUsesColour) private var leafUsesColour = false
    @AppStorage(PreferenceKey.leafColour) private var leafColour = StoredColour.defaultLeaf
    @AppStorage(PreferenceKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius
    @AppStorage(PreferenceKey.capacityStyle) private var capacityStyle = CapacityStyle.defaultStyle
    @AppStorage(PreferenceKey.chargeRelativeToLimit) private var relativeToLimit = false
    @AppStorage(PreferenceKey.chargeVisibility) private var chargeVisibility = ChargeVisibility.always
    /// The side to restore when the icon is turned back on.
    @ViewState private var lastIconSide = BatterySymbolPosition.left
    @ViewState private var draggingToken: MenuBarToken?
    @AppStorage(PreferenceKey.menuBarDateIcon) private var dateIcon = true

    var body: some View {
        Group {
            Section {
                Toggle("Show Pulse in the menu bar", isOn: $showInMenuBar)
            }

            Section {
                LabeledContent("Preview") {
                    HStack(spacing: 10) {
                        MenuBarLabel(inMenuBar: false)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                        Button("Use Default") { format = MenuBarToken.defaultFormat }
                            .disabled(format == MenuBarToken.defaultFormat)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Shown in the menu bar")
                    if shownTokens.isEmpty {
                        Text("Nothing: only the battery icon")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        FlowLayout(spacing: 4) {
                            ForEach(shownTokens) { token in
                                Button(token.title) { setShown(shownTokens.filter { $0 != token }) }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                    .help("Click to remove from the menu bar, drag to change the order")
                                    .onDrag {
                                        draggingToken = token
                                        return NSItemProvider(object: token.rawValue as NSString)
                                    }
                                    .onDrop(of: [.text], delegate: ReorderDrop(target: token, dragging: $draggingToken) {
                                        moveToken($0, to: $1)
                                    })
                                    .contextMenu {
                                        Button("Move Left") { moveToken(token, by: -1) }
                                            .disabled(shownTokens.first == token)
                                        Button("Move Right") { moveToken(token, by: 1) }
                                            .disabled(shownTokens.last == token)
                                        Divider()
                                        Button("Remove") { setShown(shownTokens.filter { $0 != token }) }
                                    }
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Available")
                    if availableTokens.isEmpty {
                        Text("Everything is shown")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        FlowLayout(spacing: 4) {
                            ForEach(availableTokens) { token in
                                Button(token.title) { setShown(shownTokens + [token]) }
                                    .controlSize(.small)
                                    .help("Add to the menu bar")
                            }
                        }
                    }
                }
                if shownTokens.contains(where: \.isDate) {
                    Toggle("Show a calendar icon", isOn: $dateIcon)
                        .help("With Day shown, the day goes inside the calendar; otherwise a small calendar goes before the date.")
                }
            } header: {
                Text("Menu bar text")
            } footer: {
                SettingsNote("Click an item to add it to the menu bar or remove it. Drag a shown item to change "
                    + "the order, or Control-click it to move it left or right.")
            }

            Section {
                Toggle("Show battery icon", isOn: showIcon)
                    .disabled(shownTokens.isEmpty)
                Picker("Show charge %", selection: $chargeVisibility) {
                    Text("Always").tag(ChargeVisibility.always)
                    Text("Only when plugged in").tag(ChargeVisibility.pluggedIn)
                    Text("Only on battery").tag(ChargeVisibility.onBattery)
                }
                .help("Applies to Charge % in the menu bar text and to the percentage inside the icon.")
                if showsIcon {
                    if SystemBatteryIcon.isAvailable {
                        Toggle("Show percentage inside the icon", isOn: $percentInIcon)
                            .help("Writes the charge inside the icon, as macOS does. "
                                + "Remove Charge % from the menu bar text to show it only there.")
                    }
                    if !shownTokens.isEmpty {
                        Picker("Position", selection: iconSide) {
                            Text("Left of the text").tag(BatterySymbolPosition.left)
                            Text("Right of the text").tag(BatterySymbolPosition.right)
                        }
                        .pickerStyle(.segmented)
                    }
                    if SystemBatteryIcon.isAvailable {
                        Picker("Colour", selection: $colouring) {
                            Text("Match macOS").tag(BatteryColouring.macOS)
                            Text("By charge level").tag(BatteryColouring.chargeLevel)
                        }
                        .help("Match macOS turns the battery red when nearly empty. By charge level also "
                            + "turns it yellow at \(Int(MenuBarIconStyle.lowLevel * 100))% or less, on battery.")
                    }
                }
                Picker("Low Power Mode", selection: $lowPowerIndicator) {
                    Text("Yellow battery (like macOS)").tag(LowPowerIndicator.yellow)
                    Text("Leaf beside the battery").tag(LowPowerIndicator.leaf)
                    Text("Leaf on the battery").tag(LowPowerIndicator.leafOnBattery)
                    Text("Nothing").tag(LowPowerIndicator.none)
                }
                .help("How the menu bar shows that Low Power Mode is on.")
                if lowPowerIndicator == .leaf || lowPowerIndicator == .leafOnBattery {
                    HStack {
                        Toggle("Colour the leaf", isOn: $leafUsesColour)
                        Spacer()
                        ColorPicker("Leaf colour", selection: leafColourBinding, supportsOpacity: false)
                            .labelsHidden()
                            .disabled(!leafUsesColour)
                    }
                    .help("Off, the leaf matches the menu bar's text.")
                }
                Toggle("Show charge relative to the charge limit", isOn: $relativeToLimit)
                    .help("With an 80% limit, a battery charged to the limit shows 100% and one at 40% shows 50%.")
            } header: {
                Text("Battery icon")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if shownTokens.isEmpty {
                        SettingsNote("The icon always shows while there's no menu bar text.")
                    }
                    if relativeToLimit {
                        SettingsNote(monitor.chargeLimit?.fixedLimitPercent.map {
                            "Charge limit: \($0)%. Applies to the menu bar text and icon; the panel and window show the battery's real charge."
                        } ?? "No charge limit is set, so the real charge is shown.")
                    }
                }
            }

        }
    }

    private var shownTokens: [MenuBarToken] { MenuBarToken.tokens(in: format) }

    private var leafColourBinding: Binding<Color> {
        Binding(get: { StoredColour.color(leafColour) },
                set: { leafColour = StoredColour.hex($0) ?? StoredColour.defaultLeaf })
    }

    /// With no text the menu bar shows the icon whatever the setting says.
    private var showsIcon: Bool { symbolPosition != .none || shownTokens.isEmpty }

    private var showIcon: Binding<Bool> {
        Binding(get: { showsIcon }, set: { show in
            if show {
                symbolPosition = lastIconSide
            } else {
                lastIconSide = iconSide.wrappedValue
                symbolPosition = .none
            }
        })
    }

    /// Left or right of the text; `.none` reads as left so the picker always has a choice.
    private var iconSide: Binding<BatterySymbolPosition> {
        Binding(get: { symbolPosition == .right ? .right : .left }, set: { symbolPosition = $0 })
    }
    private var availableTokens: [MenuBarToken] { MenuBarToken.allCases.filter { !shownTokens.contains($0) } }

    private func setShown(_ tokens: [MenuBarToken]) {
        withAnimation(.easeInOut(duration: 0.15)) { format = MenuBarToken.format(tokens) }
    }

    /// Puts `token` where `target` is, as while dragging; the animation is the drop's.
    private func moveToken(_ token: MenuBarToken, to target: MenuBarToken) {
        var tokens = shownTokens
        guard let from = tokens.firstIndex(of: token), let to = tokens.firstIndex(of: target) else { return }
        tokens.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
        format = MenuBarToken.format(tokens)
    }

    private func moveToken(_ token: MenuBarToken, by offset: Int) {
        let tokens = shownTokens
        guard let index = tokens.firstIndex(of: token), tokens.indices.contains(index + offset) else { return }
        moveToken(token, to: tokens[index + offset])
    }
}

private struct NotificationSettings: View {
    @EnvironmentObject private var notifier: Notifier
    @AppStorage(PreferenceKey.alertLowChargeEnabled) private var lowChargeEnabled = false
    @AppStorage(PreferenceKey.alertLowChargePercent) private var lowChargePercent = 20
    @AppStorage(PreferenceKey.alertLowTimeEnabled) private var lowTimeEnabled = false
    @AppStorage(PreferenceKey.alertLowTimeMinutes) private var lowTimeMinutes = 30
    @AppStorage(PreferenceKey.alertFullyCharged) private var fullyCharged = false
    @AppStorage(PreferenceKey.alertDeviceChargeEnabled) private var deviceChargeEnabled = false
    @AppStorage(PreferenceKey.alertDeviceChargePercent) private var deviceChargePercent = 80

    var body: some View {
        Group {
            if !notifier.isAvailable || notifier.authorization == .denied {
                Section {
                    Text(notifier.isAvailable
                         ? "Notifications are turned off for Pulse in System Settings."
                         : "Notifications need Pulse to run as an app (build it with scripts/build-app.sh).")
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section {
                Toggle("Low charge", isOn: $lowChargeEnabled)
                if lowChargeEnabled {
                    Picker("Notify below", selection: $lowChargePercent) {
                        ForEach([5, 10, 15, 20, 25, 30, 40, 50], id: \.self) { Text("\($0)%").tag($0) }
                    }
                }
                Toggle("Low time remaining", isOn: $lowTimeEnabled)
                if lowTimeEnabled {
                    Picker("Notify below", selection: $lowTimeMinutes) {
                        Text("10 minutes").tag(10)
                        Text("20 minutes").tag(20)
                        Text("30 minutes").tag(30)
                        Text("1 hour").tag(60)
                        Text("2 hours").tag(120)
                    }
                }
                Toggle("Fully charged", isOn: $fullyCharged)
            } header: {
                Text("This Mac")
            } footer: {
                SettingsNote("Each alert fires once per discharge and again after you plug in, at most every 15 minutes.")
            }

            Section {
                Toggle("Charged to a level", isOn: $deviceChargeEnabled)
                if deviceChargeEnabled {
                    Picker("Notify at", selection: $deviceChargePercent) {
                        ForEach([50, 60, 70, 75, 80, 85, 90, 95, 100], id: \.self) { Text("\($0)%").tag($0) }
                    }
                }
            } header: {
                Text("iPhone and iPad")
            } footer: {
                SettingsNote("Fires once per charge, and again after the device drops 5% below the level.")
            }

            Section {
                HStack {
                    Button("Send Test Notification") { notifier.sendTest() }
                    Spacer()
                    Button("macOS Notification Settings…") {
                        let id = Bundle.main.bundleIdentifier ?? ""
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                .disabled(!notifier.isAvailable)
            }
        }
        .onChange(of: [lowChargeEnabled, lowTimeEnabled, fullyCharged, deviceChargeEnabled]) { _, enabled in
            if enabled.contains(true) { notifier.requestAuthorization() }
        }
        .onAppear { notifier.refreshAuthorization() }
    }
}

private struct HistorySettings: View {
    @EnvironmentObject private var history: HistoryController
    @AppStorage(PreferenceKey.autosaveNewDevices) private var autoRecordNewDevices = true

    var body: some View {
        Group {
            Section {
                Toggle("Auto-record new devices", isOn: $autoRecordNewDevices)
                    .onChange(of: autoRecordNewDevices) { _, _ in history.reload() }
            } footer: {
                SettingsNote("Auto-Record saves a device's battery data about once an hour, skipping readings that "
                    + "haven't changed since earlier the same day. You can turn it off per device on the "
                    + "History page.")
            }
        }
    }
}

/// Rules for app activity alerts, and the apps left out of them.
private struct AppAlertSettings: View {
    @EnvironmentObject private var processes: ProcessMonitorController
    @AppStorage(PreferenceKey.processAlertsEnabled) private var alertsEnabled = true
    @AppStorage(PreferenceKey.processCPUCores) private var cpuCores = 1.0
    @AppStorage(PreferenceKey.processCPUMinutes) private var cpuMinutes = 5.0
    @AppStorage(PreferenceKey.processBatteryWatts) private var batteryWatts = 3.0
    @AppStorage(PreferenceKey.processSleepMinutes) private var sleepMinutes = 30.0
    @AppStorage(PreferenceKey.processSpikeCores) private var spikeCores = 2.0
    @ViewState private var ignored: [String] = UserDefaults.standard.processIgnoredApps
    @ViewState private var selectedIgnored: String?
    @ViewState private var choosingApp = false

    var body: some View {
        Section {
            Toggle("Notify when an app breaks a rule", isOn: $alertsEnabled)
                .onChange(of: alertsEnabled) { _, on in if on { processes.requestAuthorization() } }
            NumberRow("Sustained CPU above", value: $cpuCores, in: 0.5...8, step: 0.5, unit: "cores", decimals: 1)
            NumberRow("Averaged over", value: $cpuMinutes, in: 1...30, step: 1, unit: "min")
            NumberRow("On battery above", value: $batteryWatts, in: 0.5...20, step: 0.5, unit: "W for 15 min",
                      decimals: 1)
            NumberRow("Keeping the Mac awake over", value: $sleepMinutes, in: 5...240, step: 5, unit: "min")
            NumberRow("Record spikes above", value: $spikeCores, in: 1...16, step: 0.5, unit: "cores", decimals: 1)
        } header: {
            Text("App activity")
        } footer: {
            SettingsNote("At most one notification per app per hour. Spikes and macOS reports are only recorded.")
        }
        Section {
            List(selection: $selectedIgnored) {
                ForEach(ignored, id: \.self) { app in
                    Label {
                        Text(AppIdentity.name(app))
                    } icon: {
                        Image(nsImage: AppIdentity.icon(app)).resizable().frame(width: 16, height: 16)
                    }
                    .tag(app)
                }
            }
            .frame(minHeight: 80)
            .overlay {
                if ignored.isEmpty {
                    Text("None").foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 0) {
                Button { choosingApp = true } label: { Image(systemName: "plus").frame(width: 20, height: 16) }
                    .help("Add an app")
                Divider().frame(height: 16)
                Button {
                    guard let selectedIgnored else { return }
                    setIgnored(UserDefaults.standard.processIgnoredApps.filter { $0 != selectedIgnored })
                    self.selectedIgnored = nil
                } label: { Image(systemName: "minus").frame(width: 20, height: 16) }
                    .disabled(selectedIgnored == nil)
                    .help("Remove the selected app")
                Spacer()
            }
            .buttonStyle(.borderless)
        } header: {
            Text("Apps without alerts")
        } footer: {
            SettingsNote("You can also turn alerts off for an app on the Activity page.")
        }
        .fileImporter(isPresented: $choosingApp, allowedContentTypes: [.application]) { result in
            guard case let .success(url) = result else { return }
            setIgnored(Array(Set(UserDefaults.standard.processIgnoredApps + [url.path])).sorted())
        }
        .onAppear { ignored = UserDefaults.standard.processIgnoredApps }
        // Activity turns alerts off per app too.
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            let saved = UserDefaults.standard.processIgnoredApps
            if saved != ignored { ignored = saved }
        }
    }

    private func setIgnored(_ apps: [String]) {
        ignored = apps
        UserDefaults.standard.processIgnoredApps = apps
    }
}

/// A number with its field, stepper and unit, as in System Settings.
private struct NumberRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let unit: String
    var decimals = 0

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, unit: String,
         decimals: Int = 0) {
        self.title = title
        _value = value
        self.range = range
        self.step = step
        self.unit = unit
        self.decimals = decimals
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, value: Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) }),
                          format: .number.precision(.fractionLength(decimals)))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 52)
                Stepper(title, value: $value, in: range, step: step)
                    .labelsHidden()
                Text(unit)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// What Pulse keeps, for how long, and a way to clear the app activity it saved.
private struct DataSettings: View {
    @EnvironmentObject private var processes: ProcessMonitorController
    @ViewState private var confirmingClear = false

    var body: some View {
        Section {
            LabeledContent("Battery history", value: "Kept until you delete it")
            LabeledContent("App activity, fan and temperature", value: "Each minute for 7 days")
            LabeledContent("App activity totals", value: "Each hour for 90 days")
            LabeledContent("Events", value: "90 days")
        } header: {
            Text("Kept on This Mac")
        } footer: {
            SettingsNote("Nothing leaves this Mac. Backups of the battery history are on the History page.")
        }
        Section {
            Button("Clear App Activity…", role: .destructive) { confirmingClear = true }
                .disabled(processes.store == nil)
                .confirmationDialog("Clear all saved app activity?", isPresented: $confirmingClear) {
                    Button("Clear", role: .destructive) { processes.clearActivity() }
                } message: {
                    Text("Readings, hourly totals, events, and fan and temperature readings are deleted. "
                        + "Battery history is kept. This can't be undone.")
                }
        }
    }
}

private struct PrivacySettings: View {
    @EnvironmentObject private var updater: AppUpdater

    var body: some View {
        Section("Privacy") {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(updater.isPackaged ? "Only checks GitHub for updates" : "No internet connection")
                    Text(Privacy.details(checksForUpdates: updater.isPackaged))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(Color.blue.gradient, in: RoundedRectangle(cornerRadius: 5))
            }
        }
    }
}

private struct UpdateSettings: View {
    @EnvironmentObject private var updater: AppUpdater

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "(development build)"
    }

    @ViewBuilder
    private var statusLine: some View {
        switch updater.status {
        case .checking:
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text("Checking for updates…")
            }
        case .upToDate:
            Text("Up to date")
        case let .available(newVersion):
            Text("Version \(newVersion) is available")
        case .failed:
            Text("Couldn't check for updates. Check your internet connection and try again.")
        case .couldNotStart:
            Text("Updates aren't working in this copy. Download the latest version from GitHub Releases.")
        case .idle:
            if let date = updater.lastUpdateCheckDate {
                Text("Last checked \(date.formatted(.dateTime.month().day().hour().minute()))")
            } else {
                Text("Not checked yet")
            }
        }
    }

    var body: some View {
        Group {
            Section {
                // As in Software Update: the result of the last check in place,
                // with no windows until there's an update to look at.
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pulse \(version)")
                        statusLine
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if case .available = updater.status {
                        Button("Update Now…", action: updater.checkForUpdates)
                            .buttonStyle(.borderedProminent)
                            .disabled(!updater.canCheckForUpdates)
                    } else {
                        Button("Check Now", action: updater.checkForUpdatesQuietly)
                            .disabled(!updater.canCheckForUpdates || updater.status == .checking)
                    }
                }
            } footer: {
                if !updater.isPackaged {
                    SettingsNote("Updates are available in the packaged application. Download it from GitHub Releases.")
                }
            }
            Section {
                Toggle("Automatically check for updates", isOn: Binding(
                    get: { updater.automaticallyChecksForUpdates },
                    set: { enabled in updater.setAutomaticallyChecksForUpdates(enabled) }))
                Toggle("Automatically download and install updates", isOn: Binding(
                    get: { updater.automaticallyDownloadsUpdates },
                    set: { enabled in updater.setAutomaticallyDownloadsUpdates(enabled) }))
                    .disabled(!updater.automaticallyChecksForUpdates)
            } footer: {
                SettingsNote("Checks GitHub once a day. Automatic updates install when you quit Pulse.")
            }
            .disabled(!updater.isAvailable)
        }
    }
}

/// Secondary explanatory text under a setting; wraps instead of truncating.
private struct SettingsNote: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Lays out children left to right, wrapping onto new lines as needed.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

/// The panel's blocks beside a live preview of the panel they make.
private struct PanelSettings: View {
    var body: some View {
        HStack(spacing: 0) {
            Form { PanelLayoutSettings() }
                .formStyle(.grouped)
                .frame(width: 420)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Preview")
                    .font(.headline)
                    .padding(.horizontal, 4)
                ScrollView {
                    // The real panel, with this Mac's data; looking only.
                    MenuBarPanel()
                        .allowsHitTesting(false)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
                        .padding(1)
                }
                .scrollIndicators(.never)
            }
            .padding(20)
            .frame(width: 352)
            .background(Color(nsColor: .underPageBackgroundColor))
        }
        .frame(height: 640)
    }
}

/// The panel's blocks: a checkbox to show each and drag to reorder them.
private struct PanelLayoutSettings: View {
    @AppStorage(PreferenceKey.panelLayout) private var storedLayout = PanelLayout.standard.stored
    @AppStorage(PreferenceKey.doubleBarStyle) private var doubleBarStyle = DoubleBarStyle.split
    @AppStorage(PreferenceKey.panelCircles) private var storedCircles = PanelCircles.standard.stored
    /// The block being dragged, moved live as it passes over the others.
    @ViewState private var dragging: PanelBlock?

    var body: some View {
        Section {
            // Plain form rows rather than a List: a List kept showing old ticks
            // after the layout changed.
            ForEach(layout.order) { block in
                PanelBlockRow(block: block, isShown: !layout.hidden.contains(block)) { show in
                    update { if show { $0.hidden.remove(block) } else { $0.hidden.insert(block) } }
                }
                .contentShape(Rectangle())
                .onDrag {
                    dragging = block
                    return NSItemProvider(object: block.rawValue as NSString)
                }
                .onDrop(of: [.text], delegate: ReorderDrop(target: block, dragging: $dragging) { moving, target in
                    move(moving, to: target)
                })
                .contextMenu {
                    Button("Move Up") { move(block, by: -1) }
                        .disabled(layout.order.first == block)
                    Button("Move Down") { move(block, by: 1) }
                        .disabled(layout.order.last == block)
                }
            }
            Button("Restore Default") { storedLayout = PanelLayout.standard.stored }
                .disabled(layout == .standard)
        } header: {
            Text("Menu bar panel")
        } footer: {
            SettingsNote("Drag a row to change the order, or Control-click it to move it up or down. A block with nothing to show stays hidden, such as Devices with no iPhone or iPad connected.")
        }
        // Choices for a block show once it does.
        if !layout.hidden.contains(.doubleBar) {
            Section {
                Picker("Style", selection: $doubleBarStyle) {
                    Text("Two halves").tag(DoubleBarStyle.split)
                    Text("One scale").tag(DoubleBarStyle.single)
                }
            } header: {
                Text("Double bar")
            } footer: {
                SettingsNote("Two halves show charge and health side by side. One scale is as wide as the battery when new, with the capacity lost to wear hatched.")
            }
        }
        if !layout.hidden.contains(.circles) {
            Section("Circles") {
                let circles = PanelCircles(stored: storedCircles)
                ForEach(circles.readings.indices, id: \.self) { index in
                    Picker("Circle \(index + 1)", selection: Binding(
                        get: { circles.readings[index] },
                        set: { reading in
                            var changed = circles
                            changed.set(reading, at: index)
                            storedCircles = changed.stored
                        }
                    )) {
                        ForEach(CircleReading.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
        }
    }

    private var layout: PanelLayout { PanelLayout(stored: storedLayout) }

    private func update(_ change: (inout PanelLayout) -> Void) {
        var layout = layout
        change(&layout)
        storedLayout = layout.stored
    }

    /// Puts `block` where `target` is, pushing the rest along.
    private func move(_ block: PanelBlock, to target: PanelBlock) {
        guard block != target else { return }
        update { layout in
            guard let from = layout.order.firstIndex(of: block),
                  let to = layout.order.firstIndex(of: target) else { return }
            layout.order.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
        }
    }

    private func move(_ block: PanelBlock, by step: Int) {
        let order = layout.order
        guard let index = order.firstIndex(of: block), order.indices.contains(index + step) else { return }
        move(block, to: order[index + step])
    }
}

/// Moves the dragged row as it enters another, as Finder's sidebar does.
/// Reorders a list while dragging: the dragged item takes the place of the one under the pointer.
private struct ReorderDrop<Item: Equatable>: DropDelegate {
    let target: Item
    @Binding var dragging: Item?
    let move: (Item, Item) -> Void

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target else { return }
        withAnimation(.snappy(duration: 0.2)) { move(dragging, target) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

/// One block, laid out as rows in System Settings are: a coloured icon,
/// the name with what it shows underneath, and a switch.
private struct PanelBlockRow: View {
    let block: PanelBlock
    let isShown: Bool
    let setShown: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: block.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(block.tint.gradient, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(block.title)
                Text(block.contents)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .opacity(isShown ? 1 : 0.5)
            Spacer(minLength: 8)
            Toggle(block.title, isOn: Binding(get: { isShown }, set: { setShown($0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .help("Drag to reorder")
        }
    }
}

extension PanelBlock {
    var title: String {
        switch self {
        case .ring: "Charge Ring"
        case .charge: "Charge"
        case .health: "Health"
        case .doubleBar: "Double Bar"
        case .circles: "Circles"
        case .battery: "Battery"
        case .system: "System"
        case .fan: "Fan"
        case .attention: "Needs Attention"
        case .significantEnergy: "Using Significant Energy"
        case .devices: "Devices"
        }
    }

    /// What the block shows, for choosing it.
    var contents: String {
        switch self {
        case .ring: "Charge with the time left or until charged"
        case .charge: "Charge percentage and bar"
        case .health: "Maximum capacity and bar"
        case .doubleBar: "Charge and health in one wide bar"
        case .circles: "Four readings of your choice"
        case .battery: "Cycles, temperature, charge limit"
        case .system: "Power draw, charging or discharging"
        case .fan: "Fan speed, CPU temperature, speed range"
        case .attention: "Up to 4: heavy apps, drain, sleep blockers"
        case .significantEnergy: "Apps macOS flags for energy use"
        case .devices: "Connected iPhones and iPads with their charge"
        }
    }

    var tint: Color {
        switch self {
        case .ring: .green
        case .charge: .green
        case .health: .pink
        case .doubleBar: .mint
        case .circles: .indigo
        case .battery: .gray
        case .system: .orange
        case .fan: .teal
        case .attention: .yellow
        case .significantEnergy: .red
        case .devices: .blue
        }
    }

    var systemImage: String {
        switch self {
        case .ring: "timer"
        case .charge: "battery.75percent"
        case .health: "heart.fill"
        case .doubleBar: "rectangle.split.2x1.fill"
        case .circles: "circle.grid.2x2.fill"
        case .battery: "arrow.triangle.2.circlepath"
        case .system: "bolt.fill"
        case .fan: "fan"
        case .attention: "exclamationmark.triangle.fill"
        case .significantEnergy: "flame.fill"
        case .devices: "iphone"
        }
    }
}
