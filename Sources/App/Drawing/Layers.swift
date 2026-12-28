import SwiftUI

// Live graphics drawn with Core Animation layers. SwiftUI animations run in this process on every
// frame, up to 120 times a second; a layer animation is handed to the system once and costs the app
// nothing while it plays. On the overview that is the difference between 12% of a core and under 2%.

/// Layer-backed view with a top-left origin that tells its drawing code when to start over.
class LayerView: NSView {
    var redraw: (() -> Void)?
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
    }
    required init?(coder: NSCoder) { nil }
    override func layout() {
        super.layout()
        redraw?()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        redraw?()
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        redraw?()
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // hover and drags belong to SwiftUI

    /// Runs `body` with colors resolved for this view, and layer changes animated over `duration`.
    func update(_ duration: Double, _ body: () -> Void) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(duration == 0)
            CATransaction.setAnimationDuration(duration)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.25, 0.9, 0.3, 1))
            body()
            CATransaction.commit()
        }
    }
    func fit<L: CALayer>(_ layers: inout [L], to count: Int, in parent: CALayer? = nil, make: () -> L) {
        while layers.count > count { layers.removeLast().removeFromSuperlayer() }
        while layers.count < count {
            let new = make()
            (parent ?? layer)?.addSublayer(new)
            layers.append(new)
        }
        for l in layers { l.contentsScale = window?.backingScaleFactor ?? 2 }
    }
}

// MARK: - switching pages

/// Covers what is below and fades away when that changes, so that everything new appears at once.
struct Veil: NSViewRepresentable {
    @Environment(\.calm) private var still
    let shown: AnyHashable

    final class Cover: LayerView { var shown: AnyHashable? }
    func makeNSView(context: Context) -> Cover {
        let view = Cover()
        view.layer?.opacity = 0
        return view
    }
    func updateNSView(_ view: Cover, context: Context) {
        guard view.shown != shown else { return }
        if view.shown != nil, !still {
            view.update(0) { view.layer?.backgroundColor = NSColor(Color.page).cgColor }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = 0.2
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            view.layer?.add(fade, forKey: "fade")
        }
        view.shown = shown
    }
}

/// The highlight behind the selected tab. Slides to its new place.
struct Pill: NSViewRepresentable {
    @Environment(\.calm) private var still
    let frame: CGRect

    final class Highlight: LayerView {
        let pill = CALayer()
        var shown = CGRect.zero
    }
    func makeNSView(context: Context) -> Highlight {
        let view = Highlight()
        view.layer?.masksToBounds = false
        view.pill.shadowOpacity = 0.12
        view.pill.shadowRadius = 3
        view.pill.shadowOffset = CGSize(width: 0, height: 1)
        view.layer?.addSublayer(view.pill)
        return view
    }
    func updateNSView(_ view: Highlight, context: Context) {
        view.redraw = { [weak view] in if let view { draw(view, 0) } }
        draw(view, still || view.shown.isEmpty || view.shown == frame ? 0 : 0.3)
        view.shown = frame
    }
    private func draw(_ view: Highlight, _ duration: Double) {
        view.update(duration) {
            view.pill.frame = frame
            view.pill.cornerRadius = frame.height / 2
            view.pill.backgroundColor = NSColor(Color.card).cgColor
        }
    }
}

// MARK: - lines

struct LineLayers: NSViewRepresentable {
    @Environment(\.calm) private var still
    let traces: [Trace]
    let scale: Double
    let tick: Int

    final class Lines: LayerView {
        let track = CALayer()          // everything that slides
        var strokes: [CAShapeLayer] = []
        let fill = CAGradientLayer(), fillMask = CAShapeLayer()
        var tick = 0
    }

    func makeNSView(context: Context) -> Lines {
        let view = Lines()
        view.layer?.addSublayer(view.track)
        view.track.addSublayer(view.fill)
        view.fill.mask = view.fillMask
        return view
    }

    func updateNSView(_ view: Lines, context: Context) {
        view.redraw = { [weak view] in if let view { draw(view) } }
        draw(view)
        if tick != view.tick, view.tick != 0, !still, view.window != nil {
            let slide = CABasicAnimation(keyPath: "transform.translation.x")
            slide.fromValue = view.bounds.width / Double(History.capacity - 1)
            slide.toValue = 0
            slide.duration = 0.6
            slide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            view.track.add(slide, forKey: "slide")
        }
        view.tick = tick
    }

