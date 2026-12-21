import AppKit

func showError(_ title: String, _ detail: String) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = title
    alert.informativeText = detail
    NSApp.activate(ignoringOtherApps: true)
    alert.runModal()
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var lock: MonitorLock?
    private var monitor: Monitor?
    private var item: NSStatusItem?
    private let overview = Overview()
    private var settingsWindow: NSWindow?
    private var exitReason = "shutdown"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        let directory: URL
        if let i = args.firstIndex(of: "--data-dir"), args.indices.contains(i + 1) {
            directory = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        } else {
            directory = applicationData
        }
        do {
            let lock = try MonitorLock(directory)
            guard lock.acquired else {
                showError("已有监控正在运行", "请先退出旧监控再打开 MyBattery，以免重复记录。")
                NSApp.terminate(nil)
                return
            }
            self.lock = lock
            let monitor = Monitor(try Storage(directory, repairTail: true))
            self.monitor = monitor
            monitor.onChange = { [weak self, weak monitor] statusChanged in
                guard let self, let monitor else { return }
                if statusChanged { self.updateStatus() }
                self.overview.panel?.update(stats: monitor.storage.stats, battery: monitor.lastBattery,
                                            current: monitor.tracker.current)
            }
            monitor.onError = { error in
                showError("记录已停止", "无法写入电池记录。\n\(error.localizedDescription)")
                NSApp.terminate(nil)
            }
            monitor.onExit = { [weak self] reason in
                self?.exitReason = reason
                NSApp.terminate(nil)
            }
            try monitor.start()
            try lock.publish()
            let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item = statusItem
            if let button = statusItem.button {
                button.imagePosition = .imageLeading
                button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                overview.makePanel = { [unowned self] in self.makePanel(monitor) }
                let shortcuts = [("设置…", #selector(settings), ","), ("退出 MyBattery", #selector(quit), "q")].map {
                    let entry = NSMenuItem(title: $0.0, action: $0.1, keyEquivalent: $0.2)
                    entry.target = self
                    return entry
                }
                overview.attach(to: button, shortcuts: shortcuts)
            }
            updateStatus()
        } catch {
            showError("MyBattery 无法启动", "\(directory.path)\n\(error.localizedDescription)")
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        do { try monitor?.finish(exitReason) }
        catch { fputs("保存记录失败：\(error)\n", stderr) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let settingsWindow { settingsWindow.makeKeyAndOrderFront(nil) }
        return false
    }

    private func updateStatus() {
        guard let monitor, let button = item?.button else { return }
        let recording = monitor.tracker.current != nil
        overview.recording = recording
        let state = recording ? "统计中" : "等待记录"
        let battery = monitor.lastBattery
        let level = battery.map { "\($0.percent)%" } ?? ""
        let title = UserDefaults.standard.bool(forKey: "showPercentage") ? level : ""
        if button.title != title { button.title = title }
        let detail = battery.map { $0.onBattery ? "电池供电" : "外接电源" } ?? "未检测到电池"
        let tip = "MyBattery · \(state)  \(level)  \(detail)"
        if button.toolTip != tip { button.toolTip = tip }
    }

    @objc private func settings() {
        guard let monitor else { return }
        if settingsWindow == nil {
            let controller = SettingsController(directory: monitor.storage.directory)
            controller.onPreferenceChange = { [weak self] in self?.updateStatus() }
            controller.onQuit = { [weak self] in self?.quit() }
            controller.onClose = { [weak self] in self?.settingsWindow = nil }
            settingsWindow = controller.makeWindow()
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() { exitReason = "stopped"; NSApp.terminate(nil) }

    private func makePanel(_ monitor: Monitor) -> PanelController {
        monitor.refresh()
        let panel = PanelController(directory: monitor.storage.directory, stats: monitor.storage.stats,
                                    battery: monitor.lastBattery, current: monitor.tracker.current)
        panel.onSettings = { [weak self] in
            self?.overview.close()
            DispatchQueue.main.async { [weak self] in self?.settings() }
        }
        return panel
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
