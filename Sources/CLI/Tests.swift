import Foundation

func selfTest() throws {
    func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() { fputs("FAIL: \(message)\n", stderr); exit(1) }
    }
    var t = Tracker()
    let date = Date(timeIntervalSince1970: 0)
    t.begin(Battery(percent: 85, onBattery: true), date: date, uptime: 100)
    t.sample(Battery(percent: 76, onBattery: true), date: date.addingTimeInterval(5400), uptime: 5500)
    let first = t.finish("screen_sleep")!
    check(first.seconds == 5400 && first.drop == 9 && first.valid, "时长和掉电")
    check(first.osVersion == systemRelease.version && first.osBuild == systemRelease.build, "新记录自动带上系统版本和构建号")
    check(t.finish("external_power") == nil, "重复结束不会产生重复记录")
    check(Totals([first]).minutesPerPercent == 10, "单段平均")
    var second = first; second.seconds = 1800; second.startPercent = 70; second.endPercent = 66
    check(abs(Totals([first, second]).minutesPerPercent! - 120.0 / 13) < 0.00001, "按总时长和总掉电加权")
    t.begin(Battery(percent: 80, onBattery: true), date: date, uptime: 9000)
    t.sample(Battery(percent: 81, onBattery: true), date: date, uptime: 9060)
    t.sample(Battery(percent: 79, onBattery: true), date: date, uptime: 9120)
    let increased = t.finish("external_power")!
    check(!increased.valid && Totals([increased]).seconds == 0, "电量回升后即使净下降也排除")
    var zero = first; zero.endPercent = zero.startPercent
    check(Totals([zero]).minutesPerPercent == nil, "零掉电不除零")
    check(Totals([first, zero]).seconds == 10800, "零掉电段参与累计时长")
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Storage(dir)
    try store.append(first)
    try store.checkpoint(first)
    let recovered = try Storage(dir); try recovered.recover()
    check(recovered.stats.all.count == 1, "崩溃恢复按 ID 去重")
    second.id = UUID().uuidString
    try recovered.checkpoint(second)
    let again = try Storage(dir); try again.recover(); try again.render()
    check(again.stats.all.count == 2 && again.stats.recent.last!.reason == "interrupted", "异常记录恢复")
    check(!again.stats.recent.last!.valid, "异常记录不纳入均值")
    let csv = try String(contentsOf: dir.appendingPathComponent("sessions.csv"), encoding: .utf8)
    check(csv.contains("screen_sleep") && csv.contains("interrupted"), "CSV 持久化")
    let jsonl = dir.appendingPathComponent("sessions.jsonl")
    let handle = try FileHandle(forWritingTo: jsonl); try handle.seekToEnd()
    try handle.write(contentsOf: Data("{broken".utf8)); try handle.close()
    let repaired = try Storage(dir, repairTail: true)
    check(repaired.stats.all.count == 2, "恢复尾部写入不完整的日志")
    var noNewline = try Data(contentsOf: jsonl)
    noNewline.removeLast()
    try noNewline.write(to: jsonl)
    let completeTail = try Storage(dir, repairTail: true)
    var third = first; third.id = UUID().uuidString
    try completeTail.append(third)
    let reread = try Storage(dir)
    check(reread.stats.all.count == 3, "完整尾行缺少换行时仍可追加")
    // Legacy files must decode without inventing an OS version.
    var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(first)) as! [String: Any]
    legacy.removeValue(forKey: "osVersion"); legacy.removeValue(forKey: "osBuild")
    let legacyData = try JSONSerialization.data(withJSONObject: legacy)
    let old = try JSONDecoder().decode(Session.self, from: legacyData)
    check(old.osVersion == nil && old.osBuild == nil, "旧格式兼容，缺失版本保持未知")
    let migrationDir = dir.appendingPathComponent("migration")
    let migration = try Storage(migrationDir)
    try migration.append(old)
    var labelled = first; labelled.id = UUID().uuidString
    labelled.osVersion = "99.0"; labelled.osBuild = "TEST"
    try migration.append(labelled); try migration.checkpoint(old)
    try migration.backfillVersion()
    let migrated = try Storage(migrationDir)
    check(migrated.stats.recent[0].osVersion == systemRelease.version, "补全历史版本")
    check(migrated.stats.recent[1].osVersion == "99.0" && migrated.stats.recent[1].osBuild == "TEST", "保留已标注的其他系统版本")
    check(migrated.stats.recent[0].id == old.id && migrated.stats.recent[0].seconds == old.seconds, "迁移保持原始测量数据")
    let active = try JSONDecoder().decode(Session.self, from: Data(contentsOf: migration.currentURL))
    check(active.osBuild == systemRelease.build, "补全检查点版本")
    check(migrated.summary().contains("macOS 99.0 (TEST)"), "按版本分别汇总")
    let backedUp = try FileManager.default.contentsOfDirectory(at: migrationDir.appendingPathComponent("backups"), includingPropertiesForKeys: nil)
    let backupData = try Data(contentsOf: backedUp[0].appendingPathComponent("sessions.jsonl"))
    let backupOld = try JSONDecoder().decode(Session.self, from: Data(backupData.split(separator: 10)[0]))
    check(backupOld.osVersion == nil, "备份保留迁移前原始记录")
    try migrated.backfillVersion()
    let twice = try Storage(migrationDir)
    check(twice.stats.all.count == 2 && twice.stats.recent[1].osBuild == "TEST", "重复迁移不重复记录或覆盖已知版本")
    // Storage and the event loop cooperate without a real power source in these tests.
    let eventDir = dir.appendingPathComponent("events")
    let events = try Storage(eventDir)
    try events.recover()
    let monitor = Monitor(events)
    let on = Battery(percent: 65, onBattery: true)
    let next = Battery(percent: 64, onBattery: true)
    let ac = Battery(percent: 64, onBattery: false)
    let instant = Date()
    try monitor.record(ac, screenOn: true, now: instant, uptime: 1)
    try monitor.record(on, screenOn: false, now: instant, uptime: 2)
    check(monitor.tracker.current == nil, "接电、熄屏不记录")
    try monitor.record(on, screenOn: true, now: instant, uptime: 10)
    let initial = try Data(contentsOf: events.currentURL)
    try monitor.record(on, screenOn: true, now: instant, uptime: 30)
    let unchanged = try Data(contentsOf: events.currentURL)
    check(initial == unchanged, "重复通知跳过检查点")
    try monitor.record(on, screenOn: true, checkpoint: true, now: instant, uptime: 70)
    let checkpoint = try Data(contentsOf: events.currentURL)
    check(checkpoint != initial, "定时检查点")
    try monitor.record(next, screenOn: true, now: instant, uptime: 80)
    let changed = try Data(contentsOf: events.currentURL)
    check(changed != checkpoint, "电量变化立即更新")
    try monitor.record(ac, screenOn: true, now: instant, uptime: 190)
    check(events.stats.all.minutesPerPercent == 3 && events.stats.recent.last?.reason == "external_power", "接电结束当前段")
    check(!FileManager.default.fileExists(atPath: events.currentURL.path), "结束移除检查点")
    let csvURL = eventDir.appendingPathComponent("sessions.csv")
    let firstCSV = try Data(contentsOf: csvURL)
    let firstFile = try FileManager.default.attributesOfItem(atPath: csvURL.path)[.systemFileNumber] as? NSNumber
    try monitor.record(on, screenOn: true, uptime: 200)
    try monitor.record(on, screenOn: false, reason: "system_sleep", uptime: 260)
    try monitor.record(on, screenOn: false, uptime: 270)
    try monitor.record(next, screenOn: true, uptime: 300)
    try monitor.record(nil, screenOn: true, uptime: 320)
    check(events.stats.all.validCount == 2 && events.stats.all.count == 3 && events.stats.all.seconds == 240, "休眠、重复通知、电池不可用")
    let fullCSV = try Data(contentsOf: csvURL)
    let secondFile = try FileManager.default.attributesOfItem(atPath: csvURL.path)[.systemFileNumber] as? NSNumber
    check(fullCSV.starts(with: firstCSV) && firstFile == secondFile, "CSV 只追加新记录")
    try firstCSV.write(to: csvURL)
    let rebuilt = try Storage(eventDir)
    try rebuilt.recover()
    let fixedCSV = try Data(contentsOf: csvURL)
    check(fixedCSV == fullCSV, "意外中断后从 JSONL 修复 CSV")
    var history = Statistics()
    for i in 0..<15 {
        var item = first
        item.id = String(i)
        history.add(item)
    }
    check(history.all.count == 15 && history.recent.map(\.id) == (5..<15).map(String.init), "仅保留最近十段明细，汇总覆盖全部历史")
    check(history.versions[first.systemLabel]?.count == 15, "版本对比覆盖全部历史")
    let target = dir.appendingPathComponent("support", isDirectory: true)
    let before = try Data(contentsOf: eventDir.appendingPathComponent("sessions.jsonl"))
    try migrateData(from: eventDir, to: target)
    try migrateData(from: eventDir, to: target)
    let copied = try Data(contentsOf: target.appendingPathComponent("sessions.jsonl"))
    check(before == copied, "原始数据无损迁移")
    let originalLock = try MonitorLock(eventDir)
    let targetLock = try MonitorLock(target)
    check(originalLock.acquired && !targetLock.acquired, "数据链接和应用目录共用进程锁")
    let other = dir.appendingPathComponent("other")
    _ = try Storage(other)
    do {
        try migrateData(from: other, to: target)
        check(false, "已有历史必须拒绝覆盖")
    } catch { /* expected */ }
    // Charge cycles span sleep, app restarts and more than ten sessions.
    let cycleDir = dir.appendingPathComponent("charge-test")
    let cycleStore = try Storage(cycleDir)
    let cycles = Monitor(cycleStore)
    func feed(_ level: Int, _ time: Double, ac: Bool = false, charging: Bool = false, awake: Bool = true) throws {
        let power = Battery(percent: level, onBattery: !ac, isCharging: charging)
        try cycles.record(power, screenOn: awake, now: date.addingTimeInterval(time), uptime: time)
    }
    func live() -> ChargeUsage { cycleStore.stats.usage(including: cycles.tracker.current) }
    try feed(60, 0)
    check(live().screen.minutesPerPercent == nil && !live().hasChargeBoundary, "首次运行无充电历史")
    try feed(55, 600, ac: true)
    try feed(55, 700)
    try feed(53, 1300, awake: false)
    check(live().screen.seconds == 1200 && live().totalDrop == 7, "接电但未充电时不清零")
    try feed(53, 1400, ac: true, charging: true, awake: false)
    try feed(90, 1500, ac: true, awake: false)
    check(live().totalDrop == 7, "充电中保留上轮结果")
    try feed(90, 1600, awake: false)
    try feed(88, 1900)
    check(live().screen.minutesPerPercent == nil, "待机掉电不计入每格电时长")
    try feed(85, 2500)
    let activeUsage = live()
    check(activeUsage.hasChargeBoundary && !activeUsage.inferred && activeUsage.start?.percent == 90, "熄屏拔电保留起始电量")
    check(activeUsage.screen.seconds == 600 && activeUsage.totalDrop == 5 && activeUsage.screen.drop == 3, "亮屏耗电和待机分开")
    check(activeUsage.screen.minutesPerPercent == 10.0 / 3 && live().screen.count == 1, "每 1% 亮屏分钟数和重复刷新")
    try feed(85, 2500, awake: false)
    try feed(81, 5500)
    try feed(81, 6100, awake: false)
    check(live().screen.seconds == 1200 && live().screen.minutesPerPercent == 20.0 / 3 && live().totalDrop == 9, "不累计休眠时长，零掉电段参与加权")
    let loaded = try Storage(cycleDir)
    let restored = loaded.stats.usage()
    check(restored.start?.percent == 90 && restored.totalDrop == 9 && restored.screen.seconds == 1200 && !restored.inferred, "重启从历史恢复充电标记")
    try feed(81, 6200, ac: true, awake: false)
    try feed(84, 6300, ac: true, awake: false)
    try feed(84, 6400)
    check(live().screen.seconds == 0 && live().start?.percent == 84, "接电期间实际涨电，部分充电也开启新一轮")
    var oldStats = Statistics()
    var oldEnd = first
    oldEnd.reason = "external_power"
    oldStats.add(oldEnd)
    for i in 0..<15 {
        var sample = first
        sample.id = "old-\(i)"
        sample.startPercent = 90 - i
        sample.endPercent = sample.startPercent - 1
        sample.seconds = 300
        oldStats.add(sample)
    }
    let historical = oldStats.usage()
    check(historical.inferred && historical.screen.count == 15 && historical.totalDrop == 15 && historical.screen.minutesPerPercent == 5, "旧记录推断充电，累计不限最近十段")
    var correction = first
    correction.startPercent = 76
    correction.endPercent = 76
    correction.increased = true
    oldStats.add(correction)
    check(oldStats.usage().screen.validCount == 15 && oldStats.usage().screen.seconds == 4500, "单格修正不误重置，异常记录不计入亮屏均值")
    print("PASS：统计、充电周期、累计亮屏与每 1% 亮屏分钟数、恢复、旧格式、版本分组、电源切换、检查点去重、CSV 增量与修复、最近记录、安装迁移与互斥")
}
