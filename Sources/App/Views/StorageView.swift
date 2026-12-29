import SwiftUI

/// The drive inside the Mac: how full it is, how busy, and how worn.
struct StorageView: View {
    @EnvironmentObject private var feed: Feed
    private var s: Snapshot { feed.now }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                space
                drive.frame(width: 330)
            }
            .frame(height: 316)
            speed.frame(height: 444)
        }
    }

    // MARK: space

    private var space: some View {
        let used = s.storage.map { [(tr("Your data and apps"), Color.blue1, $0.files), ("macOS", .aqua3, $0.system), (tr("Swap for memory"), .aqua3.opacity(0.45), $0.swap)] } ?? []
        return Card(title: tr("Space"), trailing: {
            Button { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!) } label: { Text(tr("Manage in System Settings…")).hoverWords() }
                .buttonStyle(.plain).foregroundStyle(Color.blue1).help(tr("macOS shows there what takes up space and how to make room"))
        }) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Ticker(s.ready ? Format.bytes(s.diskFree, unit: 1000) : "–", size: 40)
                Text(tr("free of %@", Format.bytes(s.diskTotal, unit: 1000))).font(.system(size: 13)).foregroundStyle(Color.ink2)
                Spacer(minLength: 0)
                if s.ready, s.diskLevel != .normal {
                    HStack(spacing: 4) {
                        LevelIcon(level: s.diskLevel)
                        Text(s.diskLevel == .hot ? tr("Almost full") : tr("Filling up"))
                    }
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink)
                }
            }
            BlockLayers(blocks: bar(used.map { ($0.2 / s.diskTotal, $0.1) })).clipShape(.rect(cornerRadius: 6)).frame(height: 22)
                .accessibilityElement().accessibilityLabel(tr("Space")).accessibilityValue(tr("%@ in use", Format.percent(s.diskFraction)))
            VStack(spacing: 0) {
                ForEach(used, id: \.0) { row($0.0, $0.1, $0.2) }
                if let clearable = s.storage?.clearable, clearable > 0 {
                    row(tr("macOS can clear by itself"), nil, clearable)
                        .help(tr("Copies and caches that macOS removes when room is needed. They count as in use until then."))
                }
            }
        }
    }
    private func bar(_ parts: [(share: Double, color: Color)]) -> [Block] {
        var x = 0.0
        return parts.map { part in
            defer { x += part.share }
            return Block(frame: CGRect(x: x, y: 0, width: max(0, part.share - 0.003), height: 1), color: part.color)
        } + [Block(frame: CGRect(x: x, y: 0, width: max(0, 1 - x), height: 1), color: .track)]
    }
    private func row(_ name: String, _ color: Color?, _ bytes: Double) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color ?? .clear).frame(width: 8, height: 8)
            Fact(name, Format.bytes(bytes, unit: 1000))
        }
        .font(.system(size: 13))
        .frame(maxHeight: .infinity)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    // MARK: wear

    private var drive: some View {
        let life = s.storage?.life, spare = s.storage?.spare
        return Card(title: "SSD", trailing: {
            if let life {
                let fine = life > 0.1 && (spare ?? 1) > 0.1
                Label { Text(fine ? tr("Healthy") : tr("Worn out, back up your data")) } icon: {
                    Image(systemName: fine ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(fine ? Color.good : .critical)
                }
                .font(.system(size: 12, weight: .medium))
            }
        }) {
            VStack(spacing: 0) {
                fact(tr("Life left"), life.map(Format.percent), tr("The SSD counts this itself, against the amount of writing it was built for."))
                fact(tr("Spare cells left"), spare.map(Format.percent), tr("They replace cells that wear out."))
                fact(tr("Written since new"), s.storage?.written.map { Format.bytes($0, unit: 1000) }, tr("Writing is what wears an SSD."))
                fact(tr("Read since new"), s.storage?.read.map { Format.bytes($0, unit: 1000) }, tr("Reading does not wear an SSD."))
                fact(tr("Temperature now"), s.sensor(T_SSD)?.now.map { Format.temp1($0) }, nil)
                fact(tr("Highest since launch"), s.sensor(T_SSD)?.max.map { Format.temp1($0) }, nil)
            }
            .font(.system(size: 13))
        }
    }
    private func fact(_ name: String, _ value: String?, _ note: String?) -> some View {
        Fact(name, value ?? "–").frame(maxHeight: .infinity).contentShape(.rect)
            .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
            .help(note ?? "")
    }

    // MARK: speed

    private var speed: some View {
        Card(tr("Reading and writing")) {
            Legend(items: [(tr("Read"), .blue1, Format.rate(s.diskRead)), (tr("Write"), .aqua3, Format.rate(s.diskWrite))])
            LiveChart(label: tr("Reading and writing"), traces: [Trace(id: tr("Read"), color: .blue1, values: feed.history.diskRead), Trace(id: tr("Write"), color: .aqua3, values: feed.history.diskWrite)],
                      tick: s.tick, floor: 65536, format: Format.rate)
        }
    }
}
