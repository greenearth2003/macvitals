import SwiftUI

struct BatteryView: View {
    @EnvironmentObject private var model: Model
    @EnvironmentObject private var feed: Feed
    @State private var temp: Double?      // what-if temperature; nil means the measured average

    var body: some View {
        if let b = model.battery {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    health(b).entrance(0)
                    facts(b).frame(width: 330).entrance(1)
                }
                .frame(height: 246)
                if b.wear.reliable {
                    projection(b).frame(height: 318).entrance(2)
                    HStack(spacing: 14) { table(b).entrance(3); advice(b).entrance(4) }.frame(height: 178)
                } else {
                    Card("Estimate") {
                        ContentUnavailableView("Too early to tell", systemImage: "hourglass",
                                               description: Text("An estimate needs a battery older than six months with some wear on it. If the date above is wrong, correct it."))
                    }
                    .frame(height: 260).entrance(2)
                }
            }
        } else {
            ContentUnavailableView(feed.now.ready && feed.now.batteryPercent == nil ? "No battery in this Mac" : "Reading the battery…", systemImage: "battery.0percent")
                .frame(maxWidth: .infinity, minHeight: 420)
        }
    }

    // MARK: today

    private func health(_ b: Battery) -> some View {
        Card(title: "Capacity left", trailing: { Text(verbatim: "\(b.wear.nominal) of \(b.wear.design) mAh").monospacedDigit() }) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Ticker(Format.percent(b.health), size: 46)
                Text("of its capacity when new").font(.system(size: 13)).foregroundStyle(Color.ink2)
            }
            CapacityBar(health: b.health, cycles: b.fromCycles(.likely))
            HStack(spacing: 16) {
                key(.blue1, "Left", b.health)
                key(.aqua3, "Lost to charge cycles", b.fromCycles(.likely))
                key(.orange2, "Lost to age and heat", 1 - b.health - b.fromCycles(.likely))
            }
            .font(.system(size: 12))
            Spacer(minLength: 0)
            Text("macOS shows \(b.macOSHealth.map(Format.percent) ?? "no figure"); the raw gauge reads \(Format.percent(Double(b.wear.raw) / Double(b.wear.design))). The three rarely agree, so the estimate uses all of them.")
                .font(.system(size: 11)).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func key(_ c: Color, _ name: String, _ v: Double) -> some View {
        HStack(spacing: 6) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(name).foregroundStyle(Color.ink2)
            Text(String(format: "%.1f%%", v * 100)).fontWeight(.semibold).monospacedDigit().foregroundStyle(Color.ink)
        }
        .lineLimit(1)
    }

    private func facts(_ b: Battery) -> some View {
        Card("This battery") {
            VStack(spacing: 9) {
                fact("Charge cycles", "\(b.wear.cycles) of \(b.wear.rated_cycles)")
                fact("Temperature now", Format.temp1(feed.now.sensor(T_BATT)?.now))
                fact("Average temperature", Format.temp1(b.averageTemp))
                fact("Age", String(format: "%.1f years", b.wear.age))
                if let source = feed.now.source { fact("Running on", source == .battery ? "Battery" : source == .both ? "Charger + battery" : source == .charging ? "Charger, charging" : "Charger, battery idle").help(source.explanation) }
                HStack {
                    Text("In use since").foregroundStyle(Color.ink2)
                    Spacer()
                    SincePicker(date: b.since) { model.setSince($0) }
                }
                if b.wear.age_guessed {
                    Label("Guessed from when this Mac was set up. Correct it if you know better.", systemImage: "info.circle")
                        .font(.system(size: 11)).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .font(.system(size: 13))
        }
    }
    private func fact(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(Color.ink2)
            Spacer()
            Live(value).fontWeight(.semibold).foregroundStyle(Color.ink)
        }
    }

    // MARK: projection

    private func date(_ years: Double) -> Date { Date().addingTimeInterval(years * 365.25 * 86400) }
    private func when(_ years: Double) -> String {
        years <= 0 ? "already" : years >= 10 ? "after \(date(10).formatted(.dateTime.year()))" : date(years).formatted(.dateTime.month(.abbreviated).year())
    }

    private func eighty(_ years: Double) -> String {
        years <= 0 ? "Already at or below 80%." : years >= 10 ? "80% is more than 10 years away." : "80% is likely around \(when(years))."
    }

    private func projection(_ b: Battery) -> some View {
        let loss = { (s: Battery.Scenario) in (b.value(s) - b.project(s, years: 1, temp: temp)) * 100 }
        return Card(title: "Where it is heading", trailing: { Text("estimate, not a measurement") }) {
            VStack(alignment: .leading, spacing: 3) {
                Live(String(format: "About %.0f%% lost over the next year", loss(.likely)))
                    .font(.system(size: 22, weight: .semibold, design: .rounded)).foregroundStyle(Color.ink)
                Live(String(format: "Anywhere from %.0f to %.0f%%. ", loss(.best), loss(.worst)) + eighty(b.years(.likely, to: 0.8, temp: temp)))
                    .font(.system(size: 13)).foregroundStyle(Color.ink2)
            }
            chart(b)
            slider(b)
        }
    }

    private func chart(_ b: Battery) -> some View {
        Projection(battery: b, temp: temp) { tooltip(b, $0) }
            .accessibilityElement().accessibilityLabel("Projected battery capacity")
            .accessibilityValue((0...3).map { "\($0 == 0 ? "now" : "in \($0) years"): \(Format.percent(b.project(.likely, years: Double($0), temp: temp)))" }.joined(separator: ", "))
    }

    private func tooltip(_ b: Battery, _ y: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(date(y).formatted(.dateTime.month(.abbreviated).year())).foregroundStyle(Color.ink2)
            Text("Likely \(Format.percent(b.project(.likely, years: y, temp: temp)))").fontWeight(.semibold)
            Text("\(Format.percent(b.project(.worst, years: y, temp: temp))) to \(Format.percent(b.project(.best, years: y, temp: temp)))").foregroundStyle(Color.ink2)
        }
        .font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.ink)
        .padding(8).background(.regularMaterial, in: .rect(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.hairline))
    }

    @ViewBuilder private func slider(_ b: Battery) -> some View {
        if let average = b.averageTemp {
            HStack(spacing: 12) {
                Text("If the battery averaged").font(.system(size: 13)).foregroundStyle(Color.ink2)
                Slider(value: Binding(get: { temp ?? average }, set: { new in
                    let step = (new * 2).rounded() / 2     // half degrees, so a drag does not redraw the chart for nothing
                    if step != temp { temp = step }
                }), in: 20...45) { Text("Average battery temperature") }
                    .labelsHidden().frame(maxWidth: 320).tint(.blue1)
                Text(String(format: "%.0f °C", temp ?? average)).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(Color.ink).frame(width: 52, alignment: .leading)
                Button("Use measured average") { withAnimation(.value) { temp = nil } }
                    .controlSize(.small).opacity(temp == nil ? 0 : 1).disabled(temp == nil).animation(.easeOut(duration: 0.15), value: temp == nil)
                Spacer()
                if 1 - b.health - b.fromCycles(.likely) < 0.001 {
                    Text("Charge cycles explain all of the loss so far, so temperature changes nothing here.").font(.system(size: 11)).foregroundStyle(Color.ink2)
                }
            }
        }
    }

    // MARK: details

    private func table(_ b: Battery) -> some View {
        Card("Capacity by year") {
            Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 7) {
                GridRow {
                    Text("").gridColumnAlignment(.leading)
                    ForEach(["Best", "Likely", "Worst"], id: \.self) { Text($0).foregroundStyle(Color.ink2).frame(maxWidth: .infinity, alignment: .trailing) }
                }
                ForEach(1..<4) { y in
                    GridRow {
                        Text(date(Double(y)).formatted(.dateTime.month(.abbreviated).year())).foregroundStyle(Color.ink2)
                        ForEach(Battery.Scenario.allCases, id: \.self) { s in Live(Format.percent(b.project(s, years: Double(y), temp: temp))).fontWeight(s == .likely ? .semibold : .regular) }
                    }
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    Text(verbatim: "Reaches 80%").foregroundStyle(Color.ink2)
                    ForEach(Battery.Scenario.allCases, id: \.self) { s in Text(when(b.years(s, to: 0.8, temp: temp))).fontWeight(s == .likely ? .semibold : .regular) }
                }
            }
            .font(.system(size: 12)).foregroundStyle(Color.ink)
        }
    }

    private func advice(_ b: Battery) -> some View {
        let cycle = b.fromCycles(.likely) * 100, total = (1 - b.health) * 100
        return Card("What this means") {
            VStack(alignment: .leading, spacing: 10) {
                let t = b.averageTemp ?? 0, cooler = t - 5
                let cost = { (temp: Double?) in (b.health - b.project(.likely, years: 1, temp: temp)) * 100 }
                if t > 28, cost(nil) - cost(cooler) >= 0.1 {
                    line("thermometer.medium", String(format: "Heat is the lever. At %.0f °C instead of %.0f °C, the next year would cost about %.1f%% rather than %.1f%%.", cooler, t, cost(cooler), cost(nil)))
                }
                line("arrow.triangle.2.circlepath", String(format: "%d cycles explain about %.1f of the %.1f points lost.", b.wear.cycles, cycle, total) + (cycle < total / 2 ? " Age and heat did the rest." : ""))
                if let trend = b.trend {
                    line("chart.line.downtrend.xyaxis", String(format: "Measured over %.0f days: ", b.wear.log_days) + (trend > 0 ? String(format: "%.1f%% lost per year.", trend * 100) : "no measurable loss."))
                } else {
                    line("chart.line.downtrend.xyaxis", String(format: "A measured trend appears after 60 days of readings. So far: %.0f.", b.wear.log_days))
                }
            }
        }
    }
    private func line(_ icon: String, _ text: String) -> some View {
        Label { Text(text).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: icon).foregroundStyle(Color.ink2).frame(width: 18) }
            .font(.system(size: 12))
    }
}

