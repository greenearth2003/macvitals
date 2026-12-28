<img alt="" width="96" src="docs/images/icon.png">

# MacVitals

Temperature, CPU, GPU, memory, network, disk and power for Apple silicon Macs, plus an estimate of how fast the battery is wearing out. A native app and a terminal tool, both **without an administrator password**, so they also run on a Mac managed by your company.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/overview-dark.png">
  <img alt="Overview: temperature of each part, load, power, memory, network and disk" src="docs/images/overview-light.png">
</picture>

## Install

You need Apple silicon (M1 or later) and macOS 14 or later. Nothing here asks for an administrator password. Pick one way.

### Quick: ready-made

Paste this into Terminal. It downloads the latest release, checks it, installs it and opens the app.

```sh
cd "$(mktemp -d)" &&
curl -fsSL --remote-name-all https://github.com/greenearth2003/macvitals/releases/latest/download/{MacVitals-arm64.zip,macvitals-cli-arm64.tar.gz,SHA256SUMS} &&
shasum -a 256 -c SHA256SUMS &&
mkdir -p ~/Applications ~/.local/bin &&
ditto -xk MacVitals-arm64.zip ~/Applications &&
tar -xzf macvitals-cli-arm64.tar.gz -C ~/.local/bin macvitals &&
open ~/Applications/MacVitals.app
```

The release is not notarized by Apple. If you download the zip with a browser instead, macOS will block the app; use the commands above or build it yourself.

### From source

This needs Apple's Command Line Tools (`xcode-select --install`), not Xcode.

```sh
git clone https://github.com/greenearth2003/macvitals.git
make -C macvitals install
open ~/Applications/MacVitals.app
```

### Let Claude do it

