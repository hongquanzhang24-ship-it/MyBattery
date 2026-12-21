import AppKit

func showError(_ title: String, _ detail: String) { fatalError("\(title) \(detail)") }
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let stats = try Storage(directory).stats
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: PanelController.width, height: 243), styleMask: .borderless,
                      backing: .buffered, defer: false)
let checkpoint = try? JSONDecoder().decode(Session.self, from: Data(contentsOf: directory.appendingPathComponent("current.json")))
let level = checkpoint?.endPercent ?? stats.recent.last?.endPercent ?? 37
let battery = Battery(percent: level, onBattery: true)
let current = checkpoint ?? Session(start: Date(), end: Date(), seconds: 0, startPercent: level, endPercent: level)
func preview(_ name: String, _ page: PanelPage, dark: Bool = false, data: Statistics = stats, power: Battery? = battery, record: Session? = current) throws {
    let panel = PanelController(directory: directory, stats: data, battery: power, current: record, page: page)
    let root = panel.view
    let size = root.frame.size
    let titles = root.subviews.compactMap { ($0 as? NSTextField)?.stringValue }
    precondition(!titles.contains { $0.contains("预计") })
    precondition(!titles.contains { $0.hasSuffix(" 段") })
    if page == .overview {
        precondition(!root.subviews.contains { $0 is ComparisonBar })
        precondition(titles.contains("每 1% 可用"))
        if name == "no-drop" { precondition(titles.contains("—") && titles.contains("开始记录后")) }
        if name == "ac" { precondition(titles.contains("暂无充电后记录")) }
        if name == "charge-start" { precondition(titles.contains("上次充电至 87%")) }
        if name == "low" { precondition(titles.contains("3.32 分钟")) }
        if name.hasPrefix("rate-") {
            let expected = ["rate-up": "↑ 7.40 分钟", "rate-down": "↓ 6.00 分钟", "rate-equal": "7.20 分钟"]
            let field = root.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == expected[name] }
            precondition(field?.toolTip?.contains("均值 7.20 分钟/1%") == true, name)
            precondition(field!.intrinsicContentSize.width <= field!.frame.width, name)
        }
    }
    window.setContentSize(size)
    window.contentView = root
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    root.wantsLayer = true
    root.layer!.backgroundColor = (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.975, alpha: 1)).cgColor
    root.layoutSubtreeIfNeeded()
    window.display()
    for field in root.subviews.compactMap({ $0 as? NSTextField }) where field.intrinsicContentSize.width > field.frame.width + 1 {
        print("overflow \(name): \(field.stringValue), \(field.intrinsicContentSize.width) > \(field.frame.width)")
    }
    let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
    root.cacheDisplay(in: root.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("\(name).png"))
    print("\(name) \(size)")
}
try preview("overview", .overview)
try preview("dark", .overview, dark: true)
try preview("history", .history)
try preview("versions", .versions)
try preview("no-drop", .overview, data: Statistics(), power: Battery(percent: 100, onBattery: true),
            record: Session(start: Date(), end: Date(), seconds: 180, startPercent: 100, endPercent: 100))
var afterCharge = Session(start: Date(), end: Date(), seconds: 1800, startPercent: 85, endPercent: 80)
afterCharge.chargeStart = ChargeStart(date: afterCharge.start.addingTimeInterval(-600), percent: 87)
try preview("charge-start", .overview, data: Statistics(), power: Battery(percent: 80, onBattery: true), record: afterCharge)
var comparison = Statistics()
var past = Session(start: Date(), end: Date(), seconds: 4320, startPercent: 95, endPercent: 85,
                   reason: "screen_sleep", osVersion: systemRelease.version, osBuild: systemRelease.build)
