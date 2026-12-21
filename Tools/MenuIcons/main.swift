import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let scale = 2
let width = 660, height = 412
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * scale, pixelsHigh: height * scale,
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
var graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = graphics
graphics.cgContext.scaleBy(x: 2, y: 2)

func grey(_ value: CGFloat) -> NSColor { NSColor(srgbRed: value, green: value, blue: value, alpha: 1) }
func box(_ rect: NSRect, _ color: NSColor, _ r: CGFloat = 0) {
    color.setFill()
    NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
}
func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ font: NSFont, _ color: NSColor) {
    let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let size = (text as NSString).size(withAttributes: style)
    (text as NSString).draw(at: NSPoint(x: x - size.width / 2, y: y - size.height / 2), withAttributes: style)
}
func draw(_ img: NSImage, _ x: CGFloat, _ y: CGFloat, _ tint: NSColor, _ zoom: CGFloat = 1) {
    let ctx = graphics.cgContext
    ctx.saveGState()
    let bounds = NSRect(x: x - img.size.width * zoom / 2, y: y - img.size.height * zoom / 2,
                        width: img.size.width * zoom, height: img.size.height * zoom)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    img.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)
    ctx.setBlendMode(.sourceIn)
    ctx.setFillColor(tint.cgColor)
    ctx.fill(bounds)
    ctx.endTransparencyLayer()
    ctx.restoreGState()
}
func symbol(_ name: String) -> NSImage {
    let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)!
    return base.withSymbolConfiguration(.init(pointSize: 13, weight: .medium))!
}
let wifi = symbol("wifi"), battery = symbol("battery.75percent")
box(NSRect(x: 0, y: 0, width: width, height: height), grey(0.996), 0)
for (idx, option) in MenuIconOption.allCases.enumerated() {
    let x = CGFloat(120 + idx % 3 * 210)
    let y = CGFloat(209 - idx / 3 * 195)
    let glyph = option.glyph()
    draw(glyph, x, y + 150, grey(0.10), 3)
    label(String(Array("ABCDEF")[idx]), x - 36, y + 105,
          .systemFont(ofSize: 13, weight: .semibold), NSColor(srgbRed: 0.0, green: 0.48, blue: 0.39, alpha: 1))
    label(option.rawValue, x + 11, y + 105, .systemFont(ofSize: 13, weight: .medium), grey(0.17))
    for dark in [false, true] {
        let barY = y + (dark ? 31 : 65)
        let ink = dark ? grey(0.99) : grey(0.07)
        box(NSRect(x: x - 86, y: barY - 15, width: 172, height: 30), dark ? grey(0.16) : grey(0.925), 7)
        draw(glyph, x - 62, barY, ink)
        draw(battery, x - 23, barY, ink)
        draw(wifi, x + 12, barY, ink)
        label("12:12", x + 53, barY + 0.5, .systemFont(ofSize: 13, weight: .medium), ink)
    }
}
NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("menu-icons.png"))

// Compare progress at the same five levels in each appearance.
let levelBoard = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * scale, pixelsHigh: height * scale,
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
graphics = NSGraphicsContext(bitmapImageRep: levelBoard)!
let choices: [(String, MenuIconOption)] = [("A", .flash), ("B", .ticks), ("C", .time)]
let levels = [9, 25, 50, 72, 100]
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = graphics
graphics.cgContext.scaleBy(x: 2, y: 2)
for dark in [false, true] {
    let origin: CGFloat = dark ? 0 : 206
    let fg = dark ? grey(0.98) : grey(0.1)
    let secondary = dark ? grey(0.76) : grey(0.37)
    box(NSRect(x: 0, y: origin, width: 660, height: 206), dark ? grey(0.16) : grey(0.976))
    for (row, pair) in choices.enumerated() {
        let y = origin + 142 - CGFloat(row) * 53
        label(pair.0, 33, y, .systemFont(ofSize: 14, weight: .semibold), secondary)
        label(pair.1.rawValue, 89, y, .systemFont(ofSize: 14, weight: .medium), fg)
        for (i, level) in levels.enumerated() {
            let x = CGFloat(188 + i * 104)
            if row == 0 {
                label("\(level)%", x, origin + 180, .monospacedDigitSystemFont(ofSize: 12, weight: .medium), secondary)
            }
            draw(pair.1.glyph(level: level), x, y, fg, 1.6)
        }
    }
}
NSGraphicsContext.restoreGraphicsState()
try levelBoard.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("menu-icon-levels.png"))

