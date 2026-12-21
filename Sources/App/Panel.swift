import AppKit

final class Canvas: NSView {
    override var isFlipped: Bool { true }
}

private func duration(_ seconds: Double) -> String {
    let seconds = seconds.rounded()
    guard seconds >= 60 else { return "\(max(0, Int(seconds))) 秒" }
    let minutes = Int(seconds / 60)
    if minutes < 60 { return "\(minutes) 分钟" }
    if minutes >= 60000 { return String(format: "%.0f 小时", seconds / 3600) }
    return minutes % 60 == 0 ? "\(minutes / 60) 小时" : "\(minutes / 60)时\(minutes % 60)分"
}

enum PanelPage { case overview, history, versions }
private let currentSystemLabel = "\(systemRelease.version) (\(systemRelease.build))"

class CompactContent: NSViewController {
    class var width: CGFloat { 272 }
    static let inset: CGFloat = 14
    class var contentWidth: CGFloat { width - 2 * inset }

    @discardableResult
    func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ size: CGFloat = 13,
                       _ weight: NSFont.Weight = .regular, _ color: NSColor = .labelColor,
                       align: NSTextAlignment = .left, numeric: Bool = false, in parent: NSView? = nil) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = numeric ? numberFont(size, weight: weight) : .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.alignment = align
        field.lineBreakMode = .byTruncatingTail
        field.frame = NSRect(x: x - 2, y: y, width: w + 4, height: ceil(size * 1.4) + 2)
        (parent ?? view).addSubview(field)
        return field
    }

    @discardableResult
    func button(_ title: String, _ icon: String, _ tooltip: String, _ action: Selector,
                        _ x: CGFloat, _ y: CGFloat, _ w: CGFloat) -> NSButton {
        let image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) ?? NSImage()
        let button = NSButton(title: title, image: image, target: self, action: action)
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeft
        button.symbolConfiguration = .init(pointSize: title.isEmpty ? 14 : 12, weight: .medium)
        button.bezelStyle = .accessoryBarAction
        button.isBordered = false
        button.showsBorderOnlyWhileMouseInside = true
        button.contentTintColor = .secondaryLabelColor
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.frame = NSRect(x: x, y: y, width: w, height: 30)
        button.toolTip = tooltip
        button.setAccessibilityLabel(tooltip)
        view.addSubview(button)
        return button
    }

    func divider(_ y: CGFloat) {
        let line = NSBox(frame: NSRect(x: Self.inset, y: y, width: Self.contentWidth, height: 1))
        line.boxType = .separator
        view.addSubview(line)
    }
}

final class PanelController: CompactContent {
    override class var width: CGFloat { 248 }
    static let panelSize = NSSize(width: PanelController.width, height: 243)
    private var panelHeight: CGFloat { Self.panelSize.height }
    private var footerY: CGFloat { panelHeight - 41 }
    private weak var historyScroll: NSScrollView?
    private let directory: URL
    private var page: PanelPage
    private var stats: Statistics
    private var battery: Battery?
    private var current: Session?
    private var percentLabel: NSTextField?
    private var sourceLabel: NSTextField?
    private var sessionLabel: NSTextField?
    private weak var sessionTitle: NSTextField?
    private weak var usageTitle: NSTextField?
    private var meter: ChargeMeter?
    private weak var screenTime: NSTextField?
    private weak var totalDrop: NSTextField?
    private weak var screenDrop: NSTextField?
    private weak var minutesPerPercent: NSTextField?
    var onSettings: (() -> Void)?
    var onDismiss: (() -> Void)?

    init(directory: URL, stats: Statistics, battery: Battery?, current: Session?, page: PanelPage = .overview) {
        self.directory = directory
        self.stats = stats
        self.battery = battery
        self.current = current
        self.page = page
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func cancelOperation(_ sender: Any?) { onDismiss?() }

    override func loadView() {
        view = Canvas(frame: NSRect(x: 0, y: 0, width: Self.width, height: panelHeight))
        preferredContentSize = view.frame.size
        build()
    }

    func update(stats: Statistics, battery: Battery?, current: Session?) {
        let added = stats.all.count != self.stats.all.count
        let powerChanged = self.battery != battery
        let sessionChanged = self.current?.id != current?.id
        self.stats = stats
        self.battery = battery
        self.current = current
        if page == .overview {
            updateLive(powerChanged: powerChanged, sessionChanged: sessionChanged)
        } else if added {
            let offset = historyScroll?.contentView.bounds.minY ?? 0
            build()
            if let scroll = historyScroll, offset > 0 {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: offset + 22))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
        }
    }

