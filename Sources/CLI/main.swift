import Foundation

let args = Array(CommandLine.arguments.dropFirst())
let command = args.first ?? "run"
let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.resolvingSymlinksInPath()
let dataDirectory: URL = {
    if let index = args.firstIndex(of: "--data-dir"), index + 1 < args.count {
        return URL(fileURLWithPath: args[index + 1], isDirectory: true).standardizedFileURL
    }
    let legacy = executable.deletingLastPathComponent().appendingPathComponent("data", isDirectory: true)
    if FileManager.default.fileExists(atPath: legacy.path) && !FileManager.default.fileExists(atPath: applicationData.path) { return legacy }
    return applicationData
}()
setbuf(stdout, nil)
do {
    if command == "install-data" {
        let legacy = executable.deletingLastPathComponent().appendingPathComponent("data", isDirectory: true)
        try migrateData(from: legacy, to: applicationData)
        exit(0)
    }
    if command == "self-test" { try selfTest(); exit(0) }
    guard ["run", "summary", "status", "stop", "backfill-version"].contains(command) else {
        print("用法：battery-monitor [run|summary|status|stop|self-test|backfill-version] [--data-dir 路径]"); exit(2)
    }
    let lock = try MonitorLock(dataDirectory)
    defer { withExtendedLifetime(lock) {} }
    let acquired = lock.acquired
    let pidURL = lock.pidURL
    if command == "status" || command == "stop" {
        if acquired { print("监控未运行"); exit(0) }
        guard let text = try? String(contentsOf: pidURL, encoding: .utf8), let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 1 else {
            fputs("监控持有锁，但 PID 不可读；请稍后重试\n", stderr); exit(1)
        }
        if command == "stop" {
            var buffer = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0,
                  ["MyBattery", "battery-monitor"].contains(URL(fileURLWithPath: String(cString: buffer)).lastPathComponent) else {
                fputs("无法核实监控进程，未发送退出请求。\n", stderr)
                exit(1)
            }
            guard kill(pid, SIGTERM) == 0 else { throw NSError(domain: "无法停止进程", code: Int(errno)) }
            for _ in 0..<100 {
                if try MonitorLock(dataDirectory).acquired { print("监控已停止"); exit(0) }
                usleep(50_000)
            }
            fputs("已发送停止请求，监控仍在退出。\n", stderr)
            exit(1)
        } else {
            print("监控运行中（PID \(pid)）")
            print("当前系统：macOS \(systemRelease.version) (\(systemRelease.build))")
            if let battery = readBattery() { print("当前电量：\(battery.percent)%；\(battery.onBattery ? "电池供电" : "外部电源")；\(screenAwake() ? "亮屏" : "熄屏")") }
            if let data = try? Data(contentsOf: dataDirectory.appendingPathComponent("current.json")), let session = try? JSONDecoder().decode(Session.self, from: data) {
                print("本段截至最近检查点：\(minutes(session.seconds)) 分钟，\(session.startPercent)% → \(session.endPercent)%")
            } else { print("等待电池供电且屏幕亮起") }
        }
        exit(0)
    }
    if command == "summary" { print(try Storage(dataDirectory).summary()); exit(0) }
    guard acquired else { fputs("监控已经运行，请勿重复启动\n", stderr); exit(1) }
    if command == "backfill-version" {
        try Storage(dataDirectory).backfillVersion(); exit(0)
    }
    let monitor = Monitor(try Storage(dataDirectory, repairTail: true))
    monitor.onError = { error in fputs("写入失败：\(error)\n", stderr); exit(1) }
    monitor.onExit = { reason in
        do { try monitor.finish(reason); exit(0) }
        catch { fputs("结束失败：\(error)\n", stderr); exit(1) }
    }
    try monitor.start()
    try lock.publish()
    print("监控已启动，数据目录：\(dataDirectory.path)")
    withExtendedLifetime(lock) { RunLoop.main.run() }
} catch { fputs("错误：\(error.localizedDescription)\n", stderr); exit(1) }