/// Shows the date in words; a click opens a calendar, with menus to jump by month and year.
private struct SincePicker: View {
    let date: Date
    let save: (Date) -> Void
    @State private var open = false
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = .current      // month names
        return c
    }()
    private var range: ClosedRange<Date> {
        let first = DateComponents(calendar: calendar, year: 2020).date!      // the first Apple silicon Macs
        return first...max(Date(), first)
    }

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 6) {
                Text(date.formatted(.dateTime.day().month(.abbreviated).year())).fontWeight(.semibold).monospacedDigit().foregroundStyle(Color.ink)
                Image(systemName: "calendar").font(.system(size: 11)).foregroundStyle(Color.blue1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).help("Change the date").accessibilityLabel("In use since \(date.formatted(date: .long, time: .omitted)). Change")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(spacing: 12) {
                Text("When did you start using this battery?").font(.system(size: 13, weight: .semibold))
                HStack {
                    Picker("Month", selection: part(.month)) { ForEach(1...12, id: \.self) { Text(calendar.monthSymbols[$0 - 1]).tag($0) } }
                    Picker("Year", selection: part(.year)) { ForEach(2020...calendar.component(.year, from: range.upperBound), id: \.self) { Text(String($0)).tag($0) } }
                }
                .labelsHidden()
                DatePicker("Day", selection: Binding(get: { date }, set: save), in: range, displayedComponents: .date).labelsHidden().datePickerStyle(.graphical)
            }
            .padding(16)
        }
    }

    private func part(_ unit: Calendar.Component) -> Binding<Int> {
        Binding(get: { calendar.component(unit, from: date) }) { value in
            var c = calendar.dateComponents([.year, .month, .day], from: date)
            if unit == .month { c.month = value } else { c.year = value }
            let days = calendar.range(of: .day, in: .month, for: calendar.date(from: DateComponents(year: c.year, month: c.month)) ?? date)?.count ?? 28
            c.day = min(c.day ?? 1, days)
            if let new = calendar.date(from: c) { save(min(max(new, range.lowerBound), range.upperBound)) }
        }
    }
}

