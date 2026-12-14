<img src="assets/icon.svg" width="128" height="128" alt="Citrus Battery icon">

# Citrus Battery

Citrus Battery shows how your Mac's battery is really doing, and your iPhone's and
iPad's too. You get live charge, health, charge cycles, temperature and power draw.
It keeps a history of how capacity changes over time, forecasts when health will
reach 80%, checks your charger, and records everything the battery's gauge has
logged over its life. It's free, open source, and every feature
is included.

> **Version 1.3.3.** Data availability varies by hardware and OS version.

<p align="center">
  <a href="assets/screenshots/mac-dashboard.png">
    <picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/mac-dashboard.png"><img src="assets/screenshots/mac-dashboard.png" alt="Citrus Battery's Mac dashboard with sample battery health, charge, temperature and power readings" width="1100"></picture>
  </a>
  <br>
  <em>Your Mac's battery, at a glance.</em>
  <br>
  <sub>All screenshots use fictional devices and sample data.</sub>
</p>

## Download and install

Open the [latest GitHub release](https://github.com/citrus-apps/citrus-battery/releases/latest)
and use the **Download the application** links for **Apple Silicon (M1 or later)**
or **Intel**. You only need one app ZIP; `-sources.zip` files and GitHub's
**Source code** archives are for developers, and `.sha256` files are optional checksums.
The filename states the minimum macOS version for that build. Extract the app ZIP and
drag **Citrus Battery.app** into **Applications**. Homebrew is not needed to run it.

Releases use **ad hoc signing** and are **not notarized by Apple**. If macOS blocks
the first launch, and you trust the release, try opening the app and then use
**System Settings → Privacy & Security → Open Anyway**. See the full
[installation instructions](docs/INSTALL.md) and
[Apple's first-launch guidance](https://support.apple.com/en-gb/102445).
From version 1.1, Citrus Battery can check GitHub for updates. On its second
launch it asks whether to check automatically, and whether to also download and
install updates without asking. Use **Check for Updates…** at any time, or change
these choices in **Settings → Updates**.
Users of version 1.0.1 or earlier need to install 1.1 manually once.

## A closer look

Click any screenshot to see it at full resolution.

<table>
  <tr>
    <td colspan="2" align="center" valign="top">
      <a href="assets/screenshots/mac-power.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/mac-power.png"><img src="assets/screenshots/mac-power.png" alt="Sample power readings with battery level and power use for the last 24 hours as bar charts, the Mac's sleep on a strip underneath, and a charger check for a 30 W USB-C adapter" width="100%"></picture></a>
      <p><strong>Power history and charger check</strong><br><sub>See battery level and power use over time, when the Mac slept, and whether the charger is holding charging back.</sub></p>
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center" valign="top">
      <a href="assets/screenshots/sleep.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/sleep.png"><img src="assets/screenshots/sleep.png" alt="Sample Sleep page for the last 7 days: average drain, loss per sleep and brief wakes, a chart of each night's drain per hour with one high night, the reasons the Mac woke, and a table of sleeps" width="100%"></picture></a>
      <p><strong>Sleep</strong><br><sub>How much charge each sleep cost, for any period, and why macOS kept waking the Mac.</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/wake-details.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/wake-details.png"><img src="assets/screenshots/wake-details.png" alt="Sample Wake Details for one night: 112 brief wakes, time awake, what kept the Mac awake and the apps iCloud worked for, above a table of each wake" width="100%"></picture></a>
      <p><strong>Wake details</strong><br><sub>Every brief wake in a sleep: how long, why, and for which app.</sub></p>
    </td>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/mac-energy.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/mac-energy.png"><img src="assets/screenshots/mac-energy.png" alt="Sample Energy by App card ranking Safari, Photos, Music, Mail, Messages and Notes by energy used in the last 24 hours" width="100%"></picture></a>
      <p><strong>Energy by app</strong><br><sub>Which apps used the most energy over the last hour, day, week or month.</sub></p>
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center" valign="top">
      <a href="assets/screenshots/menu-bar.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/menu-bar.png"><img src="assets/screenshots/menu-bar.png" alt="The menu bar with macOS's own battery icon and the charge, and below it Citrus Battery's menu with charge and health bars, battery details, an app using significant energy, two apps preventing sleep, an iPhone and iPad, and commands" width="70%"></picture></a>
      <p><strong>Menu bar</strong><br><sub>macOS's own battery icon, and a menu styled like Control Center's, with apps using significant energy or keeping the Mac awake.</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/iphone.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/iphone.png"><img src="assets/screenshots/iphone.png" alt="Sample iPhone battery health and charging details, with an iPad also listed in the sidebar" width="100%"></picture></a>
      <p><strong>iPhone &amp; iPad</strong><br><sub>Charge, health and battery details over USB or Wi-Fi.</sub></p>
    </td>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/history.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/history.png"><img src="assets/screenshots/history.png" alt="Sample battery history with six months of health readings and a sortable records table" width="100%"></picture></a>
      <p><strong>History over time</strong><br><sub>Follow battery health with automatic records and backups.</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/lifetime.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/lifetime.png"><img src="assets/screenshots/lifetime.png" alt="Sample battery lifetime report showing operating time, temperature extremes and calibration statistics" width="100%"></picture></a>
      <p><strong>Battery lifetime</strong><br><sub>Explore operating hours, temperature extremes and calibration.</sub></p>
    </td>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/advanced.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/advanced.png"><img src="assets/screenshots/advanced.png" alt="Advanced Viewer with sample Mac hardware, expanded SSD health, display and USB information" width="100%"></picture></a>
      <p><strong>Advanced hardware details</strong><br><sub>Inspect battery data, SSD health, displays and USB devices.</sub></p>
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center" valign="top">
      <a href="assets/screenshots/settings.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/settings.png"><img src="assets/screenshots/settings.png" alt="Settings in the main window, laid out like System Settings, showing the menu bar items you can pick and the battery icon options" width="80%"></picture></a>
      <p><strong>Settings</strong><br><sub>Laid out like System Settings; pick what the menu bar shows.</sub></p>
    </td>
  </tr>
</table>

The screenshots above follow your GitHub theme. To see them in the other appearance:

<details>
<summary><strong>Dark mode</strong></summary>

<table>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/dark/mac-dashboard.png"><img src="assets/screenshots/dark/mac-dashboard.png" alt="This Mac, dark mode" width="100%"></a><br><sub>This Mac</sub></td>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/dark/mac-power.png"><img src="assets/screenshots/dark/mac-power.png" alt="Power history and charger check, dark mode" width="100%"></a><br><sub>Power history and charger check</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/dark/sleep.png"><img src="assets/screenshots/dark/sleep.png" alt="Sleep, dark mode" width="100%"></a><br><sub>Sleep</sub></td>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/dark/wake-details.png"><img src="assets/screenshots/dark/wake-details.png" alt="Wake details, dark mode" width="100%"></a><br><sub>Wake details</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/dark/mac-energy.png"><img src="assets/screenshots/dark/mac-energy.png" alt="Energy by app, dark mode" width="100%"></a><br><sub>Energy by app</sub></td>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/dark/menu-bar.png"><img src="assets/screenshots/dark/menu-bar.png" alt="Menu bar, dark mode" width="100%"></a><br><sub>Menu bar</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/dark/iphone.png"><img src="assets/screenshots/dark/iphone.png" alt="iPhone &amp; iPad, dark mode" width="100%"></a><br><sub>iPhone &amp; iPad</sub></td>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/dark/history.png"><img src="assets/screenshots/dark/history.png" alt="History over time, dark mode" width="100%"></a><br><sub>History over time</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/dark/lifetime.png"><img src="assets/screenshots/dark/lifetime.png" alt="Battery lifetime, dark mode" width="100%"></a><br><sub>Battery lifetime</sub></td>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/dark/advanced.png"><img src="assets/screenshots/dark/advanced.png" alt="Advanced hardware details, dark mode" width="100%"></a><br><sub>Advanced hardware details</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/dark/settings.png"><img src="assets/screenshots/dark/settings.png" alt="Settings, dark mode" width="100%"></a><br><sub>Settings</sub></td>
  </tr>
</table>

</details>

<details>
<summary><strong>Light mode</strong></summary>

<table>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/mac-dashboard.png"><img src="assets/screenshots/mac-dashboard.png" alt="This Mac, light mode" width="100%"></a><br><sub>This Mac</sub></td>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/mac-power.png"><img src="assets/screenshots/mac-power.png" alt="Power history and charger check, light mode" width="100%"></a><br><sub>Power history and charger check</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/sleep.png"><img src="assets/screenshots/sleep.png" alt="Sleep, light mode" width="100%"></a><br><sub>Sleep</sub></td>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/wake-details.png"><img src="assets/screenshots/wake-details.png" alt="Wake details, light mode" width="100%"></a><br><sub>Wake details</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/mac-energy.png"><img src="assets/screenshots/mac-energy.png" alt="Energy by app, light mode" width="100%"></a><br><sub>Energy by app</sub></td>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/menu-bar.png"><img src="assets/screenshots/menu-bar.png" alt="Menu bar, light mode" width="100%"></a><br><sub>Menu bar</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/iphone.png"><img src="assets/screenshots/iphone.png" alt="iPhone &amp; iPad, light mode" width="100%"></a><br><sub>iPhone &amp; iPad</sub></td>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/history.png"><img src="assets/screenshots/history.png" alt="History over time, light mode" width="100%"></a><br><sub>History over time</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/lifetime.png"><img src="assets/screenshots/lifetime.png" alt="Battery lifetime, light mode" width="100%"></a><br><sub>Battery lifetime</sub></td>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/advanced.png"><img src="assets/screenshots/advanced.png" alt="Advanced hardware details, light mode" width="100%"></a><br><sub>Advanced hardware details</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><a href="assets/screenshots/settings.png"><img src="assets/screenshots/settings.png" alt="Settings, light mode" width="100%"></a><br><sub>Settings</sub></td>
  </tr>
</table>

</details>

## Features

**Your Mac's battery**
- Charge, health (full-charge capacity ÷ design capacity), charge cycles, temperature,
  voltage, current, time remaining and charger details.
- Battery manufacturer and manufacture date. The date comes from what the battery
  records or from its serial number, or is estimated from its operating hours.
- Power use from the SMC: system usage, its 1-minute peak, adapter input, battery
  charge or discharge rate and CPU temperature.
- Power history: live power over the last 2 minutes, and battery level and power use
  as bars over the last hour, 24 hours, 7 days or 30 days, like the charts in macOS's
  Battery settings. A strip shows when the Mac slept, and brief wakes during sleep show
  as small power bars. Hover for exact readings (macOS 14 or later).
- Energy by app: which apps used the most energy over the last hour, 24 hours, 7 days
  or 30 days, in total or on battery only, with helpers counted towards their app.
  Citrus Battery reads every app's running total once a minute, which takes a few
  milliseconds.
- Preventing sleep: apps keeping the Mac awake or its display on, such as a video call,
  audio playing or `caffeinate`, with how long they've done so, in the menu and on
  the This Mac page.
- Charger check: the charger's name and maker, the power it agreed with the Mac, the
  USB-C voltage and current options it offers, and how much it's supplying now. It says
  when the charger is what limits charging speed, or can't keep up and the battery
  drains while plugged in.
- Charge limits: shows macOS's Charge Limit and Optimized Battery Charging, and spots
  third-party charge limiters (AlDente, Battery Toolkit, batt). Where a limit can make
  reported capacity read low, it says so.
- Cell voltages for each cell in the pack, with a warning when they drift apart.
- Sleep drain: how much charge the Mac lost during each sleep of 30 minutes or more
  on battery, and a warning when it's unusually high. A Sleep page keeps every sleep
  and shows the average drain, loss per sleep and brief wakes for any period, with a
  chart and a sortable table. It also shows why the Mac woke (scheduled tasks, network
  upkeep, Wi-Fi or Bluetooth), read from macOS's power log, and which scheduled tasks
  woke it most, for the whole period or for the sleeps you pick in the chart or table.
  Wake Details lists every brief wake with how long the Mac stayed awake, what kept it
  awake, and which apps iCloud or background downloads worked for, and tells push
  notifications apart from other Wi-Fi wakes. The system log is read once per sleep, at
  background priority and preferably on the charger, so viewing the details costs nothing.
- Permanent battery failure flags, decoded.
- A notice when health falls below 80%, with a link to search for a replacement.

**iPhone and iPad**
- Devices connected by USB or on the same Wi-Fi network appear in the sidebar and menu
  bar, with charge, health, cycles, temperature, charger and lifetime data.
- Shows when iOS has paused charging because of Charge Limit or Optimized Battery
  Charging.

**History**
- Auto-Record saves each battery about once an hour when something changes.
- Health forecast: a trend line through the last year of readings, showing how fast
  the battery is losing capacity and roughly when it will reach 80%.
- A health chart, a sortable table, JSON backup and restore, and import of
  coconutBattery backups (`.ccba`, which needs coconutBattery installed).

**Battery Lifetime Data**
- Total operating time, age, temperature and pack-voltage extremes, peak charge and
  discharge current (also as a C-rate), the number of temperature samples, the last
  gauge calibration and any battery failures. Available for the Mac and each device.

**Advanced Viewer**
- Every value the battery and device report, as a searchable tree. Also NVMe SSD
  health (life used, data read and written, power-on hours, errors), displays and
  USB devices. Everything can be copied as tab-separated text.

**Menu bar and notifications**
- macOS's own battery icon, drawn by macOS: filled to the exact charge, with a bolt
  while charging and a plug when charging is paused, yellow in Low Power Mode and red
  when nearly empty. Optionally with the percentage inside, as macOS can show it, a
  leaf in any colour beside or on the battery for Low Power Mode instead, or yellow
  when the charge is low.
- Status text built from the items you pick: charge, cycles, temperature, health,
  time remaining, charge status, system usage, battery in/out and charger.
- A menu styled like Control Center's, with glass on macOS 26 or later: charge and
  health, battery details, Low Power Mode and **Charging On Hold** status, your iPhones
  and iPads, and a shortcut to macOS's Battery settings.
- Can open at login, starting in the menu bar without its window, with an optional
  menu-bar-only mode.
- Notifications for low charge, low time remaining, fully charged, and an iPhone/iPad
  reaching a chosen level.

**Settings**
- 8 temperature units, mAh or Wh, raw or macOS-style percentages, and a smoothed or
  fast (1-second) refresh.
- `citrusbattery://` links (`mac`, `history`, `sleep`, `settings`, `device/<udid>`, `advanced[/<udid>]`,
  `lifetime[/<udid>]`) and command-line output (`--dump`, `--ios`, `--advanced`).

Works on Apple Silicon and Intel Macs.

## Comparison

How Citrus Battery compares with coconutBattery 4.4. **Paid** marks features that
need coconutBattery Plus.

| Feature | Citrus Battery | coconutBattery |
|---|:-:|:-:|
| Price | Free | Free, Plus is paid |
| Source code | Open (GPL v3) | Closed |
| Mac battery: charge, health, cycles, temperature, manufacture date | ✓ | ✓ |
| Live power use | ✓ | ✓ |
| Charge limit detection and advice | ✓ | — |
| Power history chart, up to 30 days, with sleep and brief wakes | ✓ | — |
| Charger check: agreed power, voltage options, whether it limits charging | ✓ | — |
| Sleep drain per sleep, with a warning when high | ✓ | — |
| Sleep history with statistics for any date range | ✓ | — |
| Why the Mac woke during sleep | ✓ | — |
| Energy use by app, up to 30 days | ✓ | — |
| Apps preventing sleep | ✓ | — |
| Health forecast: loss per year and when health reaches 80% | ✓ | — |
| iPhone/iPad over USB | ✓ | ✓ |
| iPhone/iPad over Wi-Fi | ✓ | Paid |
| History with automatic recording and backups | ✓ | ✓ |
| Menu bar status | ✓ | ✓ |
| Custom menu bar text and notifications | ✓ | Paid |
| Battery Lifetime Data | ✓ | Paid |
| Advanced Viewer (SSD health, displays, USB) | ✓ | Paid |
| Wh units, fast refresh, all 8 temperature units | ✓ | Paid |
| Printable information sheet | — | ✓ |
| Online comparison with other devices | — | ✓ |
| Automatic updates | ✓ | ✓ |

## Building

Citrus Battery runs on macOS 13 or later. Building requires Swift 6 (Xcode or the
Command Line Tools), Python 3 and pkg-config. librsvg renders the app icon from
`assets/icon.svg`; without it, the pre-rendered `assets/AppIcon.icns` is used:

```bash
brew install pkgconf librsvg
./scripts/build-dependencies.sh  # libimobiledevice and its libraries, for macOS 13
```

`scripts/build-dependencies.sh` builds libimobiledevice, libplist,
libimobiledevice-glue, libusbmuxd, libtatsu and OpenSSL from pinned, checksummed
source releases into `.build/deps`, targeting macOS 13. `scripts/build-app.sh`
copies them into the app bundle and embeds the pinned Sparkle framework, so the
built app runs on Macs without Homebrew. Sparkle verifies signed update feeds and
downloads before installing them. Without `.build/deps`, the build falls back to
Homebrew's libimobiledevice, which raises the app's minimum macOS to that of the
machine Homebrew built it for.

```bash
swift build                      # debug build
./scripts/build-app.sh           # release build → dist/Citrus Battery.app
./scripts/package-release.sh     # ZIPs, matching sources and checksums
```

Packaging needs a clean, committed checkout. See [releasing](docs/RELEASING.md)
for the GitHub workflow and publishing instructions. The root `VERSION` file is
the source of the app and release version: `1.0`, then `1.0.1` for fixes, `1.1`
for new features, and `2.0` for major compatibility changes.

Command-line helpers:

```bash
.build/debug/CitrusBattery --dump              # print current readings
.build/debug/CitrusBattery --snapshot out.png  # render the main view to an image
```

## Testing

```bash
swift test
```

With only the Command Line Tools installed, Swift Testing's macro plugin isn't on the
default search path, so pass it explicitly:

```bash
swift test -Xswiftc -plugin-path \
  -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

With a macOS GUI session, test the updater's real signature verification,
installation and relaunch using disposable apps and an ephemeral signing key:

```bash
swift package resolve
python3 scripts/test-updater.py
```

Regenerate the README screenshots on macOS with:

```bash
./scripts/readme-screenshots.sh
```

This renders the actual app views with fictional readings and an in-memory
history database. It does not read connected devices or your saved history, and
the sample-data renderer is excluded from release builds.

## Layout

| Path | Contents |
|---|---|
| `Sources/CSMC` | C shims for the AppleSMC user client and NVMe SMART |
| `Sources/CPowerUI` | Read-only charge limit status from macOS |
| `Sources/CIDevice` | iPhone/iPad access through libimobiledevice |
| `Sources/CitrusKit` | Data layer: battery, power, devices, history, units |
| `Sources/CitrusBattery` | SwiftUI app |
| `Tests/CitrusKitTests` | Unit tests, including fixtures from real Apple Silicon and Intel layouts |

## License

Citrus Battery is free software, licensed under the
[GNU General Public License v3.0](LICENSE).
