**Download for your Mac** (macOS 13 or later):
[Apple Silicon](https://github.com/citrus-apps/citrus-battery/releases/download/v1.3.3/CitrusBattery-1.3.3-arm64-macOS13.0.zip) ·
[Intel](https://github.com/citrus-apps/citrus-battery/releases/download/v1.3.3/CitrusBattery-1.3.3-x86_64-macOS13.0.zip)

Already using Citrus Battery 1.1 or later? It offers this update itself. New
installs: the app isn't notarized, so allow it once in **System Settings → Privacy
& Security → Open Anyway**. See [INSTALL.md](https://github.com/citrus-apps/citrus-battery/blob/v1.3.3/docs/INSTALL.md).

## Fixes

- The menu bar icon no longer stays highlighted after choosing Battery Settings…
  or another command from its menu, and one click opens the menu again.
- A sleep on battery that ended with plugging in the charger is now measured,
  rather than skipped as if the Mac had been charging.
- A sleep whose charge read slightly higher after hours of rest is now measured
  as losing nothing, when macOS's power log shows the Mac stayed on battery.
- On wide windows, the toolbar's glass spans the whole page instead of only the
  cards.
- Updates use Sparkle 2.10.1.
