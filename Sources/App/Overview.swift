import AppKit

final class Overview: NSObject, NSMenuDelegate {
    private static let openDuration = 0.16
    private static let closeDuration = 0.12
    private let menu = NSMenu()
    private let shortcuts = NSMenu()
    private let host = NSView(frame: NSRect(origin: .zero, size: PanelController.panelSize))
    private(set) var panel: PanelController?
    var makePanel: (() -> PanelController)?
    private var tracking = false
    private var closedAt: TimeInterval = 0
    private weak var button: NSStatusBarButton?
    private var iconStep = 0
    private var iconTimer: Timer?
    var recording = false {
        didSet {
            if oldValue != recording && panel == nil { updateIcon(animated: false) }
        }
    }

    override init() {
        super.init()
        menu.autoenablesItems = false
        menu.delegate = self
        let content = NSMenuItem()
        content.view = host
        menu.addItem(content)
    }

    func attach(to button: NSStatusBarButton, shortcuts entries: [NSMenuItem]) {
        self.button = button
        updateIcon(animated: false)
        shortcuts.items = entries
        button.target = self
        button.action = #selector(present(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
    }

    // A menu assigned to NSStatusItem.menu is positioned by the system host.
    // Start native tracking at an explicit screen point instead.
    @objc private func present(_ button: NSStatusBarButton) {
        if tracking { close(); return }
        guard let window = button.window else { return }
        let event = NSApp.currentEvent
        let mouseDown = event?.type == .leftMouseDown || event?.type == .rightMouseDown
        if mouseDown, let time = event?.timestamp, time > 0, time <= closedAt { return }
        let secondary = event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true
        let target = secondary ? shortcuts : menu
        var rect = window.convertToScreen(button.convert(button.bounds, to: nil))
        // A menu bar on a second display can be hosted outside the app's window.
        if mouseDown, let event, event.window === window {
            let point = NSEvent.mouseLocation
            let local = button.convert(event.locationInWindow, from: nil)
            if !rect.insetBy(dx: -1, dy: -1).contains(point), button.bounds.contains(local) {
                rect.origin.x = point.x - (local.x - button.bounds.minX)
                rect.origin.y = point.y - (button.isFlipped ? button.bounds.maxY - local.y : local.y - button.bounds.minY)
            }
        }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: rect.midX, y: rect.midY)) })
                ?? window.screen else { return }
        let menuSize = target.size
        let width = menuSize.width
        let left = min(max(rect.midX - width / 2, screen.frame.minX + 8), screen.frame.maxX - 8 - width)
        let x = button.userInterfaceLayoutDirection == .rightToLeft ? left + width : left
        // The button can be inset within the menu bar. AppKit also places
        // the menu's top padding above the requested content origin.
        let barBottom = min(rect.minY, screen.visibleFrame.maxY,
                            screen.frame.maxY - NSStatusBar.system.thickness)
        let topPadding = secondary ? 5 : max(0, (menuSize.height - host.frame.height) / 2)
        let gap: CGFloat = 5
        let point = NSPoint(x: x.rounded(), y: barBottom - gap - topPadding)
        tracking = true
        button.highlight(true)
        defer {
            button.highlight(false)
            tracking = false
            closedAt = ProcessInfo.processInfo.systemUptime
        }
        target.popUp(positioning: nil, at: point, in: nil)
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard panel == nil, let controller = makePanel?() else { return }
        controller.onDismiss = { [weak self] in self?.close() }
        panel = controller
        host.addSubview(controller.view)
        let animated = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        updateIcon(animated: animated)
        if animated { reveal(controller.view) }
    }

    func menuDidClose(_ menu: NSMenu) {
        panel?.view.removeFromSuperview()
        panel = nil
        updateIcon(animated: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func updateIcon(animated: Bool) {
        iconTimer?.invalidate()
        iconTimer = nil
        guard let button else { return }
        let open = panel != nil
        let end = open ? MenuGlyph.steps : 0
        let state = recording ? "统计中" : "等待记录"
        button.setAccessibilityLabel(open ? "收起 MyBattery" : "MyBattery 亮屏统计，\(state)")
        let start = iconStep
        guard animated, start != end else {
            iconStep = end
            button.image = MenuGlyph.image(recording: recording, step: end)
            return
        }
        // Keep AppKit's template tint and percentage layout. Reverse from the
        // displayed frame on a rapid click, skipping late frames during tracking.
        let interval = (open ? Self.openDuration : Self.closeDuration) / Double(MenuGlyph.steps)
        let began = CACurrentMediaTime()
        let timer = Timer(fire: Date(timeIntervalSinceNow: interval), interval: interval, repeats: true) { [weak self, weak button] timer in
            guard let self, let button else { timer.invalidate(); return }
            let elapsed = Int(((CACurrentMediaTime() - began) / interval).rounded())
            let step = open ? min(end, start + elapsed) : max(end, start - elapsed)
            if step != self.iconStep {
                self.iconStep = step
                button.image = MenuGlyph.image(recording: self.recording, step: step)
            }
            if step == end {
                timer.invalidate()
                self.iconTimer = nil
            }
        }
        iconTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func reveal(_ view: NSView) {
        view.wantsLayer = true
        guard let layer = view.layer else { return }
        // Only animate the presentation layer. Menu tracking and hit testing
        // use the final frame from the first click.
        let scale = CABasicAnimation(keyPath: "transform")
        var from = CATransform3DMakeScale(0.94, 0.89, 1)
        from.m42 = -view.bounds.height * 0.055
        scale.fromValue = NSValue(caTransform3D: from)
        scale.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.25
        fade.toValue = 1
        let group = CAAnimationGroup()
        scale.duration = Self.openDuration
        fade.duration = Self.openDuration
        group.animations = [scale, fade]
        group.duration = Self.openDuration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(group, forKey: "reveal")
    }

    // Explicit dismissals must end tracking immediately, even mid-reveal.
    func close() { menu.cancelTrackingWithoutAnimation() }
}
