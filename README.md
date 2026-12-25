<img src="assets/icon.svg" width="128" height="128" alt="Pulse icon">

# Pulse

Pulse is a native macOS app that shows how your Mac is doing: battery charge and
health, power draw, CPU temperature and fan speed, and which apps are using the
CPU and energy over time. It warns you when an app keeps a heavy load, drains the
battery or keeps the Mac awake, and lives in the menu bar with a panel you can
arrange to your liking. It also reads the battery of iPhones and iPads.

Pulse began as a fork of [Citrus Battery](https://github.com/citrus-apps/citrus-battery)
by Citrus Apps and is now developed as its own project. It keeps Citrus Battery's
battery tools and adds per-app history, alerts, thermals and a redesigned interface.
Free software under the GPL v3.

<p align="center">
  <a href="assets/screenshots/overview.png">
    <picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/overview.png"><img src="assets/screenshots/overview.png" alt="Pulse's Overview page: charge and health rings, power and CPU temperature over the last hour, a Needs Attention list and the busiest apps" width="1000"></picture>
  </a>
  <br>
  <em>Overview: what your Mac is doing, and what needs a look.</em>
  <br>
  <sub>All screenshots use fictional devices and sample data.</sub>
</p>

## What Pulse adds

- **App activity over time.** Pulse records each app's CPU and energy use every
  minute: 7 days in detail and 90 days of hourly totals. The Activity page is a
  sortable, searchable table for the last hour up to 90 days, with an
  *On Battery Only* filter and an inspector with each app's CPU chart and events.
- **Alerts for sustained load.** A notification when an app keeps using several
  cores for a while, draws too much power on battery, or keeps the Mac awake.
  Thresholds are adjustable, and apps can be excluded.
- **Thermals.** CPU temperature (the hottest sensor) and fan speed in the menu bar
  panel, with the fan's range, and as charts on the Energy page, on the same time
  axis as power and battery level.
- **Overview and Needs Attention.** One page with charge, health, power and
  temperature at a glance, plus what needs a look: battery failures, charger or
  charge limit advice, high drain during sleep, heavy apps and sleep blockers.
- **Its own time estimate.** How long the battery will last, from the power the Mac
  is using and what it usually uses on battery, or how long until it's charged to
  your charge limit. It's ready as soon as you unplug once there's an hour of
  history, and steadier than macOS's; on recorded discharges it was about as accurate.
- **A customizable menu bar panel.** Show, hide and reorder its blocks (Charge
  Ring, Charge, Health, Double Bar, Circles, Battery, System, Fan, Needs Attention,
  Using Significant Energy, Devices), with a live preview in Settings. The Double
  Bar, which sets charge against health in one of two styles, and the Circles, four
  readings of your choice, start turned off.
- **Charge limit aware.** A small dot after the percentage when a charge limit is
  holding the charge, the option to show charge relative to the limit, and the
  choice to show the percentage always, only on the charger or only on battery.
- **The date in the menu bar.** The day inside a small calendar, or the date,
  weekday or day and month, formatted like the macOS clock for your region.
- **Private by design.** Pulse sends nothing anywhere: battery, power and app
  history stay on your Mac, and iPhones and iPads are read over USB or your own
  network. The only connection it can make is to this repository, to check for
  updates.
- **A native interface.** Laid out like macOS's own apps: a sidebar, one time range
  shared by every page, a separate Settings window (⌘,), grouped forms and
  keyboard shortcuts (⌘1–⌘6).

## Screenshots

Click any screenshot to see it at full resolution. They follow your GitHub theme.

<table>
  <tr>
    <td colspan="2" align="center" valign="top">
      <a href="assets/screenshots/energy.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/energy.png"><img src="assets/screenshots/energy.png" alt="Energy page for the last 24 hours: battery level, power use, CPU temperature and fan speed charts on one time axis, with when the Mac slept" width="100%"></picture></a>
      <p><strong>Energy</strong><br><sub>Battery level, power use, CPU temperature and fan speed on one timeline, with when the Mac slept. Hover any chart to read every value at that moment.</sub></p>
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center" valign="top">
      <a href="assets/screenshots/activity.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/activity.png"><img src="assets/screenshots/activity.png" alt="Activity page: a table of apps with CPU, energy and alerts for the last 24 hours, and an inspector listing recent events" width="100%"></picture></a>
      <p><strong>Activity</strong><br><sub>Which apps used the CPU and energy, for any range up to 90 days, and when they triggered an alert.</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/menu-bar.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/menu-bar.png"><img src="assets/screenshots/menu-bar.png" alt="The menu bar panel with charge and health bars, battery and system details, Needs Attention, apps using significant energy and connected devices" width="100%"></picture></a>
      <p><strong>Menu bar</strong><br><sub>macOS's own battery icon and a panel styled like a macOS menu.</sub></p>
    </td>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/settings-panel.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/settings-panel.png"><img src="assets/screenshots/settings-panel.png" alt="Settings, Panel tab: a switch and drag handle for each panel block beside a live preview of the panel" width="100%"></picture></a>
      <p><strong>Panel settings</strong><br><sub>Pick and order the panel's blocks, with a live preview.</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/battery.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/battery.png"><img src="assets/screenshots/battery.png" alt="Battery page: charge, status, health, cycles, health trend, temperature and charger details in a grouped form" width="100%"></picture></a>
      <p><strong>Battery</strong><br><sub>Charge, health and its trend, and a charger check.</sub></p>
    </td>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/sleep.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/sleep.png"><img src="assets/screenshots/sleep.png" alt="Sleep page: average drain, loss per sleep and brief wakes, a chart of each night's drain and the reasons the Mac woke" width="100%"></picture></a>
      <p><strong>Sleep</strong><br><sub>How much charge each sleep cost, and why the Mac woke.</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/history.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/history.png"><img src="assets/screenshots/history.png" alt="Battery history with health readings over months and a sortable table" width="100%"></picture></a>
      <p><strong>History</strong><br><sub>Battery health over time, with automatic records and backups.</sub></p>
    </td>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/iphone.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/iphone.png"><img src="assets/screenshots/iphone.png" alt="iPhone battery health and charging details" width="100%"></picture></a>
      <p><strong>iPhone &amp; iPad</strong><br><sub>Charge, health and battery details over USB or Wi-Fi.</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/lifetime.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/lifetime.png"><img src="assets/screenshots/lifetime.png" alt="Battery lifetime report with operating time, temperature extremes and calibration" width="100%"></picture></a>
      <p><strong>Battery lifetime</strong><br><sub>Operating hours, temperature extremes and calibration.</sub></p>
    </td>
    <td width="50%" align="center" valign="top">
      <a href="assets/screenshots/advanced.png"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/dark/advanced.png"><img src="assets/screenshots/advanced.png" alt="Advanced Viewer with Mac hardware, SSD health, display and USB information" width="100%"></picture></a>
      <p><strong>Advanced Viewer</strong><br><sub>Battery data, SSD health, displays and USB devices.</sub></p>
    </td>
  </tr>
</table>

## Features

**Your Mac**
- Charge, health (full-charge capacity ÷ design capacity), charge cycles,
  temperature, voltage, current, time remaining, manufacturer and manufacture date.
- Power from the SMC: system usage and its 1-minute peak, adapter input, battery
  charge or discharge rate, CPU temperature and fan speed.
- Energy page: battery level, power use, CPU temperature and fan speed for the last
  hour, 24 hours, 7 days or 30 days, with when the Mac slept and its brief wakes, or
  a live view of the last 2 minutes.
- Charger check: the charger's name and maker, the power it agreed with the Mac, the
  USB-C voltage and current options it offers, and whether it limits charging.
- Charge limits: macOS's Charge Limit and Optimized Battery Charging, and
  third-party limiters (AlDente, Battery Toolkit, batt).
- Sleep: the charge lost in each sleep, a warning when it's unusually high, why the
  Mac woke, and every brief wake with what kept it awake.
- Apps preventing sleep, cell voltages, permanent battery failure flags, and a
  notice when health falls below 80%.

**Apps**
- CPU and energy for every app, recorded once a minute, with helper processes
  counted towards their app.
- Alerts for sustained CPU load, high power on battery and long sleep blocks, each
  with its own threshold, and a list of apps never to alert about.
- macOS's own *Using Significant Energy* list in the menu bar panel.

**iPhone and iPad**
- Devices connected by USB or on the same Wi-Fi network, with charge, health,
  cycles, temperature, charger and lifetime data.

**History**
- Battery records about once an hour, a health forecast (loss per year and when it
  reaches 80%), a chart and table, JSON backup and restore, and import of
  coconutBattery backups.

**Menu bar and notifications**
- macOS's own battery icon, with a bolt while charging, or status text built from
  the items you pick: charge, cycles, temperature, health, time remaining, charge
  status, system usage, battery in/out, charger, and the day, date or weekday.
  Drag the items to put them in any order, and the battery icon before or after.
- A panel with the blocks you choose, in the order you choose.
- Notifications for low charge, low time remaining, fully charged, an iPhone or iPad
  reaching a chosen level, and the app alerts above.
- Opens at login, optionally in the menu bar only, without a Dock icon.

**Also**
- 8 temperature units, mAh or Wh, raw or macOS-style percentages.
- `pulse://` links (`overview`, `battery`, `energy`, `activity`, `sleep`,
  `history`, `settings`, `device/<udid>`, `advanced[/<udid>]`, `lifetime[/<udid>]`).
- Works on Apple Silicon and Intel Macs running macOS 14 or later.

## Install

Download the [latest release](https://github.com/NoviZXC/pulse/releases/latest):
the ZIP with `arm64` for Apple Silicon (M1 or later) or `x86_64` for Intel. Extract
it and drag **Pulse.app** into **Applications**. Pulse is ad hoc signed and not
notarized, so the first time macOS may block it: allow it once in **System
Settings → Privacy & Security → Open Anyway**. Or build it from source, below.

## Building

Pulse needs macOS 14 or later, Swift 6 (Xcode or the Command Line Tools),
Python 3 and pkg-config. librsvg renders the app icon from `assets/icon.svg`;
without it, the pre-rendered `assets/AppIcon.icns` is used:

```bash
brew install pkgconf librsvg
./scripts/build-dependencies.sh  # libimobiledevice and its libraries, for macOS 14
```

`scripts/build-dependencies.sh` builds libimobiledevice and its dependencies from
pinned, checksummed source releases into `.build/deps`, and `scripts/build-app.sh`
copies them into the app, so it runs on Macs without Homebrew.

```bash
swift build                 # debug build
./scripts/build-app.sh      # release build → dist/Pulse.app
```

Command-line helpers (the executable keeps Citrus Battery's name, which eases
merging fixes from it):

```bash
.build/debug/CitrusBattery --dump              # print current readings
.build/debug/CitrusBattery --ios               # list connected iPhones and iPads
.build/debug/CitrusBattery --snapshot out.png  # render the Energy view to an image
```

## Testing

```bash
swift test
python3 scripts/test-app-launch.py dist/Pulse.app   # launches the built app
```

With only the Command Line Tools installed, pass Swift Testing's plugin path:

```bash
swift test -Xswiftc -plugin-path \
  -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

Regenerate the screenshots with `./scripts/readme-screenshots.sh`. It renders the
app's real views with fictional readings and an in-memory history, and never reads
your devices or saved data.

## Layout

| Path | Contents |
|---|---|
| `Sources/CSMC` | C shims for the AppleSMC user client and NVMe SMART |
| `Sources/CPowerUI` | Read-only charge limit status from macOS |
| `Sources/CIDevice` | iPhone/iPad access through libimobiledevice |
| `Sources/CitrusKit` | Data layer: battery, power, processes, devices, history, units |
| `Sources/CitrusBattery` | The SwiftUI app |
| `Tests/CitrusKitTests` | Unit tests, including fixtures from real Apple Silicon and Intel layouts |

## Credits and license

Pulse is based on [Citrus Battery](https://github.com/citrus-apps/citrus-battery)
by [Citrus Apps](https://github.com/citrus-apps), whose battery, device, history
and sleep features it builds on. Thank you.

Pulse is free software, licensed under the
[GNU General Public License v3.0](LICENSE), like Citrus Battery.
