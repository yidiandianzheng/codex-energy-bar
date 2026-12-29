import Foundation

// 视频算力 fixture 回归：只编译纯模型 / 解析 / payload 文件，不依赖 SwiftUI，也不链 SQLite。
// 覆盖 LibTV account / memberPower / 试算响应解析、分钟换算、单项失败保留、memberPower 回退，
// 小云雀 credit / 价目 / 流水解析、预计更新日期、签名样例、状态组合，
// 新片场 AIGC 的 Shotlab 余额解析与状态组合，以及 payload 的 schema 与脱敏边界。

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
    VideoQuoteCatalog.libtv.prefix(sampleCosts.count).enumerated().map { index, definition in
        guard index < sampleCosts.count, let cost = sampleCosts[index] else {
            return LibTVVideoComputeClient.failedOutcome(definition)
        }
        return LibTVQuoteOutcome(definition: definition,
                                 sampleDurationSeconds: VideoQuoteCatalog.sampleDurationSeconds,
                                 sampleCost: Double(cost),
                                 pointsPerSecond: Double(cost) / Double(VideoQuoteCatalog.sampleDurationSeconds), quotedAt: now)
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
    check(LibTVParsing.failureReason(from: Data(#"{"code":401,"msg":"未登录","data":null}"#.utf8))
            == "LibTV 登录已失效（code=401 未登录），请在 LibTV 客户端重新登录后重试",
          "401 归类成登录失效，不再报「无法解析」")
    check(LibTVParsing.failureReason(from: Data(#"{"code":10021,"msg":"参数错误","data":{}}"#.utf8))
            == "LibTV 接口返回异常（code=10021 参数错误）",
          "其它非 0 code 保留官方 code 与 msg")
    check(LibTVParsing.failureReason(from: Data(#"{"code":0,"data":{}}"#.utf8)) == nil,
          "code 0 没有失败原因")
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
    check(reading.quotes.count == 4 && reading.quotes.allSatisfy { $0.quotedAt == now }, "四笔试算及其独立采集时间都保留")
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
    let loginExpired = #"{"ret":"1015","errmsg":"login required","data":{}}"#
    check(XiaoyunqueParsing.failureReason(from: Data(loginExpired.utf8))
            == "小云雀会话校验未通过（ret=1015），请先在小云雀客户端打开工作台后重试；仍失败可重新登录小云雀",
          "1015 保留错误码，给可操作建议但不武断断言必须重新登录")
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

    let expected: [Double?] = [9, 7, 14, 33, 12, nil, nil, nil]
    let rates = VideoQuoteCatalog.xiaoyunque.map { $0.rate(from: xyqPrices) }
    check(rates == expected, "已返回价目按资源 + 权益类型匹配：9 / 7 / 14 / 33 积分每秒")
    check(xyqPrices["cc_biz_video_agent_seedance25_480p|draft"] == 9, "draft 单价挂在资源 + 权益键上")
    check(xyqPrices["cc_biz_video_agent_seedance25_480p"] == nil,
          "同一资源有两种权益价时不允许退化成裸资源键")
    check(xyqPrices["draft"] == nil, "权益类型不能跨资源匹配")
    check(xyqPrices["standard"] == nil, "权益类型不唯一时不挂裸键")
    check(XiaoyunqueParsing.priceKeys(for: VideoQuoteCatalog.xiaoyunqueSeedanceDraft480p)
            == ["cc_biz_video_agent_seedance25_480p|draft",
                "cc_biz_video_agent_seedance25_draft_480p|draft",
                "cc_biz_video_agent_seedance25_480p|cc_biz_video_agent_seedance25_draft_480p",
                "cc_biz_video_agent_seedance25_draft_480p"],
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
    let split = XiaoyunqueParsing.prices(from: Data(splitResources.utf8))
    let splitRates = VideoQuoteCatalog.xiaoyunque.map { $0.rate(from: split) }
    check(splitRates == expected, "两套资源同时出现时四项价目仍是 9 / 7 / 14 / 33")

    let fullBenefit = #"{"ret":0,"data":{"metadata_list":[{"resource_id":"cc_biz_video_agent_seedance25_720p","benefits_pay_strategy":[{"benefit_type":"cc_biz_video_agent_seedance25_720p","credit_unit_price":30},{"benefit_type":"cc_biz_video_agent_seedance25_720p_with_reference","credit_unit_price":20}]}]}}"#
    let observed = XiaoyunqueReading.make(points: nil, memberPoints: nil, bonusPoints: nil,
                                         rates: XiaoyunqueParsing.prices(from: Data(fullBenefit.utf8)), update: nil,
                                         now: now.addingTimeInterval(40), quotedAt: now)
    let priced = observed.quotes.filter(\.hasRate)
    check(priced.count == 1 && priced.first?.rateText == "30/秒" && priced.first?.quotedAt == now,
          "余额失败仍保留独立采集时间，仅匹配当前资源及无参考权益")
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

    check(reading.quotes.count == 8, "八项价目都列出")
    check(reading.quotes.map(\.rateText) == ["9/秒", "7/秒", "14/秒", "33/秒", "12/秒", "—", "—", "—"], "每秒价来自价目接口")
    check(reading.quotes.map(\.minutesText) == ["11.7", "15.1", "7.5", "3.2", "8.8", "—", "—", "—"], "分钟换算 11.7 / 15.1 / 7.5 / 3.2")
    checkClose(reading.quotes.map(\.minutesRemaining)[0] ?? -1, 11.7222, message: "6330/9/60 = 11.72 分钟")
    check(reading.quotes.allSatisfy { $0.sampleDurationSeconds == 1 }, "小云雀样本时长按 1 秒表达")
    check(reading.quotes.allSatisfy { $0.sampleCost == nil }, "价目接口不给样本消耗，不编一个")
    check(reading.quotes.filter(\.hasRate).allSatisfy { $0.failureText == nil }, "有价项不留失败原因")
    check(reading.quotes.map(\.id) == ["xiaoyunque-seedance-2.5-draft-480p", "xiaoyunque-wan-3.0-480p",
                                       "xiaoyunque-wan-3.0-720p", "xiaoyunque-wan-3.0-1080p",
                                       "xiaoyunque-seedance-2.5-standard-480p", "xiaoyunque-seedance-2.5-standard-720p",
                                       "xiaoyunque-seedance-2.5-standard-1080p", "xiaoyunque-seedance-2.5-standard-4k"],
          "报价 id 稳定")
}

private func testXiaoyunquePartialFailures() {
    // 价目失败：积分照常显示，四行标「价目读取失败」，不许出现 0 分钟。
    let noPrices = xiaoyunqueReading(rates: [:], failure: "小云雀价目无法解析")
    check(noPrices.state == .ok, "价目失败不拖垮积分")
    check(noPrices.pointsText == "6,330", "价目失败时积分仍是 6,330")
    check(noPrices.quotes.count == 8, "八项都保留")
    check(noPrices.quotes.allSatisfy { !$0.hasRate && $0.quotedAt == nil }, "没有价目时不填价")
    check(noPrices.quotes.map(\.failureText) == Array(repeating: "价目读取失败", count: 8),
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
    check(noPoints.quotes.count == 8, "失败时价目行仍在，只缺分钟数")
    check(noPoints.quotes.allSatisfy { $0.minutesText == "—" }, "积分未知时不折算分钟数")

    // 文案由客户端在缺登录 / 读不到本机数据时使用，这里钉住字句。
    let unconfigured = XiaoyunqueReading.unconfigured("未检测到小云雀本机登录数据，请先在小云雀客户端登录")
    check(unconfigured.state.name == "unconfigured" && unconfigured.showsData == false,
          "未登录是 unconfigured，不是 0 积分")
    check(unconfigured.quotes.count == 8, "未登录也列出既有档位")
    check(unconfigured.quotes.allSatisfy { $0.failureText == "价目读取失败" }, "未登录时价目行说明读取失败")
    let failed = XiaoyunqueReading.failed("小云雀本机登录数据无法读取")
    check(failed.state.name == "failed", "本机数据打不开是 failed")
}

// MARK: - 新片场 AIGC（Shotlab）

/// `shotlab credits balance --json` 的真实形状：钱包给原子数与小数位，空间名用于套餐位。
private let xpcBalanceFixture = #"""
{"ok":true,"data":{"payer_id":"10617818","payer_type":"personal","space":{"name":"个人空间","space_id":"10617818","space_type":"personal","readable":true,"writable":true},"wallet":{"balance_atomic":100934,"currency":"creation_coin","decimal_places":1,"display_amount":"10093.4","status":"available"}}}
"""#

private func testXinpianchangParsing() {
    guard let credit = XinpianchangParsing.credit(from: Data(xpcBalanceFixture.utf8)) else {
        failures.append("新片场余额 fixture 应能解析")
        return
    }
    checkClose(credit.points, 10_093.4, message: "100934 / 10^1 = 10093.4 创作币")
    check(credit.plan == "个人空间", "空间名放进套餐位")

    let displayOnly = #"{"ok":true,"data":{"wallet":{"display_amount":"88.5"}}}"#
    checkClose(XinpianchangParsing.credit(from: Data(displayOnly.utf8))?.points, 88.5,
               message: "没有原子数时退回 display_amount")
    check(XinpianchangParsing.credit(from: Data(#"{"ok":true,"data":{"wallet":{}}}"#.utf8)) == nil,
          "没有余额字段时不编造 0")
    check(XinpianchangParsing.credit(from: Data(#"{"ok":false,"error":{"code":"network_error"}}"#.utf8)) == nil,
          "ok 为 false 不解析成余额")
    check(XinpianchangParsing.credit(from: Data("not json".utf8)) == nil, "坏 JSON 不解析成余额")

    check(XinpianchangParsing.failureState(
        from: Data(#"{"ok":false,"error":{"code":"network_error","message":"网络请求未确认"}}"#.utf8))
            == .failed("Shotlab 网络请求失败，请稍后重试"), "网络错误给可读分类")
    check(XinpianchangParsing.failureState(
        from: Data(#"{"ok":false,"error":{"code":"invalid_credentials","message":"登录失效"}}"#.utf8))
            == .unconfigured("Shotlab 登录已失效，请重新登录 Shotlab"), "登录失效按未配置处理")
    check(XinpianchangParsing.failureState(
        from: Data(#"{"ok":false,"error":{"code":"other","message":"余额服务维护"}}"#.utf8))
            == .failed("余额服务维护"), "其它错误保留官方文案")
    check(XinpianchangParsing.failureState(from: Data(#"{"ok":true,"data":{}}"#.utf8)) == nil,
          "成功响应没有失败状态")
}

private func testXinpianchangComposition() {
    let credit = XinpianchangParsing.credit(from: Data(xpcBalanceFixture.utf8))
    let reading = XinpianchangVideoComputeClient.makeReading(credit: credit, state: .ok, now: now)
    check(reading.id == "xinpianchang" && reading.kind == .xinpianchang, "新片场平台 id / kind 稳定")
    check(reading.title == "新片场 AIGC", "卡片标题")
    check(reading.railTitle == "新片场", "rail 用短标题")
    check(reading.pointsText == "10,093.4", "创作币按既有口径显示，小数保留 1 位")
    check(reading.railAccessibilityValue.contains("创作币 10,093.4"), "竖条读出新片场本位单位")
    check(reading.plan == "个人空间", "空间名作为套餐位展示")
    check(reading.balance?.expiresAt == nil && reading.balance?.nextUpdateAt == nil,
          "CLI 不提供到期 / 更新日期时不编造")
    check(reading.quotes.isEmpty, "不伪造视频报价")
    check(reading.note?.contains("Shotlab") == true, "note 说明数据来自本机 Shotlab CLI")

    let missing = XinpianchangVideoComputeClient.makeReading(
        credit: nil, state: .unconfigured(XinpianchangVideoComputeClient.missingCLIMessage), now: now)
    check(missing.state.name == "unconfigured" && missing.showsData == false,
          "没有 CLI 时是未配置，不是 0 积分")
    check(missing.railValueText == "没充值", "rail 未配置短词")
}

private func testFailureRailLines() {
    let lastSuccess = now.addingTimeInterval(-23 * 60)
    var reading = railReading("libtv", kind: .libtv, state: .failed("LibTV 登录已失效"), points: nil)
    reading.lastSuccessAt = lastSuccess
    check(reading.railDateLines == ["上次成功 " + VideoComputeText.railDate(lastSuccess)],
          "失败时 rail 写上次成功时间，不再写「积分到期 未取得」")
    check(reading.railDetailParts.contains { $0.hasPrefix("上次成功 ") },
          "help 明细里也带上次成功时间")
    var neverSucceeded = railReading("xiaoyunque", kind: .xiaoyunque,
                                     state: .failed("小云雀登录会话已失效"), points: nil)
    neverSucceeded.lastSuccessAt = nil
    check(neverSucceeded.railDateLines.isEmpty,
          "从未成功过就不编时间，行下不占位")
    // 短提示不能吃掉详情：错误码、建议与上次成功必须同时留在 help / 无障碍里。
    var actionable = railReading("xiaoyunque", kind: .xiaoyunque, state: .failed(
        "小云雀会话校验未通过（ret=1015），请先在小云雀客户端打开工作台后重试；仍失败可重新登录小云雀"),
        points: nil)
    actionable.lastSuccessAt = lastSuccess
    check(actionable.railValueText == "会话异常" && actionable.railDateLines
            == ["上次成功 " + VideoComputeText.railDate(lastSuccess)],
          "短提示与上次成功时间同时保留")
    check(actionable.railHelpText.contains("ret=1015")
        && actionable.railAccessibilityValue.contains("ret=1015"),
          "help 与无障碍都保留机器可读错误码")
}

private func testPersonalCreditsCLI() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let command = folder.appendingPathComponent("fixture")
    let client = XiaoyunqueVideoComputeClient(cookieDatabaseURL: folder.appendingPathComponent("missing"),
                                             creditTool: command)
    func probe(_ json: String, exitCode: Int = 0) throws -> VideoPlatformReading {
        let script = """
        #!/bin/sh
        [ "$*" = "get-credit-balance --team-id 0" ] || exit 42
        echo 'private diagnostic' >&2
        echo '\(json)'
        exit \(exitCode)
        """
        try script.write(to: command, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: command.path)
        return client.fetch(now: now)
    }
    let personal = try probe(#"{"total_remain_amount":"2468"}"#)
    check(personal.state == .ok && personal.railValueText == "2,468", "小云雀个人空间可回退到官方 CLI")
    check(personal.balance?.memberPoints == nil && personal.balance?.bonusPoints == nil
        && personal.balance?.nextUpdateAt == nil && (personal.note ?? "").contains("个人空间")
        && !(personal.note ?? "").contains("private diagnostic"), "个人余额不补分项、不混用桌面流水或泄露诊断")
    let zero = try probe(#"{"total_remain_amount":0}"#)
    check(zero.state == .ok && zero.balance?.points == 0, "小云雀真实零余额是有效读数")
    for invalid in ["{}", "bad", #"{"total_remain_amount":true}"#, #"{"total_remain_amount":"-4"}"#,
                    #"{"total_remain_amount":"NaN"}"#, #"{"total_remain_amount":"inf"}"#] {
        let reading = try probe(invalid)
        check(reading.balance?.points == nil && !reading.state.isUsable, "CLI 无效值不能冒充积分")
    }
    let failed = try probe(#"{"total_remain_amount":"3"}"#, exitCode: 1)
    check(failed.balance?.points == nil, "CLI 失败不采信输出")
}

private func testXinpianchangCLIOutput() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let executable = directory.appendingPathComponent("shotlab-fixture")
    let client = XinpianchangVideoComputeClient(executableURL: executable, timeout: 5)

    func writeScript(_ body: String) throws {
        try ("#!/bin/sh\n" + body).write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    }

    try writeScript("""
    /bin/dd if=/dev/zero bs=1024 count=512 1>&2 2>/dev/null
    printf '%s' '\(xpcBalanceFixture)'
    """)
    checkClose(client.fetch(now: now).balance?.points, 10_093.4,
               message: "进程写满 stderr 后仍能返回 stdout 的余额")

    try writeScript("""
    printf '%s' '{"ok":false,"error":{"code":"invalid_credentials"}}' >&2
    exit 1
    """)
    check(client.fetch(now: now).state == .unconfigured("Shotlab 登录已失效，请重新登录 Shotlab"),
          "stderr 上的结构化错误能识别失效登录")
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
    let xinpianchang = XinpianchangVideoComputeClient.makeReading(
        credit: XinpianchangParsing.credit(from: Data(xpcBalanceFixture.utf8)), state: .ok, now: now)
    let snapshot = VideoComputeSnapshot(generatedAt: now, lastAttemptAt: now,
                                        platforms: [libtv, xiaoyunque, xinpianchang])
    let payload = VideoComputePayload.build(snapshot, now: now)

    check(payload["ok"] as? Bool == true && payload["schemaVersion"] as? Int == 2,
          "payload 带 ok / schemaVersion 2")
    check(payload["readOnly"] as? Bool == true, "payload 明确只读")
    check(payload["platformCount"] as? Int == 3, "三个视频平台")
    check(payload["generatedAt"] as? Int == Int(now.timeIntervalSince1970), "generatedAt 是 Unix 秒")
    let platforms = payload["platforms"] as? [[String: Any]] ?? []
    check(platforms.compactMap { $0["id"] as? String } == ["libtv", "xiaoyunque", "xinpianchang"],
          "平台顺序固定为 LibTV、小云雀、新片场")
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

    let xyqJSON = platforms.first { $0["id"] as? String == "xiaoyunque" } ?? [:]
    check(xyqJSON["state"] as? String == "ok", "小云雀 state = ok")
    let xyqBalance = xyqJSON["balance"] as? [String: Any] ?? [:]
    check(xyqBalance["points"] as? Int == 6_330, "payload 小云雀 points = 6330")
    check(xyqBalance["expiresAt"] is NSNull, "小云雀没有到期时间就是 null，不是 0")
    check(xyqBalance["nextUpdateAt"] as? Int == 1_797_241_476, "payload 带预计更新日期")
    check(xyqBalance["updateIsEstimated"] as? Bool == true, "推断日期在 payload 里也标 estimated")
    check(xyqBalance["updateText"] as? String == "2026-12-14 17:44:36", "payload 更新日期文案到秒")
    check(xyqBalance["updateCountdownText"] as? String == "剩 29天 17:13:36", "payload 更新倒计时到秒")
    let xyqQuotes = xyqJSON["quotes"] as? [[String: Any]] ?? []
    check(xyqQuotes.count == 8, "小云雀八个报价都在 payload")
    check(xyqQuotes.compactMap { $0["pointsPerSecond"] as? Int } == [9, 7, 14, 33, 12], "每秒价 9/7/14/33")
    check(xyqQuotes.compactMap { $0["minutesText"] as? String } == ["11.7", "15.1", "7.5", "3.2", "8.8", "—", "—", "—"],
          "分钟文案 11.7/15.1/7.5/3.2")
    check(xyqQuotes.allSatisfy { ($0["sampleDurationSeconds"] as? Int) == 1 }, "小云雀样本时长 1 秒")
    check(xyqQuotes.allSatisfy { $0["sampleCost"] is NSNull }, "价目接口没有样本消耗")

    let xpcJSON = platforms.first { $0["id"] as? String == "xinpianchang" } ?? [:]
    check(xpcJSON["state"] as? String == "ok", "新片场 state = ok")
    let xpcBalance = xpcJSON["balance"] as? [String: Any] ?? [:]
    check(xpcBalance["points"] as? Double == 10_093.4, "payload 新片场 points = 10093.4")
    check(xpcBalance["expiresAt"] is NSNull && xpcBalance["nextUpdateAt"] is NSNull,
          "新片场没有到期 / 更新日期就是 null")
    check(xpcJSON["plan"] as? String == "个人空间", "payload 带空间名")
    check((xpcJSON["quotes"] as? [[String: Any]])?.isEmpty == true, "新片场不伪造报价")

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

    // summary 只放摘要，但三平台的分钟数、更新日期与余额都要在。
    let summary = VideoComputePayload.summary(snapshot, now: now)
    let summaryText = String(data: (try? JSONSerialization.data(withJSONObject: summary)) ?? Data(),
                             encoding: .utf8) ?? ""
    check(summaryText.contains("29.4") && summaryText.contains("11.7"), "status 摘要含两平台分钟数")
    check(summaryText.contains("2026-12-14 17:44:36"), "status 摘要含小云雀预计更新日期")
    let summaryPlatforms = summary["platforms"] as? [[String: Any]] ?? []
    check(summaryPlatforms.compactMap { $0["id"] as? String } == ["libtv", "xiaoyunque", "xinpianchang"],
          "摘要顺序稳定")
    let summaryXYQ = summaryPlatforms.first { $0["id"] as? String == "xiaoyunque" }
    check(summaryXYQ?["updateIsEstimated"] as? Bool == true, "摘要也标 estimated")
    check(summaryXYQ?["updateCountdownText"] as? String == "剩 29天 17:13:36",
          "摘要带秒级更新倒计时")
    let summaryXPC = summaryPlatforms.first { $0["id"] as? String == "xinpianchang" }
    check(summaryXPC?["points"] as? Double == 10_093.4 && summaryXPC?["balanceText"] as? String == "10,093.4",
          "摘要带新片场创作币")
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
    check(VideoQuoteCatalog.libtv.contains { $0.modelID == "star-video2.5" && $0.resolution == "4k" } && VideoQuoteCatalog.xiaoyunque.count == 8,
          "正式档包含 4K，保留平台独立目录")
    let ids = (VideoQuoteCatalog.libtv + VideoQuoteCatalog.xiaoyunque).map(\.id)
    check(Set(ids).count == ids.count, "报价 id 全局唯一")
    check(VideoQuoteCatalog.libtv.allSatisfy { $0.resourceID == nil }, "LibTV 组合不需要资源 id")
    check(VideoQuoteCatalog.xiaoyunque.allSatisfy { $0.resourceID != nil }, "小云雀组合必须带资源 id")
    check(VideoQuoteCatalog.xiaoyunqueSeedanceDraft480p.benefitType == "draft", "Seedance 走 draft 档")
    check(VideoQuoteCatalog.xiaoyunque.filter { $0.modelID == "wan3.0" }.allSatisfy { $0.benefitType == nil },
          "Wan 三档按资源 id 区分")
    check(VideoPlatformReading.loading.count == 3
            && VideoPlatformReading.loading.map(\.id) == ["libtv", "xiaoyunque", "xinpianchang"],
          "首屏三个平台都是 loading")
    check(VideoComputeSnapshot.loading.platform("xiaoyunque")?.state.name == "loading",
          "快照能按 id 取到小云雀")
    check(VideoComputeSnapshot.loading.platform("xinpianchang")?.state.name == "loading",
          "快照能按 id 取到新片场")
}

// MARK: - 侧边条（rail）视频算力区

/// rail 只借视频快照做展示：紧凑积分、三态短词、说明文案与 loading 兜底。
private func railReading(_ id: String, kind: VideoPlatformKind, state: VideoComputeState,
                         points: Double?, expiresAt: Date? = nil,
                         nextUpdateAt: Date? = nil, estimated: Bool = false) -> VideoPlatformReading {
    let title: String
    switch kind {
    case .libtv: title = VideoPlatformReading.libtvTitle
    case .xiaoyunque: title = VideoPlatformReading.xiaoyunqueTitle
    case .xinpianchang: title = VideoPlatformReading.xinpianchangTitle
    }
    return VideoPlatformReading(id: id,
                         title: title,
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
    check(railReading("xinpianchang", kind: .xinpianchang, state: .ok, points: 10_093.4).railTitle == "新片场",
          "rail 用新片场短标题")
    check(railReading("xinpianchang", kind: .xinpianchang, state: .ok, points: 10_093.4).railValueText == "10,093.4",
          "rail 显示新片场创作币")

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
    // 现场 BUG-001 / 002：侧栏的「失败」必须能指向下一步，而不是一个笼统结论。
    let xiaoyunque1015 = railReading("xiaoyunque", kind: .xiaoyunque, state:
        .failed(XiaoyunqueParsing.failureReason(from: Data(#"{"ret":"1015","errmsg":"login required","data":{}}"#.utf8))!),
        points: nil)
    check(xiaoyunque1015.railValueText == "会话异常", "1015 在侧栏显示「会话异常」")
    check(xiaoyunque1015.railHelpText.contains("ret=1015")
        && xiaoyunque1015.railHelpText.contains("小云雀客户端"),
          "详情仍保留错误码与建议")
    let upstream = railReading("xinpianchang", kind: .xinpianchang, state:
        XinpianchangParsing.failureState(from: Data(#"{"ok":false,"error":{"code":"upstream_error"}}"#.utf8))!,
        points: nil)
    check(upstream.railValueText == "服务异常", "upstream_error 在侧栏显示「服务异常」")
    check(upstream.railHelpText.contains("upstream_error") && upstream.railHelpText.contains("官网"),
          "新片场详情保留错误码与官网核对建议")
    check(railReading("xiaoyunque", kind: .xiaoyunque,
        state: .failed("小云雀服务忙，请稍后重试（ret=1014）"), points: nil).railValueText == "服务异常",
        "限流也归入服务异常，不误导成登录问题")
    check(railReading("xinpianchang", kind: .xinpianchang,
        state: .failed("Shotlab 登录已失效，请重新登录 Shotlab"), points: nil).railValueText == "需登录",
        "只有明确登录失败才提示需登录")
    check(railReading("libtv", kind: .libtv, state: .unconfigured("未配置凭据"), points: nil).railValueText == "没充值",
          "未配置用短词")
    check(railReading("libtv", kind: .libtv, state: .ok, points: nil).railValueText == "—",
          "ok 但缺数值也不填 0")

    // 文案出口脱敏：上游意外带出的路径或凭据形状不能进 help / 无障碍。
    let leaky = railReading("libtv", kind: .libtv, state: .failed("请求 /Users/demo/token=abc 失败"), points: nil)
    check(!leaky.railHelpText.contains("/Users/") && !leaky.railHelpText.contains("token="),
          "rail 文案不带本机路径与凭据")

    // loading 兜底：快照里还没有平台时给三条占位，窗口高度与内容才不会错位。
    let empty = VideoComputeSnapshot(platforms: [])
    check(empty.railReadings.count == 3, "空快照兜底成三条占位")
    check(empty.railReadings.map(\.id) == [VideoPlatformReading.libtvID, VideoPlatformReading.xiaoyunqueID,
                                           VideoPlatformReading.xinpianchangID],
          "兜底顺序固定为 libtv、xiaoyunque、xinpianchang")
    check(empty.railReadings.allSatisfy { $0.state == .loading }, "兜底一律是 loading，不冒充数值")
    let filled = VideoComputeSnapshot(platforms: [ok, estimated])
    check(filled.railReadings == [ok, estimated], "有平台时原样返回，不重排")
}

// 两个平台请求交错时，仅合并本次返回的平台；整批加入已在跑的平台。
private func testScopedMonitor() {
    let lock = NSLock()
    var calls: [VideoPlatformKind: Int] = [:]
    let gate = DispatchSemaphore(value: 0)
    let monitor = VideoComputeMonitor(timeout: 2) { kind, _ in
        lock.lock()
        calls[kind, default: 0] += 1
        let call = calls[kind]
        lock.unlock()
        if kind == .xinpianchang, call == 1 {
            _ = gate.wait(timeout: .now() + 2)
        }
        if kind == .xinpianchang, call == 2 {
            return VideoPlatformReading(id: kind.rawValue, title: "测试平台", kind: kind, state: .failed("服务异常"))
        }
        return railReading(kind.rawValue, kind: kind, state: .ok, points: 17)
    }
    var snapshot = VideoComputeSnapshot.loading
    var active: Set<VideoPlatformKind> = []
    monitor.onSnapshot = { snapshot = $0; active = $1 }
    func waitFor(_ until: () -> Bool) -> Bool {
        let limit = Date().addingTimeInterval(3)
        while !until(), Date() < limit {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        return until()
    }
    monitor.refresh(platform: .xinpianchang)
    check(waitFor { active == [.xinpianchang] }, "单平台重试只触发目标")
    monitor.refresh()
    check(waitFor { snapshot.libtv?.state == .ok && snapshot.xiaoyunque?.state == .ok && active == [.xinpianchang] },
          "整批可先收回其它平台，保留目标平台的在途状态")
    gate.signal()
    check(waitFor { snapshot.xinpianchang?.state == .ok && active.isEmpty }, "本次成功写回")
    let first = snapshot
    monitor.refresh(platform: .xinpianchang)
    check(waitFor { snapshot.xinpianchang?.state == .failed("服务异常") && active.isEmpty }, "失败只改目标卡")
    check(first.xinpianchang?.lastSuccessAt != nil && snapshot.xinpianchang?.lastSuccessAt == first.xinpianchang?.lastSuccessAt &&
          snapshot.xinpianchang?.balance == nil, "保留平台成功时间，失败不带旧余额")
    check(first.libtv == snapshot.libtv && first.xiaoyunque == snapshot.xiaoyunque, "其它平台时间和余额原样保留")
    lock.lock()
    let counts = calls
    lock.unlock()
    check(counts == [.libtv: 1, .xiaoyunque: 1, .xinpianchang: 2], "单次重试不多发请求，重叠的整批不重复读取")
    check(VideoPlatformKind.allCases.map { $0.officialURL.absoluteString } ==
          ["https://www.liblib.tv/", "https://www.xiaoyunque.com/home", "https://aigc.xinpianchang.com/"],
          "各平台官网按钮指向已核对的完整页面地址")
    check(XinpianchangParsing.failureState(from: Data(#"{"ok":false,"error":{"code":"upstream_error"}}"#.utf8))
        == .failed("新片场余额服务返回异常（upstream_error）。可打开官网核对当前空间余额。"), "上游错误附中文说明")
}

private func testLowCreditHighlight() {
    for kind in VideoPlatformKind.allCases {
        let limit: Double
        switch kind {
        case .libtv: limit = 5000
        case .xiaoyunque: limit = 1500
        case .xinpianchang: limit = 50 * 2500.0 / 188
        }
        var reading = railReading(kind.rawValue, kind: kind, state: .ok, points: limit - 0.001)
        func isLow() -> Bool { reading.hasLowPoints(at: now) }
        check(isLow(), "低于各自提醒线：\(kind)")
        if kind != .xinpianchang { check(reading.railValueText.hasPrefix("<"), "千分位进位：\(kind)") }
        reading.balance?.points = limit
        check(!isLow(), "刚好等于阈值不标红：\(kind)")
        reading.personalConversion = VideoCreditConversion(paidCNY: 50, receivedCredits: 100)
        reading.balance?.points = 100
        check(isLow() == (kind != .xinpianchang), "个人换算覆盖参考价，固定积分线优先：\(kind)")
        reading.balance?.points = 99.99
        check(isLow(), "个人折算低于50元：\(kind)")
        reading.balance?.points = 0
        check(isLow(), "真实零余额标红：\(kind)")
        reading.balance?.expiresAt = now
        check(!isLow(), "已到期余额不标红：\(kind)")
        reading.balance?.expiresAt = nil
        for state in [VideoComputeState.loading, .unconfigured("未配置"), .failed("失败"), .stale("过期")] {
            reading.state = state
            check(!isLow(), "非实时状态不标红：\(kind) \(state)")
        }
        reading.state = .ok
        reading.balance?.points = nil
        check(!isLow(), "缺余额不标红：\(kind)")
    }
}

private func testWebsiteReadings() {
    let grants = VideoWebObservation.Grants(account: "personal",
        previous: date("2026-11-14T17:44:00+08:00")!, latest: date("2026-12-14T17:48:00+08:00")!)
    let checked = date("2026-12-20T18:36:00+08:00")!
    let day = grants.nextDay(for: "personal", now: checked)
    check(day == "2027-01-14", "跨年按自然月推算到天")
    check(grants.nextDay(for: "different", now: checked) == nil
        && grants.nextDay(for: "personal", now: date("2027-01-15T00:00:00+08:00")!) == nil,
        "换账号或超过预计日期不能继续沿用")
    var xy = railReading("xiaoyunque", kind: .xiaoyunque, state: .ok, points: 650)
    xy.balance?.estimatedUpdateDay = day
    xy.balance?.updateIsEstimated = true
    check(xy.railDateLines == ["预计更新 2027-01-14"] && xy.balance?.nextUpdateAt == nil,
          "侧栏只展示可核实的发放日，不虚构时间")
    var lib = railReading("libtv", kind: .libtv, state: .ok, points: 100,
                          expiresAt: epoch(1_795_103_999), nextUpdateAt: epoch(1_795_104_000))
    lib.balance?.membershipEndDay = "2027-06-24"
    check(lib.railDateLines == ["积分到期 2026-11-19 23:59", "额度更新 2026-11-20 00:00"]
          && !lib.railHelpText.contains("会员到期"), "LibTV 只显示两项积分时间")
    let wallet = VideoWebObservation.Wallet(account: "personal", checkedAt: checked, points: 123.4)
    let failure = VideoComputeState.failed("upstream_error")
    let snapshot = wallet.fallback(for: "personal", now: checked, failure: failure)
    check(snapshot?.railValueText == "123.4" && snapshot?.railDateLines == ["官网核对 2026-12-20 18:36"]
          && snapshot?.currentPoints(at: checked) == nil && snapshot?.state.name == "stale",
          "网页值有核对时间，不作为可用实时余额")
    check(wallet.fallback(for: "other", now: checked, failure: failure) == nil
        && wallet.fallback(for: "personal", now: checked, failure: .ok) == nil
        && wallet.fallback(for: "personal", now: checked.addingTimeInterval(86400), failure: failure) == nil
        && wallet.fallback(for: "personal", now: checked.addingTimeInterval(-10), failure: failure) == nil,
        "新片场换号、过期、未来时间或实时查询成功都不用旧记录")
}

// MARK: - 入口

testWebsiteReadings()

testLowCreditHighlight()
testScopedMonitor()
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
testXinpianchangParsing()
testXinpianchangComposition()
testFailureRailLines()
do { try testPersonalCreditsCLI() }
catch { failures.append("小云雀 CLI fixture 无法运行：\(error)") }
do { try testXinpianchangCLIOutput() }
catch { failures.append("新片场 CLI fixture 无法运行：\(error)") }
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