comparison.add(past)
past.id = UUID().uuidString
past.osBuild = "OTHER"
past.seconds = 18_000
comparison.add(past)
for (name, seconds) in [("rate-up", 2220.0), ("rate-down", 1800.0), ("rate-equal", 2161.0)] {
    var live = afterCharge
    live.seconds = seconds
    try preview(name, .overview, dark: name == "rate-down", data: comparison,
                power: Battery(percent: 80, onBattery: true), record: live)
}
try preview("plugged", .overview, power: Battery(percent: 83, onBattery: false, isCharging: true), record: nil)
try preview("ac", .overview, data: Statistics(), power: Battery(percent: 100, onBattery: false), record: nil)
try preview("low", .overview, dark: true, data: Statistics(), power: Battery(percent: 9, onBattery: true),
            record: Session(start: Date(), end: Date(), seconds: 18120, startPercent: 100, endPercent: 9))

// Drive AppKit controls against a temporary preference domain and a test
// service. Do not register a real login item while testing the switch.
import ServiceManagement
final class SampleLogin: LoginService {
    var status: SMAppService.Status = .notRegistered
    func register() throws { status = .enabled }
    func unregister() throws { status = .notRegistered }
}
let suite = "local.mybattery.test.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let panel = PanelController(directory: directory, stats: stats, battery: battery, current: current)
let login = SampleLogin()
var settingsWindow: NSWindow?
panel.onSettings = {
    guard settingsWindow == nil else { return }
    let settings = SettingsController(directory: directory, preferences: defaults, loginService: login)
    settings.onClose = { settingsWindow = nil }
    settingsWindow = settings.makeWindow()
}
window.contentView = panel.view
func press(_ name: String) {
    let button = panel.view.subviews.compactMap { $0 as? NSButton }.first { $0.toolTip == name }!
    button.performClick(nil)
}
func switchControl(_ index: Int) -> NSSwitch { settingsWindow!.contentView!.subviews.compactMap { $0 as? NSSwitch }[index] }
func toggle(_ index: Int, on: Bool) {
    let control = switchControl(index)
    control.state = on ? .on : .off
    precondition(control.sendAction(control.action, to: control.target))
}
precondition(panel.view.frame.width == 248 && panel.view.frame.height <= 243)
precondition(!panel.view.subviews.contains { $0 is NSSegmentedControl })
precondition(!panel.view.subviews.contains { ($0 as? NSTextField)?.stringValue == "已完成记录" })
press("最近 10 段记录")
press("返回")
press("设置")
precondition(settingsWindow != nil && settingsWindow !== window)
precondition(settingsWindow!.styleMask.contains(.closable))
precondition(panel.view.subviews.allSatisfy { !($0 is NSSwitch) })
let firstID = ObjectIdentifier(settingsWindow!)
press("设置")
precondition(firstID == ObjectIdentifier(settingsWindow!))
func renderSettings(_ name: String) throws {
    let settings = settingsWindow!
    settings.appearance = NSAppearance(named: .aqua)
    let root = settings.contentView!.superview!
    root.layoutSubtreeIfNeeded()
    settings.display()
    let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
    root.cacheDisplay(in: root.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("\(name).png"))
    print("\(name) \(root.frame.size)")
}
try renderSettings("settings")
toggle(0, on: true)
precondition(login.status == .enabled && switchControl(0).state == .on)
toggle(0, on: false)
precondition(login.status == .notRegistered && switchControl(0).state == .off)
toggle(1, on: true)
precondition(defaults.bool(forKey: "showPercentage"))
settingsWindow!.close()
precondition(settingsWindow == nil)
login.status = .requiresApproval
press("设置")
try renderSettings("approval")
precondition(switchControl(1).state == .on)
settingsWindow!.close()
precondition(settingsWindow == nil)
print("PASS：精简版布局、面板导航、独立设置窗口打开和关闭、登录项开关（模拟服务）、菜单栏百分比偏好")

