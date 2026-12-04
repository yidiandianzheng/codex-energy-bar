import CoreGraphics
import Foundation

// 1.5.20 / 109 的风险回归：竖条三段排序边界、隐藏集合与行数下限，
// 以及「推荐指向被隐藏账户」这条最容易在后续重构中悄悄破掉的约束。
//
// 纯 Foundation + CoreGraphics：不联网、不读钥匙串、不碰 AppKit 运行时。

var failures: [String] = []
func check(_ condition: Bool, _ message: String) { if !condition { failures.append(message) } }

let now = Date()

/// 百分比账户（窗口额度）。
func percentReading(_ id: String, _ percent: Int?, state: BalanceState = .ok) -> BalanceReading {
    BalanceReading(id: id, title: id, systemImage: "circle",
                   valueText: percent.map(String.init), unitPrefix: nil, unitSuffix: "%",
                   caption: nil, detail: nil, percent: percent, windows: [], state: state,
                   sourceURL: nil, updatedAt: now)
}

/// 等价于 `ClientRunningMonitor.runningAccounts()` 的纯逻辑：把运行中的 bundle id
/// 映射成账户 id。写成独立契约，避免测试依赖 AppKit 的实时进程列表。
enum ClientRunningVisibilityContract {
    static func visibleAccounts(runningBundleIDs: Set<String>) -> Set<String> {
        var accounts: Set<String> = []
        for (account, bundleIdentifier) in AccountVisibility.clientBundleIdentifiers
        where runningBundleIDs.contains(bundleIdentifier) {
            accounts.insert(account)
        }
        return accounts
    }

    static func isCoveredByRunningClients(_ account: String) -> Bool {
        guard let bundleID = AccountVisibility.clientBundleIdentifiers[account] else { return false }
        return visibleAccounts(runningBundleIDs: [bundleID]).contains(account)
    }
}

// ── 1. 三段排序：只有问题态时顺序等于原序 ────────────────────────────────────
let failedOnly = ["f1", "f2", "f3"].map { percentReading($0, nil, state: .failed("演示：读取失败")) }
check(EnergyPanelLayout.railOrderedReadings(failedOnly).map(\.id) == ["f1", "f2", "f3"],
      "a list of only failed rows must keep its incoming order, not reorder behind the user's back")

let problemOnly = [percentReading("f1", nil, state: .failed("演示")),
                   percentReading("u1", nil, state: .unconfigured("演示")),
                   percentReading("f2", nil, state: .failed("演示"))]
check(EnergyPanelLayout.railOrderedReadings(problemOnly).map(\.id) == ["f1", "u1", "f2"],
      "failed and unconfigured share one neutral group and keep their relative order")

// ── 2. 三段排序：告警恒在问题态之前（混合）──────────────────────────────────
let mixed = [percentReading("failed", nil, state: .failed("演示")),
             percentReading("thirty", 30),
             percentReading("alert5", 5),
             percentReading("unconfigured", nil, state: .unconfigured("演示")),
             percentReading("healthy", 80)]
let mixedOrder = EnergyPanelLayout.railOrderedReadings(mixed).map(\.id)
check(mixedOrder == ["alert5", "failed", "unconfigured", "thirty", "healthy"],
      "alerts must lead, problems must follow alerts, readable rows must follow problems: \(mixedOrder)")
check(Set(mixedOrder) == Set(mixed.map(\.id)) && mixedOrder.count == mixed.count,
      "three-way grouping must never drop or duplicate a row: \(mixedOrder)")

// 多个告警：按百分比升序；同百分比保持原序（sorted 不保证稳定，代码里显式比较 offset）。
let twoAlerts = [percentReading("p20", 20), percentReading("p5a", 5),
                 percentReading("p5b", 5), percentReading("p10", 10)]
check(EnergyPanelLayout.railOrderedReadings(twoAlerts).map(\.id) == ["p5a", "p5b", "p10", "p20"],
      "alerts sort by percent ascending and equal percents keep their incoming order")

// ── 3. 阈值边界：30 不越线，29 越线 ────────────────────────────────────────
check(!EnergyPanelLayout.railEmphasizesLowBalance(percentReading("thirty", 30)),
      "percent == 30 must not cross the low-balance threshold")
check(EnergyPanelLayout.railEmphasizesLowBalance(percentReading("twentynine", 29)),
      "percent == 29 is the first value below the threshold")
