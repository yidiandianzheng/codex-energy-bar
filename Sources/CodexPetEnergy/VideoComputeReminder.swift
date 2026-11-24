import Foundation

// 算力刷新提醒的纯逻辑：事件规划、到期与刷新的合并、去重 key、刷新确认、提醒文案。
// 本文件只用 Foundation，方便 scripts/test-video-reminder.sh 用 swiftc 单独编译做 fixture 回归。
// 这里不碰网络、不读 Cookie、不建窗口：所有调度与副作用在 VideoComputeReminderCenter.swift。
// 提醒文案一律来自视频快照里已有的字段，缺字段就少写一行，绝不编造时间或积分。

enum VideoReminderTiming {
    /// 到期前 24 小时。
    static let dayLead: TimeInterval = 24 * 3600
    /// 到期 / 刷新前 1 小时。
    static let hourLead: TimeInterval = 3600
    /// 「1 小时后到期」与「1 小时后刷新」相差不到 10 分钟时合并成一条。
    static let mergeWindow: TimeInterval = 600
    /// 错过 15 分钟以内补一次（唤醒后的补检查靠它），超过就认了，不补发。
    static let missGrace: TimeInterval = 900
    /// 本地检查节奏：只读内存里的快照，不发请求。
    static let checkInterval: TimeInterval = 60
    /// 「查看已排提醒」与系统通知排程的条数上限。
    static let menuLimit = 6
    /// 同一平台同一事件只发一次；卡片一次最多显示的行数。
    static let cardLineLimit = 2
    /// 应用内提醒卡的最长停留时间，到点自动收起。
    static let cardAutoDismiss: TimeInterval = 600
}

/// 提醒事件类型。rawValue 同时是去重 key 的「事件」段，改名等于重发历史提醒，要谨慎。
enum VideoReminderKind: String, Equatable {
    /// 到期前 24 小时。
    case expire24
    /// 到期前 1 小时（能与刷新合并时不会出现）。
    case expire1
    /// 下次更新前 1 小时。
    case renew1
    /// 到期与刷新相差 10 分钟以内，合并成一条。
    case expireRenew1
    /// 后续成功读数确认额度已经刷新。
    case refreshed

    var lead: TimeInterval {
        switch self {
        case .expire24: VideoReminderTiming.dayLead
        case .expire1, .renew1, .expireRenew1: VideoReminderTiming.hourLead
        case .refreshed: 0
        }
    }

    /// 菜单与卡片上给人看的事件名。
    var label: String {
        switch self {
        case .expire24: "到期前 24 小时"
        case .expire1: "到期前 1 小时"
        case .renew1: "更新前 1 小时"
        case .expireRenew1: "到期并刷新前 1 小时"
        case .refreshed: "刷新确认"
        }
    }
}

/// 一条待发的提醒。`targetAt` 是平台上的目标时刻（到期或下次更新），
/// `fireAt` 是应该提醒的时刻；去重 key 用「平台|事件|目标时间」，
/// 因此同一份快照重复 ingest、重启、反复刷新都拿到同一个 key。
struct VideoReminderEvent: Identifiable, Equatable {
    let platformID: String
    let platformTitle: String
    let kind: VideoReminderKind
    let targetAt: Date
    let fireAt: Date
    let title: String
    let body: String

    /// 文案出口统一脱敏：上游即便意外带出路径或凭据形状，也进不了卡片与系统通知。
    init(platformID: String, platformTitle: String, kind: VideoReminderKind,
         targetAt: Date, fireAt: Date, title: String, body: String) {
        self.platformID = platformID
        self.platformTitle = VideoComputeText.sanitize(platformTitle)
        self.kind = kind
        self.targetAt = targetAt
        self.fireAt = fireAt
        self.title = VideoComputeText.sanitize(title)
        self.body = VideoComputeText.sanitize(body)
    }

    var id: String { dedupeKey }

    var dedupeKey: String {
        "\(platformID)|\(kind.rawValue)|\(Int(targetAt.timeIntervalSince1970.rounded()))"
    }

    /// 菜单 / 已排提醒里的一行：时间、平台、事件。不含任何凭据或路径。
    var summaryLine: String {
        "\(VideoComputeText.dateTime(fireAt)) · \(platformTitle) · \(kind.label)"
    }
}

/// 已发提醒的判定与筛选，纯函数，自检直接喂时间。
enum VideoComputeReminderPlanner {
    // MARK: 规划

    /// 整份快照的待排事件，按提醒时间升序。
    static func events(for snapshot: VideoComputeSnapshot, now: Date) -> [VideoReminderEvent] {
        snapshot.platforms
            .flatMap { events(for: $0, now: now) }
            .sorted { $0.fireAt < $1.fireAt }
    }