// Check that the menu's fixed content area never clips a page.
func checkNavigation(_ data: Statistics, name: String) throws {
    let controller = PanelController(directory: directory, stats: data, battery: battery, current: current)
    let root = controller.view
    let size = PanelController.panelSize
    window.setContentSize(size)
    window.contentView = root
    // Give the offscreen PNG an opaque backing without changing the app.
    root.window?.appearance = NSAppearance(named: .aqua)
    root.wantsLayer = true
    root.layer?.backgroundColor = NSColor(white: 0.975, alpha: 1).cgColor


    func verify(_ condition: Bool, _ message: String) {
        if !condition { fputs("FAIL \(name): \(message)\n", stderr); exit(1) }
    }
    func button(_ tip: String) -> NSButton {
        root.subviews.compactMap { $0 as? NSButton }.first { $0.toolTip == tip }!
    }
    func checkFrame() {
        root.layoutSubtreeIfNeeded()
        verify(root.window != nil, "page must be attached")
        verify(root.bounds.size == size, "unexpected size change")
        verify(root.visibleRect.contains(button("返回").frame), "back button is clipped")
        verify(root.visibleRect.contains(button("打开全部记录").frame), "footer is clipped")
        let title = root.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == "最近记录" }!
        verify(root.visibleRect.contains(title.frame), "title is clipped")
    }
    func wheel(_ delta: Int32, on scroll: NSScrollView) {
        // Send a local event to this test view only. No system-wide event posting.
        let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                         wheel1: delta, wheel2: 0, wheel3: 0)!
        scroll.scrollWheel(with: NSEvent(cgEvent: cg)!)
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
    button("macOS 版本对比").performClick(nil)
    verify(root.visibleRect.contains(button("返回").frame), "versions: back button clipped")
    verify(root.subviews.filter { $0 is ComparisonBar }.count == min(4, data.versions.count), "version list")
    button("返回").performClick(nil)
    verify(root.frame.size == size, "unexpected size after comparison")
    button("最近 10 段记录").performClick(nil)
    checkFrame()
    let scroll = root.subviews.compactMap { $0 as? NSScrollView }.first!
    let list = scroll.documentView!
    let header = button("返回").frame
    let footer = button("打开全部记录").frame
    let labels = list.subviews.compactMap { $0 as? NSTextField }
    verify(labels.count == 30, "expected ten three-column rows")
    for field in labels {
        verify(field.intrinsicContentSize.width <= field.frame.width + 1, "truncated row \(field.stringValue)")
    }
    verify(scroll.documentVisibleRect.contains(labels[0].frame), "first record clipped")
    verify(scroll.hasVerticalScroller && !scroll.hasHorizontalScroller, "scroll axis")
    wheel(-400, on: scroll)
    checkFrame()
    print("\(name) \(size), list \(list.frame), visible after scrolling \(scroll.documentVisibleRect)")
    verify(scroll.documentVisibleRect.contains(labels.last!.frame), "last record unreachable")
    verify(button("返回").frame == header && button("打开全部记录").frame == footer, "controls moved")
    let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
    root.cacheDisplay(in: root.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("\(name).png"))
    wheel(400, on: scroll)
    verify(scroll.documentVisibleRect.contains(labels[0].frame), "unable to return to first record")
    button("返回").performClick(nil)
    verify(root.visibleRect.contains(button("设置").frame) && root.frame.size == size, "overview did not return")
}
var singleOS = Statistics(), multiOS = Statistics()
for i in 0..<10 {
    var sample = current
    sample.startPercent = 100
    sample.endPercent = i == 9 ? 100 : 90
    sample.seconds = 36_780
    sample.osVersion = "27.3"
    sample.osBuild = systemRelease.build
    singleOS.add(sample)
    sample.osVersion = "27.\(i % 4)"
    multiOS.add(sample)
}
if stats.recent.count == 10 { try checkNavigation(stats, name: "history-bottom") }
try checkNavigation(multiOS, name: "scroll-test")
try checkNavigation(singleOS, name: "scroll-short")
print("PASS：面板切页、滚轮上下翻动、首尾行和固定按钮可见、返回首页")

