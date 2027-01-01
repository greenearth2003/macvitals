import SwiftUI

struct ProcessesView: View {
    @EnvironmentObject private var model: Model
    @EnvironmentObject private var feed: Feed
    private enum Order: String { case cpu, gpu, memory }
    @AppStorage("processOrder") private var order = Order.cpu
    @State private var query = ""

    private var rows: [ProcessRow] {
        let match = query.isEmpty ? feed.now.processes : feed.now.processes.filter { $0.name.localizedCaseInsensitiveContains(query) || String($0.id) == query }
        // Rounded, with ties in a fixed order, so near-idle rows do not swap places on every sample.
        let key = { (p: ProcessRow) in
            switch order {
            case .cpu: p.cpu.rounded()
            case .gpu: ((p.gpu ?? -1) * 10).rounded()       // few processes use it, and most of them little
            case .memory: (p.memory / 5e6).rounded()
            }
        }
        return Array(match.sorted { (key($0), $1.id) > (key($1), $0.id) }.prefix(30))
    }

    var body: some View {
        VStack(spacing: 14) {
            HeavyApps()
            processes
        }
    }

    @ViewBuilder private var processes: some View {
        let rows = rows
        Card(title: tr("Busiest processes"), trailing: { Text(tr("CPU: 100% is one core · GPU: 100% is the whole GPU")).help(tr("A process using two cores fully shows 200%")) }) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.ink2)
                    TextField(tr("Filter by name"), text: $query).textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.ink2).hoverWords() }.buttonStyle(.plain).help(tr("Clear filter"))
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.track.opacity(0.7), in: .rect(cornerRadius: Radius.inner, style: .continuous))
                .frame(maxWidth: TextSize.fit(280))
                Spacer()
                Picker(tr("Sort by"), selection: $order) { Text("CPU").tag(Order.cpu); Text("GPU").tag(Order.gpu); Text(tr("Memory")).tag(Order.memory) }
                    .pickerStyle(.segmented).frame(width: 270)
            }
            if rows.isEmpty {
                ContentUnavailableView(feed.now.processes.isEmpty ? tr("Reading processes…") : tr("Nothing matches “%@”", query), systemImage: "magnifyingglass").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: Row.gap) {
                        Spacer()
                        Text("CPU").frame(width: Row.percent, alignment: .trailing)
                        Text("GPU").frame(width: Row.percent, alignment: .trailing)
                        Text(tr("Memory")).frame(width: Row.bytes, alignment: .trailing)
                    }
                    .font(.text(11)).foregroundStyle(Color.ink2).padding(.horizontal, 8).padding(.bottom, 5).accessibilityHidden(true)
                    Rectangle().fill(Color.hairline).frame(height: 1)
                    // Only the rows scroll. They reach the edges of the card, where the scroll bar belongs, and keep
                    // their width if macOS always shows it, so that they stay in line with the names of the columns.
                    GeometryReader { space in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(rows) { p in
                                    Row(process: p, icon: model.icon(for: p.id), share: value(p) / max(value(rows[0]), order == .memory ? 1 : 100), order: order)
                                }
                            }
                            .frame(width: max(space.size.width - 16, 0)).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4).padding(.bottom, 10)
                        }
                        .contentMargins(.bottom, 14, for: .scrollIndicators)
                        .id(order)      // begins at the top again
                    }
                    .padding(.trailing, -16).padding(.bottom, -16)
                }
            }
        }
    }

    private func value(_ p: ProcessRow) -> Double {
        switch order {
        case .cpu: p.cpu
        case .gpu: p.gpu ?? 0
        case .memory: p.memory
        }
    }

    private struct Row: View {
        static let gap = 10.0
        static var percent: Double { TextSize.fit(64) }
        static var bytes: Double { TextSize.fit(70) }
        let process: ProcessRow
        let icon: NSImage?
        let share: Double
        let order: Order
        @State private var hovering = false

        var body: some View {
            HStack(spacing: Self.gap) {
                Group {
                    if let icon { Image(nsImage: icon).resizable() } else { Image(systemName: "gearshape").foregroundStyle(Color.ink2) }
                }
                .frame(width: TextSize.fit(18), height: TextSize.fit(18))
                Text(process.name).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.ink)
                Text(verbatim: "\(process.id)").font(.text(11)).monospacedDigit().foregroundStyle(Color.ink2).opacity(hovering ? 1 : 0)
                Spacer(minLength: 12)
                Meter(value: share).frame(width: 140)
                number(fmt("%.1f%%", process.cpu), "CPU", .cpu, width: Self.percent)
                number(process.gpu.map { fmt("%.1f%%", $0) } ?? "–", "GPU", .gpu, width: Self.percent).foregroundStyle(process.gpu == nil ? Color.ink2 : .ink)
                number(Format.bytes(process.memory), tr("Memory"), .memory, width: Self.bytes)
            }
            .font(.text(13)).foregroundStyle(Color.ink)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Color.track.opacity(hovering ? 0.8 : 0), in: .rect(cornerRadius: Radius.inner, style: .continuous))
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .accessibilityElement(children: .combine)
        }

        private func number(_ text: String, _ name: String, _ column: Order, width: Double) -> some View {
            Live(text).fontWeight(order == column ? .semibold : .regular).frame(width: width, alignment: .trailing).accessibilityLabel("\(name) \(text)")
        }
    }
}
