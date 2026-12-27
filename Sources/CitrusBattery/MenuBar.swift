import AppKit
import CitrusKit
import SwiftUI

extension BatteryMonitor {
    /// Values for the menu bar text, using the user's display preferences.
    func menuBarValues(temperatureUnit: TemperatureUnit, capacityStyle: CapacityStyle,
                       relativeToLimit: Bool = false, chargeVisibility: ChargeVisibility = .always) -> MenuBarValues {
        var values = MenuBarValues(
            chargeFraction: menuBarChargeFraction(style: capacityStyle, relativeToLimit: relativeToLimit),
            cycleCount: battery?.cycleCount,
            temperatureText: battery?.temperatureCelsius.map(temperatureUnit.format(celsius:)),
            healthFraction: battery?.healthFraction,
            timeRemainingMinutes: batteryTime?.minutes,
            isCalculatingTimeRemaining: batteryTime?.isCalculating ?? false,
            isCharging: battery?.isCharging ?? false,
            isExternalPowerConnected: battery?.isExternalPowerConnected ?? false,
            isFullyCharged: battery?.isFullyCharged ?? false,
            systemWatts: displayedSystemWatts,
            batteryWatts: battery?.batteryPowerWatts,
            chargerWatts: battery?.adapter?.watts
        )
        values.chargeIsRelative = relativeToLimit && chargeLimit?.fixedLimitPercent != nil
        values.showsCharge = chargeVisibility.shows(pluggedIn: battery?.isExternalPowerConnected ?? false)
        return values
    }

    /// The charge the menu bar shows: as a share of the charge limit when the
    /// user chose that, so a battery full at its 80% limit reads 100%.
    func menuBarChargeFraction(style: CapacityStyle, relativeToLimit: Bool) -> Double? {
        guard let fraction = battery?.chargeFraction(style: style) else { return nil }
        guard relativeToLimit, let chargeLimit else { return fraction }
        return chargeLimit.fractionOfLimit(fraction)
    }
}

