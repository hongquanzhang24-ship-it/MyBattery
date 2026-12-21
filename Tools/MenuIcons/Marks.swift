import AppKit

enum Mark: String, CaseIterable {
    case trace = "双峰", italic = "斜柱", samples = "点阵", spans = "时间段"
    case monogram = "字母 B", ruler = "时间刻度", split = "分区图", tile = "波形窗"
    case histogram = "柱状图", curve = "趋势线", sample = "采样波形"

    func glyph(recording: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            func capsule(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
                let r = min(w, h) / 2
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r).fill()
            }
            func stroke(_ path: NSBezierPath, _ weight: CGFloat) {
                path.lineWidth = weight
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.stroke()
            }
            func ink(_ alpha: CGFloat = 1) { NSColor.black.withAlphaComponent(alpha).set() }
            func cutout(_ body: () -> Void, remove: () -> Void) {
                let context = NSGraphicsContext.current!.cgContext
                context.saveGState()
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                body()
                context.setBlendMode(.destinationOut)
                remove()
                context.endTransparencyLayer()
                context.restoreGState()
            }
            func pause(_ x: CGFloat, _ y: CGFloat, _ height: CGFloat) {
                capsule(x - 3.5, y-height/2, 2.5, height)
                capsule(x + 1, y-height/2, 2.5, height)
            }
            ink()
            switch self {
            case .histogram:
                capsule(2, 2.5, 16, 1.5)
                if recording {
                    for (i,h) in [5.5,10,7.5].enumerated() {
                        capsule(3.5 + CGFloat(i)*5, 5.5, 3, h)
                    }
                } else {
                    capsule(6, 5.5, 3, 8.5)
                    capsule(11, 5.5, 3, 8.5)
                }
            case .curve:
                let p = NSBezierPath()
                if recording {
                    p.move(to: .init(x: 1.75, y: 4.75))
                    p.curve(to: .init(x: 10.25, y: 9),
                            controlPoint1: .init(x: 6.5, y: 5.25), controlPoint2: .init(x: 5, y: 14))
                    p.curve(to: .init(x: 18.25, y: 13.75),
                            controlPoint1: .init(x: 14.5, y: 5), controlPoint2: .init(x: 15.25, y: 13.25))
                } else {
                    p.move(to: .init(x: 1.75, y: 9))
                    p.line(to: .init(x: 5, y: 9))
                    p.move(to: .init(x: 15, y: 9))
                    p.line(to: .init(x: 18.25, y: 9))
                    capsule(7.25, 5, 2, 8)
                    capsule(10.75, 5, 2, 8)
                }
                stroke(p, 2.25)
            case .sample:
                let heights: [CGFloat] = recording ? [4, 10, 14, 7, 4] : [2, 2, 2, 2, 2]
                for (i,h) in heights.enumerated() {
                    capsule(1 + CGFloat(i)*4, 9 - h/2, 2, h)
                }
            case .trace:
                let path = NSBezierPath()
                func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { .init(x: x, y: recording ? y : 6 + (y-3) * 0.40) }
                path.move(to: point(1.5, 3.5))
                path.line(to: point(6.7, 14))
                path.curve(to: point(8.4, 13.8), controlPoint1: point(7.25, 15.15), controlPoint2: point(8.25, 15.15))
                path.line(to: point(9.6, 5))
                path.curve(to: point(11.15, 4.75), controlPoint1: point(9.75, 4.05), controlPoint2: point(10.6, 3.8))
                path.line(to: point(15, 11.5))
                path.curve(to: point(16.6, 11.25), controlPoint1: point(15.6, 12.6), controlPoint2: point(16.45, 12.4))
                path.line(to: point(18.35, 3.5))
                stroke(path, 2.45)
            case .italic:
                let icon = recording ? MenuGlyph.recording : MenuGlyph.waiting
                icon.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
            case .samples:
                for col in 0..<5 {
                    for row in 0..<4 {
                        let lit = recording ? row < [1, 3, 4, 2, 3][col] : (col == 1 || col == 3)
                        ink(lit ? 1 : 0.19)
                        capsule(0.75 + 4 * CGFloat(col), 1.75 + 4 * CGFloat(row), 2.5, 2.5)
                    }
                }
            case .spans:
                capsule(1, 12.5, 11, 3)
                capsule(14, 12.5, 5, 3)
                capsule(5, 7.5, 14, 3)
                capsule(1, 2.5, 7, 3)
                if recording {
                    capsule(10, 2.5, 9, 3)
                } else {
                    capsule(11, 2, 2.5, 4.5)
                    capsule(15.5, 2, 2.5, 4.5)
                }
            case .monogram:
                cutout {
                    let b = NSBezierPath()
                    b.move(to: .init(x: 4, y: 1.5))
                    b.line(to: .init(x: 12.5, y: 1.5))
                    b.curve(to: .init(x: 14.8, y: 9.4), controlPoint1: .init(x: 18.7, y: 1.5), controlPoint2: .init(x: 19, y: 7.6))
                    b.curve(to: .init(x: 12, y: 16.5), controlPoint1: .init(x: 18, y: 12), controlPoint2: .init(x: 16.25, y: 16.5))
                    b.line(to: .init(x: 4, y: 16.5))
                    b.curve(to: .init(x: 2.5, y: 15), controlPoint1: .init(x: 3, y: 16.5), controlPoint2: .init(x: 2.5, y: 16))
                    b.line(to: .init(x: 2.5, y: 3))
                    b.curve(to: .init(x: 4, y: 1.5), controlPoint1: .init(x: 2.5, y: 2), controlPoint2: .init(x: 3, y: 1.5))
                    b.fill()
                } remove: {
                    if recording {
                        capsule(5.5, 10.75, 5.5, 2.5)
                        capsule(5.5, 4.75, 8, 2.5)
                    } else {
                        pause(9, 9, 8)
                    }
                }
            case .ruler:
                for i in 0..<5 {
                    capsule(1 + CGFloat(i)*4, 2.5, 2, i.isMultiple(of: 2) ? 7 : 4)
                }
                if recording {
                    let marker = NSBezierPath()
                    marker.move(to: .init(x: 6.75, y: 15.5))
                    marker.line(to: .init(x: 13.25, y: 15.5))
                    marker.line(to: .init(x: 10, y: 11.75))
                    marker.close()
                    marker.fill()
                    stroke(marker, 1)
                } else {
                    pause(10, 14, 5)
                }
            case .split:
                func sector(_ x: CGFloat, _ y: CGFloat, _ start: CGFloat, _ end: CGFloat) {
                    let p = NSBezierPath()
                    let center = NSPoint(x:x,y:y)
                    p.move(to:center)
                    p.appendArc(withCenter:center, radius:7.25, startAngle:start, endAngle:end)
                    p.close()
                    p.fill()
                }
                if recording {
                    sector(9.25, 9, 90, 270)
                    sector(10.75, 9.75, 0, 90)
                    sector(10.75, 8.25, 270, 360)
                } else {
                    cutout { capsule(2, 1, 16, 16) } remove: { pause(10, 9, 8) }
                }
            case .tile:
                cutout {
                    NSBezierPath(roundedRect: .init(x: 1.5, y: 1, width: 17, height: 16),
                                 xRadius: 4.5, yRadius: 4.5).fill()
                } remove: {
                    let wave = NSBezierPath()
                    wave.move(to: .init(x: 0, y: recording ? 8 : 9))
                    if recording {
                        wave.line(to: .init(x: 5.25, y: 8))
                        wave.line(to: .init(x: 8.5, y: 13))
                        wave.line(to: .init(x: 11.5, y: 5))
                        wave.line(to: .init(x: 14.75, y: 10))
                    }
                    wave.line(to: .init(x: 20, y: recording ? 10 : 9))
                    stroke(wave, 2)
                }
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}