    private func build() {
        view.subviews.forEach { $0.removeFromSuperview() }
        percentLabel = nil
        sourceLabel = nil
        sessionLabel = nil
        meter = nil
        switch page {
        case .overview: overview()
        case .history: history()
        case .versions: versions()
        }
    }

    private func metric(_ title: String, at y: CGFloat, highlight: Bool = false) -> NSTextField {
        label(title, Self.inset, y, 102, 12, .regular, .secondaryLabelColor)
        return label("", 114, y - 1, 120, 13, highlight ? .semibold : .medium,
                     highlight ? .jade : .labelColor, align: .right, numeric: true)
    }

    private func overview() {
        percentLabel = label("", Self.inset, 7, 96, 27, .bold, numeric: true)
        sourceLabel = label("", 110, 18, 94, 12, .regular, .secondaryLabelColor)
        button("", "gearshape", "设置", #selector(showSettings), Self.width - 39, 9, 32).keyEquivalent = ","
        let gauge = ChargeMeter(frame: NSRect(x: Self.inset, y: 45, width: Self.contentWidth, height: 5))
        view.addSubview(gauge)
        meter = gauge
        sessionTitle = label("本次亮屏", Self.inset, 60, 88, 12, .regular, .secondaryLabelColor)
        sessionLabel = label("", 106, 59, 128, 13, .medium, align: .right, numeric: true)
        divider(84)

        usageTitle = label("", Self.inset, 94, Self.contentWidth, 13, .semibold)
        screenTime = metric("累计亮屏", at: 119)
        totalDrop = metric("总耗电", at: 139)
        screenDrop = metric("亮屏耗电", at: 159)
        minutesPerPercent = metric("每 1% 可用", at: 179, highlight: true)
        updateLive()
        divider(footerY)
        let actions = [("最近记录", "最近 10 段记录", #selector(showHistory)),
                       ("版本对比", "macOS 版本对比", #selector(showVersions)),
                       ("完整汇总", "打开完整统计与所有系统版本", #selector(openSummary))]
        for (index, action) in actions.enumerated() {
            let item = NSButton(title: action.0, target: self, action: action.2)
            item.frame = NSRect(x: 5 + 80 * index, y: 207, width: 78, height: 30)
            item.bezelStyle = .accessoryBarAction
            item.showsBorderOnlyWhileMouseInside = true
            item.font = .systemFont(ofSize: 12, weight: .medium)
            item.toolTip = action.1
            view.addSubview(item)
        }
    }

    private func pageHeader(_ title: String) {
        button("", "chevron.backward", "返回", #selector(goBack), 5, 5, 32)
        label(title, 40, 11, Self.width - 80, 13, .semibold, align: .center)
        divider(39)
    }

    private func versions() {
        pageHeader("macOS 版本对比")
        label("版本与构建号", Self.inset, 50, 120, 11, .regular, .secondaryLabelColor)
        label("分钟 / 1%", 167, 50, 67, 11, .regular, .secondaryLabelColor, align: .right)
        var y: CGFloat = 76
        let versions = stats.versionOrder.prefix(4)
        let maxRate = versions.compactMap { stats.versions[$0]?.minutesPerPercent }.max() ?? 0
        for key in versions {
            guard let totals = stats.versions[key] else { continue }
            let active = key == currentSystemLabel
            let color: NSColor = active ? .jade : .secondaryLabelColor
            let name = label(key, Self.inset, y, 98, 12, active ? .semibold : .regular, color)
            let bar = ComparisonBar(frame: NSRect(x: 116, y: y + 5, width: 76, height: 6))
            bar.current = active
            bar.fraction = maxRate > 0 ? (totals.minutesPerPercent ?? 0) / maxRate : 0
            view.addSubview(bar)
            let rate = totals.minutesPerPercent.map { String(format: "%.2f", $0) } ?? "—"
            let value = label(rate, 195, y, 39, 12, .semibold, active ? .jade : .labelColor, align: .right, numeric: true)
            let tip = "macOS \(key)\(active ? "（当前）" : "")，有效 \(totals.validCount) 段，\(totals.rateText)"
            for element in [name, bar, value] as [NSView] { element.toolTip = tip }
            y += 31
        }
        if versions.isEmpty {
            label("完成第一段电池亮屏记录后显示", Self.inset, y, Self.contentWidth, 12, .regular, .secondaryLabelColor)
        }
        divider(footerY)
        let rate = stats.all.minutesPerPercent.map { String(format: "%.2f", $0) } ?? "—"
        label("总体均值  " + rate, Self.inset, footerY + 12, 117, 12, .medium)
        button(" 完整汇总", "doc.text", "打开完整统计与所有系统版本", #selector(openSummary), Self.width - 91, footerY + 4, 83)
    }

    private func updateLive(powerChanged: Bool = true, sessionChanged: Bool = true) {
        if powerChanged {
            percentLabel?.stringValue = battery.map { "\($0.percent)%" } ?? "—"
            sourceLabel?.stringValue = battery.map { $0.onBattery ? "电池供电" : "外接电源" } ?? "未检测到电池"
            if let percentLabel {
                sourceLabel?.frame.origin.x = Self.inset + 6 + ceil(percentLabel.intrinsicContentSize.width)
            }
            meter?.level = battery?.percent
        }
        updateChargeUsage()
        if let current {
            sessionLabel?.stringValue = current.increased ? "电量回升，已排除" :
                (current.seconds < 60 ? "不足 1 分钟" : duration(current.seconds))
            if sessionChanged || powerChanged {
                sessionLabel?.toolTip = "本次亮屏  \(current.startPercent)% → \(current.endPercent)%"
            }
        } else {
            sessionLabel?.stringValue = battery == nil ? "等待系统提供电池信息" :
                (battery?.onBattery == true ? "亮屏后自动开始记录" : "拔掉电源后自动开始记录")
            sessionLabel?.toolTip = nil
        }
        if sessionChanged || powerChanged { sessionTitle?.toolTip = sessionLabel?.toolTip }
        guard sessionChanged else { return }
        sessionTitle?.isHidden = current == nil
        sessionLabel?.frame = current == nil
            ? NSRect(x: Self.inset - 2, y: 60, width: Self.contentWidth + 4, height: 20)
            : NSRect(x: 104, y: 59, width: 132, height: 21)
        sessionLabel?.alignment = current == nil ? .left : .right
        sessionLabel?.textColor = current == nil ? .secondaryLabelColor : .labelColor
        sessionLabel?.font = current == nil ? .systemFont(ofSize: 12) : numberFont(13, weight: .medium)
    }

    private func updateChargeUsage() {
        let usage = stats.usage(including: current)
        guard let start = usage.start else {
            usageTitle?.stringValue = "暂无充电后记录"
            for field in [screenTime, totalDrop, screenDrop, minutesPerPercent] {
                field?.stringValue = "—"
                field?.toolTip = nil
            }
            return
        }
        usageTitle?.stringValue = usage.hasChargeBoundary ? "上次充电至 \(start.percent)%" : "开始记录后"
        screenTime?.stringValue = duration(usage.screen.seconds)
        totalDrop?.stringValue = "\(usage.totalDrop)%"
        screenDrop?.stringValue = "\(usage.screen.drop)%"
        let source = usage.inferred ? "推断充电后首次亮屏" : (usage.hasChargeBoundary ? "充电后拔电" : "首次记录")
        let startInfo = "\(source)  \(displayStamp(start.date))"
        usageTitle?.toolTip = startInfo
        screenTime?.toolTip = startInfo + "\n累计有效亮屏 \(minutes(usage.screen.seconds)) 分钟"
        totalDrop?.toolTip = "电量 \(start.percent)% → \(usage.endPercent)%，包含待机耗电"
        screenDrop?.toolTip = "仅累计有效亮屏时段的电量下降"
        guard let rate = usage.screen.minutesPerPercent else {
            minutesPerPercent?.stringValue = "—"
            minutesPerPercent?.toolTip = "亮屏耗电达到 1% 后显示"
            return
        }
        let value = String(format: "%.2f", rate)
        var arrow = ""
        var tip = "累计亮屏 \(minutes(usage.screen.seconds)) 分钟 ÷ 亮屏耗电 \(usage.screen.drop)%"
        if let mean = stats.versions[currentSystemLabel]?.minutesPerPercent {
            let baseline = String(format: "%.2f", mean)
            // Match the displayed precision in the version comparison page.
            if value != baseline { arrow = rate > mean ? "↑ " : "↓ " }
            tip += "\nmacOS \(currentSystemLabel) 均值 \(baseline) 分钟/1%"
            if arrow.isEmpty { tip += "（持平）" }
        } else {
            tip += "\n当前 macOS 版本暂无可比较的均值"
        }
        minutesPerPercent?.stringValue = "\(arrow)\(value) 分钟"
        minutesPerPercent?.toolTip = tip
    }

    private func history() {
        pageHeader("最近记录")
        let rows = stats.recent
        let rowHeight: CGFloat = 22
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 68, width: Self.width, height: footerY - 70))
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = CGFloat(rows.count) * rowHeight > scroll.frame.height
        scroll.verticalLineScroll = rowHeight
        scroll.verticalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false
        scroll.setAccessibilityLabel("最近亮屏记录")
        view.addSubview(scroll)
        historyScroll = scroll
        scroll.tile()
        let right = min(Self.width - Self.inset, scroll.contentSize.width - 4)
        label("开始时间", Self.inset, 46, 76, 11, .regular, .secondaryLabelColor)
        label("亮屏时长", 92, 46, 53, 11, .regular, .secondaryLabelColor, align: .right)
        label("电量变化", 149, 46, right - 149, 11, .regular, .secondaryLabelColor, align: .right)
        let list = Canvas(frame: NSRect(x: 0, y: 0, width: scroll.contentSize.width,
                                        height: max(scroll.contentSize.height, CGFloat(rows.count) * rowHeight)))
        for (index, s) in rows.reversed().enumerated() {
            let y = CGFloat(index) * rowHeight + 3
            let stamp = displayStamp(s.start)
            let time = String(stamp.dropFirst(5).prefix(11))
            let start = label(time, Self.inset, y, 76, 11.5, .medium, numeric: true, in: list)
            let elapsed = label(duration(s.seconds), 92, y, 53, 11.5, .regular, align: .right, in: list)
            let change = label("\(s.startPercent)% → \(s.endPercent)%", 149, y, right - 149, 11.5,
                               .medium, s.valid ? .labelColor : .systemOrange, align: .right, numeric: true, in: list)
            if change.intrinsicContentSize.width > change.frame.width {
                change.stringValue = "\(s.startPercent)%→\(s.endPercent)%"
            }
            let tip = "\(stamp) → \(displayStamp(s.end))\n\(average(s))，\(reasonText(s.reason))，macOS \(s.systemLabel)"
            for field in [start, elapsed, change] { field.toolTip = tip }
        }
        if rows.isEmpty {
            label("尚无亮屏记录", Self.inset, list.bounds.midY - 9, Self.contentWidth, 12,
                  .regular, .secondaryLabelColor, align: .center, in: list)
        }
        scroll.documentView = list
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        divider(footerY)
        button(" 数据文件夹", "folder", "在 Finder 中查看数据", #selector(openDirectory), 8, footerY + 4, 97)
        button(" 打开 CSV", "tablecells", "打开全部记录", #selector(openCSV), Self.width - 100, footerY + 4, 92)
    }

    @objc private func goBack() { page = .overview; build() }
    @objc private func showSettings() { onSettings?() }
    @objc private func showVersions() { page = .versions; build() }
    @objc private func showHistory() {
        page = .history
        build()
        historyScroll?.flashScrollers()
    }
    @objc private func openDirectory() { open(directory) }
    @objc private func openSummary() { open(directory.appendingPathComponent("summary.txt")) }
    @objc private func openCSV() { open(directory.appendingPathComponent("sessions.csv")) }

    private func open(_ url: URL) {
        onDismiss?()
        if !NSWorkspace.shared.open(url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}