/// The status item: battery icon plus the user's format string.
struct MenuBarLabel: View {
    @EnvironmentObject private var monitor: BatteryMonitor
    @AppStorage(PreferenceKey.menuBarFormat) private var format = MenuBarToken.defaultFormat
    @AppStorage(PreferenceKey.batterySymbol) private var symbolPosition = BatterySymbolPosition.left
    @AppStorage(PreferenceKey.batteryPercentInIcon) private var percentInIconSetting = false
    @AppStorage(PreferenceKey.chargeVisibility) private var chargeVisibility = ChargeVisibility.always
    @AppStorage(PreferenceKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius
    @AppStorage(PreferenceKey.capacityStyle) private var capacityStyle = CapacityStyle.defaultStyle
    @AppStorage(PreferenceKey.lowPowerIndicator) private var lowPowerIndicator = LowPowerIndicator.yellow
    @AppStorage(PreferenceKey.batteryColouring) private var colouring = BatteryColouring.macOS
    @AppStorage(PreferenceKey.leafUsesColour) private var leafUsesColour = false
    @AppStorage(PreferenceKey.leafColour) private var leafColour = StoredColour.defaultLeaf
    @AppStorage(PreferenceKey.chargeRelativeToLimit) private var relativeToLimit = false
    @AppStorage(PreferenceKey.menuBarDateIcon) private var dateIcon = true
    /// Bumped when the day, region or time zone changes, so the date tokens
    /// redraw even while the battery reads the same.
    @State private var dateTick = 0

    /// In the menu bar the label follows the menu bar's appearance; elsewhere
    /// (the Settings preview) the app's.
    var inMenuBar = true

    var body: some View {
        // The status bar drops images embedded in Text, so draw icon and text into
        // one image. Usually a template, which macOS tints for light and dark menu
        // bars; when anything is coloured (the battery fill, a coloured leaf) the
        // image keeps its colours, so the rest is drawn in the menu bar's own ink.
        let style = self.style
        let _ = dateTick
        var values = monitor.menuBarValues(temperatureUnit: temperatureUnit, capacityStyle: capacityStyle,
                                           relativeToLimit: relativeToLimit, chargeVisibility: chargeVisibility)
        let _ = values.showsDateIcon = dateIcon
        let text = MenuBarFormatter.render(format, values: values)
        let coloured = style.fill != .none || (style.showsLeaf && leafUsesColour)
        let ink = coloured ? MenuBarInk.current(inMenuBar: inMenuBar) : nil
        // The battery is read every few seconds but what's shown changes far less
        // often; drawing it means a whole SwiftUI render, so reuse the last image.
        let battery = monitor.battery
        let key = MenuBarImageCache.Key(
            text: text, symbolPosition: symbolPosition, percentInIcon: percentInIcon, style: style,
            leafColour: style.showsLeaf && leafUsesColour ? leafColour : nil, ink: ink?.description,
            level: battery.map { _ in Int(((iconLevel ?? 0) * 1000).rounded()) },
            charging: iconCharging, pluggedIn: battery?.isExternalPowerConnected ?? false,
            fallbackSymbol: SystemBatteryIcon.isAvailable ? nil
                : Self.symbolName(for: battery, level: iconLevel, charging: iconCharging),
            scale: NSScreen.main?.backingScaleFactor ?? 2)
        Image(nsImage: MenuBarImageCache.image(for: key) {
            Self.render(content(style, text: text, ink: ink), template: !coloured)
        })
        .onReceive(Self.dateChanges) { _ in dateTick &+= 1 }
    }

    /// The day turning over (also posted on waking past midnight), and the
    /// region or time zone changing.
    private static let dateChanges = NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
        .merge(with: NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification),
               NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange))
        .receive(on: RunLoop.main)

    /// The percentage inside the icon, when chosen and allowed by the
    /// plugged-in/on-battery setting, like the text's.
    private var percentInIcon: Bool {
        percentInIconSetting
            && chargeVisibility.shows(pluggedIn: monitor.battery?.isExternalPowerConnected ?? false)
    }

    /// Whether the icon shows the bolt: while charging, and, as macOS's own icon
    /// does, while a charge limit holds the charge ("Charging On Hold").
    private var iconCharging: Bool {
        guard let battery = monitor.battery else { return false }
        return battery.isCharging || battery.isChargingOnHold(limit: monitor.chargeLimit)
    }

    /// The icon's fill, following the charge-limit setting like the text.
    private var iconLevel: Double? {
        monitor.menuBarChargeFraction(style: .apple, relativeToLimit: relativeToLimit)
    }

    private var style: MenuBarIconStyle {
        Self.style(for: monitor.battery, lowPowerMode: monitor.isLowPowerModeEnabled,
                   indicator: lowPowerIndicator, colouring: colouring)
    }

    /// The icon and text as a plain view; `ink` colours everything but a coloured fill or leaf.
    private func content(_ style: MenuBarIconStyle, text: String, ink: NSColor?) -> some View {
        let showsIcon = symbolPosition != .none || text.isEmpty
        let iconHasMark = Self.iconHasMark(
            percentInIcon: percentInIcon, charging: iconCharging,
            pluggedIn: monitor.battery?.isExternalPowerConnected ?? false,
            systemIcon: SystemBatteryIcon.isAvailable)
        let leafOnIcon = style.showsLeaf && style.leafOnIcon && showsIcon && !iconHasMark
        let leafStyle = ink != nil && leafUsesColour
            ? StoredColour.color(leafColour) : ink.map(Color.init(nsColor:)) ?? .black
        let iconGroup = HStack(spacing: 2) {
            if showsIcon {
                let icon = Self.icon(for: monitor.battery, level: iconLevel, charging: iconCharging,
                                     showingPercentage: percentInIcon,
                                     colour: ink == nil ? .none : style.fill, ink: ink)
                if leafOnIcon {
                    Self.withLeaf(icon, leafStyle: leafStyle)
                } else {
                    icon
                }
            }
            if style.showsLeaf && !leafOnIcon {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(leafStyle)
            }
        }
        let hasIconGroup = showsIcon || style.showsLeaf
        return HStack(spacing: 4) {
            if hasIconGroup && symbolPosition != .right { iconGroup }
            if !text.isEmpty { Self.labelText(text) }
            if hasIconGroup && symbolPosition == .right { iconGroup }
        }
        .font(.system(size: 13))
        .foregroundStyle(ink.map(Color.init(nsColor:)) ?? .black)
    }

    /// The text, with a small calendar where the formatter marked the date and
    /// the day drawn inside a calendar where it marked the day.
    static func labelText(_ text: String) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(labelRuns(text).enumerated()), id: \.offset) { _, run in
                switch run {
                case let .text(words): inlineText(words).monospacedDigit()
                case let .day(day): CalendarDayIcon(day: day)
                }
            }
        }
    }

    enum LabelRun { case text(String), day(String) }

    /// Splits the text where a day goes inside a calendar; the rest stays one Text,
    /// so its spacing is the font's own.
    static func labelRuns(_ text: String) -> [LabelRun] {
        var runs: [LabelRun] = []
        var words: [String] = []
        for word in text.split(separator: " ").map(String.init) {
            if word.hasPrefix(MenuBarFormatter.dayCalendarMarker) {
                if !words.isEmpty { runs.append(.text(words.joined(separator: " "))); words = [] }
                runs.append(.day(String(word.dropFirst(MenuBarFormatter.dayCalendarMarker.count))))
            } else {
                words.append(word)
            }
        }
        if !words.isEmpty { runs.append(.text(words.joined(separator: " "))) }
        return runs
    }

    private static func inlineText(_ text: String) -> Text {
        let parts = text.components(separatedBy: MenuBarFormatter.dateIconMarker)
        return parts.dropFirst().reduce(Text(parts[0])) { line, part in
            line + Text(Image(systemName: "calendar")).font(.system(size: 11)) + Text("\u{2009}" + part)
        }
    }

    /// Whether the battery icon has something in its middle that the leaf would
    /// cover, so the leaf goes beside it instead. macOS's icon shows the percentage,
    /// and a bolt or plug while charging or plugged in; the fallback symbol shows
    /// only a bolt while charging.
    static func iconHasMark(percentInIcon: Bool, charging: Bool, pluggedIn: Bool, systemIcon: Bool) -> Bool {
        systemIcon ? percentInIcon || charging || pluggedIn : charging
    }

    /// The battery icon with an upright leaf over its middle, reaching past its top
    /// and bottom, and a gap cut around the leaf so it stays readable against the
    /// fill and outline.
    static func withLeaf(_ icon: Image, leafStyle: Color) -> some View {
        // The symbol's leaf lies diagonally: stand it upright, narrow it to a leaner
        // leaf, then tilt it slightly to the right.
        let leaf = Image(systemName: "leaf.fill").font(.system(size: 15, weight: .regular))
            .rotationEffect(.degrees(45))
            .scaleEffect(x: 0.62, y: 1)
            .rotationEffect(.degrees(-15))
        let gap = 1.2
        // Enough copies of the leaf, shifted all the way round, for an even gap.
        let offsets = stride(from: 0.0, to: 360, by: 15).map {
            CGSize(width: gap * cos($0 * .pi / 180), height: gap * sin($0 * .pi / 180))
        }
        return icon
            .mask {
                Rectangle()
                    .overlay {
                        ZStack {
                            ForEach(offsets.indices, id: \.self) { leaf.offset(offsets[$0]) }
                        }
                        .blendMode(.destinationOut)
                    }
                    .compositingGroup()
            }
            .overlay { leaf.foregroundStyle(leafStyle) }
            // Room for the leaf, which is taller than the icon, so the image isn't cropped.
            .padding(.vertical, 4)
    }

    @MainActor
    static func render<V: View>(_ view: V, template: Bool) -> NSImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage()
        image.isTemplate = template
        return image
    }

    /// How the icon looks for this battery and the user's settings, or plain
    /// where macOS's renderer (and so a coloured fill) isn't available.
    static func style(for battery: MacBatterySnapshot?, lowPowerMode: Bool,
                      indicator: LowPowerIndicator, colouring: BatteryColouring) -> MenuBarIconStyle {
        guard let battery else { return MenuBarIconStyle(fill: .none, showsLeaf: false) }
        var style = MenuBarIconStyle.resolve(
            level: battery.chargeFraction(style: .apple) ?? 1, onBattery: !battery.isExternalPowerConnected,
            lowPowerMode: lowPowerMode, indicator: indicator, colouring: colouring)
        #if DEBUG
        switch ProcessInfo.processInfo.environment["CITRUS_DEBUG_ICON_COLOUR"] {
        case "low": style.fill = .red
        default: break
        }
        #endif
        if !SystemBatteryIcon.isAvailable { style.fill = .none }
        return style
    }

    /// The battery icon macOS itself shows in the menu bar, falling back to the
    /// nearest SF Symbol where the system's renderer isn't available.
    /// With `showingPercentage`, the charge is written inside it, as macOS can.
    /// With `ink`, everything but a coloured fill is drawn in it rather than as a template.
    /// `level` overrides the battery's own charge (see `menuBarChargeFraction`).
    /// `charging` overrides whether the bolt shows (see `iconCharging`).
    static func icon(for battery: MacBatterySnapshot?, level: Double? = nil, charging: Bool? = nil,
                     showingPercentage: Bool = false,
                     colour: SystemBatteryIcon.Colour = .none, ink: NSColor? = nil) -> Image {
        if let battery, let image = SystemBatteryIcon.image(
            level: level ?? battery.chargeFraction(style: .apple) ?? 0, charging: charging ?? battery.isCharging,
            pluggedIn: battery.isExternalPowerConnected, showingPercentage: showingPercentage,
            colour: colour, ink: ink) {
            return Image(nsImage: image)
        }
        return Image(systemName: symbolName(for: battery, level: level, charging: charging))
    }

    static func symbolName(for battery: MacBatterySnapshot?, level: Double? = nil, charging: Bool? = nil) -> String {
        guard let battery else { return "powerplug" }
        if charging ?? battery.isCharging { return "battery.100percent.bolt" }
        switch level ?? battery.chargeFraction(style: .apple) ?? 0 {
        case 0.88...: return "battery.100percent"
        case 0.63..<0.88: return "battery.75percent"
        case 0.38..<0.63: return "battery.50percent"
        case 0.13..<0.38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}

/// The last few menu bar images, by everything that goes into drawing them.
@MainActor
enum MenuBarImageCache {
    struct Key: Hashable {
        var text: String
        var symbolPosition: BatterySymbolPosition
        var percentInIcon: Bool
        var style: MenuBarIconStyle
        var leafColour: String?
        var ink: String?
        /// Charge in tenths of a percent; nil without a battery.
        var level: Int?
        var charging: Bool
        var pluggedIn: Bool
        /// The SF Symbol drawn in place of macOS's icon, which it picks from the exact
        /// charge: two readings in the same tenth of a percent can fall either side
        /// of one of its steps.
        var fallbackSymbol: String?
        var scale: CGFloat
    }

    /// The status item and the Settings preview each need one; a few more cover
    /// switching back and forth.
    private static let capacity = 4
    private static var entries: [(key: Key, image: NSImage)] = []

    static func image(for key: Key, draw: () -> NSImage) -> NSImage {
        if let index = entries.firstIndex(where: { $0.key == key }) {
            let entry = entries.remove(at: index)
            entries.insert(entry, at: 0)
            return entry.image
        }
        let image = draw()
        entries.insert((key, image), at: 0)
        if entries.count > capacity { entries.removeLast() }
        return image
    }
}

/// The battery fill colour and Low Power Mode leaf for the menu bar icon.
struct MenuBarIconStyle: Hashable {
    var fill: SystemBatteryIcon.Colour
    var showsLeaf: Bool
    /// The leaf sits on the battery icon rather than beside it.
    var leafOnIcon = false

    /// At or below this charge, on battery, "By charge level" turns the fill yellow.
    static let lowLevel = 0.20

    /// macOS's rules by default: yellow in Low Power Mode, then red when nearly
    /// empty on battery. The Low Power Mode indicator can be a leaf instead (beside
    /// or on the icon), or nothing, and the fill can also turn yellow when low.
    static func resolve(level: Double, onBattery: Bool, lowPowerMode: Bool,
                        indicator: LowPowerIndicator, colouring: BatteryColouring) -> MenuBarIconStyle {
        if lowPowerMode && indicator == .yellow { return MenuBarIconStyle(fill: .yellow, showsLeaf: false) }
        let fill: SystemBatteryIcon.Colour =
            if onBattery && level <= SystemBatteryIcon.lowLevel { .red }
            else if colouring == .chargeLevel && onBattery && level <= lowLevel { .yellow }
            else { .none }
        let showsLeaf = lowPowerMode && (indicator == .leaf || indicator == .leafOnBattery)
        return MenuBarIconStyle(fill: fill, showsLeaf: showsLeaf,
                                leafOnIcon: showsLeaf && indicator == .leafOnBattery)
    }
}

/// Draws the battery icon with the private renderer behind macOS's own battery
/// menu (BatteryUIKit), so the fill, bolt and plug match it exactly.
@MainActor
enum SystemBatteryIcon {
    private typealias Render = @convention(c) (
        AnyObject, Selector, Double, Bool, Bool, Bool, Bool, Bool, Bool, Bool) -> NSImage?

    private static let renderer: (cache: AnyObject, selector: Selector, render: Render)? = {
        guard dlopen("/System/Library/PrivateFrameworks/BatteryUIKit.framework/BatteryUIKit", RTLD_NOW) != nil,
              let type = NSClassFromString("BUIImage") as? NSObject.Type else { return nil }
        let shared = NSSelectorFromString("sharedBUIImageCache")
        let selector = NSSelectorFromString(
            "_modernBatteryImageForLevel:charging:pluggedIn:noBattery:needsReplacement:lowPowerMode:showPercentage:useRed:")
        guard type.responds(to: shared), type.instancesRespond(to: selector),
              let cache = type.perform(shared)?.takeUnretainedValue(),
              let method = class_getInstanceMethod(type, selector) else { return nil }
        return (cache, selector, unsafeBitCast(method_getImplementation(method), to: Render.self))
    }()

    static var isAvailable: Bool { renderer != nil }

    /// macOS's colours for the icon's fill: yellow is the one it uses for Low Power Mode.
    enum Colour: Hashable {
        case none, yellow, red
    }

    /// At or below this charge, on battery, the fill turns red.
    nonisolated static let lowLevel = 0.10

    /// The icon, or nil where the renderer isn't available. With `showingPercentage`
    /// the charge is cut out of the icon as digits. With `ink`, everything but a
    /// coloured fill is drawn in it; without, it is an uncoloured template image.
    static func image(level: Double, charging: Bool, pluggedIn: Bool, showingPercentage: Bool,
                      colour: Colour = .none, ink: NSColor? = nil) -> NSImage? {
        guard let renderer,
              let image = renderer.render(renderer.cache, renderer.selector, min(max(level, 0), 1),
                                          charging, pluggedIn, false, false, colour == .yellow,
                                          showingPercentage, colour == .red) else { return nil }
        if colour != .none, let ink {
            return inked(image, with: ink)
        }
        guard let solid = solidFill(image) else { return nil }
        if let ink { return inked(solid, with: ink) }
        solid.isTemplate = true
        return solid
    }

    /// The coloured icon with its grey parts (outline, empty part, bolt) redrawn
    /// in `ink`, keeping their opacity; the coloured fill is left as it is.
    private static func inked(_ image: NSImage, with ink: NSColor) -> NSImage? {
        guard let rgb = ink.usingColorSpace(.deviceRGB) else { return nil }
        return transformed(image) { red, green, blue, alpha in
            guard alpha > 0 else { return (0, 0, 0, 0) }
            let spread = max(red, green, blue) - min(red, green, blue)
            if spread > 0.2 * alpha { return (red, green, blue, alpha) }
            let inked = alpha * rgb.alphaComponent
            return (rgb.redComponent * inked, rgb.greenComponent * inked, rgb.blueComponent * inked, inked)
        }
    }

    /// Redraws every pixel through `body`, which takes and returns premultiplied
    /// red, green, blue and alpha from 0 to 1.
    private static func transformed(
        _ image: NSImage, _ body: (Double, Double, Double, Double) -> (Double, Double, Double, Double)
    ) -> NSImage? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let width = source.width, height = source.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        for index in stride(from: 0, to: width * height * 4, by: 4) {
            let result = body(Double(pixels[index]) / 255, Double(pixels[index + 1]) / 255,
                              Double(pixels[index + 2]) / 255, Double(pixels[index + 3]) / 255)
            pixels[index] = UInt8((min(max(result.0, 0), 1) * 255).rounded())
            pixels[index + 1] = UInt8((min(max(result.1, 0), 1) * 255).rounded())
            pixels[index + 2] = UInt8((min(max(result.2, 0), 1) * 255).rounded())
            pixels[index + 3] = UInt8((min(max(result.3, 0), 1) * 255).rounded())
        }
        return context.makeImage().map { NSImage(cgImage: $0, size: image.size) }
    }

    /// The renderer draws the charge at 85% opacity; the menu bar shows it
    /// opaque, so raise the fill to full opacity and leave the rest as it is.
    private static func solidFill(_ image: NSImage) -> NSImage? {
        let empty = 150.0 / 255, fill = 216.0 / 255
        // Template images only use alpha, so the colour stays black.
        return transformed(image) { _, _, _, alpha in
            (0, 0, 0, alpha > empty ? min(1, empty + (alpha - empty) * (1 - empty) / (fill - empty)) : alpha)
        }
    }
}

