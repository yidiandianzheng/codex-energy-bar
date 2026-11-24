import Foundation

// 视频算力 fixture 回归：只编译纯模型 / 解析 / payload 文件，不依赖 SwiftUI，也不链 SQLite。
// 覆盖 LibTV account / memberPower / 试算响应解析、分钟换算、单项失败保留、memberPower 回退，
// 小云雀 credit / 价目 / 流水解析、预计更新日期、签名样例、状态组合，
// 以及 payload 的 schema 与脱敏边界。

private let now = date("2026-11-15T00:31:00+08:00")!

private func date(_ raw: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let exact = formatter.date(from: raw) { return exact }
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    return plain.date(from: raw)
}

private func epoch(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

private var failures: [String] = []

private func check(_ condition: Bool, _ message: String) {
    if !condition { failures.append(message) }
}

private func checkClose(_ lhs: Double?, _ rhs: Double, tolerance: Double = 0.01, message: String) {
    guard let lhs, lhs.isFinite else {
        failures.append(message + "（缺少数值）")
        return
    }
    check(abs(lhs - rhs) <= tolerance, "\(message)：期望 \(rhs)，实得 \(lhs)")
}

// MARK: - LibTV fixtures

private let accountFixture = #"""
{
  "code": 0,
  "data": {
    "accountLevelName": "至尊版VIP",
    "name": "至尊版VIP-50500积分 连续包年",
    "effective": true,
    "endTime": "2027-06-24",
    "attr": {
      "totalPower": 50620,
      "usedPower": 15284,
      "rechargeUsablePower": 18,
      "freeUsablePower": 20,
      "exPowerSummary": {"totalPower": 4800, "usablePower": 4456}
    }
  }
}
"""#

private let memberPowerFixture = #"""
{
  "code": 0,
  "data": {
    "list": [
      {
        "packageName": "至尊版VIP-50500积分 连续包年",
        "currentPower": {
          "balance": 35298,
          "total": 50500,
          "expireTime": 1795103999,
          "nextResetTime": 1795104000
        }
      }
    ]
  }
}
"""#

private func quoteFixture(_ power: Int) -> Data {
    Data(#"{"code":0,"data":{"power":\#(power)}}"#.utf8)
}

private func quoteOutcomes(sampleCosts: [Int?]) -> [LibTVQuoteOutcome] {
    VideoQuoteCatalog.libtv.enumerated().map { index, definition in
        guard index < sampleCosts.count, let cost = sampleCosts[index] else {
            return LibTVVideoComputeClient.failedOutcome(definition)
        }
        return LibTVQuoteOutcome(definition: definition,
                                 sampleDurationSeconds: VideoQuoteCatalog.sampleDurationSeconds,
                                 sampleCost: Double(cost),
                                 pointsPerSecond: Double(cost) / Double(VideoQuoteCatalog.sampleDurationSeconds))
    }
}

private func libtvReading(account: LibTVParsing.Account?, power: LibTVParsing.MemberPower?,
                          outcomes: [LibTVQuoteOutcome]) -> VideoPlatformReading {
    LibTVVideoComputeClient.makeReading(account: account, power: power, outcomes: outcomes, now: now)
}

private func libtvReady() -> VideoPlatformReading {
    libtvReading(account: LibTVParsing.account(from: Data(accountFixture.utf8)),
                 power: LibTVParsing.memberPower(from: Data(memberPowerFixture.utf8), now: now),
                 outcomes: quoteOutcomes(sampleCosts: [100, 20, 40, 80]))
}

// MARK: - 小云雀 fixtures

/// 官方只读接口的三条真实响应形状（数值为工单实测值）。
private let xyqCreditFixture = #"""
{"ret":"0","msg":"","errmsg":"success","data":{"credit":{"vip_credit":6330,"gift_credit":0,"purchase_credit":0}}}
"""#

private let xyqMetadataFixture = #"""
{"ret":"0","data":{"metadata_list":[
  {"resource_id":"cc_biz_video_agent_seedance25_480p","resource_type":"aigc","benefits_pay_strategy":[
    {"benefit_type":"draft","credit_strategy":{"credit_pricing_info":{"credit_unit_price":9,"original_credit_unit_price":12,"min_charge_cnt":1}}},
    {"benefit_type":"standard","credit_strategy":{"credit_pricing_info":{"credit_unit_price":12,"original_credit_unit_price":12,"min_charge_cnt":1}}}
  ]},
  {"resource_id":"cc_biz_video_agent_wan3_480p","resource_type":"aigc","benefits_pay_strategy":[
    {"benefit_type":"standard","credit_strategy":{"credit_pricing_info":{"credit_unit_price":7,"original_credit_unit_price":7,"min_charge_cnt":1}}}
  ]},
  {"resource_id":"cc_biz_video_agent_wan3_720p","resource_type":"aigc","benefits_pay_strategy":[
    {"benefit_type":"standard","credit_strategy":{"credit_pricing_info":{"credit_unit_price":14,"original_credit_unit_price":14,"min_charge_cnt":1}}}
  ]},
  {"resource_id":"cc_biz_video_agent_wan3_1080p","resource_type":"aigc","benefits_pay_strategy":[
    {"benefit_type":"standard","credit_strategy":{"credit_pricing_info":{"credit_unit_price":33,"original_credit_unit_price":33,"min_charge_cnt":1}}}
  ]}
]}}
"""#

private let xyqHistoryFixture = #"""
{"ret":"0","data":{"records":[
  {"record_id":"r1","history_type":2,"trade_source":"VIDEO_GENERATE","title":"视频生成消耗","amount":-180,"create_time":1794650000,"balance_after":"6150"},
  {"record_id":"r2","history_type":1,"trade_source":"VIP_GIFT","title":"订阅积分发放","amount":6330,"create_time":1794649476,"balance_after":"6330"},
  {"record_id":"r3","history_type":1,"trade_source":"PURCHASE","title":"购买积分","amount":100,"create_time":1794600000,"balance_after":"100"},
  {"record_id":"r4","history_type":1,"trade_source":"VIP_GIFT","title":"订阅积分发放","amount":6330,"create_time":1791971065,"balance_after":"6330"}
],"cursor":"page-2","has_more":true}}
"""#

private let xyqPrices = XiaoyunqueParsing.prices(from: Data(xyqMetadataFixture.utf8))

private func xiaoyunqueReading(rates: [String: Double] = xyqPrices, points: Double? = 6_330,
                               update: XiaoyunqueUpdateEstimate? = nil,
                               failure: String? = nil) -> VideoPlatformReading {
    XiaoyunqueReading.make(points: points,
                            memberPoints: points == nil ? nil : 6_330,
                            bonusPoints: points == nil ? nil : 0,
                            rates: rates,
                            update: update ?? XiaoyunqueParsing.updateEstimate(from: xyqHistoryRecords(),
                                                                               now: now),
                            now: now,
                            failure: failure)
}

private func xyqHistoryRecords() -> [[String: Any]] {
    XiaoyunqueParsing.historyPage(from: Data(xyqHistoryFixture.utf8))?.records ?? []
}

// MARK: - LibTV 解析

private func testAccountParsing() {
    let account = LibTVParsing.account(from: Data(accountFixture.utf8))
    check(account != nil, "account fixture 应能解析")
    check(account?.plan == "至尊版VIP", "accountLevelName 是套餐名")
    check(account?.rechargeUsablePower == 18, "rechargeUsablePower = 18")
    check(account?.freeUsablePower == 20, "freeUsablePower = 20")
    check(account?.totalPower == 50_620, "totalPower = 50620")
    check(account?.usedPower == 15_284, "usedPower = 15284")
    check(LibTVParsing.account(from: Data(#"{"code":10021,"data":{}}"#.utf8)) == nil,
          "非 0 code 不解析成账户")
    check(LibTVParsing.account(from: Data("not json".utf8)) == nil, "坏 JSON 不解析成账户")
}

private func testMemberPowerParsing() {
    let power = LibTVParsing.memberPower(from: Data(memberPowerFixture.utf8), now: now)
    check(power?.memberPoints == 35_298, "memberPower balance = 35298")
    check(power?.totalPoints == 50_500, "memberPower total = 50500")
    check(power?.expiresAt?.timeIntervalSince1970 == 1_795_103_999, "expireTime = 1795103999")
    check(power?.nextResetAt?.timeIntervalSince1970 == 1_795_104_000, "nextResetTime = 1795104000")
    check(power?.packageName == "至尊版VIP-50500积分 连续包年", "packageName 保留")

    let mixed = #"""
    {"code":0,"data":{"list":[
      {"packageName":"已过期","currentPower":{"balance":1,"expireTime":100}},
      {"packageName":"未来","currentPower":{"balance":2,"expireTime":1795103999}}
    ]}}
    """#
    check(LibTVParsing.memberPower(from: Data(mixed.utf8), now: now)?.memberPoints == 2,
          "优先选 expireTime 在未来的第一项")
    let allExpired = #"{"code":0,"data":{"list":[{"currentPower":{"balance":7,"expireTime":100}},{"currentPower":{"balance":9,"expireTime":200}}]}}"#
    check(LibTVParsing.memberPower(from: Data(allExpired.utf8), now: now)?.memberPoints == 7,
          "没有未来项时退回第一项")
    check(LibTVParsing.memberPower(from: Data(#"{"code":0,"data":{"list":[]}}"#.utf8), now: now) == nil,
          "空列表不解析成积分明细")
}

private func testQuoteParsing() {
    let expected: [(Int, Double)] = [(100, 20), (20, 4), (40, 8), (80, 16)]
    for (cost, rate) in expected {
        let data = quoteFixture(cost)
        check(LibTVParsing.sampleCost(from: data) == Double(cost), "试算样本消耗 \(cost)")
        check(LibTVParsing.pointsPerSecond(from: data, sampleDurationSeconds: 5) == rate,
              "\(cost)/5 = \(rate) 积分/秒")
    }
    check(LibTVParsing.pointsPerSecond(from: quoteFixture(100), sampleDurationSeconds: 0) == nil,
          "样本时长为 0 时不产出每秒价")
    check(LibTVParsing.sampleCost(from: Data(#"{"code":10021,"data":{"power":100}}"#.utf8)) == nil,
          "非 0 code 的试算不产出价格")
}

// MARK: - LibTV 组合与分钟换算

private func testComposition() {
    let reading = libtvReady()

    check(reading.state == .ok, "账户与积分明细都成功时状态为 ok")
    check(reading.id == "libtv" && reading.kind == .libtv, "LibTV 平台 id / kind 稳定")
    check(reading.plan == "至尊版VIP", "卡片显示套餐名")
    check(reading.balance?.points == 35_336, "可用积分 = 35298 + 18 + 20 = 35336")
    check(reading.balance?.memberPoints == 35_298, "会员积分 35298")
    check(reading.balance?.bonusPoints == 38, "充值 + 免费 = 38")
    check(reading.balance?.expiresAt?.timeIntervalSince1970 == 1_795_103_999, "积分到期 1795103999")
    check(reading.balance?.nextResetAt?.timeIntervalSince1970 == 1_795_104_000, "下次重置 1795104000")
    check(reading.balance?.nextUpdateAt?.timeIntervalSince1970 == 1_795_104_000,
          "LibTV 下次更新直接取官方 nextResetTime")
    check(reading.balance?.updateIsEstimated == false, "LibTV 的更新日期是官方值，不能标成推断")
    check(reading.pointsText == "35,336", "积分展示带千分位")
    check(reading.quotes.count == 4, "四个固定试算组合都保留")
    check(reading.quotes.allSatisfy { $0.sampleDurationSeconds == 5 }, "LibTV 样本时长 5 秒")

    let expectedMinutes: [String: Double] = [
        "libtv-seedance-2.5-480p": 29.4467,
        "libtv-wan-3.0-480p": 147.2333,
        "libtv-wan-3.0-720p": 73.6167,
        "libtv-wan-3.0-1080p": 36.8083,
    ]
    for quote in reading.quotes {
        checkClose(quote.minutesRemaining, expectedMinutes[quote.id] ?? -1, message: "\(quote.id) 分钟换算")
    }
    check(reading.quotes.map(\.minutesText) == ["29.4", "147.2", "73.6", "36.8"],
          "分钟展示四舍五入到 1 位")
    check(reading.quotes.map(\.rateText) == ["20/秒", "4/秒", "8/秒", "16/秒"],
          "每秒价来自接口，不是硬编码表")
    check(reading.quotes.first?.sampleCost == 100 && reading.quotes.first?.sampleDurationSeconds == 5,
          "5 秒样本 100 积分")
}

private func testSingleQuoteFailure() {
    let reading = libtvReading(account: LibTVParsing.account(from: Data(accountFixture.utf8)),
                               power: LibTVParsing.memberPower(from: Data(memberPowerFixture.utf8), now: now),
                               outcomes: quoteOutcomes(sampleCosts: [100, 20, nil, 80]))
    check(reading.state == .ok, "单个试算失败不拖垮平台")
    check(reading.quotes.count == 4, "失败项仍保留在列表中")
    check(reading.quotes.filter(\.hasRate).count == 3, "其余 3 项仍有价格")
    let failed = reading.quotes.first { !$0.hasRate }
    check(failed?.id == "libtv-wan-3.0-720p" && failed?.failureText == "试算失败",
          "失败项明确显示「试算失败」而不是 0")
    check(failed?.minutesText == "—", "失败项不编造分钟数")
    check(reading.quotes.filter { !$0.hasRate }.map(\.rateText).allSatisfy { $0 == "—" },
          "失败项的每秒价显示 —")
}

private func testMemberPowerFallback() {
    let reading = libtvReading(account: LibTVParsing.account(from: Data(accountFixture.utf8)), power: nil,
                               outcomes: quoteOutcomes(sampleCosts: [100, 20, 40, 80]))
    check(reading.state == .ok, "memberPower 失败时仍可用 totalPower - usedPower")
    check(reading.balance?.points == 35_336, "回退值 = 50620 - 15284 = 35336")
    check(reading.balance?.memberPoints == nil && reading.balance?.bonusPoints == nil,
          "回退时不编造会员 / 赠送拆分")
    check(reading.balance?.expiresAt == nil, "回退时到期时间必须未知")
    check(reading.balance?.nextUpdateAt == nil, "回退时下次更新也必须未知")
    check(reading.expiresText == "到期时间未知", "回退时到期文案写未知")
    check(reading.updateText == "更新日期未知", "回退时更新文案写未知")
    check(reading.note?.contains("回退") == true, "回退原因写进 note")
    checkClose(reading.quotes.first?.minutesRemaining, 29.4467, message: "回退后仍折算分钟数")

    let nothing = LibTVVideoComputeClient.makeReading(account: nil, power: nil,
                                                      outcomes: quoteOutcomes(sampleCosts: [100, 20, 40, 80]),
                                                      now: now)
    check(nothing.state.name == "failed", "账户与积分明细都失败时状态为 failed")
    check(nothing.balance?.points == nil, "失败时不填 0 积分")
    check(nothing.state.message?.isEmpty == false, "失败时给出可读原因")
    check(nothing.showsData == false, "失败时不展示任何数值")
}

// MARK: - 小云雀解析

private func testXiaoyunqueCreditParsing() {
    let credit = XiaoyunqueCredit(vip: 6_330, gift: 0, purchase: 0)
    check(XiaoyunqueParsing.credit(from: Data(xyqCreditFixture.utf8)) == credit,
          "credit 解析出 vip / gift / purchase")
    check(XiaoyunqueParsing.credit(from: Data(xyqCreditFixture.utf8))?.total == 6_330,
          "可用积分 = vip + gift + purchase")

    let numeric = #"{"ret":0,"data":{"credit":{"vip_credit":10,"gift_credit":5,"purchase_credit":2}}}"#
    check(XiaoyunqueParsing.credit(from: Data(numeric.utf8))?.total == 17,
          "ret 是数字 0 也算成功")

    let failed = #"{"ret":"1014","errmsg":"busy","data":{}}"#
    check(XiaoyunqueParsing.credit(from: Data(failed.utf8)) == nil, "非 0 ret 不解析成积分")
    check(XiaoyunqueParsing.failureReason(from: Data(failed.utf8)) == "小云雀服务忙，请稍后重试",
          "1014 给「服务忙」")
    check(XiaoyunqueParsing.failureReason(from: Data(xyqCreditFixture.utf8)) == nil, "ret 0 没有失败原因")
    check(XiaoyunqueParsing.failureReason(from: Data("not json".utf8)) == "小云雀接口返回异常",
          "坏 JSON 给统一原因")

    let partial = #"{"ret":"0","data":{"credit":{"vip_credit":6330}}}"#
    check(XiaoyunqueParsing.credit(from: Data(partial.utf8)) == nil, "缺分量的 credit 不当成整包余额")
    check(XiaoyunqueParsing.credit(from: Data(#"{"ret":"0","data":{}}"#.utf8)) == nil,
          "没有 credit 结构时不编造 0")
    check(XiaoyunqueCredit().total == nil, "全空的积分是未知，不是 0")
}

private func testXiaoyunquePriceParsing() {
    check(XiaoyunqueParsing.replyCode(of: ["ret": "0"] as [String: Any]) == 0, "ret 字符串 0 可读")
    check(XiaoyunqueParsing.prices(from: Data("not json".utf8)).isEmpty, "坏 JSON 不产出价目")
    check(XiaoyunqueParsing.prices(from: Data(#"{"ret":"1014","data":{}}"#.utf8)).isEmpty,
          "非 0 ret 不产出价目")

    let rates = VideoQuoteCatalog.xiaoyunque.map { $0.rate(from: xyqPrices) }
    check(rates == [9, 7, 14, 33], "四项价目按资源 + 权益类型匹配：9 / 7 / 14 / 33 积分每秒")
    check(xyqPrices["cc_biz_video_agent_seedance25_480p|draft"] == 9, "draft 单价挂在资源 + 权益键上")
    check(xyqPrices["cc_biz_video_agent_seedance25_480p"] == nil,
          "同一资源有两种权益价时不允许退化成裸资源键")
    check(xyqPrices["draft"] == 9, "权益类型唯一时才可挂裸键")
    check(xyqPrices["standard"] == nil, "权益类型不唯一时不挂裸键")
    check(XiaoyunqueParsing.priceKeys(for: VideoQuoteCatalog.xiaoyunqueSeedanceDraft480p)
            == ["cc_biz_video_agent_seedance25_480p|draft",
                "cc_biz_video_agent_seedance25_draft_480p|draft",
                "cc_biz_video_agent_seedance25_draft_480p", "draft"],
          "声明权益类型的组合只认这个权益：资源 + 权益 → 本行自己的资源 id → 裸权益")
    check(!XiaoyunqueParsing.priceKeys(for: VideoQuoteCatalog.xiaoyunqueSeedanceDraft480p)
            .contains("cc_biz_video_agent_seedance25_480p"),
          "绝不退到裸资源键，那里可能是别的档位的价")
    check(XiaoyunqueParsing.priceKeys(for: VideoQuoteCatalog.xiaoyunque.first { $0.benefitType == nil }!)
          == ["cc_biz_video_agent_wan3_480p"], "没声明权益类型的组合按资源 id 匹配")
    let onlyStandard = #"{"ret":0,"data":{"metadata_list":[{"resource_id":"cc_biz_video_agent_seedance25_480p","benefits_pay_strategy":[{"benefit_type":"standard","credit_strategy":{"credit_pricing_info":{"credit_unit_price":12}}}]}]}}"#
    check(VideoQuoteCatalog.xiaoyunqueSeedanceDraft480p.rate(from: XiaoyunqueParsing.prices(from: Data(onlyStandard.utf8))) == nil,
          "查询资源只给出别的档位价时 draft 行判为读取失败，不拿 12 当 9")
    let splitResources = #"""
{"ret":0,"data":{"metadata_list":[
  {"resource_id":"cc_biz_video_agent_seedance25_480p","benefits_pay_strategy":[
    {"benefit_type":"standard","credit_strategy":{"credit_pricing_info":{"credit_unit_price":12}}}]},
  {"resource_id":"cc_biz_video_agent_seedance25_draft_480p","benefits_pay_strategy":[
    {"credit_strategy":{"credit_pricing_info":{"credit_unit_price":9}}}]},
  {"resource_id":"cc_biz_video_agent_wan3_480p","benefits_pay_strategy":[
    {"credit_strategy":{"credit_pricing_info":{"credit_unit_price":7}}}]},
  {"resource_id":"cc_biz_video_agent_wan3_720p","benefits_pay_strategy":[
    {"credit_strategy":{"credit_pricing_info":{"credit_unit_price":14}}}]},
  {"resource_id":"cc_biz_video_agent_wan3_1080p","benefits_pay_strategy":[
    {"credit_strategy":{"credit_pricing_info":{"credit_unit_price":33}}}]}
]}}
"""#
    check(VideoQuoteCatalog.xiaoyunqueSeedanceDraft480p.rate(from: XiaoyunqueParsing.prices(from: Data(splitResources.utf8))) == 9,
          "draft 价挂在点名资源 id 上时按裸 id 取到 9")
    check(VideoQuoteCatalog.xiaoyunque.map { $0.rate(from: XiaoyunqueParsing.prices(from: Data(splitResources.utf8))) }
          == [9, 7, 14, 33], "两套资源同时出现时四项价目仍是 9 / 7 / 14 / 33")

    let flattened = #"{"ret":0,"data":{"metadata_list":[{"resource_id":"cc_biz_video_agent_wan3_480p","benefits_pay_strategy":[{"benefit_type":"standard","credit_unit_price":7}]}]}}"#
    check(XiaoyunqueParsing.prices(from: Data(flattened.utf8))["cc_biz_video_agent_wan3_480p|standard"] == 7,
          "价目摊在策略层时也能读到")
    let zero = #"{"ret":0,"data":{"metadata_list":[{"resource_id":"x","benefits_pay_strategy":[{"benefit_type":"draft","credit_strategy":{"credit_pricing_info":{"credit_unit_price":0}}}]}]}}"#
    check(XiaoyunqueParsing.prices(from: Data(zero.utf8)).isEmpty, "0 价不算价目")
}

private func testXiaoyunqueHistoryParsing() {
    guard let page = XiaoyunqueParsing.historyPage(from: Data(xyqHistoryFixture.utf8)) else {
        failures.append("history fixture 应能解析")
        return
    }
    check(page.records.count == 4, "四条流水都保留")
    check(page.cursor == "page-2", "游标透传用于翻页")
    check(page.hasMore, "has_more 为真")
    check(XiaoyunqueParsing.hasEnoughGrants(page.records), "两笔订阅发放足够推断")

    let grants = XiaoyunqueParsing.subscriptionGrants(in: page.records)
    check(grants.count == 2, "只认 VIP_GIFT + 订阅积分 + history_type 1 的发放")
    check(grants.map(\.amount) == [6_330, 6_330], "两笔发放各 6330")
    checkClose(grants.map(\.at).max()?.timeIntervalSince1970 ?? -1, 1_794_649_476,
               tolerance: 0.5, message: "最新发放 1794649476")

    let estimate = XiaoyunqueParsing.updateEstimate(from: page.records, now: now)
    check(estimate?.latestGrantAt.timeIntervalSince1970 == 1_794_649_476, "推断锚点是最新一笔发放")
    check(estimate?.nextUpdateAt.timeIntervalSince1970 == 1_797_241_476,
          "下次更新 = 最新发放 + 1 自然月 = 1797241476")
    check(XiaoyunqueParsing.timestamp(in: ["create_time": 1_794_649_476_000], keys: ["create_time"])?
            .timeIntervalSince1970 == 1_794_649_476, "毫秒时间戳折算成秒")

    let noGrants = [["history_type": 2, "trade_source": "VIDEO_GENERATE", "title": "视频生成消耗",
                     "amount": -180, "create_time": 1_794_650_000]]
    check(XiaoyunqueParsing.updateEstimate(from: noGrants, now: now) == nil,
          "没有发放记录时不编造更新日期")
    check(!XiaoyunqueParsing.hasEnoughGrants(noGrants), "不足两笔时继续翻页")
    check(XiaoyunqueParsing.historyPage(from: Data("not json".utf8)) == nil, "坏 JSON 不当成空页")
    check(XiaoyunqueParsing.historyPage(from: Data(#"{"ret":"1014","data":{}}"#.utf8)) == nil,
          "非 0 ret 的流水页算失败")
}

private func testXiaoyunqueSignature() {
    let signature = XiaoyunqueSigning.signature(path: "/commerce/v1/benefits/user_credit",
                                                timestamp: 1_794_649_476)
    check(signature == "1d744880dc0be73cdc3b667dda89793b", "签名样例与官方实测一致")
    check(XiaoyunqueSigning.canonicalString(path: "/commerce/v1/benefits/user_credit",
                                            timestamp: 1_794_649_476)
            == "9e2c|_credit|7|5.8.0|1794649476||11ac", "签名原文格式固定")
    check(XiaoyunqueSigning.signature(path: "/commerce/v1/benefits/user_credit_history",
                                      timestamp: 1_794_649_476).count == 32, "签名恒为 32 位小写十六进制")

    let headers = XiaoyunqueSigning.headers(path: "/commerce/v1/benefits/user_credit",
                                            timestamp: 1_794_649_476, cookie: "a=1; b=2")
    check(headers["appid"] == "795647" && headers["Appid"] == "795647", "appid 两个大小写都带")
    check(headers["pf"] == "7" && headers["appvr"] == "5.8.0" && headers["sign-ver"] == "1",
          "固定参数与官方一致")
    check(headers["tdid"] == "", "tdid 留空")
    check(headers["device-time"] == "1794649476", "device-time 与签名秒一致")
    check(headers["sign"] == signature, "sign 头就是同一次计算的签名")
    check(headers["Cookie"] == "a=1; b=2", "Cookie 只由调用方注入")
    check(headers["Referer"] == "https://xyq.jianying.com/home?tab_name=home"
            && headers["Origin"] == "https://xyq.jianying.com", "Referer / Origin 固定")
}

// MARK: - 小云雀组合

private func testXiaoyunqueComposition() {
    let reading = xiaoyunqueReading()
    check(reading.state == .ok, "积分读到时状态为 ok")
    check(reading.id == "xiaoyunque" && reading.kind == .xiaoyunque, "小云雀平台 id / kind 稳定")
    check(reading.title == "小云雀", "卡片标题")
    check(reading.pointsText == "6,330", "积分显示 6,330")
    check(reading.balance?.memberPoints == 6_330 && reading.balance?.bonusPoints == 0,
          "会员 / 赠送拆分如实带上")
    check(reading.balance?.expiresAt == nil, "小云雀没有可展示的到期时间，不借用 LibTV 字段")
    check(reading.balance?.nextUpdateAt?.timeIntervalSince1970 == 1_797_241_476, "预计更新 1797241476")
    check(reading.balance?.updateIsEstimated == true, "推断出来的更新日期必须标记 estimated")
    check(reading.updateText == "2026-12-14 17:44:36", "更新日期显示到秒")
    check(reading.note?.contains("推断") == true, "note 说明推断口径")

    check(reading.quotes.count == 4, "四项价目都列出")
    check(reading.quotes.map(\.rateText) == ["9/秒", "7/秒", "14/秒", "33/秒"], "每秒价来自价目接口")
    check(reading.quotes.map(\.minutesText) == ["11.7", "15.1", "7.5", "3.2"], "分钟换算 11.7 / 15.1 / 7.5 / 3.2")
    checkClose(reading.quotes.map(\.minutesRemaining)[0] ?? -1, 11.7222, message: "6330/9/60 = 11.72 分钟")
    check(reading.quotes.allSatisfy { $0.sampleDurationSeconds == 1 }, "小云雀样本时长按 1 秒表达")
    check(reading.quotes.allSatisfy { $0.sampleCost == nil }, "价目接口不给样本消耗，不编一个")
    check(reading.quotes.allSatisfy { $0.failureText == nil }, "四项都有价，不留失败原因")
    check(reading.quotes.map(\.id) == ["xiaoyunque-seedance-2.5-draft-480p", "xiaoyunque-wan-3.0-480p",
                                       "xiaoyunque-wan-3.0-720p", "xiaoyunque-wan-3.0-1080p"],
          "报价 id 稳定")
}

private func testXiaoyunquePartialFailures() {
    // 价目失败：积分照常显示，四行标「价目读取失败」，不许出现 0 分钟。
    let noPrices = xiaoyunqueReading(rates: [:], failure: "小云雀价目无法解析")
    check(noPrices.state == .ok, "价目失败不拖垮积分")
    check(noPrices.pointsText == "6,330", "价目失败时积分仍是 6,330")
    check(noPrices.quotes.count == 4, "四项都保留")
    check(noPrices.quotes.allSatisfy { !$0.hasRate }, "没有价目时不填价")
    check(noPrices.quotes.map(\.failureText) == Array(repeating: "价目读取失败", count: 4),
          "小云雀行内原因写「价目读取失败」")
    check(noPrices.quotes.allSatisfy { $0.minutesText == "—" }, "没有价目时分钟数显示未知")
    check(noPrices.note?.contains("部分数据读取失败") == true, "note 说明哪部分失败")

    // 流水失败：只让更新日期未知，平台仍 ok。
    let noHistory = XiaoyunqueReading.make(points: 6_330, memberPoints: 6_330, bonusPoints: 0,
                                           rates: xyqPrices, update: nil, now: now)
    check(noHistory.state == .ok, "读不到发放记录不算平台失败")
    check(noHistory.balance?.nextUpdateAt == nil, "没有发放记录就不给更新日期")
    check(noHistory.balance?.updateIsEstimated == false, "未知日期不标推断，避免当成结论")
    check(noHistory.updateText == "更新日期未知", "更新日期显示未知")
    check(noHistory.note?.contains("更新日期未知") == true, "note 说明更新日期未知")

    // 积分失败：状态 failed，但价目行仍保留且没有分钟数。
    let noPoints = xiaoyunqueReading(points: nil, failure: "小云雀服务忙，请稍后重试")
    check(noPoints.state.name == "failed", "积分读不到时平台失败")
    check(noPoints.state.message == "小云雀服务忙，请稍后重试", "失败原因用接口口径")
    check(noPoints.balance?.points == nil, "失败时不填 0 积分")
    check(noPoints.showsData == false, "失败时卡片不展示数值")
    check(noPoints.quotes.count == 4, "失败时价目行仍在，只缺分钟数")
    check(noPoints.quotes.allSatisfy { $0.minutesText == "—" }, "积分未知时不折算分钟数")

    // 文案由客户端在缺登录 / 读不到本机数据时使用，这里钉住字句。
    let unconfigured = XiaoyunqueReading.unconfigured("未检测到小云雀本机登录数据，请先在小云雀客户端登录")
    check(unconfigured.state.name == "unconfigured" && unconfigured.showsData == false,
          "未登录是 unconfigured，不是 0 积分")
    check(unconfigured.quotes.count == 4, "未登录也列出固定四档")
    check(unconfigured.quotes.allSatisfy { $0.failureText == "价目读取失败" }, "未登录时价目行说明读取失败")
    let failed = XiaoyunqueReading.failed("小云雀本机登录数据无法读取")
    check(failed.state.name == "failed", "本机数据打不开是 failed")
}

// MARK: - 时间文案与倒计时

private func testCountdownText() {
    let expires = epoch(1_795_103_999)
    let nextUpdate = epoch(1_797_241_476)
    check(VideoComputeText.dateTime(expires) == "2026-11-19 23:59:59", "到期时间显示到秒（上海时区）")
    check(VideoComputeText.expires(expires) == "2026-11-19 23:59", "payload 的到期文案保持到分钟")
    check(VideoComputeText.dateTime(nextUpdate) == "2026-12-14 17:44:36", "更新时间显示到秒")
    check(VideoComputeText.countdown(to: expires, now: now) == "剩 4天 23:28:59", "到期倒计时精确到秒")
    check(VideoComputeText.countdown(to: nextUpdate, now: now) == "剩 29天 17:13:36",
          "更新倒计时精确到秒")
    check(VideoComputeText.countdown(to: now.addingTimeInterval(65), now: now) == "剩 00:01:05",
          "不足 1 天只显示时分秒")
    check(VideoComputeText.countdown(to: now.addingTimeInterval(-1), now: now) == "已过期", "过期显示已过期")
    check(VideoComputeText.countdown(to: nil, now: now) == "到期时间未知", "未知时间不编造倒计时")
    check(VideoComputeText.countdown(expiresAt: expires, now: now) == "剩 4天 23:28:59",
          "旧调用名与到时间点的倒计时同结果")
    check(VideoComputeText.update(nil) == "更新日期未知", "更新日期未知有专门文案")
    check(VideoComputeText.expiryIsUrgent(now.addingTimeInterval(3_600), now: now), "24 小时内标红")
    check(!VideoComputeText.expiryIsUrgent(now.addingTimeInterval(2 * 86_400), now: now),
          "超过 24 小时不标红")
    check(VideoComputeText.rate(nil) == "—" && VideoComputeText.points(nil) == "—"
            && VideoComputeText.minutes(nil) == "—", "无数据统一显示 —")
    check(VideoComputeText.rate(9) == "9/秒" && VideoComputeText.rate(2.5) == "2.5/秒",
          "整数价不带小数")
    // stale 也带上次读数，与新读数同样展示。
    let stale = libtvReady().withState(.stale("请求超时"))
    check(stale.showsData && stale.state.message == "请求超时", "旧数据保留上次读数并给出原因")
}

// MARK: - payload / 脱敏

private func testPayload() {
    let libtv = libtvReady()
    let xiaoyunque = xiaoyunqueReading()
    let snapshot = VideoComputeSnapshot(generatedAt: now, lastAttemptAt: now,
                                        platforms: [libtv, xiaoyunque])
    let payload = VideoComputePayload.build(snapshot, now: now)

    check(payload["ok"] as? Bool == true && payload["schemaVersion"] as? Int == 2,
          "payload 带 ok / schemaVersion 2")
    check(payload["readOnly"] as? Bool == true, "payload 明确只读")
    check(payload["platformCount"] as? Int == 2, "只有两个视频平台")
    check(payload["generatedAt"] as? Int == Int(now.timeIntervalSince1970), "generatedAt 是 Unix 秒")
    let platforms = payload["platforms"] as? [[String: Any]] ?? []
    check(platforms.compactMap { $0["id"] as? String } == ["libtv", "xiaoyunque"],
          "平台顺序固定为 LibTV 在前、小云雀在后")
    check(platforms.allSatisfy { $0["localBalance"] == nil && $0["running"] == nil },
          "schema 2 里任何平台都不许再出现 localBalance / running 字段")

    let libtvJSON = platforms.first ?? [:]
    let libtvBalance = libtvJSON["balance"] as? [String: Any] ?? [:]
    check(libtvBalance["points"] as? Int == 35_336, "payload LibTV points = 35336")
    check(libtvBalance["memberPoints"] as? Int == 35_298, "payload LibTV memberPoints = 35298")
    check(libtvBalance["bonusPoints"] as? Int == 38, "payload LibTV bonusPoints = 38")
    check(libtvBalance["expiresAt"] as? Int == 1_795_103_999, "payload LibTV expiresAt")
    check(libtvBalance["nextResetAt"] as? Int == 1_795_104_000, "payload LibTV nextResetAt")
    check(libtvBalance["expiresText"] as? String == "2026-11-19 23:59", "payload expiresText 用上海时区")
    check(libtvBalance["nextUpdateAt"] as? Int == 1_795_104_000, "LibTV 下次更新来自官方 nextResetTime")
    check(libtvBalance["updateIsEstimated"] as? Bool == false, "LibTV 的更新日期不标推断")
    check(libtvBalance["updateText"] as? String == "2026-11-20 00:00:00", "LibTV 更新文案显示到秒")
    check(libtvBalance["updateCountdownText"] as? String == "剩 4天 23:29:00", "LibTV 更新倒计时精确到秒")

    let libtvQuotes = libtvJSON["quotes"] as? [[String: Any]] ?? []
    check(libtvQuotes.count == 4, "payload 保留四个 LibTV 报价")
    check(libtvQuotes.first?["id"] as? String == "libtv-seedance-2.5-480p", "LibTV 报价 id 稳定")
    check(libtvQuotes.first?["modelID"] as? String == "star-video2.5-draft", "Seedance 模型 ID")
    check(libtvQuotes.first?["pointsPerSecond"] as? Int == 20, "每秒价 20")
    check(libtvQuotes.first?["sampleCost"] as? Int == 100, "样本消耗 100")
    check(libtvQuotes.first?["sampleDurationSeconds"] as? Int == 5, "LibTV 样本 5 秒")
    check(libtvQuotes.first?["minutesText"] as? String == "29.4", "分钟文案 29.4")

    let xyqJSON = platforms.last ?? [:]
    check(xyqJSON["state"] as? String == "ok", "小云雀 state = ok")
    let xyqBalance = xyqJSON["balance"] as? [String: Any] ?? [:]
    check(xyqBalance["points"] as? Int == 6_330, "payload 小云雀 points = 6330")
    check(xyqBalance["expiresAt"] is NSNull, "小云雀没有到期时间就是 null，不是 0")
    check(xyqBalance["nextUpdateAt"] as? Int == 1_797_241_476, "payload 带预计更新日期")
    check(xyqBalance["updateIsEstimated"] as? Bool == true, "推断日期在 payload 里也标 estimated")
    check(xyqBalance["updateText"] as? String == "2026-12-14 17:44:36", "payload 更新日期文案到秒")
    check(xyqBalance["updateCountdownText"] as? String == "剩 29天 17:13:36", "payload 更新倒计时到秒")
    let xyqQuotes = xyqJSON["quotes"] as? [[String: Any]] ?? []
    check(xyqQuotes.count == 4, "小云雀四个报价都在 payload")
    check(xyqQuotes.compactMap { $0["pointsPerSecond"] as? Int } == [9, 7, 14, 33], "每秒价 9/7/14/33")
    check(xyqQuotes.compactMap { $0["minutesText"] as? String } == ["11.7", "15.1", "7.5", "3.2"],
          "分钟文案 11.7/15.1/7.5/3.2")
    check(xyqQuotes.allSatisfy { ($0["sampleDurationSeconds"] as? Int) == 1 }, "小云雀样本时长 1 秒")
    check(xyqQuotes.allSatisfy { $0["sampleCost"] is NSNull }, "价目接口没有样本消耗")

    let wire = String(data: (try? JSONSerialization.data(withJSONObject: payload)) ?? Data(),
                      encoding: .utf8) ?? ""
    for forbidden in ["usertoken", "test-token", "alice", "alice@example.com", "/Users/", "/Volumes/", "~/",
                      "jianying.com", "Cookie"] {
        check(!wire.contains(forbidden), "payload 不得出现「\(forbidden)」")
    }
    check(!containsSensitiveKey(payload), "payload 递归扫描无 token / cookie / 账户字段名")
    check(JSONSerialization.isValidJSONObject(payload), "payload 可序列化")

    // 失败 / 未配置同样进 payload，只带原因不带数值。
    let degraded = VideoComputeSnapshot(generatedAt: now, lastAttemptAt: now,
                                        platforms: [libtv, XiaoyunqueReading.failed("小云雀本机登录数据无法读取")])
    let degradedWire = String(data: (try? JSONSerialization.data(
        withJSONObject: VideoComputePayload.build(degraded, now: now))) ?? Data(), encoding: .utf8) ?? ""
    check(degradedWire.contains("小云雀本机登录数据无法读取"), "失败原因如实带出")
    check(!degradedWire.contains("6330"), "小云雀失败时不残留上次数值")

    // summary 只放摘要，但两平台的分钟数与更新日期都要在。
    let summary = VideoComputePayload.summary(snapshot, now: now)
    let summaryText = String(data: (try? JSONSerialization.data(withJSONObject: summary)) ?? Data(),
                             encoding: .utf8) ?? ""
    check(summaryText.contains("29.4") && summaryText.contains("11.7"), "status 摘要含两平台分钟数")
    check(summaryText.contains("2026-12-14 17:44:36"), "status 摘要含小云雀预计更新日期")
    let summaryPlatforms = summary["platforms"] as? [[String: Any]] ?? []
    check(summaryPlatforms.compactMap { $0["id"] as? String } == ["libtv", "xiaoyunque"], "摘要顺序稳定")
    check(summaryPlatforms.last?["updateIsEstimated"] as? Bool == true, "摘要也标 estimated")
    check(summaryPlatforms.last?["updateCountdownText"] as? String == "剩 29天 17:13:36",
          "摘要带秒级更新倒计时")
    check(!summaryText.contains("alice@example.com"), "摘要不含账户信息")
}

private func containsSensitiveKey(_ value: Any) -> Bool {
    let forbidden: Set<String> = ["token", "usertoken", "accesstoken", "refreshtoken", "api_key",
                                  "apikey", "authorization", "cookie", "cookies", "password", "secret",
                                  "email", "username", "user_id", "uid", "nickname", "avatar",
                                  "display_name", "account"]
    if let object = value as? [String: Any] {
        for (key, item) in object {
            if forbidden.contains(key.lowercased()) { return true }
            if containsSensitiveKey(item) { return true }
        }
    }
    if let array = value as? [Any] {
        return array.contains { containsSensitiveKey($0) }
    }
    return false
}

private func testSanitisingAndCredentials() {
    check(!VideoComputeText.sanitize("/Users/someone/.libtv/credentials.json").contains("/Users/"),
          "模型层脱敏移除本机路径")
    check(!VideoComputeText.sanitize("Authorization: Bearer abc").contains("abc"),
          "模型层脱敏移除凭据形状内容")
    check(VideoComputeText.sanitize("sessionid=abcdef; ntesid=1").contains("=") == false,
          "Cookie 形状文本一律替换")
    check(VideoComputeText.sanitize("uid=5237 nickname=小明").contains("5237") == false,
          "uid / 昵称形状文本一律替换")
    check(VideoComputeText.sanitize(String(repeating: "啊", count: 400)).count <= VideoComputeText.textLimit + 1,
          "自由文本截断到 200 字")
    check(VideoComputeText.sanitize("5 秒试算价格") == "5 秒试算价格", "普通文案原样保留")
    check(VideoComputeText.sanitize("小云雀服务忙，请稍后重试（ret=1014）")
            == "小云雀服务忙，请稍后重试（ret=1014）", "接口错误文案不被误伤")

    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("video-compute-credentials-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let credentials = root.appendingPathComponent("credentials.json")
    let raw = #"{"usertoken":"test-token","useruuid":"uuid-should-not-matter","webid":"web","savedAt":1,"activeAccountId":"a"}"#
    try? raw.write(to: credentials, atomically: true, encoding: .utf8)
    check(LibTVCredentials.load(from: credentials) == "test-token",
          "凭据只取 usertoken，其它字段不参与")
    try? #"{"useruuid":"no-token"}"#.write(to: credentials, atomically: true, encoding: .utf8)
    check(LibTVCredentials.load(from: credentials) == nil, "缺少 usertoken 视为未配置")
    try? #"{"usertoken":"   "}"#.write(to: credentials, atomically: true, encoding: .utf8)
    check(LibTVCredentials.load(from: credentials) == nil, "空白 usertoken 视为未配置")
}

private func testCatalog() {
    check(VideoQuoteCatalog.sampleDurationSeconds == 5, "LibTV 官方试算样本 5 秒")
    check(VideoQuoteCatalog.xiaoyunqueSampleDurationSeconds == 1, "小云雀价目按每秒表达")
    check(VideoQuoteCatalog.libtv.count == 4 && VideoQuoteCatalog.xiaoyunque.count == 4,
          "两组各四个固定组合")
    let ids = (VideoQuoteCatalog.libtv + VideoQuoteCatalog.xiaoyunque).map(\.id)
    check(Set(ids).count == ids.count, "报价 id 全局唯一")
    check(VideoQuoteCatalog.libtv.allSatisfy { $0.resourceID == nil }, "LibTV 组合不需要资源 id")
    check(VideoQuoteCatalog.xiaoyunque.allSatisfy { $0.resourceID != nil }, "小云雀组合必须带资源 id")
    check(VideoQuoteCatalog.xiaoyunqueSeedanceDraft480p.benefitType == "draft", "Seedance 走 draft 档")
    check(VideoQuoteCatalog.xiaoyunque.dropFirst().allSatisfy { $0.benefitType == nil },
          "Wan 三档按资源 id 区分")
    check(VideoPlatformReading.loading.count == 2
            && VideoPlatformReading.loading.map(\.id) == ["libtv", "xiaoyunque"],
          "首屏两个平台都是 loading")
    check(VideoComputeSnapshot.loading.platform("xiaoyunque")?.state.name == "loading",
          "快照能按 id 取到小云雀")
}

// MARK: - 侧边条（rail）视频算力区

/// rail 只借视频快照做展示：紧凑积分、三态短词、说明文案与 loading 兜底。
private func railReading(_ id: String, kind: VideoPlatformKind, state: VideoComputeState,
                         points: Double?, expiresAt: Date? = nil,
                         nextUpdateAt: Date? = nil, estimated: Bool = false) -> VideoPlatformReading {
    VideoPlatformReading(id: id,
                         title: kind == .libtv ? VideoPlatformReading.libtvTitle : VideoPlatformReading.xiaoyunqueTitle,
                         kind: kind, state: state,
                         balance: VideoBalance(points: points, memberPoints: nil, bonusPoints: nil,
                                               expiresAt: expiresAt, nextResetAt: nextUpdateAt,
                                               nextUpdateAt: nextUpdateAt, updateIsEstimated: estimated))
}

private func testRailPresentation() {
    // rail 显示完整积分：带千分位逗号，不做 K / M 缩写；缺值一律「—」，不写 0。
    // 与总览页视频卡、help 文案同一个 VideoComputeText.points 口径（小数只保留 1 位）。
    check(railReading("libtv", kind: .libtv, state: .ok, points: 35_048).railValueText == "35,048",
          "35,048 写全，不缩写")
    check(railReading("xiaoyunque", kind: .xiaoyunque, state: .ok, points: 6_330).railValueText == "6,330",
          "6,330 写全，不缩写")
    check(railReading("libtv", kind: .libtv, state: .ok, points: 1_234_567).railValueText == "1,234,567",
          "七位也写全，逗号分组")
    check(railReading("libtv", kind: .libtv, state: .ok, points: 0).railValueText == "0", "真实读到 0 才写 0")
    check(railReading("libtv", kind: .libtv, state: .ok, points: 999).railValueText == "999", "999 不补 .0")
    check(railReading("libtv", kind: .libtv, state: .ok, points: 1_729.7).railValueText == "1,729.7",
          "小数按既有口径保留 1 位")
    check(railReading("libtv", kind: .libtv, state: .ok, points: nil).railValueText == "—", "缺积分显示 —，不伪造 0")
    check(railReading("libtv", kind: .libtv, state: .ok, points: .nan).railValueText == "—", "非有限值也走 —")
    check(railReading("libtv", kind: .libtv, state: .stale("请求超时"), points: 35_048).railValueText == "35,048",
          "旧数据同样写全")

    // 短标题：全称在 168 pt 竖条里会被截断。
    check(railReading("libtv", kind: .libtv, state: .ok, points: 35_048).railTitle == "LibTV",
          "rail 用 LibTV 短标题")
    check(railReading("xiaoyunque", kind: .xiaoyunque, state: .ok, points: 6_330).railTitle == "小云雀",
          "rail 用小云雀短标题")

    // 三态：ok / stale 给积分，loading / failed / unconfigured 给短词。
    let ok = railReading("libtv", kind: .libtv, state: .ok, points: 35_048,
                         expiresAt: epoch(1_795_103_999), nextUpdateAt: epoch(1_795_104_000))
    check(ok.railValueText == "35,048", "ok 显示完整积分")
    check(ok.railHelpText.contains("视频算力"), "help 里写明是视频算力")
    check(ok.railHelpText.contains("当前积分 35,048"), "help 的精确积分与行上写的是同一个数")
    check(ok.railHelpText.contains("到期 2026-11-19 23:59:59"), "help 带到期时间")
    check(ok.railHelpText.contains("下次更新 2026-11-20 00:00:00"), "官方更新日期不写「预计」")
    check(!ok.railHelpText.contains("按近两月发放推断"), "官方日期不挂推断来源")
    check(ok.railHelpText.hasSuffix("单击查看总览"), "help 说明点击行为")

    let estimated = railReading("xiaoyunque", kind: .xiaoyunque, state: .ok, points: 6_330,
                                nextUpdateAt: epoch(1_797_241_476), estimated: true)
    check(estimated.railHelpText.contains("预计更新 2026-12-14 17:44:36（按近两月发放推断）"),
          "推断的更新日期必须标来源")
    check(estimated.railHelpText.contains("当前积分 6,330"), "小云雀 help 带精确积分")
    check(!estimated.railHelpText.contains("到期"), "没有到期时间就不写，不编造")

    let stale = ok.withState(.stale("请求超时"))
    check(stale.railValueText == "35,048", "旧数据仍显示上次读数，且同样写全")
    check(stale.railHelpText.contains("旧数据"), "help 必须标出旧数据")
    check(stale.railAccessibilityValue.contains("旧数据"), "无障碍同样标出旧数据")

    check(railReading("libtv", kind: .libtv, state: .loading, points: nil).railValueText == "…", "加载中用省略号")
    check(railReading("libtv", kind: .libtv, state: .failed("读取失败"), points: nil).railValueText == "失败",
          "失败用短词")
    check(railReading("libtv", kind: .libtv, state: .unconfigured("未配置凭据"), points: nil).railValueText == "未配",
          "未配置用短词")
    check(railReading("libtv", kind: .libtv, state: .ok, points: nil).railValueText == "—",
          "ok 但缺数值也不填 0")

    // 文案出口脱敏：上游意外带出的路径或凭据形状不能进 help / 无障碍。
    let leaky = railReading("libtv", kind: .libtv, state: .failed("请求 /Users/zheng/token=abc 失败"), points: nil)
    check(!leaky.railHelpText.contains("/Users/") && !leaky.railHelpText.contains("token="),
          "rail 文案不带本机路径与凭据")

    // loading 兜底：快照里还没有平台时给两条占位，窗口高度与内容才不会错位。
    let empty = VideoComputeSnapshot(platforms: [])
    check(empty.railReadings.count == 2, "空快照兜底成两条占位")
    check(empty.railReadings.map(\.id) == [VideoPlatformReading.libtvID, VideoPlatformReading.xiaoyunqueID],
          "兜底顺序固定为 libtv、xiaoyunque")
    check(empty.railReadings.allSatisfy { $0.state == .loading }, "兜底一律是 loading，不冒充数值")
    let filled = VideoComputeSnapshot(platforms: [ok, estimated])
    check(filled.railReadings == [ok, estimated], "有平台时原样返回，不重排")
}

// MARK: - 入口

testAccountParsing()
testMemberPowerParsing()
testQuoteParsing()
testComposition()
testSingleQuoteFailure()
testMemberPowerFallback()
testXiaoyunqueCreditParsing()
testXiaoyunquePriceParsing()
testXiaoyunqueHistoryParsing()
testXiaoyunqueSignature()
testXiaoyunqueComposition()
testXiaoyunquePartialFailures()
testCountdownText()
testPayload()
testSanitisingAndCredentials()
testCatalog()
testRailPresentation()

if failures.isEmpty {
    print("Video compute tests passed: LibTV parsing and fallbacks, Xiaoyunque credit / price / history parsing, signature sample, minute conversion, estimated update date, countdown text, payload schema 2, sanitising, rail full-number points and loading fallback")
    exit(0)
} else {
    failures.forEach { print("Video compute test failed: \($0)") }
    exit(1)
}
