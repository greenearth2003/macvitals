import SwiftUI

struct Trace: Identifiable {
    let id: String
    let color: Color
    let values: [Double]
}

/// Live history with a hover crosshair. All traces share one axis.
struct LiveChart: View {
    @EnvironmentObject private var feed: Feed
    let label: String
    let traces: [Trace]
    let tick: Int
    var top: Double?               // fixed axis top; nil scales to the data
    var floor: Double = 1          // smallest automatic axis top
    var times = true               // says below the chart how far back it goes
    let format: (Double) -> String
    @State private var hover: CGFloat?

    private var scale: Double {
        if let top { return top }
        let peak = max(traces.flatMap(\.values).filter(\.isFinite).max() ?? 0, floor)
        let unit = pow(2, Foundation.floor(log2(peak)))
        return [1, 1.25, 1.5, 2].map { $0 * unit }.first { $0 >= peak } ?? peak
    }

    var body: some View {
        VStack(spacing: 4) {
            plot
            if times {
                HStack {
                    Text(Format.ago(feed.history.span))
                    Spacer()
                    Text(tr("Now"))
                }
                .font(.system(size: 10)).monospacedDigit().foregroundStyle(Color.ink2).accessibilityHidden(true)
            }
        }
    }

    private var plot: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                ForEach(0..<3) { i in
                    Rectangle().fill(Color.hairline).frame(height: 1).offset(y: (size.height - 1) * Double(i) / 2)
                }
                LineLayers(traces: traces, scale: scale, tick: tick)
                Text(format(scale)).font(.system(size: 10)).monospacedDigit().foregroundStyle(Color.ink2)
                    .padding(.horizontal, 4).background(Color.card.opacity(0.8), in: .capsule).offset(y: 3)
                if let hover { crosshair(at: hover, in: size) }
            }
            .clipShape(.rect(cornerRadius: Radius.small))
            .contentShape(.rect)
            .onContinuousHover { phase in
                if case .active(let p) = phase { hover = p.x } else { withAnimation(.easeOut(duration: 0.15)) { hover = nil } }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(traces.map { "\($0.id) \(format($0.values.last ?? 0))" }.joined(separator: ", "))
    }

    @ViewBuilder private func crosshair(at x: CGFloat, in size: CGSize) -> some View {
        let step = size.width / Double(History.capacity - 1)
        let back = Int(((size.width - x) / step).rounded())
        let shown = traces.filter { back >= 0 && back < $0.values.count && $0.values[$0.values.count - 1 - back].isFinite }
        if !shown.isEmpty {
            let px = size.width - Double(back) * step
            Rectangle().fill(Color.ink2.opacity(0.5)).frame(width: 1).offset(x: px)
            ForEach(shown) { t in
                let v = t.values[t.values.count - 1 - back]
                Circle().fill(t.color).stroke(Color.card, lineWidth: 2).frame(width: 9, height: 9)
                    .offset(x: px - 4.5, y: size.height - 1 - min(max(v / scale, 0), 1) * (size.height - 2) - 4.5)
            }
            VStack(alignment: .leading, spacing: 3) {
                ForEach(shown) { t in
                    HStack(spacing: 5) {
                        Circle().fill(t.color).frame(width: 6, height: 6)
                        if traces.count > 1 { Text(t.id).foregroundStyle(Color.ink2) }
                        Text(format(t.values[t.values.count - 1 - back])).fontWeight(.semibold).monospacedDigit()
                    }
                }
            }
            .font(.system(size: 11)).foregroundStyle(Color.ink)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.regularMaterial, in: .rect(cornerRadius: Radius.inner))
            .overlay(RoundedRectangle(cornerRadius: Radius.inner).strokeBorder(Color.hairline))
            .fixedSize()
            .alignmentGuide(.leading) { d in px > size.width / 2 ? d.width - px + 10 : -px - 10 }
            .padding(.top, 4)
            .allowsHitTesting(false)
        }
    }
}

struct Legend: View {
    let items: [(name: String, color: Color, value: String)]
    var body: some View {
        HStack(spacing: 16) {
            ForEach(items, id: \.name) { item in
                HStack(spacing: 6) {
                    Circle().fill(item.color).frame(width: 8, height: 8)
                    Text(item.name).foregroundStyle(Color.ink2)
                    Live(item.value).fontWeight(.semibold).foregroundStyle(Color.ink)
                }
            }
        }
        .font(.system(size: 12))
        .lineLimit(1)
    }
}