/// The colour the menu bar draws its text and icons in, for images that can't
/// be templates.
@MainActor
enum MenuBarInk {
    static func current(inMenuBar: Bool) -> NSColor {
        // The status item's window takes the menu bar's appearance, which follows
        // the wallpaper rather than the app.
        let appearance = inMenuBar
            ? NSApp.windows.first { String(describing: type(of: $0)).contains("StatusBarWindow") }?.effectiveAppearance
            : nil
        let dark = (appearance ?? NSApp.effectiveAppearance).bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        // Matches how the menu bar tints template images for apps.
        return dark ? NSColor(white: 1, alpha: 0.9) : NSColor(white: 0, alpha: 0.85)
    }
}

/// The window shown when clicking the status item, laid out like a macOS menu:
/// a title with the charge, value rows, sections and menu-style commands.
struct MenuBarPanel: View {
    @EnvironmentObject private var monitor: BatteryMonitor
    @EnvironmentObject private var navigator: Navigator
    @EnvironmentObject private var iosDevices: IOSDeviceMonitor
    @EnvironmentObject private var updater: AppUpdater
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PreferenceKey.panelLayout) private var storedLayout = PanelLayout.standard.stored
    @AppStorage(PreferenceKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius
    @AppStorage(PreferenceKey.capacityStyle) private var capacityStyle = CapacityStyle.defaultStyle
    @AppStorage(PreferenceKey.doubleBarStyle) private var doubleBarStyle = DoubleBarStyle.split
    @AppStorage(PreferenceKey.panelCircles) private var storedCircles = PanelCircles.standard.stored
    @EnvironmentObject private var processes: ProcessMonitorController
    @EnvironmentObject private var history: HistoryController
    @StateObject private var energy = SignificantEnergyMonitor()
    @StateObject private var sleepBlockers = SleepBlockerMonitor()
    @ViewState private var events: [ProcessEvent] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let attention = attentionItems
            let blocks = layout.visible { hasContent($0, attention: attention) }
            if let battery = monitor.battery {
                header(battery, showsTime: !blocks.contains(.ring))
            } else {
                Text(monitor.marketingName ?? "This Mac")
                    .font(.system(size: 13, weight: .semibold))
                    .menuRowPadding()
                Text("No battery found")
                    .foregroundStyle(.secondary)
                    .menuRowPadding()
            }
            ForEach(Array(blocks.enumerated()), id: \.element) { index, block in
                if PanelLayout.separatorBefore(index, in: blocks) { MenuSeparator() }
                content(of: block, attention: attention)
            }

            MenuSeparator()
            PanelButton("Open Pulse") { show(.overview) }
            PanelButton("Activity…") { show(.activity) }
            PanelButton("History…") { show(.history) }
            MenuSeparator()
            PanelButton("Battery Settings…") {
                closePanel()
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
            }
            PanelButton("Settings…") {
                closePanel()
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
            if updater.isPackaged {
                PanelButton("Check for Updates…") {
                    closePanel()
                    updater.checkForUpdates()
                }
                .disabled(!updater.canCheckForUpdates)
            }
            MenuSeparator()
            PanelButton("Quit Pulse") { NSApp.terminate(nil) }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .frame(width: 300)
        .onAppear {
            energy.start()
            sleepBlockers.start()
        }
        .onDisappear {
            energy.stop()
            sleepBlockers.stop()
        }
        .task(id: processes.revision / 6) { await loadEvents() }
    }

    private var layout: PanelLayout { PanelLayout(stored: storedLayout) }

    /// What needs a look, as on the Overview page; at most four.
    private var attentionItems: [AttentionItem] {
        MacAttention.items(monitor: monitor, sleeps: history.sleepSessions,
                           blockers: sleepBlockers.blockers, events: events, limit: 4)
    }

    private func hasContent(_ block: PanelBlock, attention: [AttentionItem]) -> Bool {
        switch block {
        case .ring, .charge, .health, .doubleBar, .circles, .battery, .system: monitor.battery != nil
        case .fan: monitor.thermal.fan != nil || monitor.thermal.cpuCelsius != nil
        case .attention: !attention.isEmpty
        case .significantEnergy: !(energy.apps ?? []).isEmpty
        case .devices: !iosDevices.devices.isEmpty
        }
    }

    @ViewBuilder
    private func content(of block: PanelBlock, attention: [AttentionItem]) -> some View {
        switch block {
        case .ring:
            if let battery = monitor.battery {
                ChargeRingRow(battery: battery, time: monitor.batteryTime, limit: monitor.chargeLimit,
                              watts: monitor.displayedSystemWatts, style: capacityStyle)
            }
        case .doubleBar:
            if let battery = monitor.battery {
                DoubleBarRow(battery: battery, style: doubleBarStyle, capacityStyle: capacityStyle)
            }
        case .circles:
            if let battery = monitor.battery {
                CirclesRow(circles: PanelCircles(stored: storedCircles), battery: battery, time: monitor.batteryTime,
                           watts: monitor.displayedSystemWatts, capacityStyle: capacityStyle, temperatureUnit: temperatureUnit)
            }
        case .charge:
            if let battery = monitor.battery {
                MenuMeter(title: "Charge", fraction: battery.chargeFraction(style: capacityStyle),
                          decimals: capacityStyle == .raw, tint: .green)
            }
        case .health:
            if let battery = monitor.battery {
                MenuMeter(title: "Health", fraction: battery.healthFraction, decimals: true,
                          tint: Level.health(battery.healthFraction).colour)
            }
        case .battery:
            if let battery = monitor.battery {
                MenuSectionHeader("Battery")
                ValueRow("Cycles", battery.cycleCount.map(String.init))
                ValueRow("Temperature", battery.temperatureCelsius.map(temperatureUnit.format(celsius:)))
                if let limit = monitor.chargeLimit?.macOSLimitPercent {
                    ValueRow("Charge Limit", "\(limit)%")
                }
                if monitor.isLowPowerModeEnabled {
                    ValueRow("Low Power Mode", "On")
                }
            }
        case .system:
            if let battery = monitor.battery {
                MenuSectionHeader("System")
                ValueRow("Power", monitor.displayedSystemWatts.map { String(format: "%.1f W", $0) })
                let flow = BatteryFlow.describe(battery)
                ValueRow(flow.title, flow.value)
            }
        case .fan:
            FanRow(thermal: monitor.thermal, unit: temperatureUnit)
        case .attention:
            MenuSectionHeader("Needs Attention")
            ForEach(attention) { item in
                MenuItem(action: { open(item.destination) }) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: item.symbol)
                            .foregroundStyle(item.severity == .critical ? Color.red
                                             : item.severity == .warning ? .orange : .secondary)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).lineLimit(2)
                            if let detail = item.detail {
                                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            }
        case .significantEnergy:
            // macOS's own list, which Pulse's rules don't replace: it flags
            // apps by Energy Impact, with no threshold to cross.
            MenuSectionHeader("Using Significant Energy")
            ForEach(energy.apps ?? []) { EnergyAppRow(app: $0) }
        case .devices:
            MenuSectionHeader("Devices")
            ForEach(iosDevices.devices) { device in
                MenuItem(action: { show(.device(device.udid)) }) {
                    DevicePanelRow(device: device)
                }
            }
        }
    }

    private func open(_ destination: AttentionItem.Destination) {
        if case let .activity(app) = destination { navigator.focusedApp = app }
        show(MacAttention.sidebarItem(destination))
    }

    private func loadEvents() async {
        guard let store = processes.store else { return }
        let since = Date().addingTimeInterval(-Attention.eventWindow)
        let events = await Task.detached(priority: .utility) { (try? store.events(since: since)) ?? [] }.value
        guard !Task.isCancelled else { return }
        self.events = events
    }

    /// The Mac's name, with what's powering it underneath, and the time left
    /// unless the ring shows it.
    private func header(_ battery: MacBatterySnapshot, showsTime: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(monitor.marketingName ?? "This Mac")
                .font(.system(size: 13, weight: .bold))
                .lineLimit(1)
            Text(statusLine(battery, showsTime: showsTime))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .menuRowPadding(vertical: 6)
    }

    private func statusLine(_ battery: MacBatterySnapshot, showsTime: Bool) -> String {
        let source = battery.isExternalPowerConnected ? "Power Adapter" : "Battery"
        var parts = ["Power Source: \(source)"]
        if battery.isExternalPowerConnected && !battery.isCharging {
            // As macOS's Battery menu puts it when a limit is holding the charge.
            if battery.isChargingOnHold(limit: monitor.chargeLimit) {
                parts.append("Charging On Hold")
            } else if battery.isFullyCharged {
                parts.append("Fully Charged")
            }
        } else if showsTime, let time = monitor.batteryTime {
            parts.append(time.summary)
        }
        return parts.joined(separator: " · ")
    }

    /// Closes the panel once an action is chosen. Closing its window directly would
    /// leave the status item highlighted and the menu bar extra thinking the panel is
    /// still open, so the next click on the icon would do nothing.
    private func closePanel() {
        // The panel sits at pop-up-menu level. Noted before dismissing so the fallback
        // below closes only it, not a pop-up the chosen action opens.
        let panels = NSApp.windows.filter { $0.level == .popUpMenu && $0.isVisible }
        dismiss()
        // In case dismiss doesn't reach the menu bar extra on this macOS version.
        DispatchQueue.main.async {
            panels.filter(\.isVisible).forEach { $0.close() }
        }
    }

    private func show(_ item: SidebarItem) {
        closePanel()
        navigator.selection = item
        LaunchState.shared.windowRequested()
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// A percentage with a slim bar under it, at the panel's size.
private struct MenuMeter: View {
    let title: String
    let fraction: Double?
    let decimals: Bool
    let tint: Color

    var body: some View {
        MeterRow(title: title, fraction: fraction, tint: tint, decimals: decimals, compact: true)
            .menuRowPadding(vertical: 5)
    }
}

/// The fan's speed on a bar from its minimum to its maximum, beside the CPU
/// temperature that drives it. Macs without a fan show the temperature alone.
private struct FanRow: View {
    let thermal: ThermalSnapshot
    let unit: TemperatureUnit

    var body: some View {
        if let fan = thermal.fan {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Fan")
                    Spacer(minLength: 12)
                    Text(value(fan))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                CapacityBar(fraction: fan.fractionOfRange, tint: Level.fan(fan.fractionOfRange).colour)
                HStack {
                    Text(Self.rpm(fan.minimumRPM))
                    Spacer()
                    Text(Self.rpm(fan.maximumRPM))
                }
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.tertiary)
            }
            .menuRowPadding(vertical: 5)
        } else if let celsius = thermal.cpuCelsius {
            ValueRow("CPU Temperature", unit.format(celsius: celsius))
        }
    }

    private func value(_ fan: FanReading) -> String {
        let speed = "\(Self.rpm(fan.rpm)) rpm"
        guard let celsius = thermal.cpuCelsius else { return speed }
        return "\(speed) · CPU \(unit.format(celsius: celsius))"
    }

    static func rpm(_ value: Double) -> String { Format.rpm(value) }

}