    /// 单平台的待排事件。loading / failed / unconfigured 一律不排（没有可信日期），
    /// stale 保留上次成功读数里的日期，仍然照排。
    static func events(for reading: VideoPlatformReading, now: Date) -> [VideoReminderEvent] {
        guard reading.showsData, let balance = reading.balance else { return [] }
        var anchors: [Anchor] = []
        if let expiresAt = balance.expiresAt, expiresAt > now {
            anchors.append(Anchor(kind: .expire24, targetAt: expiresAt, fireAt: expiresAt - VideoReminderTiming.dayLead))
            anchors.append(Anchor(kind: .expire1, targetAt: expiresAt, fireAt: expiresAt - VideoReminderTiming.hourLead))
        }
        if let nextUpdateAt = balance.nextUpdateAt, nextUpdateAt > now {
            anchors.append(Anchor(kind: .renew1, targetAt: nextUpdateAt, fireAt: nextUpdateAt - VideoReminderTiming.hourLead))
        }
        return merge(anchors).map { render(reading: reading, anchor: $0, balance: balance) }
            .sorted { $0.fireAt < $1.fireAt }
    }

    /// 「1 小时后到期」与「1 小时后刷新」相差在合并窗口以内时，只留一条合并事件。
    /// LibTV 的会员到期与积分刷新常常只差几秒，不合并就是同一分钟弹两张卡。
    static func merge(_ anchors: [Anchor]) -> [Anchor] {
        guard let expire1 = anchors.first(where: { $0.kind == .expire1 }),
              let renew1 = anchors.first(where: { $0.kind == .renew1 }) else { return anchors.sorted { $0.fireAt < $1.fireAt } }
        guard abs(expire1.fireAt.timeIntervalSince(renew1.fireAt)) <= VideoReminderTiming.mergeWindow else {
            return anchors.sorted { $0.fireAt < $1.fireAt }
        }
        let combined = Anchor(kind: .expireRenew1, targetAt: expire1.targetAt, fireAt: min(expire1.fireAt, renew1.fireAt))
        return (anchors.filter { $0.kind != .expire1 && $0.kind != .renew1 } + [combined])
            .sorted { $0.fireAt < $1.fireAt }
    }

    struct Anchor: Equatable {
        let kind: VideoReminderKind
        let targetAt: Date
        let fireAt: Date
    }

    private static func render(reading: VideoPlatformReading, anchor: Anchor, balance: VideoBalance) -> VideoReminderEvent {
        let name = reading.title
        let points = VideoComputeText.points(balance.points)
        let expiry = VideoComputeText.dateTime(balance.expiresAt)
        let update = VideoComputeText.dateTime(balance.nextUpdateAt)
        let estimated = balance.updateIsEstimated
        switch anchor.kind {
        case .expire24:
            return VideoReminderEvent(platformID: reading.id, platformTitle: name, kind: .expire24,
                                       targetAt: anchor.targetAt, fireAt: anchor.fireAt,
                                       title: "\(name) 算力将在 24 小时后到期",
                                       body: "当前积分 \(points)，到期时间 \(expiry)。")
        case .expire1:
            return VideoReminderEvent(platformID: reading.id, platformTitle: name, kind: .expire1,
                                      targetAt: anchor.targetAt, fireAt: anchor.fireAt,
                                      title: "\(name) 算力将在 1 小时后到期",
                                      body: "当前积分 \(points)，到期时间 \(expiry)。")
        case .renew1:
            return VideoReminderEvent(platformID: reading.id, platformTitle: name, kind: .renew1,
                                      targetAt: anchor.targetAt, fireAt: anchor.fireAt,
                                      title: "\(name) 预计 1 小时后更新积分",
                                      body: "当前积分 \(points)，\(updateNote(estimated: estimated, time: update))。")
        case .expireRenew1:
            return VideoReminderEvent(platformID: reading.id, platformTitle: name, kind: .expireRenew1,
                                      targetAt: anchor.targetAt, fireAt: anchor.fireAt,
                                      title: "\(name) 算力将在 1 小时后到期并刷新",
                                      body: "当前积分 \(points)，到期时间 \(expiry)，\(updateNote(estimated: estimated, time: update))。")
        case .refreshed:
            break
        }
        // .refreshed 只在 VideoComputeReminderRefresh 里构造，这里不会走到。
        return VideoReminderEvent(platformID: reading.id, platformTitle: name, kind: .refreshed,
                                  targetAt: anchor.targetAt, fireAt: anchor.fireAt,
                                  title: "\(name) 已更新",
                                  body: "当前积分 \(points)。")
    }