/// Capacity over the next years: the likely line inside the band from worst to best.
/// Drawn by hand: Swift Charts took most of a core while the temperature slider moved.
private struct Projection<Tip: View>: View {
    let battery: Battery, temp: Double?
    @ViewBuilder let tip: (Double) -> Tip
    @State private var hover: Double?      // years from now
    private let years = 4.0, floor = 0.5, inset = EdgeInsets(top: 7, leading: 38, bottom: 20, trailing: 0)

    var body: some View {
        GeometryReader { geo in
            let plot = CGRect(x: inset.leading, y: inset.top, width: geo.size.width - inset.leading, height: geo.size.height - inset.top - inset.bottom)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in draw(in: context, plot) }
                if let hover { crosshair(hover, plot) }
            }
            .contentShape(.rect)
            .onContinuousHover { phase in
                guard case .active(let p) = phase, plot.contains(p) else { hover = nil; return }
                hover = (p.x - plot.minX) / plot.width * years
            }
        }
    }

    private func point(_ year: Double, _ health: Double, _ plot: CGRect) -> CGPoint {
        CGPoint(x: plot.minX + year / years * plot.width, y: plot.maxY - (max(health, floor) - floor) / (1 - floor) * plot.height)
    }
    private func line(_ scenario: Battery.Scenario, _ plot: CGRect) -> [CGPoint] {
        stride(from: 0, through: years, by: 0.125).map { point($0, battery.project(scenario, years: $0, temp: temp), plot) }
    }

    private func draw(in context: GraphicsContext, _ plot: CGRect) {
        func rule(_ a: CGPoint, _ b: CGPoint, _ color: Color, dash: [CGFloat] = []) {
            context.stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .color(color), style: StrokeStyle(lineWidth: 1, dash: dash))
        }
        func label(_ text: String, _ at: CGPoint, _ anchor: UnitPoint) {
            context.draw(Text(verbatim: text).font(.system(size: 10)).foregroundStyle(Color.ink2), at: at, anchor: anchor)
        }
        for percent in stride(from: 50, through: 100, by: 10) {
            let y = point(0, Double(percent) / 100, plot).y
            rule(CGPoint(x: plot.minX, y: y), CGPoint(x: plot.maxX, y: y), .hairline)
            label("\(percent)%", CGPoint(x: plot.minX - 6, y: y), .trailing)
        }
        let calendar = Calendar(identifier: .gregorian), thisYear = calendar.component(.year, from: Date())
        for year in thisYear + 1...thisYear + Int(years) {
            guard let start = DateComponents(calendar: calendar, year: year).date else { continue }
            let x = point(start.timeIntervalSinceNow / (365.25 * 86400), 1, plot).x
            rule(CGPoint(x: x, y: plot.minY), CGPoint(x: x, y: plot.maxY), .hairline)
            if x < plot.maxX - 30 { label(String(year), CGPoint(x: x + 3, y: plot.maxY + 5), .topLeading) }
        }
        let target = point(0, 0.8, plot).y
        context.fill(Path { $0.addLines(line(.best, plot) + line(.worst, plot).reversed()); $0.closeSubpath() }, with: .color(.blue1.opacity(0.16)))
        rule(CGPoint(x: plot.minX, y: target), CGPoint(x: plot.maxX, y: target), .ink2, dash: [4, 4])
        label("80%: Apple's design target at \(battery.wear.rated_cycles) cycles", CGPoint(x: plot.minX + 6, y: target + 4), .topLeading)
        context.stroke(Path { $0.addLines(line(.likely, plot)) }, with: .color(.blue1), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
    }

    @ViewBuilder private func crosshair(_ year: Double, _ plot: CGRect) -> some View {
        let p = point(year, battery.project(.likely, years: year, temp: temp), plot), left = year > years / 2
        Rectangle().fill(Color.ink2.opacity(0.5)).frame(width: 1, height: plot.height).offset(x: p.x, y: plot.minY)
        Circle().fill(Color.blue1).frame(width: 9, height: 9).offset(x: p.x - 4, y: p.y - 4.5)
        tip(year).fixedSize().frame(width: 160, alignment: left ? .trailing : .leading).offset(x: left ? p.x - 170 : p.x + 10, y: plot.minY + 8)
    }
}

/// The battery as it left the factory: what is left, and what each cause took.
private struct CapacityBar: View {
    @Environment(\.calm) private var still
    let health: Double, cycles: Double
    @State private var grown = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width - 11
            HStack(spacing: 2) {
                HStack(spacing: 2) {
                    Rectangle().fill(Color.blue1).frame(width: max(0, w * (grown ? health : 0)))
                    Rectangle().fill(Color.aqua3).frame(width: max(2, w * cycles))
                    Rectangle().fill(Color.orange2)
                }
                .clipShape(.rect(cornerRadius: 9, style: .continuous))
                UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3).fill(Color.ink2.opacity(0.45)).frame(width: 5, height: 14)   // the terminal
            }
        }
        .frame(height: 34)
        .onAppear { withAnimation(still ? nil : .spring(duration: 1, bounce: 0.1).delay(0.15)) { grown = true } }
        .animation(.value, value: health)
        .accessibilityHidden(true)
    }
}