/// A label with its value right-aligned in grey, as in macOS's own status menus.
private struct ValueRow: View {
    let title: String
    let value: String?

    init(_ title: String, _ value: String?) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            Text(value ?? "—")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .menuRowPadding()
    }
}

/// A menu section title.
private struct MenuSectionHeader: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .menuRowPadding(vertical: 4)
    }
}

/// A menu separator: a hairline inset from the edges.
private struct MenuSeparator: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.1))
            .frame(height: 1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
    }
}

extension View {
    /// The insets of a macOS menu item.
    func menuRowPadding(vertical: CGFloat = 4) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, vertical)
    }
}

/// One iPhone or iPad in the panel: icon, name and charge, with the charge
/// drawn like the menu bar's battery icon.
private struct DevicePanelRow: View {
    let device: TrackedDevice

    var body: some View {
        let battery = device.snapshot?.battery
        let fraction = battery?.chargeFraction(style: .apple)
        HStack(spacing: 10) {
            // A round badge, like the network icons in the Wi-Fi menu.
            Image(systemName: device.symbolName)
                .font(.system(size: 13))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.primary.opacity(0.12)))
            VStack(alignment: .leading, spacing: 1) {
                Text(device.displayName).lineLimit(1)
                if device.state == .disconnected {
                    Text("Not connected")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            Text(stateText(fraction: fraction))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if let fraction, device.state == .ready || device.state == .disconnected,
               let icon = SystemBatteryIcon.image(level: fraction, charging: battery?.isCharging ?? false,
                                                  pluggedIn: battery?.isExternalPowerConnected ?? false,
                                                  showingPercentage: false) {
                Image(nsImage: icon)
                    .foregroundStyle(.primary)
                    .opacity(device.state == .disconnected ? 0.5 : 1)
            }
        }
    }