// Run the same NSMenu used in production. Do not install a test menu bar icon.
func checkMenu() {
    let overview = Overview()
    let display = NSScreen.main!
    let screen = display.frame
    let barBottom = min(display.visibleFrame.maxY, screen.maxY - NSStatusBar.system.thickness)
    let anchor = NSStatusBarButton(frame: NSRect(x: 0, y: 0, width: 36, height: 25))
    anchor.imagePosition = .imageLeading
    let container = NSView(frame: window.contentView!.bounds)
    container.addSubview(anchor)
    window.contentView = container
    overview.attach(to: anchor, shortcuts: [])
    precondition(anchor.image === MenuGlyph.waiting)
    for recording in [false, true] {
        for step in 0...MenuGlyph.steps {
            let icon = MenuGlyph.image(recording: recording, step: step)
            precondition(icon.isTemplate && icon.size == NSSize(width: 20, height: 18))
        }
    }
    var openings = 0
    weak var last: PanelController?
    overview.makePanel = {
        openings += 1
        let content = PanelController(directory: directory, stats: multiOS, battery: battery, current: current)
        last = content
        return content
    }
    let centers = [screen.midX - 80, screen.midX, screen.midX + 80, screen.midX + 160,
                   screen.minX + 24, screen.maxX - 24]
    for (index, center) in centers.enumerated() {
        let iteration = index + 1
        autoreleasepool {
            let inset: CGFloat = index.isMultiple(of: 2) ? 4 : 0
            window.setFrameOrigin(NSPoint(x: center - 18, y: barBottom + inset))
            var checked = false
            let fast = iteration == 5
            let timer = Timer(timeInterval: fast ? 0.065 : 0.26, repeats: false) { _ in
                defer { if !checked { overview.close() } }
                guard let content = overview.panel, content.view.window != nil else { return }
                let root = content.view
                func button(_ tip: String) -> NSButton? {
                    root.subviews.compactMap { $0 as? NSButton }.first { $0.toolTip == tip }
                }
                let rect = root.window!.convertToScreen(root.convert(root.bounds, to: nil))
                let gap = barBottom - root.window!.frame.maxY
                print("menu anchor", center, "delta", rect.midX - center, "inset", inset, "outer gap", gap)
                guard abs(gap - 5) <= 0.5 else { return }
                if !fast {
                    guard anchor.image === MenuGlyph.collapse else {
                        print("icon not collapsed", anchor.image as Any)
                        return
                    }
                    overview.recording.toggle()
                    guard anchor.image === MenuGlyph.collapse else { return }
                }
                guard root.visibleRect.contains(root.bounds), button("关闭面板") == nil,
                      button("设置") != nil, screen.contains(rect) else { return }
                if index < 4 && abs(rect.midX - center) > 1 { return }
                if iteration == 2 {
                    button("最近 10 段记录")?.performClick(nil)
                    guard button("返回") != nil else { return }
                    button("返回")?.performClick(nil)
                }
                checked = true
                if iteration == 1 || fast { precondition(anchor.sendAction(anchor.action, to: anchor.target)) }
                else if iteration == 3 { content.cancelOperation(nil) }
                else { overview.close() }
            }
            RunLoop.main.add(timer, forMode: .eventTracking)
            let timeout = Timer(timeInterval: 2, repeats: false) { _ in overview.close() }
            RunLoop.main.add(timeout, forMode: .eventTracking)
            precondition(anchor.sendAction(anchor.action, to: anchor.target))
            timeout.invalidate()
            timer.invalidate()
            RunLoop.main.run(until: Date().addingTimeInterval(fast ? 0.018 : 0.18))
            if !fast { precondition(anchor.image === (overview.recording ? MenuGlyph.recording : MenuGlyph.waiting)) }
            guard checked, openings == iteration, overview.panel == nil else {
                fputs("FAIL menu \(iteration), checked=\(checked), openings=\(openings)\n", stderr)
                exit(1)
            }
        }
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    precondition(last == nil)
    print("PASS：原生菜单、图标切换、快速反向、连续点击收起、切页、取消与释放")
}
checkMenu()
