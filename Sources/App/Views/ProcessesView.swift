import SwiftUI

struct ProcessesView: View {
    @EnvironmentObject private var model: Model
    @EnvironmentObject private var feed: Feed
    @Environment(\.calm) private var still
    @AppStorage("sortByMemory") private var byMemory = false
    @State private var query = ""

    private var rows: [ProcessRow] {
        let match = query.isEmpty ? feed.now.processes : feed.now.processes.filter { $0.name.localizedCaseInsensitiveContains(query) || String($0.id) == query }
        // Rounded, with ties in a fixed order, so near-idle rows do not swap places on every sample.
        let key = { (p: ProcessRow) in byMemory ? (p.memory / 5e6).rounded() : p.cpu.rounded() }
        return Array(match.sorted { (key($0), $1.id) > (key($1), $0.id) }.prefix(30))
    }

    var body: some View {
        let rows = rows
        Card(title: tr("Busiest processes"), trailing: { Text(tr("100% is one core")).help(tr("A process using two cores fully shows 200%")) }) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.ink2)
                    TextField(tr("Filter by name"), text: $query).textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.ink2) }.buttonStyle(.plain).help(tr("Clear filter"))
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.track.opacity(0.7), in: .capsule)
                .frame(maxWidth: 280)
                Spacer()
                Picker(tr("Sort by"), selection: $byMemory) { Text("CPU").tag(false); Text(tr("Memory")).tag(true) }
                    .pickerStyle(.segmented).frame(width: 220)
            }
            if rows.isEmpty {
                ContentUnavailableView(feed.now.processes.isEmpty ? tr("Reading processes…") : tr("Nothing matches “%@”", query), systemImage: "magnifyingglass").frame(maxWidth: .infinity, minHeight: 300)
            } else {
                let peak = max(byMemory ? rows[0].memory : max(rows[0].cpu, 100), 1)
                LazyVStack(spacing: 2) {
                    ForEach(rows) { p in
                        Row(process: p, icon: model.icon(for: p.id), share: (byMemory ? p.memory : p.cpu) / peak, byMemory: byMemory)
                            .transition(.opacity)
                    }
                }
                .animation(still ? nil : .snappy(duration: 0.3), value: rows.map(\.id))
            }
        }
        .entrance(0)
    }

    private struct Row: View {
        let process: ProcessRow
        let icon: NSImage?
        let share: Double
        let byMemory: Bool
        @State private var hovering = false

        var body: some View {
            HStack(spacing: 10) {
                Group {
                    if let icon { Image(nsImage: icon).resizable() } else { Image(systemName: "gearshape").foregroundStyle(Color.ink2) }
                }
                .frame(width: 18, height: 18)
                Text(process.name).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.ink)
                Text(verbatim: "\(process.id)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.ink2).opacity(hovering ? 1 : 0)
                Spacer(minLength: 12)
                Meter(value: share).frame(width: 140)
                Live(fmt("%.1f%%", process.cpu)).fontWeight(byMemory ? .regular : .semibold).frame(width: 64, alignment: .trailing)
                Live(Format.bytes(process.memory)).fontWeight(byMemory ? .semibold : .regular).frame(width: 70, alignment: .trailing)
            }
            .font(.system(size: 13)).foregroundStyle(Color.ink)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Color.track.opacity(hovering ? 0.8 : 0), in: .rect(cornerRadius: 8))
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .accessibilityElement(children: .combine)
        }
    }
}
