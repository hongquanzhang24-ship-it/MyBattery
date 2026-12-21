import Foundation

// JSONL is authoritative. The monitor keeps only totals and recent records.
final class Storage {
    private let encoder = JSONEncoder()
    let directory: URL
    private(set) var stats = Statistics()
    private var jsonURL: URL { directory.appendingPathComponent("sessions.jsonl") }
    private var csvURL: URL { directory.appendingPathComponent("sessions.csv") }
    private var summaryURL: URL { directory.appendingPathComponent("summary.txt") }
    var currentURL: URL { directory.appendingPathComponent("current.json") }
    private let header = "\u{FEFF}id,start_time,end_time,duration_minutes,start_percent,end_percent,drop_percent,minutes_per_percent,end_reason,valid,os_version,os_build\n"
    private var checkpointAlreadySaved = false

    init(_ directory: URL, repairTail: Bool = false) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let currentID = (try? Data(contentsOf: currentURL)).flatMap { try? JSONDecoder().decode(Session.self, from: $0).id }
        try readRecords(repairTail: repairTail) { session in
            stats.add(session)
            if currentID == session.id { checkpointAlreadySaved = true }
        }
    }

    private func readRecords(repairTail: Bool = false, _ visit: (Session) -> Void) throws {
        guard FileManager.default.fileExists(atPath: jsonURL.path) else { return }
        let data = try Data(contentsOf: jsonURL, options: .mappedIfSafe)
        let decoder = JSONDecoder()
        var start = data.startIndex
        while start < data.endIndex {
            let end = data[start...].firstIndex(of: 10) ?? data.endIndex
            if start < end {
                do { visit(try decoder.decode(Session.self, from: data[start..<end])) }
                catch {
                    guard end == data.endIndex else { throw error }
                    if repairTail {
                        let backup = directory.appendingPathComponent("sessions-damaged-\(UUID().uuidString).jsonl")
                        try data.write(to: backup, options: .atomic)
                        try data.prefix(start).write(to: jsonURL, options: .atomic)
                    }
                    return
                }
            }
            start = end + 1
        }
        if repairTail, !data.isEmpty, data.last != 10 { try appendLine(Data([10]), to: jsonURL) }
    }

    func checkpoint(_ session: Session?) throws {
        if let s = session { try encoder.encode(s).write(to: currentURL, options: .atomic) }
        else if FileManager.default.fileExists(atPath: currentURL.path) { try FileManager.default.removeItem(at: currentURL) }
    }

    func recover() throws {
        // A crash can fall between syncing JSONL, exporting CSV and clearing the checkpoint.
        if !csvIsCurrent() { try render() }
        else if !FileManager.default.fileExists(atPath: summaryURL.path) ||
                    modificationDate(summaryURL) < modificationDate(jsonURL) {
            try writeSummary()
        }
        guard FileManager.default.fileExists(atPath: currentURL.path) else { return }
        var s = try JSONDecoder().decode(Session.self, from: Data(contentsOf: currentURL))
        s.reason = "interrupted"
        if !checkpointAlreadySaved && stats.recent.last?.id != s.id { try append(s) }
        try checkpoint(nil)
    }

    private func appendLine(_ line: Data, to url: URL) throws {
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
        if url == jsonURL { try handle.synchronize() }
    }

    func append(_ s: Session) throws {
        var line = try encoder.encode(s)
        line.append(10)
        try appendLine(line, to: jsonURL)
        stats.add(s)
        if FileManager.default.fileExists(atPath: csvURL.path) {
            try appendLine(Data(csvRow(s).utf8), to: csvURL)
            try writeSummary()
        } else { try render() }
    }

    private func csvRow(_ s: Session) -> String {
        let rate = s.valid && s.drop > 0 ? String(format: "%.4f", s.seconds / 60 / Double(s.drop)) : ""
        return "\(s.id),\(stamp(s.start)),\(stamp(s.end)),\(minutes(s.seconds)),\(s.startPercent),\(s.endPercent),\(s.drop),\(rate),\(s.reason),\(s.valid),\(s.osVersion ?? ""),\(s.osBuild ?? "")\n"
    }

    private func modificationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    private func csvIsCurrent() -> Bool {
        guard let file = try? FileHandle(forReadingFrom: csvURL) else { return false }
        defer { try? file.close() }
        do {
            let size = try file.seekToEnd()
            let tail = Data((stats.recent.last.map(csvRow) ?? header).utf8)
            guard size >= tail.count else { return false }
            try file.seek(toOffset: size - UInt64(tail.count))
            return try file.read(upToCount: tail.count) == tail
        } catch { return false }
    }

    private func writeSummary() throws {
        try summary().write(to: summaryURL, atomically: true, encoding: .utf8)
    }

    func render() throws {
        var csv = header
        try readRecords { csv += csvRow($0) }
        try csv.write(to: csvURL, atomically: true, encoding: .utf8)
        try writeSummary()
    }

    func summary() -> String {
        let total = stats.all
        var text = "电池亮屏使用统计\n更新时间：\(displayStamp(Date()))\n已完成记录：\(total.count) 段，有效 \(total.validCount) 段\n累计有效使用：\(minutes(total.seconds)) 分钟\n累计掉电：\(total.drop) 个百分点\n平均每掉 1%：\(total.rateText)\n\n按系统版本统计：\n"
        for label in stats.versions.keys.sorted() {
            guard let totals = stats.versions[label] else { continue }
            text += "macOS \(label) | 有效 \(totals.validCount)/\(totals.count) 段 | \(minutes(totals.seconds)) 分钟 | 掉电 \(totals.drop)% | \(totals.rateText)\n"
        }
        text += "\n最近 10 次（当前进行中的记录不计入汇总）：\n"
        for s in stats.recent.reversed() {
            text += "\(displayStamp(s.start)) → \(displayStamp(s.end)) | \(minutes(s.seconds)) 分钟 | \(s.startPercent)% → \(s.endPercent)% | \(average(s)) | \(reasonText(s.reason)) | macOS \(s.systemLabel)\n"
        }
        return text
    }

    #if CLI
    // Explicit, one-time operation under the same lock as the monitor.
    // Only run when the user knows all unlabelled records belong to the current OS.
    func backfillVersion() throws {
        guard systemRelease.build != "unknown" else {
            throw NSError(domain: "无法读取系统构建号，未修改历史记录", code: 1)
        }
        let backup = directory.appendingPathComponent("backups/version-backfill-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        for name in ["sessions.jsonl", "sessions.csv", "summary.txt", "current.json"] {
            let source = directory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: source.path) {
                try FileManager.default.copyItem(at: source, to: backup.appendingPathComponent(name))
            }
        }
        func fill(_ s: inout Session) {
            if s.osVersion == nil { s.osVersion = systemRelease.version }
            if s.osBuild == nil { s.osBuild = systemRelease.build }
        }
        var sessions: [Session] = []
        try readRecords { sessions.append($0) }
        let count = sessions.filter { $0.osVersion == nil || $0.osBuild == nil }.count
        for index in sessions.indices { fill(&sessions[index]) }
        let e = JSONEncoder()
        var data = Data()
        for s in sessions { data.append(try e.encode(s)); data.append(10) }
        try data.write(to: directory.appendingPathComponent("sessions.jsonl"), options: .atomic)
        if FileManager.default.fileExists(atPath: currentURL.path) {
            var s = try JSONDecoder().decode(Session.self, from: Data(contentsOf: currentURL))
            fill(&s); try checkpoint(s)
        }
        stats = Statistics()
        for s in sessions { stats.add(s) }
        try render()
        print("已补全 \(count) 段记录：macOS \(systemRelease.version) (\(systemRelease.build))")
        print("原始数据备份：\(backup.path)")
    }
    #endif
}
