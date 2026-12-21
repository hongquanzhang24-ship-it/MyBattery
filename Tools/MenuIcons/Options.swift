import AppKit

// Preview-only alternatives. Each is drawn in the menu bar's native coordinate space.
enum MenuIconOption: String, CaseIterable {
    case flash = "闪电圆环", ticks = "斜线电量", time = "续航时钟"
    case display = "亮屏统计", trend = "耗电曲线", leaf = "闪电叶片"

    func glyph(level: Int = 72) -> NSImage {
        let percent = max(0, min(level, 100))
        let width: CGFloat = [.flash, .time, .leaf].contains(self) ? 18 : 22
        let icon = NSImage(size: NSSize(width: width, height: 18), flipped: false) { _ in
            func round(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
            }
            func stroke(_ path: NSBezierPath, _ weight: CGFloat = 1.5) {
                path.lineWidth = weight
                path.lineJoinStyle = .round
                path.lineCapStyle = .round
                path.stroke()
            }
            func line(_ points: [(CGFloat, CGFloat)], _ weight: CGFloat) {
                let p = NSBezierPath()
                for (i, xy) in points.enumerated() {
                    let point = NSPoint(x: xy.0, y: xy.1)
                    if i == 0 { p.move(to: point) } else { p.line(to: point) }
                }
                stroke(p, weight)
            }
            func lightning() -> NSBezierPath {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: 10.45, y: 13.4))
                for (x, y) in [(5.9, 8.5), (8.65, 8.5), (7.5, 4.55), (12.1, 9.55), (9.25, 9.55)] {
                    path.line(to: NSPoint(x: x, y: y))
                }
                path.close()
                path.lineJoinStyle = .round
                path.lineWidth = 0.65
                return path
            }
            NSColor.black.set()
            switch self {
            case .trend:
                line([(2, 14.1), (8, 8.25), (12, 11.4), (19, 4.25)], 2)
                NSBezierPath(ovalIn: NSRect(x: 16.75, y: 2, width: 4.5, height: 4.5)).fill()
            case .time, .flash:
                let center = NSPoint(x: 9, y: 9)
                let track = NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: 14, height: 14))
                NSColor.black.withAlphaComponent(0.24).setStroke()
                stroke(track, 2)
                NSColor.black.setStroke()
                if percent > 0 {
                    let arc = NSBezierPath()
                    arc.appendArc(withCenter: center, radius: 7, startAngle: 90,
                                  endAngle: 90 - CGFloat(percent) * 3.6, clockwise: true)
                    stroke(arc, 2)
                }
                if self == .time {
                    line([(9, 12.8), (9, 9), (11.8, 7.25)], 1.65)
                } else {
                    let bolt = lightning()
                    bolt.fill()
                    bolt.stroke()
                }
            case .ticks:
                for i in 0..<4 {
                    let x = 2.6 + CGFloat(i) * 4.65
                    NSColor.black.withAlphaComponent(i * 25 < percent ? 1 : 0.23).setStroke()
                    line([(x, 4.2), (x + 2.9, 13.8)], 2.95)
                }
            case .display:
                stroke(round(1.75, 4.75, 18.5, 11.5, 2.3))
                round(9.75, 1.5, 2.5, 3, 0.5).fill()
                round(6.5, 0.75, 9, 1.5, 0.75).fill()
                for i in 0..<3 {
                    round(5.75 + CGFloat(i) * 4, 7, 2.5, 3 + CGFloat(i) * 1.9, 0.65).fill()
                }
            case .leaf:
                let leaf = NSBezierPath()
                leaf.move(to: NSPoint(x: 16.3, y: 17))
                leaf.curve(to: NSPoint(x: 3.3, y: 3.15), controlPoint1: NSPoint(x: 10.3, y: 15.2),
                           controlPoint2: NSPoint(x: -1, y: 14.6))
                leaf.curve(to: NSPoint(x: 16.3, y: 17), controlPoint1: NSPoint(x: 10.3, y: -1.3),
                           controlPoint2: NSPoint(x: 17.2, y: 5.1))
                leaf.close()
                leaf.fill()
                line([(1.5, 1.2), (5, 4.6)], 1.6)
                let ctx = NSGraphicsContext.current!.cgContext
                ctx.saveGState()
                ctx.setBlendMode(.destinationOut)
                let bolt = lightning()
                bolt.fill()
                bolt.stroke()
                ctx.restoreGState()
            }
            return true
        }
        icon.isTemplate = true
        return icon
    }
}