check(EnergyPanelLayout.railEmphasizesLowBalance(percentReading("zero", 0)),
      "0% still counts as a low-balance alert (it is a real reading, not a missing one)")

// ── 4. 状态与百分比交叉：状态说了算，百分比不能把「没结论」变成告警 ──────────
let failedWithPercent = percentReading("failed-with-percent", 5, state: .failed("演示"))
check(!EnergyPanelLayout.railEmphasizesLowBalance(failedWithPercent),
      "a failed read is never a low-balance alert, even when it carries a stale percent value")
check(EnergyPanelLayout.railShowsProblemState(failedWithPercent),
      "a failed read belongs to the neutral problem group")

let loadingWithPercent = percentReading("loading", 5, state: .loading)
check(!EnergyPanelLayout.railEmphasizesLowBalance(loadingWithPercent)
      && !EnergyPanelLayout.railShowsProblemState(loadingWithPercent),
      "a loading row is neither an alert nor a problem: it has no conclusion yet")
check(EnergyPanelLayout.railEmphasizesLowBalance(percentReading("stale5", 5, state: .stale("演示"))),
      "a stale row keeps its last real reading, so 5% is still an alert")

// 积分告警只读结构化余额，辅助百分比不覆盖绝对阈值。
func credit(_ id: String, amount: Double?, percent: Int? = nil,
            state: BalanceState = .ok, currency: String? = "credits", suffix: String? = " 积分") -> BalanceReading {
    BalanceReading(id: id, title: id, systemImage: "circle", valueText: "展示值",
                   unitPrefix: nil, unitSuffix: suffix, caption: nil, detail: nil, percent: percent,
                   windows: [], state: state, sourceURL: nil, updatedAt: now, numericValue: amount, currency: currency)
}
for id in QuotaSemantics.creditsIDs {
    check(credit(id, amount: 299.99, percent: 80, currency: nil).hasLowCredits, "299.99 credits: " + id)
    check(!EnergyPanelLayout.railEmphasizesLowBalance(credit(id, amount: 300, percent: 2)),
          "300 credits with a low auxiliary percentage: " + id)
}
check(CreditAlert.display("300", amount: 299.9999) == "<300", "rounding up may not display a red 300")
check(CreditAlert.display("300.00", amount: 299.999) == "<300", "decimal precision at the threshold")
check(CreditAlert.display("299.99", amount: 299.99) == "299.99", "preserve the visible precise amount")
check(CreditAlert.display("300", amount: 300) == "300", "preserve exact threshold")
check(CreditAlert.display("300", amount: nil) == "300", "preserve text without raw amount")
check(CreditAlert.display("不限", amount: nil) == "不限", "preserve descriptive text")
for invalid: Double? in [nil, -1, .infinity, .nan, 300, 301] {
    check(!credit("workbuddy", amount: invalid).hasLowCredits, "invalid or sufficient credit amount")
}
for state: BalanceState in [.stale("旧读数"), .failed("读取失败"), .unconfigured("未配置"), .loading] {
    check(!EnergyPanelLayout.railEmphasizesLowBalance(credit("workbuddy", amount: 1, percent: 1, state: state)),
          "unusable credits must stay neutral")
}
var expired = credit("workbuddy", amount: 1)
expired.updatedAt = now.addingTimeInterval(-3_600)
check(!expired.hasLowCredits, "expired credit amounts must stay neutral")
check(credit("new1", amount: 0, currency: "points", suffix: nil).hasLowCredits, "points currency and zero")
check(credit("new2", amount: 2, currency: nil).hasLowCredits, "explicit credit unit")
check(!credit("deepseek", amount: 1, currency: "CNY", suffix: nil).hasLowCredits, "cash is not credits")
check(!credit("new3", amount: 1, currency: "USD", suffix: nil).hasLowCredits, "unknown cash account")
check(!credit("new4", amount: 1, currency: "percent", suffix: "%").hasLowCredits, "percent is not credits")
let mixedCredits = [credit("c299", amount: 299), percentReading("p20", 20),
                    credit("c0", amount: 0), percentReading("p5", 5), credit("c0b", amount: 0),
                    percentReading("neutral", 31), percentReading("failure", nil, state: .failed("失败"))]
check(EnergyPanelLayout.railOrderedReadings(mixedCredits).map(\.id) ==
        ["p5", "p20", "c0", "c0b", "c299", "failure", "neutral"],
      "alerts sort within each unit, then problems, then other rows")

