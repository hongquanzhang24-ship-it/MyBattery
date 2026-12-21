import Foundation

struct Totals {
    var count = 0
    var validCount = 0
    var seconds = 0.0
    var drop = 0

    init(_ sessions: [Session] = []) {
        for session in sessions { add(session) }
    }

    mutating func add(_ session: Session) {
        count += 1
        guard session.valid else { return }
        validCount += 1
        seconds += session.seconds
        drop += session.drop
    }

    var minutesPerPercent: Double? { drop > 0 ? seconds / 60 / Double(drop) : nil }
    var rateText: String {
        minutesPerPercent.map { String(format: "%.2f 分钟/1%%", $0) } ?? "电量变化不足"
    }
}

// A single running subtotal, independent of the ten rows kept for display.
struct ChargeUsage {
    private(set) var start: ChargeStart?
    private(set) var hasChargeBoundary = false
    private(set) var inferred = false
    private(set) var endPercent = 0
    private(set) var screen = Totals()

    var totalDrop: Int { max(0, (start?.percent ?? endPercent) - endPercent) }

    mutating func add(_ session: Session, after previous: Session?) {
        // Older logs and charging while asleep may have no explicit marker.
        // Ignore a lone one-point correction unless AC power was seen.
        let gain = session.startPercent - (previous?.endPercent ?? session.startPercent)
        let likelyCharge = gain >= 2 || (gain > 0 && previous?.reason == "external_power")
        if start == nil || session.chargeStart != nil || likelyCharge {
            start = session.chargeStart ?? ChargeStart(date: session.start, percent: session.startPercent)
            hasChargeBoundary = session.chargeStart != nil || likelyCharge
            inferred = session.chargeStart == nil && likelyCharge
            screen = Totals()
        }
        screen.add(session)
        endPercent = session.endPercent
    }
}

struct Statistics {
    private(set) var all = Totals()
    private(set) var versions: [String: Totals] = [:]
    private(set) var versionOrder: [String] = []
    private(set) var recent: [Session] = []
    private var completedUsage = ChargeUsage()

    func usage(including current: Session? = nil) -> ChargeUsage {
        var result = completedUsage
        if let current, current.id != recent.last?.id {
            result.add(current, after: recent.last)
        }
        return result
    }

    mutating func add(_ s: Session) {
        completedUsage.add(s, after: recent.last)
        all.add(s)
        let version = s.systemLabel
        versions[version, default: Totals()].add(s)
        if versionOrder.first != version {
            versionOrder.removeAll { $0 == version }
            versionOrder.insert(version, at: 0)
        }
        if recent.count == 10 { recent.removeFirst() }
        recent.append(s)
    }
}