In [Claude Code](https://claude.com/claude-code), paste:

```
Install MacVitals on this Mac by following https://github.com/greenearth2003/macvitals/blob/main/INSTALL.md
```

### After installing

The app is in `~/Applications`, the terminal tool in `~/.local/bin`. If your shell cannot find `macvitals`, run this and open a new terminal:

```sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zprofile
```

To update, repeat the install. To remove it, quit MacVitals and run `rm -r ~/Applications/MacVitals.app ~/.local/bin/macvitals`.

## The app

- **Overview**: how hot each part is and how close to its limit, load per core, clock speeds, throttling, memory, network, disk and system power. Efficient cores are green and fast ones blue; any core turns yellow above 50% load, orange above 80% and red above 95%.
- **Where the power comes from**: battery, charger alone with the battery idle, charger while charging, or charger and battery together when the Mac needs more than the charger gives.
- **Heat alerts**: a notification when the CPU stays above 90 °C or the battery above 45 °C for 10 seconds, naming the process that uses the most CPU. Set your own limits, or turn it off, in Settings. The menu bar icon becomes a flame for as long as it is too hot. macOS asks for permission once; if you miss the question, click the crossed-out bell at the top right of the window.
- **Battery**: capacity left, what it was lost to, and where it is heading.
- **Processes**: the busiest ones, by CPU or memory, with a filter.
- **Floating window**: the key numbers above your other apps, on every Space and over full-screen apps. Double-click to switch between the full and the compact size, drag it anywhere, press ⇧⌘F in MacVitals to show or hide it.
- **Light and dark**: follows macOS, or switch with the sun and moon button at the top right.
- **English and Vietnamese**, **°C and °F**: the VI/EN button at the top right changes the language, Settings has both.
- **Menu bar**: temperature and CPU at a glance. It stays when you close the window. Settings can change what it shows and open MacVitals at login.

<p>
  <img width="252" alt="Floating window" src="docs/images/floating-dark.png">
  <img width="252" alt="Compact floating window" src="docs/images/floating-compact-light.png">
</p>

### What it costs to run

Measured on a MacBook Air M4 with a 120 Hz display and the default 2 second interval, as a share of one core, including the helper it starts to list processes:

| On screen | CPU |
|---|---|
| Menu bar only | 0.3% |
| Floating window, compact | 0.5% |
| Floating window, full | 0.7% |
| Overview or Battery | about 1.5% |
| Processes | 3–12%, depending on how busy the Mac is |

Charts, rings and digits are animated by Core Animation, outside the app. The smaller the view, the less is measured: the compact window reads only temperature, CPU, memory and throttling, and with nothing but the menu bar showing, MacVitals updates every 5 seconds. A window you cannot see is not updated, and processes are listed only while a list is showing. Animations stop with Reduce Motion or Low Power Mode.

## The terminal tool

It is in English and uses °C.

```sh
macvitals             # live view: q quit, c/m sort by CPU/memory, +/- interval, p pause
macvitals --once      # print once and exit
macvitals --battery   # battery report
macvitals --sensors   # every raw temperature sensor
```

## How the battery estimate works

It is an estimate, not a measurement, and it shows a range for that reason.

1. **Capacity left** comes from the battery's own gauge. Its nominal value, its raw value and the figure macOS shows rarely agree. The nominal value is the likely case; the highest and the lowest of the three start the best and the worst case.
2. **Cycle wear** uses [Apple's figure](https://support.apple.com/en-us/102888): batteries are designed to keep up to 80% of their capacity at 1000 full cycles. If that rate exceeds everything your battery has lost so far, only the worst case uses it.
3. **Age and heat** get the rest of the loss so far. It is carried forward as time to the power 0.5, 0.75 or 1, the range seen in published ageing tests.
4. **Temperature** scales that part with an Arrhenius law at 55 kJ/mol. Published values for lithium-ion cells run from about 21 to 86 kJ/mol ([Werner et al. 2021](https://doi.org/10.3390/batteries7020028), Table 6), so treat the temperature slider as a direction rather than a promise.

The date the battery entered service matters a lot. MacVitals guesses it from when your user account was created; correct it on the Battery page or with `macvitals --battery --since 2024-09`. A reading is saved every 30 minutes while either tool runs, and after 60 days the measured trend is shown as well. The readings start over by themselves when the battery is replaced.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/battery-dark.png">
  <img alt="Battery page: capacity left, projection with a range, and what heat does to it" src="docs/images/battery-light.png">
</picture>

## Good to know

- **Sensors are undocumented.** Temperatures come from the SMC with a table of keys per chip. Only the M4 has been checked against a real machine. The table is based on the one in the [Stats](https://github.com/exelban/stats) project ([notice](THIRD_PARTY_NOTICES.md)). On chips with three kinds of cores, the clock speed of the middle kind is not shown. If yours look wrong, open an issue with the output of `macvitals --sensors`.
- **CPU power in watts is missing** because macOS gives it only to administrators. System power is shown instead.
- **Privacy.** MacVitals makes no network connections. Battery readings stay in `~/Library/Application Support/macvitals`.

## Tiếng Việt

<img alt="Giao diện tiếng Việt" src="docs/images/overview-vi.png">

MacVitals theo dõi nhiệt độ (°C hoặc °F), CPU, GPU, RAM, mạng, ổ đĩa, điện năng và ước tính tốc độ chai pin cho máy Mac dùng chip Apple. Không cần mật khẩu quản trị, nên chạy được cả trên máy do công ty quản lý.

**Đổi sang tiếng Việt:** bấm nút **VI** ở góc trên bên phải cửa sổ. Trong Cài đặt có thể chọn ngôn ngữ, đơn vị °C hoặc °F và ngưỡng cảnh báo nhiệt.

**Cài nhanh:** mở Terminal, dán khối lệnh ở mục [Quick: ready-made](#quick-ready-made). Lệnh sẽ tải bản mới nhất, kiểm tra, cài đặt rồi mở ứng dụng. Không nên tải file zip bằng trình duyệt, vì macOS sẽ chặn ứng dụng chưa được Apple công chứng.

**Nhờ Claude cài:** mở Claude Code rồi dán câu lệnh ở mục [Let Claude do it](#let-claude-do-it).

Ứng dụng nằm trong `~/Applications`, công cụ dòng lệnh là `~/.local/bin/macvitals`. Nếu máy báo không tìm thấy lệnh `macvitals`, chạy lệnh `echo` ở mục [After installing](#after-installing) rồi mở cửa sổ Terminal mới.

Ứng dụng báo khi CPU trên 90 °C hoặc pin trên 45 °C; có thể đổi hai ngưỡng này trong Cài đặt.

Con số về pin là ước tính theo số chu kỳ sạc, tuổi pin và nhiệt độ, không phải phép đo. Hãy sửa lại ngày bắt đầu dùng pin ở trang Pin để kết quả sát hơn.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) explains the code and how to build and test it. Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE). Third-party notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