// ── 6. 排序后的截断：屏高不够时先砍正常行，告警必须留在可见行内 ──────────────
let tooManyForScreen = [percentReading("ok80", 80), percentReading("ok70", 70),
                        percentReading("failed", nil, state: .failed("演示")),
                        percentReading("ok60", 60), percentReading("alert4", 4)]
for doubao in [percentReading("doubao", 98), percentReading("doubao", 2), percentReading("doubao", 2, state: .failed("offline"))] {
    let list = EnergyPanelLayout.railOrderedReadings([doubao, percentReading("normal", 80)])
    check(list.map(\.id) == ["normal", "doubao"], "Doubao stays last in all states")
}
check(EnergyPanelLayout.railEmphasizesLowBalance(percentReading("doubao", 2)), "low Doubao still warns")

let truncatedToTwo = Array(EnergyPanelLayout.railOrderedReadings(tooManyForScreen).prefix(2)).map(\.id)
check(truncatedToTwo == ["alert4", "failed"],
      "truncating to the screen capacity must keep the alert and the problem row first: \(truncatedToTwo)")

// ── 7. 隐藏集合与行数：全部隐藏时不得为负，高度不小于固定部分 ────────────────
let fixedRailHeight = EnergyPanelLayout.railDragHeight + EnergyPanelLayout.railPricingHeight
    + EnergyPanelLayout.railStatusHeight
let allHiddenRows = EnergyPanelLayout.railRows(visibleAccounts: 0, capacity: 30)
check(allHiddenRows == 0, "hiding every account leaves zero account rows, not one empty row")
check(EnergyPanelLayout.railHeight(rows: allHiddenRows) >= fixedRailHeight,
      "rail height must still cover the drag strip, the pricing row and the status row")
check(abs(EnergyPanelLayout.railHeight(rows: 0) - fixedRailHeight) < 0.001,
      "zero account rows must collapse to exactly the fixed part (\(fixedRailHeight) pt)")
check(EnergyPanelLayout.railRows(visibleAccounts: -3, capacity: 8) == 0,
      "a negative visible count can only clamp up to zero")
check(EnergyPanelLayout.railRowCapacity(screenHeight: 0) == 1
      && EnergyPanelLayout.railRows(visibleAccounts: 5, capacity: EnergyPanelLayout.railRowCapacity(screenHeight: 0)) == 1,
      "an unknown screen height keeps a usable single row instead of a negative height")

// 行数永远是「可见数与容量取小」，且高度公式与行数一一对应（控制器与视图共用）。
for visible in 0...13 {
    for capacity in 1...14 {
        let rows = EnergyPanelLayout.railRows(visibleAccounts: visible, capacity: capacity)
        check(rows >= 0 && rows == min(visible, capacity),
              "railRows must clamp to the capacity (visible \(visible), capacity \(capacity), rows \(rows))")
    }
}

// 视频区先占位：账户全隐藏但有两个视频平台行时，高度仍必须容纳视频区 + 固定行。
let hiddenWithVideo = EnergyPanelLayout.railSize(rows: 0, videoRows: 2)
check(abs(hiddenWithVideo.height - (fixedRailHeight + EnergyPanelLayout.railVideoHeight(2))) < 0.001,
      "with every account hidden the rail still reserves the video section (\(hiddenWithVideo.height) pt)")
check(hiddenWithVideo.height > fixedRailHeight,
      "two video rows must keep the rail taller than its fixed part")

// 重置卡随可见 Codex 移动，日期行最多占 20 pt，视频与底栏优先保留。
let railAccounts = [percentReading("alert", 3), percentReading("codex", 60), percentReading("normal", 40)]
func checkCardLayout(height: CGFloat, ids: [String], showsCard: Bool, showsAPI: Bool = false) {
    let content = EnergyPanelLayout.railContent(readings: railAccounts, videoRows: 2, screenHeight: height)
    check(content.readings.map(\.id) == ids && content.showsResetCredit == showsCard, "reset credit layout at \(height)")
    check(content.showsAPIBenefit == showsAPI, "API benefit visibility matches available space")
    let expected = EnergyPanelLayout.railHeight(rows: ids.count, videoRows: 2) + (showsCard ? 20 : 0) + (showsAPI ? 32 : 0)
    check(content.size == CGSize(width: 168, height: expected), "rendered rows match the window height")
}
checkCardLayout(height: 143, ids: ["alert"], showsCard: false)
checkCardLayout(height: 169, ids: ["alert", "codex"], showsCard: false)
checkCardLayout(height: 189, ids: ["alert", "codex"], showsCard: true)
checkCardLayout(height: 215, ids: ["alert", "codex", "normal"], showsCard: true)
checkCardLayout(height: 221, ids: ["alert", "codex"], showsCard: true, showsAPI: true)
checkCardLayout(height: 247, ids: ["alert", "codex", "normal"], showsCard: true, showsAPI: true)

