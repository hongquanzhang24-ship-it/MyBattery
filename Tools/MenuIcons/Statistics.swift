import AppKit

// Two fixed silhouettes per design. No battery level or animation is needed.
enum StatisticsIcon: String, CaseIterable {
    case bars = "分段统计", line = "趋势折线", screen = "亮屏统计", timer = "累计时长"

    func glyph(recording: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> NSBezierPath {
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h),
                             xRadius: radius, yRadius: radius)
            }
            func stroke(_ path: NSBezierPath, _ weight: CGFloat = 1.5) {
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.lineWidth = weight
                path.stroke()
            }
            func endpoint(_ x: CGFloat, _ y: CGFloat) {
                let r: CGFloat = recording ? 2.75 : 2.125
                let dot = NSBezierPath(ovalIn: NSRect(x: x-r, y: y-r, width: 2*r, height: 2*r))
                if recording { dot.fill() } else { stroke(dot, 1.25) }
            }
            NSColor.black.set()
            switch self {
            case .bars:
                for (i, h) in [7.0, 13, 9.5, 5.5].enumerated() {
                    rect(1.5 + CGFloat(i) * 4.5, 2, 3, h, 1.25).fill()
                }
                endpoint(17, 13.25)
            case .line:
                let trend = NSBezierPath()
                trend.move(to: NSPoint(x: 1.5, y: 4))
                trend.line(to: NSPoint(x: 7, y: 10.5))
                trend.line(to: NSPoint(x: 11, y: 7))
                trend.line(to: NSPoint(x: 15, y: 11.5))
                stroke(trend, 2)
                endpoint(16.75, 13.5)
            case .screen, .timer:
                let frame: NSBezierPath
                if self == .screen {
                    frame = rect(1.25, 4.75, 17.5, 11.5, 2.25)
                    rect(9, 1.25, 2, 3.5, 0.5).fill()
                    rect(5.5, 0.75, 9, 1.5, 0.75).fill()
                } else {
                    frame = NSBezierPath(ovalIn: NSRect(x: 3.5, y: 1.25, width: 13, height: 13))
                    rect(7.5, 15.75, 5, 1.75, 0.875).fill()
                }
                let ctx = NSGraphicsContext.current!.cgContext
                ctx.saveGState()
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                stroke(frame)
                if recording {
                    frame.fill()
                    ctx.setBlendMode(.destinationOut)
                }
                let y: CGFloat = self == .screen ? 7.5 : 5.25
                let step: CGFloat = self == .screen ? 3.5 : 3
                for (i, h) in [3.0, 6, 4.5].enumerated() {
                    rect(9 + CGFloat(i-1) * step, y, 2, h, 0.8).fill()
                }
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