    private func stateText(fraction: Double?) -> String {
        switch device.state {
        case .ready, .disconnected:
            // When disconnected, the last reading, with "Not connected" under the name.
            return fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "–"
        case .notTrusted: return "Tap Trust"
        case .locked: return "Locked"
        case .unavailable: return "–"
        }
    }
}

/// Polls macOS's "Using Significant Energy" list while the panel is open, as
/// macOS's own battery menu does.
@MainActor
final class SignificantEnergyMonitor: ObservableObject {
    /// Nil until the first reading, or when macOS doesn't provide the list.
    @Published private(set) var apps: [SignificantEnergyApp]?
    private var timer: Timer?

    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    #if DEBUG
    /// Fictional apps for the README screenshots, in place of this Mac's own.
    static var sample: [SignificantEnergyApp]?
    #endif

    private func refresh() {
        #if DEBUG
        if let sample = Self.sample {
            apps = sample
            return
        }
        #endif
        Task.detached(priority: .utility) {
            let apps = SignificantEnergy.read()
            await MainActor.run { [weak self] in self?.apps = apps }
        }
    }
}

/// One app in "Using Significant Energy": its icon and name, as in macOS's menu.
private struct EnergyAppRow: View {
    let app: SignificantEnergyApp

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier)
        HStack(spacing: 8) {
            Image(nsImage: url.map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSWorkspace.shared.icon(for: .applicationBundle))
                .resizable()
                .frame(width: 18, height: 18)
            Text(app.displayName ?? url.map { FileManager.default.displayName(atPath: $0.path) }
                .map { $0.hasSuffix(".app") ? String($0.dropLast(4)) : $0 } ?? app.bundleIdentifier)
                .lineLimit(1)
        }
        .menuRowPadding()
    }
}


/// A full-width menu item with the hover highlight of a macOS menu.
private struct MenuItem<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label
    @ViewState private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            label
                .menuRowPadding()
                .background(hovering && isEnabled ? Color.primary.opacity(0.1) : .clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// A text menu item.
private struct PanelButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        MenuItem(action: action) { Text(title) }
    }
}

/// The day inside a small calendar page, drawn with the battery icon's stroke
/// and in the label's ink, so a lone "21" reads as the date.
struct CalendarDayIcon: View {
    let day: String

    /// Apple's own "21.calendar" symbol when the day is a plain 1–31 number;
    /// otherwise (other numbering systems) a drawn calendar with the text inside.
    private var symbolName: String? {
        guard let n = Int(day), (1...31).contains(n) else { return nil }
        let name = "\(n).calendar"
        return NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil ? nil : name
    }

    var body: some View {
        if let symbolName {
            Image(systemName: symbolName)
                .font(.system(size: 14, weight: .regular))
        } else {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(lineWidth: 1.2)
                UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                    .frame(height: 2.5)
                Text(day)
                    .font(.system(size: 8, weight: .medium))
                    .monospacedDigit()
                    .padding(.top, 2.5)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: 16, height: 14)
        }
    }
}