    private func draw(_ view: Lines) {
        let size = view.bounds.size
        guard size.width > 0, scale > 0 else { return }
        let step = size.width / Double(History.capacity - 1)
        view.update(0) {
            view.track.frame = view.bounds
            view.fit(&view.strokes, to: traces.count, in: view.track) {
                let l = CAShapeLayer()
                l.fillColor = nil
                l.lineWidth = 2
                l.lineCap = .round
                l.lineJoin = .round
                return l
            }
            view.fill.isHidden = traces.count != 1
            for (t, stroke) in zip(traces, view.strokes) {
                let path = CGMutablePath(), area = CGMutablePath()
                var run: [CGPoint] = []
                func finish() {      // one stretch without gaps
                    if run.count > 1 {
                        path.addLines(between: run)
                        area.addLines(between: [CGPoint(x: run[0].x, y: size.height)] + run + [CGPoint(x: run[run.count - 1].x, y: size.height)])
                        area.closeSubpath()
                    }
                    run = []
                }
                for (i, v) in t.values.enumerated() {
                    guard v.isFinite else { finish(); continue }
                    run.append(CGPoint(x: size.width - Double(t.values.count - 1 - i) * step, y: size.height - 1 - min(max(v / scale, 0), 1) * (size.height - 2)))
                }
                finish()
                stroke.path = path
                stroke.strokeColor = NSColor(t.color).cgColor
                if traces.count == 1 {
                    view.fillMask.path = area
                    view.fill.frame = view.bounds
                    view.fill.colors = [NSColor(t.color).withAlphaComponent(0.28).cgColor, NSColor(t.color).withAlphaComponent(0.03).cgColor]
                }
            }
        }
    }
}

// MARK: - bars

/// Rounded rectangles that glide to their new size: core loads, meters, memory.
struct Block: Equatable {
    var frame: CGRect          // fractions of the view, from the top left
    var color: Color
    var radius: CGFloat = 0
    var minimum: CGFloat = 0   // points, along the side that varies
}

struct BlockLayers: NSViewRepresentable {
    @Environment(\.calm) private var still
    let blocks: [Block]
    var vertical = false       // bars that grow upward

    final class Blocks: LayerView { var items: [CALayer] = [], shown: [Block] = [] }

    func makeNSView(context: Context) -> Blocks { Blocks() }
    func updateNSView(_ view: Blocks, context: Context) {
        guard view.shown != blocks else { return }
        view.shown = blocks
        view.redraw = { [weak view] in if let view { draw(view, 0) } }
        draw(view, still || view.items.isEmpty ? 0 : 0.5)
    }
    private func draw(_ view: Blocks, _ duration: Double) {
        let size = view.bounds.size
        guard size.width > 0 else { return }
        view.update(0) { view.fit(&view.items, to: blocks.count) { CALayer() } }
        view.update(duration) {
            for (b, l) in zip(blocks, view.items) {
                var f = CGRect(x: b.frame.minX * size.width, y: b.frame.minY * size.height, width: b.frame.width * size.width, height: b.frame.height * size.height)
                if vertical, f.height < b.minimum { f.origin.y -= b.minimum - f.height; f.size.height = b.minimum }
                if !vertical { f.size.width = max(f.width, b.minimum) }
                l.frame = f
                l.cornerRadius = min(b.radius, f.height / 2, f.width / 2)
                l.backgroundColor = NSColor(b.color).cgColor
            }
        }
    }
}

struct Meter: View {
    let value: Double
    var color = Color.blue1
    var body: some View {
        BlockLayers(blocks: [Block(frame: CGRect(x: 0, y: 0, width: 1, height: 1), color: .track, radius: 3),
                             Block(frame: CGRect(x: 0, y: 0, width: min(max(value, 0), 1), height: 1), color: color, radius: 3, minimum: value > 0.004 ? 5 : 0)])
            .frame(height: 6)
    }
}

// MARK: - ring

struct RingLayers: NSViewRepresentable {
    @Environment(\.calm) private var still
    let value: Double
    let color: Color

    final class Ring: LayerView {
        let back = CAShapeLayer(), arc = CAShapeLayer()
        var drawn = false
        var shown: (Double, Color)?
    }
    func makeNSView(context: Context) -> Ring {
        let view = Ring()
        for l in [view.back, view.arc] {
            l.fillColor = nil
            l.lineWidth = 7
            l.lineCap = .round
            view.layer?.addSublayer(l)
        }
        view.arc.strokeEnd = 0
        return view
    }
    func updateNSView(_ view: Ring, context: Context) {
        if let shown = view.shown, shown == (value, color) { return }
        view.shown = (value, color)
        view.redraw = { [weak view] in if let view { shape(view) } }
        shape(view)
        view.update(still ? 0 : view.drawn ? 0.6 : 0.9) {
            view.arc.strokeEnd = min(max(value, 0), 1)
            view.arc.strokeColor = NSColor(color).cgColor
            view.arc.opacity = value > 0.004 ? 1 : 0
        }
        view.drawn = true
    }
    private func shape(_ view: Ring) {
        let side = min(view.bounds.width, view.bounds.height)
        guard side > 0 else { return }
        view.update(0) {
            let path = CGMutablePath()
            path.addArc(center: CGPoint(x: view.bounds.midX, y: view.bounds.midY), radius: side / 2 - 3.5, startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: false)
            for l in [view.back, view.arc] {
                l.frame = view.bounds
                l.path = path
                l.contentsScale = view.window?.backingScaleFactor ?? 2
            }
            view.back.strokeColor = NSColor(Color.track).cgColor
            view.arc.strokeColor = NSColor(color).cgColor
        }
    }
}

