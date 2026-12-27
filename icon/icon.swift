import AppKit
// 1024 캔버스, macOS 규격: 824 둥근 사각형, 여백 100
let n = 1024, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
let c = NSGraphicsContext.current!.cgContext
func col(_ h: Int, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255)/255, green: CGFloat(h >> 8 & 255)/255, blue: CGFloat(h & 255)/255, alpha: a) }
func shadow(_ y: CGFloat, _ b: CGFloat, _ a: CGFloat) { let s = NSShadow(); s.shadowOffset = NSSize(width: 0, height: -y); s.shadowBlurRadius = b; s.shadowColor = NSColor.black.withAlphaComponent(a); s.set() }
let base = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
c.saveGState(); shadow(12, 24, 0.35); col(0x223E85).setFill(); base.fill(); c.restoreGState()
c.saveGState(); base.addClip()
NSGradient(starting: col(0x2A4A9C), ending: col(0x1B8A96))!.draw(in: NSRect(x: 100, y: 100, width: 824, height: 824), angle: -50)
func card(_ rot: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ front: Bool) {
    c.saveGState(); c.translateBy(x: 512 + dx, y: 560 + dy); c.rotate(by: rot * .pi / 180)
    let f = NSRect(x: -205, y: -190, width: 410, height: 400)
    c.saveGState(); shadow(10, 26, 0.35); (front ? NSColor.white : col(0xDCE6F2)).setFill(); NSBezierPath(roundedRect: f, xRadius: 40, yRadius: 40).fill(); c.restoreGState()
    let p = NSBezierPath(roundedRect: f.insetBy(dx: 28, dy: 28), xRadius: 20, yRadius: 20); p.addClip()
    if front {
        NSGradient(starting: col(0xFFD98A), ending: col(0xFF9E6B))!.draw(in: f, angle: -90)
        col(0xFFFFFF, 0.95).setFill(); NSBezierPath(ovalIn: NSRect(x: 50, y: 60, width: 84, height: 84)).fill()
        func hill(_ x: CGFloat, _ w: CGFloat, _ h: CGFloat, _ k: Int) { let b = NSBezierPath(); b.move(to: NSPoint(x: x - w, y: -200)); b.line(to: NSPoint(x: x, y: h)); b.line(to: NSPoint(x: x + w, y: -200)); b.close(); b.lineJoinStyle = .round; b.lineWidth = 30; col(k).setFill(); col(k).setStroke(); b.fill(); b.stroke() }
        hill(80, 220, 0, 0x2F7F8C); hill(-70, 250, 60, 0x24507F)
    } else { col(0xA9BDD6).setFill(); f.fill() }
    c.restoreGState()
}
card(13, -70, 20, false); card(-10, 66, 14, false); card(0, 0, 0, true)
// 보관함 앞판
c.saveGState(); shadow(-8, 30, 0.35)
let box = NSBezierPath(roundedRect: NSRect(x: 212, y: 210, width: 600, height: 270), xRadius: 56, yRadius: 56)
col(0xF4F7FB).setFill(); box.fill(); c.restoreGState()
NSGradient(starting: col(0xFFFFFF), ending: col(0xD9E3EF))!.draw(in: box, angle: -90)
col(0x2A4A9C).setFill(); NSBezierPath(roundedRect: NSRect(x: 412, y: 325, width: 200, height: 44), xRadius: 22, yRadius: 22).fill()
c.restoreGState()
try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
