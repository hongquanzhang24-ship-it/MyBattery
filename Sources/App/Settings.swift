import AppKit
import ServiceManagement

// The system is the sole source of truth for login items.
protocol LoginService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}
extension SMAppService: LoginService {}

// Only the visible window owns this controller. It never retains monitoring data.
final class SettingsController: CompactContent, NSWindowDelegate {
    private let directory: URL
    private let preferences: UserDefaults
    private let loginService: LoginService
    private var displayedStatus: SMAppService.Status?
    var onPreferenceChange: (() -> Void)?
    var onQuit: (() -> Void)?
    var onClose: (() -> Void)?

    init(directory: URL, preferences: UserDefaults = .standard, loginService: LoginService = SMAppService.mainApp) {
        self.directory = directory
        self.preferences = preferences
        self.loginService = loginService
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = Canvas(frame: .zero)
        build()
    }

    func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: view.bounds, styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = "MyBattery 设置"
        window.isReleasedWhenClosed = false
        window.contentViewController = self
        window.delegate = self
        window.collectionBehavior = .moveToActiveSpace
        window.center()
        return window
    }

    func windowWillClose(_ notification: Notification) { onClose?() }

    func windowDidBecomeKey(_ notification: Notification) {
        if loginService.status != displayedStatus { build() }
    }

    override func cancelOperation(_ sender: Any?) { view.window?.performClose(sender) }

    private func toggle(_ name: String, _ on: Bool, y: CGFloat, action: Selector) {
        label(name, Self.inset, y, 202, 13, .medium)
        let control = NSSwitch()
        control.state = on ? .on : .off
        control.target = self
        control.action = action
        control.setAccessibilityLabel(name)
        control.sizeToFit()
        control.setFrameOrigin(NSPoint(x: Self.width - Self.inset - control.frame.width, y: y - 3))
        view.addSubview(control)
    }

    private func build() {
        view.subviews.forEach { $0.removeFromSuperview() }
        let status = loginService.status
        displayedStatus = status
        let pending = status == .requiresApproval
        let shift: CGFloat = pending ? 24 : 0
        let size = NSSize(width: Self.width, height: 179 + shift)
        view.setFrameSize(size)
        view.window?.setContentSize(size)
        toggle("登录时自动启动", status == .enabled, y: 19, action: #selector(changeLogin))
        if pending {
            label("请在系统登录项中允许 MyBattery", Self.inset, 45, Self.contentWidth, 12, .regular, .systemOrange)
        }
        toggle("菜单栏显示电量百分比", preferences.bool(forKey: "showPercentage"), y: 56 + shift, action: #selector(changePercentage))
        divider(89 + shift)
        button(" 管理系统登录项", "gearshape", "打开系统设置中的登录项", #selector(loginItems), 10, 96 + shift, 122)
        button(" 数据文件夹", "folder", "在 Finder 中查看数据", #selector(openDirectory), Self.width - 107, 96 + shift, 97)
        divider(132 + shift)
        label("macOS \(systemRelease.version) (\(systemRelease.build))", Self.inset, 147 + shift, 199, 12, .regular, .secondaryLabelColor)
        button(" 退出", "power", "保存本次记录并退出", #selector(quit), Self.width - 74, 140 + shift, 63).keyEquivalent = "q"
    }

    @objc private func changeLogin(_ sender: NSSwitch) {
        let service = loginService
        do {
            if sender.state == .on {
                if service.status != .requiresApproval { try service.register() }
                if service.status == .requiresApproval { loginItems(); return }
            } else { try service.unregister() }
        } catch {
            if service.status == .requiresApproval { loginItems(); return }
            showError("无法更改登录项", error.localizedDescription)
        }
        build()
    }

    @objc private func changePercentage(_ sender: NSSwitch) {
        preferences.set(sender.state == .on, forKey: "showPercentage")
        onPreferenceChange?()
    }

    @objc private func loginItems() { build(); SMAppService.openSystemSettingsLoginItems() }
    @objc private func openDirectory() { NSWorkspace.shared.open(directory) }
    @objc private func quit() { onQuit?() }
}