// MARK: - digits

/// A temperature: rolling digits with a smaller, quieter unit.
struct Degrees: View {
    let value: Double?
    let size: CGFloat
    var decimals = 1
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.14) {
            Ticker(value.map { fmt("%.*f", decimals, TemperatureUnit.current.from(celsius: $0)) } ?? "–", size: size)
            if value != nil { Text(verbatim: TemperatureUnit.current.symbol).font(.system(size: max(11, size * 0.52), weight: .medium, design: .rounded)).foregroundStyle(Color.ink2) }
        }
        .fixedSize()
        .accessibilityElement().accessibilityLabel(Format.temp1(value))
    }
}

/// Headline number whose digits roll up or down when they change.
struct Ticker: View {
    let text: String
    let size: CGFloat
    init(_ text: String, size: CGFloat) { (self.text, self.size) = (text, size) }
    var body: some View {
        DigitLayers(text: text, size: size)
            .alignmentGuide(.firstTextBaseline) { $0.height + NSFont.systemFont(ofSize: size, weight: .semibold).descender }
            .accessibilityElement().accessibilityLabel(text)
    }
}

private struct DigitLayers: NSViewRepresentable {
    @Environment(\.calm) private var still
    let text: String
    let size: CGFloat

    final class Digits: LayerView {
        var cells: [CALayer] = []      // from the right, so 9% becoming 10% only adds a digit
        var text = ""
    }

    /// Fonts and glyph widths are asked for on every sample but never change.
    @MainActor private enum Cache {
        static var fonts: [CGFloat: NSFont] = [:]
        static var widths: [String: CGFloat] = [:]
    }
    private var font: NSFont {
        if let known = Cache.fonts[size] { return known }
        let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        Cache.fonts[size] = font
        return font
    }
    private func width(_ s: String) -> CGFloat {
        let key = "\(s)\(size)"
        if let known = Cache.widths[key] { return known }
        let width = ceil((s as NSString).size(withAttributes: [.font: font]).width * 2) / 2
        Cache.widths[key] = width
        return width
    }
    private var height: CGFloat { ceil(font.ascender - font.descender) }

    func makeNSView(context: Context) -> Digits { Digits() }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Digits, context: Context) -> CGSize? {
        CGSize(width: text.reduce(0) { $0 + width(String($1)) }, height: height)
    }
    func updateNSView(_ view: Digits, context: Context) {
        let old = view.text
        guard old != text else { return }
        view.text = text
        view.redraw = { [weak view] in if let view { draw(view, was: view.text) } }
        draw(view, was: old)
    }

    private func draw(_ view: Digits, was old: String) {
        let font = font, new = Array(text.reversed()).map(String.init), before = Array(old.reversed()).map(String.init)
        let number = { (s: String) in Double(s.filter { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        let rising = number(text) >= number(old)
        view.update(0) {
            view.fit(&view.cells, to: new.count) {
                let cell = CALayer(), glyph = CATextLayer()
                cell.masksToBounds = true
                cell.addSublayer(glyph)
                return cell
            }
            var right = text.reduce(0) { $0 + width(String($1)) }
            for (i, (character, cell)) in zip(new, view.cells).enumerated() {
                guard let glyph = cell.sublayers?.first as? CATextLayer else { continue }
                let w = width(character)
                right -= w
                cell.frame = CGRect(x: right, y: 0, width: w, height: height)
                glyph.frame = cell.bounds
                glyph.contentsScale = cell.contentsScale
                glyph.string = NSAttributedString(string: character, attributes: [.font: font, .foregroundColor: NSColor(Color.ink).cgColor])
                if !still, !old.isEmpty, i >= before.count || before[i] != character {
                    let roll = CATransition()
                    roll.type = .push
                    roll.subtype = rising ? .fromTop : .fromBottom
                    roll.duration = 0.35
                    roll.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.9, 0.3, 1)
                    glyph.add(roll, forKey: "roll")
                }
            }
        }
    }
}
