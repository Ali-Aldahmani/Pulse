// Draws the app icon and writes an .icns: `swift Scripts/make-icon.swift Support/AppIcon.icns`
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Support/AppIcon.icns"
let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    // macOS icon grid: 824/1024 body with rounded corners.
    let inset = s * 100 / 1024
    let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let shape = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)
    NSGradient(colors: [NSColor(red: 0.08, green: 0.10, blue: 0.16, alpha: 1),
                        NSColor(red: 0.13, green: 0.17, blue: 0.27, alpha: 1)])!.draw(in: shape, angle: 90)

    // Heartbeat-style line across the middle.
    let line = NSBezierPath()
    let midY = body.midY
    let w = body.width, x0 = body.minX
    let pts: [(CGFloat, CGFloat)] = [(0.10, 0), (0.34, 0), (0.42, 0.16), (0.50, -0.26), (0.58, 0.30), (0.66, 0), (0.90, 0)]
    for (i, p) in pts.enumerated() {
        let pt = NSPoint(x: x0 + w * p.0, y: midY + w * p.1)
        i == 0 ? line.move(to: pt) : line.line(to: pt)
    }
    line.lineWidth = w * 0.055
    line.lineCapStyle = .round
    line.lineJoinStyle = .round
    NSColor(red: 0.25, green: 0.90, blue: 0.55, alpha: 1).setStroke()
    line.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out]
try p.run()
p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote \(out)" : "iconutil failed")
