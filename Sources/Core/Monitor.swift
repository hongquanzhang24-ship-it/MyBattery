import AppKit
import IOKit.ps

let applicationData = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("MyBattery", isDirectory: true)

final class MonitorLock {
    let acquired: Bool
    let pidURL: URL
    private let descriptor: Int32

    init(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pidURL = directory.appendingPathComponent("monitor.pid")
        let path = directory.appendingPathComponent("monitor.lock").path
        descriptor = open(path, O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        acquired = flock(descriptor, LOCK_EX | LOCK_NB) == 0
        if !acquired && errno != EWOULDBLOCK {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    func publish() throws {
        precondition(acquired)
        try "\(getpid())\n".write(to: pidURL, atomically: true, encoding: .utf8)
    }
    deinit { close(descriptor) }
}

// Both front ends use the same main run loop. Only a live session or missing
// power notifications require a periodic wakeup.
final class Monitor {
    let storage: Storage
    private(set) var tracker = Tracker()
    private(set) var lastBattery: Battery?
    private var sawCharging = false
    private var pendingCharge: ChargeStart?
    private var awake = screenAwake()
    private var sleeping = false
    private var stopped = false
    private var observers: [NSObjectProtocol] = []
    private var signals: [DispatchSourceSignal] = []
    private var timer: Timer?
    private let checkpointInterval: TimeInterval = 60
    private var powerSource: CFRunLoopSource?
    var onChange: ((_ statusChanged: Bool) -> Void)?
    var onExit: ((String) -> Void)?
    var onError: ((Error) -> Void)?

    init(_ storage: Storage) { self.storage = storage }

    // Feed the exact same transitions from notifications and deterministic tests.
    func record(_ battery: Battery?, screenOn: Bool, reason: String? = nil,
                checkpoint: Bool = false, now: Date = Date(),
                uptime: Double = ProcessInfo.processInfo.systemUptime) throws {
        let changed = lastBattery != battery
        // External power alone can mean pass-through power with no charging.
        // Keep the unplug reading even if the display is off until the next session.
        if let battery {
            let previous = lastBattery?.percent ?? storage.stats.recent.last?.endPercent
            let gained = battery.percent > (previous ?? battery.percent)
            if !battery.onBattery {
                if battery.isCharging || gained { sawCharging = true }
            } else if sawCharging || (lastBattery?.onBattery == false && gained) {
                pendingCharge = ChargeStart(date: now, percent: battery.percent)
                sawCharging = false
            }
        }
        lastBattery = battery
        tracker.sample(battery, date: now, uptime: uptime)
        let end: String?
        if let reason { end = reason }
        else if battery == nil { end = "battery_unavailable" }
        else if battery?.onBattery == false { end = "external_power" }
        else if !screenOn { end = "screen_sleep" }
        else { end = nil }

        if let end {
            if let session = tracker.finish(end) {
                try storage.append(session)
                try storage.checkpoint(nil)
            }
        } else if let battery {
            let beginning = tracker.current == nil
            if beginning {
                tracker.begin(battery, date: now, uptime: uptime)
                tracker.current?.chargeStart = pendingCharge
                pendingCharge = nil
            }
            if beginning || changed || checkpoint { try storage.checkpoint(tracker.current) }
        }
    }

    private func update(reason: String? = nil, checkpoint: Bool = false) {
        guard !stopped else { return }
        let oldBattery = lastBattery
        let wasTracking = tracker.current != nil
        do {
            try record(readBattery(), screenOn: awake && !sleeping, reason: reason, checkpoint: checkpoint)
        } catch {
            stopped = true
            timer?.invalidate()
            onError?(error)
            return
        }
        let tracking = tracker.current != nil
        let powerChanged = oldBattery != lastBattery
        if tracking && wasTracking && powerChanged && !checkpoint {
            // The power event just saved a fresh checkpoint. Start the next minute here.
            timer?.fireDate = Date(timeIntervalSinceNow: checkpointInterval)
        }
        scheduleTimer()
        let statusChanged = powerChanged || wasTracking != tracking
        if statusChanged || (checkpoint && tracking) { onChange?(statusChanged) }
    }

    private func scheduleTimer() {
        let needed = !sleeping && (tracker.current != nil || powerSource == nil || lastBattery == nil)
        guard needed != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard needed else { return }
        let tick = Timer(timeInterval: checkpointInterval, repeats: true) { [weak self] _ in
            self?.refresh(checkpoint: true)
        }
        tick.tolerance = 10
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
    }

    func refresh(checkpoint: Bool = false) {
        awake = screenAwake()
        update(checkpoint: checkpoint)
    }

    func finish(_ reason: String) throws {
        guard !stopped else { return }
        stopped = true
        timer?.invalidate()
        if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
        for token in observers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        for signal in signals { signal.cancel() }
        try record(readBattery(), screenOn: false, reason: reason)
    }

    func start() throws {
        try storage.recover()
        let center = NSWorkspace.shared.notificationCenter
        func observe(_ name: NSNotification.Name, _ block: @escaping (Monitor) -> Void) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                if let self { block(self) }
            })
        }
        observe(NSWorkspace.screensDidSleepNotification) { $0.awake = false; $0.update(reason: "screen_sleep") }
        observe(NSWorkspace.screensDidWakeNotification) { $0.awake = true; $0.sleeping = false; $0.update() }
        observe(NSWorkspace.willSleepNotification) { $0.sleeping = true; $0.update(reason: "system_sleep") }
        observe(NSWorkspace.didWakeNotification) { $0.sleeping = false; $0.refresh() }
        observe(NSWorkspace.willPowerOffNotification) { $0.onExit?("shutdown") }
        powerSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<Monitor>.fromOpaque(context).takeUnretainedValue().update()
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        else { fputs("电源事件监听不可用，已切换到每分钟检查。\n", stderr) }
        for sig in [SIGINT, SIGTERM, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in self?.onExit?("stopped") }
            source.resume()
            signals.append(source)
        }
        update()
    }
}
