import Foundation

// Called by the installer with both monitors stopped. Publish the data only
// after the copy has been checked. Never merge or overwrite existing histories.
func migrateData(from legacy: URL, to target: URL) throws {
    let fm = FileManager.default
    func fail(_ message: String) -> NSError {
        NSError(domain: "MyBattery", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
    let sourceExists = fm.fileExists(atPath: legacy.path)
    if let _ = try? fm.destinationOfSymbolicLink(atPath: legacy.path) {
        guard sourceExists, legacy.resolvingSymlinksInPath().standardizedFileURL.path == target.resolvingSymlinksInPath().standardizedFileURL.path
        else { throw fail("原数据链接指向其他位置，请核对后再安装。") }
        return
    }
    if !sourceExists {
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: legacy, withDestinationURL: target)
        return
    }
    let originalLock = try MonitorLock(legacy)
    defer { withExtendedLifetime(originalLock) {} }
    guard originalLock.acquired else { throw fail("旧监控仍在运行，请先停止监控。") }
    guard !fm.fileExists(atPath: target.path) else {
        throw fail("两个数据目录均已存在，未合并或覆盖任何记录。")
    }
    let parent = target.deletingLastPathComponent()
    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
    let staged = parent.appendingPathComponent(".MyBattery-\(UUID().uuidString)")
    try fm.copyItem(at: legacy, to: staged)
    let copyLock = try MonitorLock(staged)
    defer { withExtendedLifetime(copyLock) {} }
    guard copyLock.acquired else { throw fail("无法锁定迁移副本。") }
    for file in ["sessions.jsonl", "sessions.csv", "summary.txt", "current.json"] {
        let original = legacy.appendingPathComponent(file).path
        if fm.fileExists(atPath: original), !fm.contentsEqual(atPath: original, andPath: staged.appendingPathComponent(file).path) {
            throw fail("校验 \(file) 失败，原数据未改动。")
        }
    }
    let count = try Storage(staged).stats.all.count
    let backup = legacy.deletingLastPathComponent().appendingPathComponent("data.before-app-\(Int(Date().timeIntervalSince1970))")
    try fm.moveItem(at: staged, to: target)
    do {
        try fm.moveItem(at: legacy, to: backup)
        do { try fm.createSymbolicLink(at: legacy, withDestinationURL: target) }
        catch { try fm.moveItem(at: backup, to: legacy); throw error }
    } catch {
        try fm.moveItem(at: target, to: staged)
        throw error
    }
    print("已校验并迁移 \(count) 段记录。原始备份位于 \(backup.path)")
}