    /// 推断出来的更新日期必须写清楚来源，官方给的日期才说「下次更新」。
    private static func updateNote(estimated: Bool, time: String) -> String {
        estimated ? "预计更新 \(time)（按近两月发放推断）" : "下次更新 \(time)"
    }

    // MARK: 筛选

    /// 现在该发的：时间到了、没发过、且没错过 15 分钟。
    static func due(_ events: [VideoReminderEvent], now: Date, delivered: Set<String>) -> [VideoReminderEvent] {
        events.filter { event in
            guard !delivered.contains(event.dedupeKey) else { return false }
            let late = now.timeIntervalSince(event.fireAt)
            return late >= 0 && late <= VideoReminderTiming.missGrace
        }
        .sorted { $0.fireAt < $1.fireAt }
    }

    /// 还没到点的，按时间升序给菜单与系统通知排程用，最多 `limit` 条。
    static func upcoming(_ events: [VideoReminderEvent], now: Date, delivered: Set<String>,
                         limit: Int = VideoReminderTiming.menuLimit) -> [VideoReminderEvent] {
        events.filter { $0.fireAt > now && !delivered.contains($0.dedupeKey) }
            .sorted { $0.fireAt < $1.fireAt }
            .prefix(max(0, limit))
            .map { $0 }
    }

    /// 一次卡片最多显示 `cardLineLimit` 行；同刻多事件合并成一张卡，不叠多张。
    static func cardLines(_ events: [VideoReminderEvent], limit: Int = VideoReminderTiming.cardLineLimit) -> [VideoReminderEvent] {
        Array(events.sorted { $0.fireAt < $1.fireAt }.prefix(max(1, limit)))
    }
}

// MARK: - 刷新确认

/// 每个平台上次成功读数里的关键值。只用来判断「额度是不是真刷新了」，
/// 不参与任何数值口径，也不写进只读通道。
struct VideoReminderKnownReading: Codable, Equatable {
    var nextUpdateAt: Date?
    var points: Double?
    var expiresAt: Date?
}

enum VideoComputeReminderRefresh {
    /// 对比上次读数与新读数：旧的下一次更新时间已经过去、而更新日期变新或积分变了，就发一次「已刷新 / 已更新」。
    /// 首次运行只记录基线不发提醒；失败与 stale 读数不更新基线，也不发提醒。
    static func ingest(known: [String: VideoReminderKnownReading], snapshot: VideoComputeSnapshot, now: Date)
        -> (events: [VideoReminderEvent], known: [String: VideoReminderKnownReading]) {
        var next = known
        var produced: [VideoReminderEvent] = []
        for reading in snapshot.platforms {
            guard reading.state.isUsable, let balance = reading.balance else { continue }
            let previous = known[reading.id]
            next[reading.id] = VideoReminderKnownReading(nextUpdateAt: balance.nextUpdateAt,
                                                         points: balance.points,
                                                         expiresAt: balance.expiresAt)
            // 没有基线 = 本机第一次读到这个平台，只记录。
            guard let old = previous, let oldUpdate = old.nextUpdateAt else { continue }
            guard oldUpdate <= now else { continue }   // 旧日期还没到，谈不上刷新
            let newUpdate = balance.nextUpdateAt
            let changed = newUpdate != oldUpdate || balance.points != old.points
            guard changed else { continue }
            produced.append(event(reading: reading, balance: balance, targetAt: newUpdate ?? oldUpdate, now: now))
        }
        return (produced, next)
    }

    private static func event(reading: VideoPlatformReading, balance: VideoBalance, targetAt: Date, now: Date) -> VideoReminderEvent {
        let name = reading.title
        let estimated = balance.updateIsEstimated
        // 官方周期刷新说「已刷新」，按发放推断的更新说「已更新」，不把工作假设写成事实。
        let headline = "\(name) \(estimated ? "已更新" : "已刷新")"
        var body = "最新积分 \(VideoComputeText.points(balance.points))"
        if let nextUpdateAt = balance.nextUpdateAt {
            body += "，\(estimated ? "预计下次更新" : "下次更新") \(VideoComputeText.dateTime(nextUpdateAt))"
        }
        if let expiresAt = balance.expiresAt {
            body += "，到期时间 \(VideoComputeText.dateTime(expiresAt))"
        }
        body += "。"
        return VideoReminderEvent(platformID: reading.id, platformTitle: name, kind: .refreshed,
                                  targetAt: targetAt, fireAt: now,
                                  title: headline, body: body)
    }
}
