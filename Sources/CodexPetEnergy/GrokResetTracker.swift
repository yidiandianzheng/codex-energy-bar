import Foundation

/// Records observations, never a promise that a scheduled reset has happened.
/// The identity supplied by the client is a safe hash; no credentials are stored.
final class GrokResetTracker {
    static let defaultsKey = "energy-grok-reset-observation-v1"

    private struct Snapshot: Codable {
        let identity: String
        let observedAt: Date
        let cycleStart: Date?
        let cycleEnd: Date
        let remainingPercent: Int?
        let status: String?
    }

    private let defaults: UserDefaults
    private let key: String
    private var previous: Snapshot?

    init(defaults: UserDefaults = .standard, key: String = GrokResetTracker.defaultsKey) {
        self.defaults = defaults
        self.key = key
        if let data = defaults.data(forKey: key),
           let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
           Self.isValid(snapshot) {
            previous = snapshot
        }
    }

    /// A fresh successful sample can confirm a new billing cycle only after
    /// the previous cycle ended. A quota increase alone has an unknown cause.
    func observe(_ reading: BalanceReading, now: Date = .now) -> String? {
        guard reading.id == BalanceProvider.grokbot.id,
              case .ok = reading.state, reading.isFresh(at: now),
              let identity = reading.sourceIdentity, !identity.isEmpty,
              let observedAt = reading.updatedAt,
              let end = reading.billingCycleEnd,
              Self.validDate(observedAt), Self.validDate(end) else { return nil }
        let start = reading.billingCycleStart
        if let start, !Self.validDate(start) || start >= end || start > observedAt { return nil }

        let percent = reading.percent.flatMap { (0...100).contains($0) ? $0 : nil }
        var status: String?
        if let old = previous, old.identity == identity {
            // Old callbacks, repeated observations and cycle regressions cannot
            // replace a newer baseline or confirm a reset.
            guard observedAt > old.observedAt, end >= old.cycleEnd else { return nil }
            if let start, let oldStart = old.cycleStart, start < oldStart { return nil }
            let bothStarts = start.flatMap { current in old.cycleStart.map { (current, $0) } }
            let sameCycle = end == old.cycleEnd && (bothStarts.map { $0.0 == $0.1 } ?? true)
            // Percentages are displayed as integers; at least one whole point
            // is required, so rounding noise below display precision is ignored.
            let rose = old.remainingPercent.flatMap { before in percent.map { $0 - before >= 1 } } ?? false
            if end > old.cycleEnd, bothStarts.map({ $0.0 > $0.1 }) ?? true,
               observedAt >= old.cycleEnd, end > observedAt {
                status = rose ? "已观测到周期重置" : "已观测到周期更新"
            } else if sameCycle {
                if rose {
                    status = "检测到额度回升，原因待确认"
                } else if observedAt < end || old.status == "检测到额度回升，原因待确认" {
                    status = old.status
                }
                // Once this cycle ends, its old confirmation cannot describe
                // the next recovery. An unchanged boundary awaits new evidence.
            }
            // An early schedule change establishes a new baseline but cannot
            // carry a reset claim from the previous schedule into this cycle.
        }

        let snapshot = Snapshot(identity: identity, observedAt: observedAt,
                                cycleStart: start, cycleEnd: end,
                                remainingPercent: percent, status: status)
        previous = snapshot
        if let data = try? JSONEncoder().encode(snapshot) { defaults.set(data, forKey: key) }
        return status
    }

    private static func validDate(_ value: Date) -> Bool { value.timeIntervalSince1970.isFinite }

    private static func isValid(_ snapshot: Snapshot) -> Bool {
        !snapshot.identity.isEmpty && validDate(snapshot.observedAt)
            && validDate(snapshot.cycleEnd)
            && (snapshot.cycleStart.map {
                validDate($0) && $0 < snapshot.cycleEnd && $0 <= snapshot.observedAt
            } ?? true)
            && (snapshot.remainingPercent.map { (0...100).contains($0) } ?? true)
            && (snapshot.status.map {
                ["已观测到周期重置", "已观测到周期更新", "检测到额度回升，原因待确认"].contains($0)
            } ?? true)
    }
}