// 固定账户与 API 区，三张按实际张数展开；数量超出可用屏高时只限制视口。
for (count, height, visibleCards) in [(0, 900, 1), (-1, 900, 1), (1, 900, 1), (3, 900, 3),
                                      (3, 247, 1), (3, 267, 2), (3, 287, 3), (Int.max, 287, 3)] {
    let layout = EnergyPanelLayout.railContent(readings: railAccounts, videoRows: 2,
        screenHeight: CGFloat(height), resetCreditCount: count)
    check(layout.resetCreditViewportRows == visibleCards, "credit viewport matches reported count and screen height")
    check(layout.showsAPIBenefit && layout.readings.count == 3, "extra cards preserve API and account rows")
    check(layout.size.height == 227 + CGFloat(visibleCards) * 20, "panel includes every visible credit row")
}

let dated = EnergyPanelLayout.railContent(readings: railAccounts, videoRows: 3, screenHeight: 900,
    resetCreditCount: 3, codexDateCount: 2, videoDateCount: 2)
let baseline = EnergyPanelLayout.railContent(readings: railAccounts, videoRows: 3, screenHeight: 900, resetCreditCount: 3)
check(dated.codexResetRows == 2 && dated.resetCreditViewportRows == 3, "both quota windows and all three cards fit")
check(dated.size.height == baseline.size.height + 4 * EnergyPanelLayout.railDateHeight, "window reserves all four date lines")
let hiddenCodex = EnergyPanelLayout.railContent(readings: [], videoRows: 3, screenHeight: 900, codexDateCount: 2, videoDateCount: 2)
check(hiddenCodex.codexResetRows == 0, "hidden Codex consumes no quota date rows")

// ── 8. 推荐不能指向被隐藏的账户（Mini 条的硬约束）────────────────────────────
// 现场：Grok Bot 客户端关掉后 grokbot 被隐藏，而它恰恰是读数最健康的账户。
// `compactAdvice` 只喂可见账户，所以推荐不该落到它身上。
let allAccounts = [percentReading("codex", 5),
                   percentReading("grokbot", 90),
                   percentReading("doubao", 80)]
let noClients = AccountVisibility.visibleReadings(allAccounts, runningClients: [], autoHide: true)
check(noClients.map(\.id) == ["codex"],
      "with every client closed only Codex stays on the bar: \(noClients.map(\.id))")
let hiddenOnlyAdvice = AIUsageAdvisor.advise(readings: noClients, now: now)
check(hiddenOnlyAdvice.recommendedID != "grokbot" && hiddenOnlyAdvice.recommendedID != "doubao",
      "the Mini advice must never recommend an account hidden from the bar, no matter how healthy it is")
check(hiddenOnlyAdvice.recommendedID == nil || noClients.contains(where: { $0.id == hiddenOnlyAdvice.recommendedID }),
      "every recommendation must point at a reading the bar actually renders")
check(hiddenOnlyAdvice.level(for: "grokbot") == .unavailable,
      "a hidden account has no level in the Mini advice (levels only cover the readings passed in)")

// 同一批读数、客户端打开时，推荐**应该**指向 grokbot —— 这条对照证明上一条断言不是空转。
let withClients = AccountVisibility.visibleReadings(allAccounts, runningClients: ["grokbot", "doubao"], autoHide: true)
check(AIUsageAdvisor.advise(readings: withClients, now: now).recommendedID == "grokbot",
      "control: an open client puts grokbot back in the pool and it wins on headroom")

// 跨账户建议（insights.headroom）最危险：它的 alternativeProvider 来自全量读数，
// 但只有 `levels` 里存在且为 .ample 时才会被输出，而 levels 只覆盖传入的可见账户。
// 一旦有人把这条 levels 校验删掉，Mini 就会推荐一个看不见的账户 —— 这里锁住它。
let headroomToHidden = QuotaHeadroomAdvice(
    constrainedProvider: "codex", alternativeProvider: "grokbot",
    constrainedRemaining: 5, alternativeRemaining: 90,
    constrainedWindowKey: "codex:weekly", alternativeWindowKey: "grokbot:weekly",
    reason: .threshold)
