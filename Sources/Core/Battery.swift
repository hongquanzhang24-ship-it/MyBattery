import Foundation
import AppKit
import CoreGraphics
import IOKit.ps
import Darwin

// All event handling and file writes run on the main thread.
struct Battery: Equatable {
    let percent: Int
    let onBattery: Bool
    var isCharging = false
}
func readBattery() -> Battery? {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
    for source in sources {
        guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
              d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let current = d[kIOPSCurrentCapacityKey] as? Int,
              let maximum = d[kIOPSMaxCapacityKey] as? Int, maximum > 0,
              let state = d[kIOPSPowerSourceStateKey] as? String else { continue }
        return Battery(percent: min(100, max(0, Int((Double(current) * 100 / Double(maximum)).rounded()))),
                       onBattery: state == kIOPSBatteryPowerValue,
                       isCharging: d[kIOPSIsChargingKey] as? Bool ?? false)
    }
    return nil
}
func screenAwake() -> Bool {
    var displays = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    guard CGGetOnlineDisplayList(32, &displays, &count) == .success else { return false }
    return displays.prefix(Int(count)).contains { CGDisplayIsActive($0) != 0 && CGDisplayIsAsleep($0) == 0 }
}
let iso: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.timeZone = .current
    return formatter
}()
func stamp(_ date: Date) -> String { iso.string(from: date) }
let displayDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = .current
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return formatter
}()
func displayStamp(_ date: Date) -> String { displayDateFormatter.string(from: date) }

// Read once per process; a system update requires restarting the monitor.
let systemRelease: (version: String, build: String) = {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    let version = "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion == 0 ? "" : ".\(v.patchVersion)")
    var size = 0
    guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 0 else {
        return (version, "unknown")
    }
    var buffer = [CChar](repeating: 0, count: size)
    guard sysctlbyname("kern.osversion", &buffer, &size, nil, 0) == 0 else { return (version, "unknown") }
    return (version, String(cString: buffer))
}()

struct ChargeStart: Codable {
    let date: Date
    let percent: Int
}

struct Session: Codable {
    var id = UUID().uuidString
    var start: Date
    var end: Date
    var seconds: Double = 0
    var startPercent: Int
    var endPercent: Int
    var reason = "tracking"
    var increased = false
    // Optional so old files remain readable; missing versions are never silently guessed.
    var osVersion: String? = nil
    var osBuild: String? = nil
    // Only set on the first battery session after observed charging.
    var chargeStart: ChargeStart? = nil
    var systemLabel: String {
        "\(osVersion ?? "未知版本") (\(osBuild ?? "未知构建号"))"
    }
    var drop: Int { startPercent - endPercent }
    var valid: Bool { !increased && drop >= 0 && reason != "interrupted" && reason != "battery_unavailable" }
}
struct Tracker {
    var current: Session?
    var beganUptime: Double = 0
    mutating func begin(_ b: Battery, date: Date, uptime: Double) {
        current = Session(start: date, end: date, startPercent: b.percent, endPercent: b.percent)
        current?.osVersion = systemRelease.version
        current?.osBuild = systemRelease.build
        beganUptime = uptime
    }
    mutating func sample(_ b: Battery?, date: Date, uptime: Double) {
        guard var s = current else { return }
        if let b = b { s.increased = s.increased || b.percent > s.endPercent; s.endPercent = b.percent }
        s.end = date; s.seconds = max(0, uptime - beganUptime); current = s
    }
    mutating func finish(_ reason: String) -> Session? {
        guard var s = current else { return nil }
        s.reason = reason; current = nil; return s
    }
}
func reasonText(_ reason: String) -> String {
    ["screen_sleep": "熄屏", "system_sleep": "系统睡眠", "external_power": "接入电源",
     "stopped": "手动停止", "shutdown": "退出登录或关机", "interrupted": "异常中断",
     "battery_unavailable": "电池数据不可用", "tracking": "统计中"][reason] ?? reason
}
func minutes(_ seconds: Double) -> String { String(format: "%.2f", seconds / 60) }
func average(_ s: Session) -> String {
    if !s.valid { return "异常记录，不计入均值" }
    if s.drop == 0 { return "电量变化不足" }
    return String(format: "%.2f 分钟/1%%", s.seconds / 60 / Double(s.drop))
}

