<img alt="" width="96" src="docs/images/icon.png">

# MacVitals

Temperature, CPU, GPU, memory, network, storage, power and USB-C ports for Apple silicon Macs, plus an estimate of how fast the battery is wearing out. A native app and a terminal tool, both **without an administrator password**, so they also run on a Mac managed by your company.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/overview-dark.png">
  <img alt="Overview: a sentence that says how the Mac is doing, eight numbers, and the details of the chosen one" src="docs/images/overview-light.png">
</picture>

## Highlights

- **Says it in one sentence.** The overview opens with "Everything looks good", or names what needs attention. Color works the same way: blue is data, and yellow or red asks for attention.
- **Light on your Mac.** About 0.5% of one CPU core in the menu bar, about 1.5% with the full window open, roughly 45 to 75 MB of memory and an app of 1.5 MB.
- **Uses only what it shows.** Each view measures just the numbers on screen. Close the window or shrink it, and MacVitals does less work by itself. [How that works](#light-on-your-mac)
- **Sees what is plugged in.** A drawing of your own MacBook with every port in its real place. Click one to see which device it holds, how many watts go in or out, and how fast it reads and writes. An iPhone, iPad or AirPods also show their model, battery and roughly when they will be full.
- **Helps when the Mac is slow or hot.** It names the apps that weigh the most and says what would help. Run one light, on the efficiency cores, and it still gets full speed when it needs it; or reopen or quit it to get memory back. Always with a question first.
- **Knows how your battery ages.** Capacity left, what wore it out, and a forecast for the coming years with a best and a worst case.
- **Shows where the power comes from.** Battery, charger with the battery idle, or both at once.
- **Looks after your SSD.** How much room is left and what takes it up, how fast the drive reads and writes, and how much of its life is used.
- **Warns you about heat.** You set the limits for the CPU and the battery, and the alert names the busiest process.
- **Stays out of the way.** A menu bar item, and a floating window that shrinks to a small pill.
- **Updates itself when you say so.** One click in Settings looks for a new version and installs it if you agree.
- **No administrator password, no tracking.** Your readings stay on your Mac. MacVitals goes online only when you click "Check for Updates".
- **Shows you around.** A short interactive guide on the first launch, which you can skip.
- **English and Vietnamese, °C and °F, light and dark.**

## Light on your Mac

A monitor should not be what keeps your Mac busy. MacVitals changes how much it measures, and how often, with what you are looking at:

| On screen | What it measures | How often | CPU, share of one core |
|---|---|---|---|
| Menu bar only | CPU temperature and load | 5 seconds | **0.4–0.5%** |
| Floating window, compact | CPU temperature and load, memory, throttling | 2 seconds | **0.5%** |
| Floating window, full | the above, plus GPU, network, power and battery | 2 seconds | **0.7%** |
| Overview, Compute or Battery page | everything except ports, the state of the SSD and the list of processes | 2 seconds | **about 1.5%** |
| Storage page | the above, plus what fills the SSD; its wear once a minute | 2 seconds | **about 1.5%** |
| Ports page | as the overview, plus the ports | 2 seconds | **about 1.5%** |
| Processes page | everything except ports | 2 seconds; processes of the system every 10 | **about 2–4%**, more on a busy Mac |

Heat alerts add one reading, the battery temperature. With the menu bar set to show only the icon, MacVitals wakes every 10 seconds for those alerts and measures nothing else.

- **Hidden means idle.** A window that is closed, minimized or fully covered is neither measured for nor redrawn.
- **Gives memory back.** Pages you have not opened for a minute are let go, and at once when macOS runs short of memory. Memory is counted as in Activity Monitor; it peaks for a moment when a page is first drawn.
- **The costly part runs on demand.** Processes are listed only while a list of them is on screen, or once when an alert needs a name.
- **Smooth without the cost.** Core Animation moves the charts, rings and digits outside the app. Animations stop with Reduce Motion or Low Power Mode.
- **Kind to the battery.** Loose timers let macOS wake the processor once for several apps.

Measured on a MacBook Air M4, and the menu bar and the Overview, Compute and Storage pages also on a MacBook Air M5, with the default 2 second interval, including the helper that lists processes. You can also choose 1 or 5 seconds in Settings.

## Install

You need Apple silicon (any M-series chip, or a MacBook Neo) and macOS 14 or later. Nothing here asks for an administrator password. Pick one way.

### Quick: ready-made

Paste this into Terminal. It downloads the latest release, checks it, installs it and opens the app. Run it again to update.

```sh
curl -fsSL https://raw.githubusercontent.com/greenearth2003/macvitals/main/install.sh | sh
```

You can [read the script](install.sh) first. The release is not notarized by Apple. If you download the zip with a browser instead, macOS will block the app; use the command above or build it yourself.

### From source

This needs Apple's Command Line Tools (`xcode-select --install`), not Xcode.

```sh
git clone https://github.com/greenearth2003/macvitals.git
make -C macvitals install
open ~/Applications/MacVitals.app
```

### Let an AI agent do it

Paste this into your AI agent:

```
Install MacVitals on this Mac by following https://github.com/greenearth2003/macvitals/blob/main/INSTALL.md
```

### After installing

The app is in `~/Applications`, the terminal tool in `~/.local/bin`. If your shell cannot find `macvitals`, run this and open a new terminal:

```sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zprofile
```

To update, click "Check for Updates…" in Settings, or repeat the install. The button came with version 3.0.0; from an older version, repeat the install once. To remove it, quit MacVitals and run `rm -r ~/Applications/MacVitals.app ~/.local/bin/macvitals`.

## The app

- **Overview**: one sentence on how the Mac is doing, and the numbers for temperature, CPU, GPU, memory, battery, system power, network and storage. Click one for its details and the last few minutes.
- **Compute**: load over time and per core, clock speeds, temperature of each kind of core, and what the GPU is doing. macOS reports the GPU as a whole, not core by core. Efficient cores are green and fast ones blue; any core turns yellow above 50% load, orange above 80% and red above 95%.
- **Storage**: free space, what fills the drive and what macOS can clear by itself, reading and writing speed, and the wear that the SSD reports about itself: life left, spare cells and the data written since it was new.
- **Where the power comes from**: battery, charger alone with the battery idle, charger while charging, or charger and battery together when the Mac needs more than the charger gives.
- **Heat alerts**: a notification when the CPU stays above 90 °C or the battery above 45 °C for 10 seconds, naming the process that uses the most CPU. Set your own limits, or turn it off, in Settings. The menu bar icon becomes a flame for as long as it is too hot. macOS asks for permission once; if you miss the question, click the crossed-out bell at the top right of the window.
- **Battery**: capacity left, what it was lost to, and where it is heading.
- **Ports**: MagSafe, USB-C 1, USB-C 2 and so on, and HDMI if your Mac has it. The drawing at the top shows the sides of your Mac with each port in its place; there is one for the MacBook Air, the MacBook Pro and the MacBook Neo, and other Macs get a plain panel. Ports in use are chosen by themselves. Click a port to see only that one, hold ⌘ and click to see several. Each gets a card that names what is plugged in (drive, display, hub, phone, keyboard and so on) with its maker, link speed or resolution, and shows the power through the port and the data read and written. An iPhone or iPad that trusts this Mac shows its exact model, battery and time until full. AirPods show the battery of each bud and the case, over Bluetooth.
- **Processes**: the busiest ones, by CPU, GPU or memory, with a filter.
- **Apps that weigh the most**: at the top of the Processes page, three open apps with everything each of them runs. A blue button marks what would help: quitting one that has not been used for an hour and takes a lot, running one light that works in the background, or reopening one that has grown a lot since it was opened. This goes by measurements, not by a list of names. MacVitals does nothing by itself: you click, and it asks once more.
  - **Run light** keeps an app on the efficiency cores while you use other apps, so the Mac stays cooler and the battery lasts longer. The app stays open. It gets the performance cores back at once when you return to it, for as long as it plays, records or is in a call, and for up to a minute at a time when it has heavy work, with four minutes between two turns. Work in the background, such as syncing, can take longer. It ends when you turn it off, or quit the app or MacVitals.
  - **Reopen** and **Quit** ask the app to quit as ⌘Q does. They never force it and delete no files. They are dimmed while the app plays sound, uses the microphone, keeps the screen or the Mac awake, or has a terminal open, and the line under the app says which of these it is and what to do about it. Apps that protect or connect the Mac, such as a VPN, are left alone.
- **Pages** are also in the View menu, with ⌘1 to ⌘6.
- **Guide**: opens by itself the first time, and asks you to click things in the real window. Skip it with Esc; the Help menu brings it back.
- **Floating window**: the key numbers above your other apps, on every Space and over full-screen apps. Double-click to switch between the full and the compact size, drag it anywhere, press ⇧⌘F in MacVitals to show or hide it.
- **Light and dark**: follows macOS, or switch with the sun and moon button at the top right.
- **English and Vietnamese**, **°C and °F**: the VI/EN button at the top right changes the language, Settings has both.
- **Text size**: 100%, 120% or 150%, in Settings. It enlarges the small text in every window.
- **Updates**: Settings shows your version and has the "Check for Updates…" button; it is in the MacVitals menu too. The app replaces itself, and the terminal tool if it is in `~/.local/bin`, after checking the download. If anything is wrong with it, the version you have stays.
- **Menu bar**: temperature and CPU at a glance. It stays when you close the window. Settings can change what it shows and open MacVitals at login.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/compute-dark.png">
  <img alt="Compute page: load of the CPU over time and per core, load and clock speeds of the GPU, and details" src="docs/images/compute-light.png">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/storage-dark.png">
  <img alt="Storage page: free space and what fills the drive, the wear of the SSD, and reading and writing speed" src="docs/images/storage-light.png">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/ports-dark.png">
  <img alt="Ports page: the sides of a MacBook Air with its ports, and the power and data rates of the charger, display and hub" src="docs/images/ports-light.png">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/processes-dark.png">
  <img alt="Processes page: the three apps that weigh the most, each with buttons to run it light, reopen it or quit it, above the list of the busiest processes" src="docs/images/processes-light.png">
</picture>

<p>
  <img width="252" alt="Floating window" src="docs/images/floating-dark.png">
  <img width="252" alt="Compact floating window" src="docs/images/floating-compact-light.png">
</p>

## The terminal tool

It is in English and uses °C.

```sh
macvitals             # live view: q quit, c/m sort by CPU/memory, +/- interval, p pause
macvitals --once      # print once and exit
macvitals --battery   # battery report
macvitals --ports     # what is plugged in, power and data rate of each port
macvitals --sensors   # every raw temperature sensor
```

## How the battery estimate works

It is an estimate, not a measurement, and it shows a range for that reason.

1. **Capacity left** comes from the battery's own gauge. Its nominal value, its raw value and the figure macOS shows rarely agree. The nominal value is the likely case; the highest and the lowest of the three start the best and the worst case.
2. **Cycle wear** uses [Apple's figure](https://support.apple.com/en-us/102888): batteries are designed to keep up to 80% of their capacity at 1000 full cycles. If that rate exceeds everything your battery has lost so far, only the worst case uses it.
3. **Age and heat** get the rest of the loss so far. It is carried forward as time to the power 0.5, 0.75 or 1, the range seen in published ageing tests.
4. **Temperature** scales that part with an Arrhenius law at 55 kJ/mol. Published values for lithium-ion cells run from about 21 to 86 kJ/mol ([Werner et al. 2021](https://doi.org/10.3390/batteries7020028), Table 6), so treat the temperature slider as a direction rather than a promise.

The date the battery entered service matters a lot. MacVitals takes it from the hours that the battery itself has counted, or, if the Mac does not tell, from when the Mac was set up. If you know better, correct it on the Battery page or with `macvitals --battery --since 2024-09`. A reading is saved every 30 minutes while either tool runs, and after 60 days the measured trend is shown as well. The readings start over by themselves when the battery is replaced.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/battery-dark.png">
  <img alt="Battery page: capacity left, projection with a range, and what heat does to it" src="docs/images/battery-light.png">
</picture>

This picture shows the readings of a MacBook Air M4 whose battery was 1.6 years old.

## Good to know

- **Sensors are undocumented.** Temperatures come from the SMC with a table of keys per chip. Only the plain M4 and M5 (not Pro or Max), and the CPU temperatures of a MacBook Air M2, have been checked against a real machine. The table is based on the one in the [Stats](https://github.com/exelban/stats) project ([notice](THIRD_PARTY_NOTICES.md)). On chips with three kinds of cores, the clock speed of the middle kind is not shown. If yours look wrong, open an issue with the output of `macvitals --sensors`.
- **Ports are undocumented too.** The page was checked on a MacBook Air M4 with a MagSafe charger, a USB hub and a display. Data rates count USB traffic and followed a USB 2.0 test load on the right port; a fast drive, Thunderbolt devices and other Macs have not been tested. HDMI is recognised from how other Macs describe it, and shows the display but no power or data rate. The headphone jack and the SD card slot are drawn but not measured. The picture for a display travels separately and is not counted.
- **CPU power in watts is missing** because macOS gives it only to administrators. System power is shown instead.
- **Batteries of other devices.** An iPhone or iPad is asked over the cable, once a minute and only while the Ports page is open, through a private macOS framework that a macOS update may change. AirPods never report their battery over a cable, so that comes from what macOS knows over Bluetooth: each bud while it is connected to this Mac, and the case only while its lid is open with a bud inside. The time until full is an estimate from the charging current (iPhone, iPad) or from how fast the level rises (AirPods), and does not know when the device pauses, for example at 80%. Checked with an iPhone XS Max from 54% to 62% and with AirPods Pro that were not charging.
- **Updates.** A download has to match the checksums of its release, have an intact signature, and be the version it says it is. The checksums come from GitHub as well, and releases are not signed with a key of their own, so this trusts GitHub just as the install commands above do.
- **SSD wear** is what the drive counts about itself, read through a macOS library that Apple does not document. Checked on a MacBook Air M5.
- **Privacy.** MacVitals goes online only when you click "Check for Updates…" or "Update Now". It then asks GitHub for the latest version and downloads it, and sends nothing about you or your Mac beyond what every download does, such as your address on the internet. It never pairs with a device, and it does not store anything it reads from one. Battery readings stay in `~/Library/Application Support/macvitals`.

## Tiếng Việt

<img alt="Giao diện tiếng Việt" src="docs/images/overview-vi.png">

MacVitals theo dõi nhiệt độ (°C hoặc °F), CPU, GPU, RAM, mạng, bộ nhớ trong, điện năng, các cổng USB-C và ước tính tốc độ chai pin cho máy Mac dùng chip Apple. Không cần mật khẩu quản trị, nên chạy được cả trên máy do công ty quản lý.

### Điểm nổi bật

- **Nói gọn trong một câu.** Mở app là thấy ngay "Mọi thứ đều tốt", hoặc biết cái gì đang cần để ý. Màu xanh là số liệu, vàng và đỏ chỉ để cảnh báo.
- **Rất nhẹ máy.** Chỉ tốn khoảng 0,5% một nhân CPU khi nằm trên thanh menu, 1,5% khi mở cửa sổ chính, khoảng 45 đến 75 MB RAM, app chỉ nặng 1,5 MB.
- **Hiện gì đo nấy.** Mỗi chế độ chỉ đo những số đang hiển thị. Đóng hoặc thu nhỏ cửa sổ là app tự giảm việc, không chiếm tài nguyên vô ích.
- **Tự trả lại RAM.** Trang nào một phút không mở tới thì app trả lại bộ nhớ của trang đó, và trả ngay khi macOS báo thiếu RAM.
- **Biết đang cắm gì.** Hình vẽ đúng dòng MacBook của bạn, cổng nào nằm đúng chỗ cổng đó. Bấm vào cổng để xem đang cắm thiết bị gì, nguồn vào hay nguồn ra bao nhiêu watt, đọc và ghi nhanh cỡ nào. iPhone, iPad và AirPods còn hiện đúng tên máy, mức pin và ước tính bao lâu nữa thì đầy.
- **Giúp khi máy chậm hoặc nóng.** App chỉ ra ứng dụng nào đang nặng máy nhất và nên làm gì. Cho nó chạy nhẹ trên nhân tiết kiệm điện mà vẫn đủ tốc độ khi cần, hoặc mở lại, thoát để lấy lại RAM. Luôn hỏi bạn trước khi làm.
- **Biết pin chai ra sao.** Dung lượng còn lại, chai vì đâu, và dự báo cho các năm tới.
- **Biết máy đang lấy điện từ đâu.** Từ pin, thẳng từ bộ sạc để pin nghỉ, hay từ cả hai.
- **Theo dõi bộ nhớ trong.** Còn trống bao nhiêu, thứ gì đang chiếm chỗ, đọc và ghi nhanh cỡ nào, SSD đã mòn đến đâu.
- **Cảnh báo khi nóng.** Bạn tự đặt ngưỡng cho CPU và pin, thông báo kèm tên ứng dụng đang chạy nặng nhất.
- **Gọn gàng.** Nằm trên thanh menu, hoặc trong cửa sổ nổi thu nhỏ được.
- **Có hướng dẫn lần đầu mở app.** Bấm thử ngay trên cửa sổ thật, bỏ qua lúc nào cũng được, xem lại trong menu Trợ giúp.
- **Tự cập nhật khi bạn đồng ý.** Bấm "Kiểm tra bản cập nhật…" trong Cài đặt; có bản mới thì app hỏi rồi mới cài.
- **Không cần mật khẩu quản trị, không theo dõi bạn.** Số liệu chỉ nằm trên máy bạn. App chỉ kết nối mạng khi bạn bấm kiểm tra bản cập nhật.

| Đang hiển thị | App đo những gì | Bao lâu một lần | CPU (một nhân) |
|---|---|---|---|
| Chỉ thanh menu | Nhiệt độ và mức dùng CPU | 5 giây | **0,4–0,5%** |
| Cửa sổ nổi thu gọn | Thêm RAM và tình trạng giảm tốc | 2 giây | **0,5%** |
| Cửa sổ nổi đầy đủ | Thêm GPU, mạng, điện năng và pin | 2 giây | **0,7%** |
| Trang Tổng quan, Hiệu năng hoặc Pin | Tất cả, trừ các cổng, tình trạng SSD và danh sách ứng dụng | 2 giây | **khoảng 1,5%** |
| Trang Bộ nhớ trong | Như trên, thêm thứ đang chiếm chỗ; độ mòn SSD mỗi phút một lần | 2 giây | **khoảng 1,5%** |
| Trang Cổng kết nối | Như trang Tổng quan, thêm các cổng | 2 giây | **khoảng 1,5%** |
| Trang Ứng dụng | Tất cả, trừ các cổng | 2 giây; tiến trình hệ thống 10 giây | **khoảng 2–4%**, máy càng bận càng cao |

### Cài đặt và sử dụng

**Đổi sang tiếng Việt:** bấm nút **VI** ở góc trên bên phải cửa sổ. Trong Cài đặt có thể chọn ngôn ngữ, đơn vị °C hoặc °F và ngưỡng cảnh báo nhiệt.

**Cài nhanh:** mở Terminal, dán một dòng lệnh ở mục [Quick: ready-made](#quick-ready-made). Lệnh sẽ tải bản mới nhất, kiểm tra, cài đặt rồi mở ứng dụng. Không nên tải file zip bằng trình duyệt, vì macOS sẽ chặn ứng dụng chưa được Apple công chứng.

**Cập nhật:** bấm **Kiểm tra bản cập nhật…** trong Cài đặt. Nút này có từ bản 3.0.0; đang dùng bản cũ hơn thì chạy lại lệnh cài nhanh một lần.

**Nhờ AI Agent cài:** dán câu lệnh ở mục [Let an AI agent do it](#let-an-ai-agent-do-it) vào AI Agent bạn đang dùng.

Ứng dụng nằm trong `~/Applications`, công cụ dòng lệnh là `~/.local/bin/macvitals`. Nếu máy báo không tìm thấy lệnh `macvitals`, chạy lệnh `echo` ở mục [After installing](#after-installing) rồi mở cửa sổ Terminal mới.

**Máy nặng hoặc nóng:** mở trang **Ứng dụng**. Ở đầu trang là ba ứng dụng đang nặng máy nhất, nút màu xanh là việc nên làm. MacVitals luôn hỏi lại trước khi làm, không ép ứng dụng thoát và không xoá file nào.

- **Chạy nhẹ**: khi bạn dùng ứng dụng khác, ứng dụng này chạy trên nhân tiết kiệm điện để máy mát hơn. Nó vẫn mở, và vẫn được dùng nhân hiệu năng cao khi cần: ngay khi bạn quay lại, suốt lúc đang phát hoặc gọi, và tối đa 1 phút mỗi lượt khi có việc nặng (các lượt cách nhau 4 phút).
- **Mở lại** và **Thoát**: dùng được khi ứng dụng không phát âm thanh, không dùng micro, không giữ màn hình hoặc máy thức và không mở terminal. Nếu nút bị mờ, ô của ứng dụng ghi rõ lý do và việc cần làm.

Ứng dụng báo khi CPU trên 90 °C hoặc pin trên 45 °C; có thể đổi hai ngưỡng này trong Cài đặt.

Con số về pin là ước tính theo số chu kỳ sạc, tuổi pin và nhiệt độ, không phải phép đo. Hãy sửa lại ngày bắt đầu dùng pin ở trang Pin để kết quả sát hơn.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) explains the code and how to build and test it. Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE). Third-party notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