let insightsWithHeadroom = UsageInsightsSnapshot(
    generatedAt: now, archive: .empty, forecasts: [:], pace: [:], alerts: [],
    headroom: headroomToHidden, constraint: nil, metrics: [:], windowTitles: [:],
    accountTitles: ["codex": "Codex", "grokbot": "Grok Bot"])
let hiddenHeadroomAdvice = AIUsageAdvisor.advise(readings: noClients, now: now, insights: insightsWithHeadroom)
check(hiddenHeadroomAdvice.recommendedID != "grokbot",
      "headroom advice must not switch the user to a hidden account: \(hiddenHeadroomAdvice.headline)")
check(hiddenHeadroomAdvice.recommendedID == nil || noClients.contains(where: { $0.id == hiddenHeadroomAdvice.recommendedID }),
      "with insights enabled the recommendation must still be limited to visible readings")
let visibleHeadroomAdvice = AIUsageAdvisor.advise(readings: withClients, now: now, insights: insightsWithHeadroom)
check(visibleHeadroomAdvice.recommendedID == "grokbot",
      "control: the same headroom pointer is honoured once grokbot is visible again")

// ── 9. 归属策略是严格二分：每个 provider 恰好落在「客户端绑定」或「未登记」一支 ──
// 已有的 `allSatisfy` 断言放过「两边都登记」。两边都登记时 hiddenIDs 走客户端一支、
// tooltip 走另一支判断，文案与行为就会悄悄分叉。
let clientBound = Set(AccountVisibility.clientBundleIdentifiers.keys)
let unmanaged = Set(AccountVisibility.unmanagedProviderIDs)
check(clientBound.isDisjoint(with: unmanaged),
      "no provider may be both client-bound and explicitly unmanaged: \(clientBound.intersection(unmanaged))")
check(AccountVisibility.unmanagedProviderIDs.count == unmanaged.count,
      "unmanagedProviderIDs must not repeat an id")
let providerIDs = Set(BalanceProvider.allCases.map(\.id))
check(clientBound.union(unmanaged) == providerIDs,
      "the two branches must cover exactly BalanceProvider.allCases, nothing more and nothing less"
      + " (missing: \(providerIDs.subtracting(clientBound.union(unmanaged))),"
      + " extra: \(clientBound.union(unmanaged).subtracting(providerIDs)))")
// Codex 不在 BalanceProvider 里，由 hiddenIDs 明确跳过；它绝不能混进这两支之一，
// 否则 tooltip 会把 Codex 列进「未配置才隐藏」，与末尾的「Codex 始终显示」自相矛盾。
check(!clientBound.contains(BalanceReading.codexID) && !unmanaged.contains(BalanceReading.codexID),
      "Codex must stay outside both branches: it is never hidden")
check(AccountVisibility.autoHideMenuToolTip.contains("Codex"),
      "the tooltip still explains that Codex is always visible")

// ── 10. grokbot 的 bundle id 必须与真实应用一致，否则账户永远隐藏 ─────────────
// 归属判据来自 `/Applications/Grok Bot.app/Contents/Info.plist`。这里只锁字符串，
// 真实安装态由 `qa/` 下的现场记录与 ClientRunningMonitor 的进程枚举共同验证。
check(AccountVisibility.clientBundleIdentifiers["grokbot"] == "com.anysphere.sand",
      "grokbot must follow com.anysphere.sand (the real bundle id of Grok Bot.app)")
check(ClientRunningVisibilityContract.isCoveredByRunningClients("grokbot"),
      "ClientRunningMonitor derives its ids from clientBundleIdentifiers, so grokbot is observable")

check(ClientRunningVisibilityContract.visibleAccounts(runningBundleIDs: ["com.anysphere.sand"]) == ["grokbot"],
      "opening Grok Bot.app must be enough to bring grokbot back onto the bar")
check(ClientRunningVisibilityContract.visibleAccounts(runningBundleIDs: ["com.apple.finder"]).isEmpty,
      "unrelated running apps must not unlock any account")

// ── 报告 ──────────────────────────────────────────────────────────────────
if failures.isEmpty {
    print("Rail visibility tests passed: three-way ordering, threshold boundaries, "
          + "hidden-set row math and recommendation/visibility agreement")
} else {
    for failure in failures { print("Rail visibility test failed: \(failure)") }
    exit(1)
}