// Each row compares recording with waiting at large and menu-bar sizes.
let statsBoard = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * scale, pixelsHigh: height * scale,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
graphics = NSGraphicsContext(bitmapImageRep: statsBoard)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = graphics
graphics.cgContext.scaleBy(x: 2, y: 2)
let accent = NSColor(srgbRed: 0, green: 0.47, blue: 0.38, alpha: 1)
box(NSRect(x: 0, y: 0, width: width, height: height), grey(0.995))
for (index, name) in ["图标方案", "统计中", "等待记录"].enumerated() {
    label(name, [71, 260, 517][index], 385, .systemFont(ofSize: 14, weight: .semibold), index == 1 ? accent : grey(0.3))
}
for (i, choice) in StatisticsIcon.allCases.enumerated() {
    let y = CGFloat(321 - i * 88)
    box(NSRect(x: 20, y: y+44, width: 620, height: 0.5), grey(0.88))
    label(String(Array("ABCD")[i]), 33, y, .systemFont(ofSize: 14, weight: .bold), accent)
    label(choice.rawValue, 84, y, .systemFont(ofSize: 14, weight: .medium), grey(0.12))
    for recording in [true, false] {
        let x: CGFloat = recording ? 260 : 517
        let glyph = choice.glyph(recording: recording)
        draw(glyph, x-76, y, grey(0.1), 2.75)
        for dark in [false, true] {
            let barY = y + (dark ? -16 : 16)
            let ink = dark ? grey(0.99) : grey(0.07)
            box(NSRect(x: x-32, y: barY-14, width: 138, height: 28), dark ? grey(0.16) : grey(0.925), 7)
            draw(glyph, x-11, barY, ink)
            draw(wifi, x+25, barY, ink)
            label("12:12", x+76, barY+0.5, .systemFont(ofSize: 13, weight: .medium), ink)
        }
    }
}
NSGraphicsContext.restoreGraphicsState()
try statsBoard.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("statistics-icons.png"))

func drawMarks(_ choices: ArraySlice<Mark>, letters: String, filename: String) throws {
    let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1280, pixelsHigh: 792, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0)!
    graphics = NSGraphicsContext(bitmapImageRep: sheet)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics
    graphics.cgContext.scaleBy(x: 2, y: 2)
    box(NSRect(x: 0, y: 0, width: 640, height: 396), grey(0.945))
    for (index, choice) in choices.enumerated() {
        let x = CGFloat(166 + (index%2)*308)
        let y = CGFloat(292 - (index/2)*188)
        box(NSRect(x:x-148,y:y-88,width:296,height:176), grey(1), 14)
        label(String(Array(letters)[index]) + "   " + choice.rawValue, x, y+66, .systemFont(ofSize: 14, weight: .semibold), grey(0.12))
        for active in [true,false] {
            let center = x + (active ? -68 : 68)
            let glyph = choice.glyph(recording: active)
            draw(glyph, center, y+22, grey(0.09), 3)
            label(active ? "统计中" : "等待", center, y-16, .systemFont(ofSize: 12, weight: .medium), active ? accent : grey(0.39))
            let dark = index == 1 || index == 2
            let ink = dark ? grey(0.99) : grey(0.07)
            box(NSRect(x:center-62,y:y-70,width:124,height:32),dark ? grey(0.14) : grey(0.925), 8)
            draw(glyph,center-42,y-54,ink)
            draw(wifi,center-10,y-54,ink)
            label("12:12",center+32,y-53.5,.systemFont(ofSize: 13, weight: .medium),ink)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try sheet.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(filename))
}
try drawMarks(Mark.allCases.prefix(4), letters: "EFGH", filename: "menu-marks.png")
try drawMarks(Mark.allCases[4..<8], letters: "IJKL", filename: "menu-marks-2.png")

func drawNeighbors() throws {
    let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1120, pixelsHigh: 792, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0)!
    graphics = NSGraphicsContext(bitmapImageRep: sheet)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics
    graphics.cgContext.scaleBy(x: 2, y: 2)
    box(NSRect(x: 0, y: 0, width: 560, height: 396), grey(0.995))
    let variants: [(String,Mark)] = [("M",.histogram),("N",.curve),("O",.sample),("F",.italic)]
    for (i, item) in variants.enumerated() {
        let y = CGFloat(313 - i * 87)
        box(.init(x:18,y:y+43,width:524,height:0.5), grey(0.88))
        label(item.0, 33, y, .systemFont(ofSize: 14,weight: .semibold), accent)
        label(item.1.rawValue, 85, y, .systemFont(ofSize: 14,weight: .medium), grey(0.12))
        for active in [true, false] {
            let x: CGFloat = active ? 230 : 440
            if i == 0 {
                label(active ? "统计中" : "等待记录", x, 375, .systemFont(ofSize: 14,weight: .semibold), grey(0.2))
            }
            let mark = item.1.glyph(recording: active)
            for dark in [false,true] {
                let baseline = y + (dark ? -17 : 17)
                let ink = dark ? grey(0.98) : grey(0.07)
                box(.init(x: x-97,y:baseline-15,width:194,height:30),dark ? grey(0.16) : grey(0.93), 7)
                draw(mark,x-75,baseline,ink)
                draw(battery,x-43,baseline,ink)
                draw(wifi,x-10,baseline,ink)
                draw(symbol("magnifyingglass"),x+20,baseline,ink)
                label("12:12",x+62,baseline+0.5,.systemFont(ofSize:13,weight:.medium),ink)
            }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try sheet.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("menu-neighbors.png"))
}
try drawNeighbors()
