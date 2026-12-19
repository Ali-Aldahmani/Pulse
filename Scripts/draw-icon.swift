import AppKit

// Run Scripts/make-icon.sh (make icon) rather than this file directly.
// Draws the Pulse app icon on Apple's macOS grid: an 824 pt rounded square
// centered on a 1024 canvas, with the standard drop shadow.
let out = CommandLine.arguments[1]
let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func c(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

// Tile
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
c(0x1A1E24).setFill()
tilePath.fill()
ctx.restoreGState()

ctx.saveGState()
tilePath.addClip()
NSGradient(colors: [c(0x2B3039), c(0x171A20), c(0x0B0D10)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
    .draw(in: tile, angle: -90)
// soft green glow behind the chip
NSGradient(colors: [c(0x2FE3A6, 0.22), c(0x2FE3A6, 0)])!
    .draw(fromCenter: NSPoint(x: 512, y: 500), radius: 0, toCenter: NSPoint(x: 512, y: 500), radius: 380, options: [])
ctx.restoreGState()

// hairline edge highlight
ctx.saveGState()
tilePath.addClip()
let edge = NSBezierPath(roundedRect: tile.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
edge.lineWidth = 4
NSGradient(colors: [c(0xFFFFFF, 0.22), c(0xFFFFFF, 0.02)])!.draw(in: edge.copy() as! NSBezierPath, angle: -90)
c(0xFFFFFF, 0.10).setStroke(); edge.stroke()
ctx.restoreGState()

// Chip
let chipColor = c(0xE8EBF0)
ctx.translateBy(x: 512, y: 512); ctx.scaleBy(x: 0.88, y: 0.88); ctx.translateBy(x: -512, y: -512)
let chip = NSRect(x: 512 - 190, y: 512 - 190, width: 380, height: 380)
let chipPath = NSBezierPath(roundedRect: chip, xRadius: 78, yRadius: 78)
c(0x0E1014, 0.55).setFill(); chipPath.fill()
chipPath.lineWidth = 30
chipColor.setStroke(); chipPath.stroke()

let pins = NSBezierPath()
pins.lineWidth = 30
pins.lineCapStyle = .round
for off in [-110.0, 0, 110] {
    let o = CGFloat(off)
    pins.move(to: NSPoint(x: 512 + o, y: chip.maxY + 15)); pins.line(to: NSPoint(x: 512 + o, y: chip.maxY + 78))
    pins.move(to: NSPoint(x: 512 + o, y: chip.minY - 15)); pins.line(to: NSPoint(x: 512 + o, y: chip.minY - 78))
    pins.move(to: NSPoint(x: chip.minX - 15, y: 512 + o)); pins.line(to: NSPoint(x: chip.minX - 78, y: 512 + o))
    pins.move(to: NSPoint(x: chip.maxX + 15, y: 512 + o)); pins.line(to: NSPoint(x: chip.maxX + 78, y: 512 + o))
}
chipColor.setStroke(); pins.stroke()

// Pulse line
let pulse = NSBezierPath()
pulse.lineWidth = 34
pulse.lineCapStyle = .round
pulse.lineJoinStyle = .round
pulse.move(to: NSPoint(x: 372, y: 506))
pulse.line(to: NSPoint(x: 446, y: 506))
pulse.line(to: NSPoint(x: 490, y: 598))
pulse.line(to: NSPoint(x: 548, y: 414))
pulse.line(to: NSPoint(x: 588, y: 506))
pulse.line(to: NSPoint(x: 652, y: 506))
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 30, color: c(0x2FE3A6, 0.85).cgColor)
c(0x3BEAB2).setStroke(); pulse.stroke()
ctx.restoreGState()
c(0x45F0BA).setStroke(); pulse.stroke()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
