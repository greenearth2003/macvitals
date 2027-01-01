# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

- Text size in Settings: 100%, 120% or 150%. It enlarges the small text in every window. Large numbers stay as they are, and parts that no longer fit side by side move below each other.
- The Compute page shows how fast the GPU runs as one bar: slow, medium, fast and idle. The twelve columns for its clock speeds looked like cores. Point at the bar to see every clock speed.

## [3.1.0] - 2026-12-30

- A calmer look. The eight cards of the overview are now one panel, numbers are larger, and there are fewer frames, shadows, badges and icons.
- The temperatures on the overview are a table with the highest value of each part since MacVitals was opened.
- The small temperature chart shows everyday changes better: it reaches 120 °C only when something gets that hot.
- Fixed: a Mac that had been set up again counted as new, so there was no estimate of its battery. The age now comes from the hours that the battery itself has counted.
- The Battery page tells a battery that is too young for an estimate from one that has lost almost nothing.
- Fixed: a Mac that had been on for weeks said so in hours. It now says "23 days 7 h".

## [3.0.0] - 2026-12-30

- New overview. One sentence says how the Mac is doing or names what needs attention, eight cards show the numbers, and a click on a card shows its details below.
- New Compute page: load over time and per core, clock speeds, temperatures, and what the GPU is doing.
- New Storage page: free space and what fills the drive, reading and writing speed, and how worn the SSD is.
- The Processes page names the apps that weigh the most on the Mac, each with everything it runs, and says what would help. It does nothing without a click and a second question.
  - Run light: the app stays open but moves to the efficiency cores while you use other apps. It gets the performance cores back whenever it needs them.
  - Reopen or quit, the way ⌘Q does. Afterwards it says how much memory came back. If an app cannot be quit right now, because it plays sound for example, its tile says why and what to do.
- The guide has a step for these apps, and says where to look for new versions. Open it again from the Help menu.
- The fast cores of an M5 are called "performance" instead of "super".
- The Processes page shows how much of the GPU each process uses, and can sort by it.
- What can be clicked changes its background under the pointer, and the buttons at the top right are larger.
- On the Processes page only the rows scroll. The filter, the sort order and the names of the columns stay in place.
- "Check for Updates…" in Settings and in the MacVitals menu. If there is a newer version, MacVitals asks, then downloads, checks and installs it, and opens again. This is the only time it goes online.
- One meaning for each color: blue is data, yellow and red are warnings. The colors of the CPU cores stay as they were.
- Charts say how far back they go.
- The pages are in the View menu, with ⌘1 to ⌘6. Battery, Ports and Processes have moved to ⌘4, ⌘5 and ⌘6.
- The Battery page has a button to correct the date where the estimate is still missing.
- Clearer Vietnamese names for the two kinds of CPU cores.
- Fixed: the GPU load could disagree with its clock speeds while the load changed. Both now come from the same measurement.
- Fixed: the disk speed counted external drives too. It is now that of the drive inside the Mac.
- Security: `macvitals --ports` removes control characters from the names that devices give themselves. A malicious USB device could have sent commands to the terminal that way.
- Security: the app and the terminal tool use the hardened runtime, which keeps other programs from loading their code into them.
- The README said 0.3% of a core in the menu bar in one place; it is 0.4 to 0.5%.
- Installs and updates with one command: `curl -fsSL https://raw.githubusercontent.com/greenearth2003/macvitals/main/install.sh | sh`.
- GitHub builds the releases from the source in this repository, and `gh attestation verify` can check that.

## [2.2.1] - 2026-12-29

- Fixed: "Hottest point" and "Highest since launch" stayed empty on a MacBook Air M5, which has no sensor of the name that the M4 uses. It now shows the chip's own figure for its hottest point. Macs with neither sensor show the hottest one that could be read, so these two are only empty if no temperature of the chip can be read at all.
- Fixed: on an M5, the temperature of the efficiency cores (CPU E) came mostly from sensors on the super cores, and was too high under load. M5 Pro and Max have other cores, and keep their list of sensors, which has not been checked.

## [2.2.0] - 2026-12-29

- An iPhone or iPad on a cable shows its exact model, such as "iPhone XS Max", how full its battery is, and roughly how long until it is full. It has to be unlocked and trust this Mac. Checked with an iPhone XS Max.
- AirPods that are connected to this Mac, or whose case is on a cable to it, show their model, the battery of each bud and the case, and roughly how long until they are full. macOS reports the case only while its lid is open with a bud inside. Checked with AirPods Pro, except for charging.
- The terminal tool shows the same with `--ports`.
- Fixed: the panel under the menu bar item was hard to read, because macOS lets what is behind it shine through. It now has a solid background, light or dark.
- Measures with less work. The Processes page now reads your own processes directly and asks `ps` for those of the system every 10 seconds instead of every 2, which takes about a fifth of the processor time. Network, battery and clock speed readings are lighter too.
- Opens sooner: the sensors are ready after about 95 ms instead of 160 ms, because ports and processes are first read when you look at them.

## [2.1.3] - 2026-12-29

- Uses less memory: about 57 MB instead of 83 MB on a Retina display after visiting every page. macOS no longer keeps a picture of the window for the next restart, pages you have not opened for a minute are let go, and hidden pages go at once when macOS runs short of memory.
- The README now gives the memory use on a Retina display. The earlier figure, 45 to 65 MB, was measured on an external display and was too low.

## [2.1.2] - 2026-12-29

- Fixed: the temperature of the efficiency cores (CPU E) was always `n/a` on a MacBook Air M2. Found, fixed and checked on a real one by phungpx ([#1](https://github.com/greenearth2003/macvitals/pull/1)). M2 Pro, Max and Ultra use the same list of sensors and have not been checked.

## [2.1.1] - 2026-12-28

- Fixed: 2.1.0 showed the two USB-C ports on the left of a MacBook Air M4 in each other's place, so a device appeared on the wrong port. USB-C 1 is the one next to the screen again. Other MacBooks were affected if macOS numbers their ports the same way.

## [2.1.0] - 2026-12-28

- The Ports page draws the sides of your Mac with each port where it really is. Click a port to see it, hold ⌘ and click to see several at once. The drawing fits the Mac: MacBook Air, MacBook Pro and MacBook Neo each have their own, and other Macs get a plain panel.
- Each port says how fast it can go: Thunderbolt, USB 3 or USB 2.
- Switching pages is smooth now. Pages stay ready in the background, and everything on a page appears at once.
- CPU and GPU temperatures for the MacBook Neo (not checked on real hardware yet).
- USB ports on the left come before those on the right. (The change to the order of the two ports on the left was wrong, see 2.1.1.)
- Ports say "near screen" or "far from screen" instead of "rear" and "front".
- Clearer Vietnamese names for power in and power out.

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

[2.1.3]: https://github.com/greenearth2003/macvitals/releases/tag/v2.1.3
[2.1.2]: https://github.com/greenearth2003/macvitals/releases/tag/v2.1.2
[2.1.1]: https://github.com/greenearth2003/macvitals/releases/tag/v2.1.1
[2.1.0]: https://github.com/greenearth2003/macvitals/releases/tag/v2.1.0
[2.0.0]: https://github.com/greenearth2003/macvitals/releases/tag/v2.0.0
[1.1.0]: https://github.com/greenearth2003/macvitals/releases/tag/v1.1.0
[1.0.0]: https://github.com/greenearth2003/macvitals/releases/tag/v1.0.0
