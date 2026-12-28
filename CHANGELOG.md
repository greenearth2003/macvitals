# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [2.0.0] - 2026-12-28

- New Ports page: what is plugged into each port, the power going in and out in watts, volts and amps, and how fast data is read and written. It finds the ports by itself: MagSafe, any number of USB-C ports, HDMI, and USB-A.
- `macvitals --ports` prints the same in the terminal.
- A guide on the first launch. It points at the real window and lets you try things. Skip it at any step, and find it again in the Help menu.
- macOS asks about notifications after the guide has explained the heat alerts, not before.
- The app takes 1.2 MB instead of 2 MB.
- Fixed: the app's own menu items keep up when you switch the language.

## [1.1.0] - 2026-12-28

- The app speaks Vietnamese. Switch with the VI/EN button at the top right, or in Settings, where it can also follow macOS.
- Temperatures in °C or °F, set in Settings.

## [1.0.0] - 2026-12-28

First release.

- App with overview, battery and process pages, a menu bar item, a floating window, and light and dark looks.
- Terminal tool with a live view, one-off output, a battery report and a list of raw sensors.
- Battery wear estimate with a best, likely and worst case.
- Where the power comes from: battery, charger, or both.
- Heat alerts with limits you can set for the CPU and the battery.

[2.0.0]: https://github.com/greenearth2003/macvitals/releases/tag/v2.0.0
[1.1.0]: https://github.com/greenearth2003/macvitals/releases/tag/v1.1.0
[1.0.0]: https://github.com/greenearth2003/macvitals/releases/tag/v1.0.0
