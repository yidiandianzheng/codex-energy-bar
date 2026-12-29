import Foundation

/// 一次预告有独立的提前提醒和临近提醒。只接受雷达已经核实过的读数。
struct ResetAlarmEvent {
    let key: String
    let target: Date?
    let headline: String
    let detail: String
    let source: String
    let checkedAt: Date
    var expiresAt: Date { min(target ?? .distantFuture, checkedAt.addingTimeInterval(1800)) }

    static func current(_ snapshot: ResetRadarSnapshot, now: Date) -> Self? {
        let age = now.timeIntervalSince(snapshot.checkedAt)
        guard (-300..<1800).contains(age) else { return nil }
        let target = snapshot.countdownTarget(now: now)
        if let target, target <= now { return nil }
        guard target != nil || snapshot.alert(now: now) != nil else { return nil }
        let percent = snapshot.alertPercentText(now: now).map { " · " + $0 } ?? ""
        let headline: String
        let detail: String
        let key: String
        let source: String
        if let target {
            key = "scheduled-" + String(Int(target.timeIntervalSince1970 / 60))
            let time = ResetRadarSources.beijing(target)
            // 24 小时综合模型还包括新增存储卡，不能当作某次定时重置的命中率。
            let sameWindow = snapshot.commitmentSignal(now: now)?.target == target
            headline = "Codex 重置预告" + (sameWindow ? percent : "")
            detail = "预计北京时间 " + time + " 前重置。请保存工作，到点查看账户额度。"
            source = snapshot.officialConfirmation(now: now) != nil ? "codex-resets.com" : "codex-reset.com"
        } else {
            let cycle = ResetRadarSources.date(snapshot.reference?.last_reset_at)
                ?? ResetRadarSources.date(snapshot.primary?.data.latest_reset?.announced_at)
                ?? ResetRadarSources.date(snapshot.activeWatch(now: now)?.observed_at)
            key = "likely-" + String(Int((cycle?.timeIntervalSince1970 ?? 0) / 3600))
            let combined = snapshot.jointModel && snapshot.usesReferenceProbability(now: now)
                && snapshot.commitmentProbability(now: now) == nil
            headline = (combined ? "Codex 综合预测" : "Codex 重置概率升高") + percent
            detail = (combined ? "未来 24 小时可能全局重置或新增存储重置卡。" : "请留意下一次额度重置。")
                + "暂无确定时间，请以账户实际额度为准。"
            source = snapshot.probabilitySourceName(now: now)
        }
        return Self(key: key, target: target, headline: headline, detail: detail,
                    source: source, checkedAt: snapshot.checkedAt)
    }

    var message: String {
        detail + "\n来源 " + source + "，北京时间 " + ResetRadarSources.beijing(checkedAt)
            + " 检查。公开预测不保证到账。"
    }
    func stage(at now: Date) -> String {
        key + ((target?.timeIntervalSince(now) ?? .infinity) <= 600 ? "-soon" : "-first")
    }
    func phoneTime(now: Date) -> Date {
        let soon = now.addingTimeInterval(30)
        guard let target else { return soon }
        return max(min(soon, target), target.addingTimeInterval(-600))
    }
}

struct ResetAlarmHistory {
    private let defaults: UserDefaults
    private let name = "radar.strong.history.v1"
    init(_ defaults: UserDefaults) { self.defaults = defaults }

    // 先落记录再启动副作用，反复刷新、切页和重启不会重复发信。
    func take(_ key: String, now: Date) -> Bool {
        var entries = (defaults.dictionary(forKey: name) as? [String: Double] ?? [:])
            .filter { now.timeIntervalSince1970 - $0.value < 30 * 86400 }
        guard entries[key] == nil else { return false }
        entries[key] = now.timeIntervalSince1970
        defaults.set(entries, forKey: name)
        return true
    }
    func takeAlarm(_ event: ResetAlarmEvent, now: Date) -> Bool {
        guard now < event.expiresAt, take(event.stage(at: now), now: now) else { return false }
        if let target = event.target, target.timeIntervalSince(now) <= 900 {
            _ = take(event.key + "-soon", now: now)
        }
        return true
    }
}
