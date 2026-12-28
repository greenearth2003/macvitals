// Draws AppIcon.icns. Run with: make icon
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: Double(px) / 1024, y: Double(px) / 1024)
    func color(_ hex: Int, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: a) }

    // A white tile. Its shadow and hairline keep the edge visible on white backgrounds.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * Double(px) / 1024), blur: 24 * Double(px) / 1024, color: color(0x000000, 0.28))   // in pixels, not scaled for us
    c.addPath(tile); c.setFillColor(color(0xffffff)); c.fillPath()
    c.restoreGState()
    c.addPath(tile); c.setStrokeColor(color(0x000000, 0.08)); c.setLineWidth(4); c.strokePath()

    // A pulse that ends in a warm dot: vital signs and temperature.
    c.addLines(between: [(248, 512), (374, 512), (442, 686), (548, 338), (616, 512), (716, 512)].map { CGPoint(x: $0.0, y: $0.1) })
    c.setStrokeColor(color(0x247ce0)); c.setLineWidth(62); c.setLineCap(.round); c.setLineJoin(.round); c.strokePath()
    c.setFillColor(color(0xf47230)); c.fillEllipse(in: CGRect(x: 662, y: 452, width: 120, height: 120))
    return rep.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    try! draw(size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try! draw(size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
