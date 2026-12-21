import AppKit

extension NSColor {
    static let jade = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.28, green: 0.83, blue: 0.70, alpha: 1)
            : NSColor(srgbRed: 0, green: 0.49, blue: 0.40, alpha: 1)
    }
}

func numberFont(_ size: CGFloat, weight: NSFont.Weight = .semibold) -> NSFont {
    let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
    return NSFont(descriptor: descriptor, size: size) ?? base
}

// Keep the same image canvas and use template tinting throughout the transition.
enum MenuGlyph {
    static let recording = make(recording: true, fraction: 0)
    static let waiting = make(recording: false, fraction: 0)
    static let collapse = make(recording: false, fraction: 1)
    static let steps = 8
    private static let activeFrames = frames(recording: true)
    private static let idleFrames = frames(recording: false)

    private static func frames(recording: Bool) -> [NSImage] {
        (1..<steps).map { make(recording: recording, fraction: CGFloat($0) / CGFloat(steps)) }
    }

    static func image(recording: Bool, step: Int) -> NSImage {
        if step == 0 { return recording ? self.recording : waiting }
        if step == steps { return collapse }
        return (recording ? activeFrames : idleFrames)[step - 1]
    }

    private static func make(recording: Bool, fraction t: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * t }
            let path = NSBezierPath()
            path.lineCapStyle = .round
            path.lineWidth = mix(3.6, 3.05)
            let base: CGFloat = recording ? 4.25 : 5.25
            let center: CGFloat = recording ? 9 : 10 - 7.5 * 0.29 / 2
            let pitch: CGFloat = 6
            let offset = recording ? pitch : pitch / 2
            func bar(_ x: CGFloat, _ height: CGFloat, _ endX: CGFloat, _ topX: CGFloat) {
                path.move(to: NSPoint(x: mix(x, endX), y: mix(base, 4.5)))
                path.line(to: NSPoint(x: mix(x + height * 0.29, topX), y: mix(base + height, 13.5)))
            }
            bar(center - offset, recording ? 3.5 : 7.5, 5.6, 14.4)
            bar(center + offset, recording ? 6.5 : 7.5, 13.1, 6.9)
            NSColor.black.setStroke()
            path.stroke()
            if recording && t * 1.8 < 1 {
                path.removeAllPoints()
                path.move(to: NSPoint(x: mix(center, 10), y: mix(base, 9)))
                path.line(to: NSPoint(x: mix(center + 10.5 * 0.29, 10), y: mix(base + 10.5, 9)))
                NSColor.black.withAlphaComponent(1 - t * 1.8).setStroke()
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

final class ChargeMeter: NSView {
    var level: Int? { didSet { if level != oldValue { needsDisplay = true } } }
    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        let track = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        NSColor.labelColor.withAlphaComponent(0.10).setFill()
        track.fill()
        guard let level, level > 0 else { return }
        var fill = bounds
        fill.size.width *= CGFloat(level) / 100
        let tint: NSColor = level <= 10 ? .systemRed : (level <= 20 ? .systemOrange : .jade)
        tint.setFill()
        NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius).fill()
    }
}

final class ComparisonBar: NSView {
    var fraction: Double = 0
    var current = false
    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.075).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 3, yRadius: 3).fill()
        guard fraction > 0 else { return }
        (current ? NSColor.jade : NSColor.secondaryLabelColor.withAlphaComponent(0.52)).setFill()
        var fill = bounds
        fill.size.width *= min(1, fraction)
        NSBezierPath(roundedRect: fill, xRadius: 3, yRadius: 3).fill()
    }
}
