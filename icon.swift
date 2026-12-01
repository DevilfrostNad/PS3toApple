import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = base * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: n * 4, bitsPerPixel: 32)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(n) / 128)
        transform.concat()
        let field = NSBezierPath(roundedRect: NSRect(x: 7, y: 7, width: 114, height: 114), xRadius: 26, yRadius: 26)
        NSGradient(starting: NSColor(srgbRed: 0.25, green: 0.33, blue: 0.76, alpha: 1),
                   ending: NSColor(srgbRed: 0.055, green: 0.08, blue: 0.23, alpha: 1))!.draw(in: field, angle: -55)
        let chip = NSBezierPath(roundedRect: NSRect(x: 34, y: 34, width: 60, height: 60), xRadius: 12, yRadius: 12)
        NSColor(white: 1, alpha: 0.92).setStroke()
        chip.lineWidth = 3
        chip.stroke()
        let pins = NSBezierPath()
        pins.lineWidth = 3
        pins.lineCapStyle = .round
        for v in [46, 58, 70, 82] {
            for (p, q) in [(NSPoint(x: v, y: 28), NSPoint(x: v, y: 34)),
                           (NSPoint(x: v, y: 94), NSPoint(x: v, y: 100)),
                           (NSPoint(x: 28, y: v), NSPoint(x: 34, y: v)),
                           (NSPoint(x: 94, y: v), NSPoint(x: 100, y: v))] {
                pins.move(to: p); pins.line(to: q)
            }
        }
        pins.stroke()
        for (i, length) in [36, 27, 18].enumerated() {
            NSColor(srgbRed: 0.60, green: 0.92 - CGFloat(i)*0.07, blue: 1, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 46, y: 72-i*11, width: length, height: 5), xRadius: 2.5, yRadius: 2.5).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try image.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
