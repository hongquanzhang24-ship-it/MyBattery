// Build-time vector artwork. Nothing is decoded or redrawn by the running app.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let size = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(size)/512, y: CGFloat(size)/512)
        let tile = NSBezierPath(roundedRect: NSRect(x: 50, y: 50, width: 412, height: 412),
                                xRadius: 94, yRadius: 94)
        let top = NSColor(srgbRed: 0.10, green: 0.78, blue: 0.67, alpha: 1)
        let bottom = NSColor(srgbRed: 0.01, green: 0.40, blue: 0.36, alpha: 1)
        // Flat scanlines avoid dithering noise in the high-resolution PNGs.
        NSGraphicsContext.saveGraphicsState()
        tile.addClip()
        context.cgContext.setShouldAntialias(false)
        let scaleFactor = CGFloat(size) / 512
        for pixel in 0..<size {
            let y = CGFloat(pixel) / scaleFactor
            let t = min(1, max(0, (y - 50) / 412))
            bottom.blended(withFraction: t, of: top)!.setFill()
            NSRect(x: 0, y: y, width: 512, height: 1 / scaleFactor).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.4).setStroke()
        tile.lineWidth = 2
        tile.stroke()
        NSColor.white.set()
        let outline = NSBezierPath(roundedRect: NSRect(x: 113, y: 158, width: 256, height: 196),
                                   xRadius: 44, yRadius: 44)
        outline.lineWidth = 24
        outline.stroke()
        NSBezierPath(roundedRect: NSRect(x: 393, y: 222, width: 22, height: 68), xRadius: 11, yRadius: 11).fill()
        for j in 0...2 {
            let rect = NSRect(x: 153 + 64 * j, y: 194, width: 46, height: 59 + 32 * j)
            NSBezierPath(roundedRect: rect, xRadius: 11, yRadius: 11).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
