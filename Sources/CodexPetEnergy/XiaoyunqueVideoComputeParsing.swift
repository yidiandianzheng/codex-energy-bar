import CryptoKit
import Foundation

// 小云雀（剪映 AI 视频工作台，xyq.jianying.com）只读接口的响应解析与请求签名。
// 本文件只做「字节进、值出」加一次纯字符串哈希：不联网、不读文件、不碰 Cookie，
// 因此可以脱离 App 用 swiftc 单独编译跑 fixture 回归（scripts/test-video-compute.sh）。
//
// 三个接口都是只读查询：
//   /commerce/v1/benefits/user_credit         积分余额（vip / gift / purchase）
//   /commerce/v3/resource/benefit_metadata    每个「资源 + 权益类型」的每秒积分价目
//   /commerce/v1/benefits/user_credit_history 积分流水，用来推断下次更新时间
// 任何一个解析不出来都返回 nil / 空集合，由上层如实显示「未知」，绝不补 0、绝不猜价。
//
// 隐私：解析层只看这几个数值字段，records 里的其它字段（标题、时间、类型）之外的东西
// 一概不取；错误文案只带机器可读的 ret 码，不回显上游文本，因此不可能带出账户信息。

struct XiaoyunqueCredit: Equatable {
    var vip: Double?
    var gift: Double?
    var purchase: Double?

    /// 只把确实读到的分量相加；一个都没有时是 nil（不是 0）。
    var total: Double? {
        let parts = [vip, gift, purchase].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        let sum = parts.reduce(0, +)
        return sum.isFinite ? sum : nil
    }
}

/// 下次积分更新：由订阅发放记录推算，界面必须标注「预计」。
struct XiaoyunqueUpdateEstimate: Equatable {
    var latestGrantAt: Date
    var nextUpdateAt: Date
}

enum XiaoyunqueParsing {
    static func personalBalance(from data: Data) -> Double? {
        struct Response: Decodable { let total_remain_amount: Double }
        struct StringResponse: Decodable { let total_remain_amount: String }
        let decoder = JSONDecoder()
        let amount = (try? decoder.decode(Response.self, from: data))?.total_remain_amount
            ?? (try? decoder.decode(StringResponse.self, from: data)).flatMap { Double($0.total_remain_amount) }
        guard let amount, amount.isFinite, amount >= 0 else { return nil }
        return amount
    }

    /// ret / code 为 0（字符串或数字）才算成功。
    static let successCodes: Set<String> = ["0"]
    /// 1014 是限流，给「服务忙」而不是「登录失效」。
    static let busyCode = 1_014
    /// 1015 是本机实测到的会话失效码（Cookie / 签名过期后返回）。
    static let loginExpiredCode = 1_015

    // MARK: - 积分余额

    /// `{"ret":"0","data":{"credit":{"vip_credit":6330,"gift_credit":0,"purchase_credit":0}}}`
    static func credit(from data: Data) -> XiaoyunqueCredit? {
        guard let root = jsonObject(data), isOK(root), let payload = payload(of: root) else { return nil }
        // credit_assets / credit 两种历史命名都出现过，取值顺序即优先级。
        let container = firstDictionary(in: payload, keys: ["credit", "credit_assets", "credit_info"]) ?? payload
        guard let vip = number(in: container, keys: ["vip_credit", "vipCredit"]),
              let gift = number(in: container, keys: ["gift_credit", "giftCredit"]),
              let purchase = number(in: container, keys: ["purchase_credit", "purchaseCredit"]) else { return nil }
        return XiaoyunqueCredit(vip: vip, gift: gift, purchase: purchase)
    }

    // MARK: - 价目

    /// 定义在小云雀价目表里的候选键，按精确度排序。
    /// 声明了权益类型的组合只认「这个权益」的价格：先按资源 + 权益类型（含官方给定的别名资源），
    /// 再试官方点名给这一行的资源 id；
    /// 绝不退到查询用的裸资源 id——那里可能是别的档位的价。
    /// 没声明权益类型的组合（Wan 三档，各只有一个价）才按资源 id 匹配。
    static func priceKeys(for definition: VideoQuoteDefinition) -> [String] {
        let queried = definition.resourceID.map { [$0] } ?? []
        let all = queried + definition.ownResourceIDs
        guard let benefit = definition.benefitType else { return all }
        var keys = all.map { "\($0)|\(benefit)" }
        if let resource = definition.resourceID {
            // 官方接口也把完整资源 ID 作为 benefit_type，严格匹配无参考素材的档位。
            let exactBenefits = benefit == "standard" ? [resource] : definition.ownResourceIDs
            keys.append(contentsOf: exactBenefits.map { "\(resource)|\($0)" })
        }
        keys.append(contentsOf: definition.ownResourceIDs)
        return keys
    }

    /// metadata_list 里每条 `benefits_pay_strategy` 的每秒单价；只保留 > 0 的有限值。
    /// 同一个值会挂在多个键下（见 `priceKeys`），让「按资源匹配」和「按权益类型匹配」都能命中，
    /// 但只有在这个键不会指向两个不同价格时才挂，避免把歧义值当成事实。
    static func prices(from data: Data) -> [String: Double] {
        guard let root = jsonObject(data), isOK(root), let payload = payload(of: root) else { return [:] }
        let items = [dictionaryArray(in: payload, key: "metadata_list"),
                     dictionaryArray(in: payload, key: "metadataList")].compactMap { $0 }.joined()
        var values: [String: Set<Double>] = [:]
        for item in items {
            let resource = string(in: item, keys: ["resource_id", "resourceId", "id"])
            let strategies = [dictionaryArray(in: item, key: "benefits_pay_strategy"),
                              dictionaryArray(in: item, key: "benefitsPayStrategy")].compactMap { $0 }.joined()
            var rates: [(benefit: String?, price: Double)] = []
            for strategy in strategies {
                guard let pricing = creditPricing(of: strategy),
                      let price = number(in: pricing, keys: ["credit_unit_price", "creditUnitPrice"]),
                      price > 0, price.isFinite else { continue }
                rates.append((string(in: strategy, keys: ["benefit_type", "benefitType"]), price))
            }
            guard let resource else { continue }
            for (benefit, price) in rates {
                values[resource, default: []].insert(price)
                if let benefit { values["\(resource)|\(benefit)", default: []].insert(price) }
            }
        }
        return values.compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    /// `credit_strategy.credit_pricing_info`；字段可能整体少一层或多一层，逐层兜底找。
    private static func creditPricing(of strategy: [String: Any]) -> [String: Any]? {
        if let wrapper = firstDictionary(in: strategy, keys: ["credit_strategy", "creditStrategy"]),
           let pricing = firstDictionary(in: wrapper, keys: ["credit_pricing_info", "creditPricingInfo"]) {
            return pricing
        }
        // 有些返回把价格摊在 credit_strategy 或策略本身里。
        for candidate in [strategy,
                          firstDictionary(in: strategy, keys: ["credit_strategy", "creditStrategy"])] {
            if let candidate, number(in: candidate, keys: ["credit_unit_price", "creditUnitPrice"]) != nil {
                return candidate
            }
        }
        return deepPricing(of: strategy)
    }

    /// 结构未知时的最后一道兜底：在限定的几层里找带 `credit_unit_price` 的字典，找不到就放弃。
    private static func deepPricing(of strategy: [String: Any], depth: Int = 0) -> [String: Any]? {
        guard depth < 4 else { return nil }
        if number(in: strategy, keys: ["credit_unit_price", "creditUnitPrice"]) != nil { return strategy }
        for value in strategy.values {
            if let item = value as? [String: Any], let found = deepPricing(of: item, depth: depth + 1) {
                return found
            }
            if let items = value as? [[String: Any]] {
                for item in items where deepPricing(of: item, depth: depth + 1) != nil {
                    return deepPricing(of: item, depth: depth + 1)
                }
            }
        }
        return nil
    }

    // MARK: - 积分流水

    /// 一页流水：`data.records[]` + 下一页游标。整页读不出来返回 nil（当失败，不当空页）。
    static func historyPage(from data: Data) -> (records: [[String: Any]], cursor: String?, hasMore: Bool)? {
        guard let root = jsonObject(data), isOK(root), let payload = payload(of: root) else { return nil }
        guard let records = dictionaryArray(in: payload, key: "records") ?? dictionaryArray(in: payload, key: "list")
        else { return nil }
        let cursor = string(in: payload, keys: ["cursor", "next_cursor", "nextCursor"])
        let hasMore: Bool
        if let flag = boolean(in: payload, keys: ["has_more", "hasMore"]) {
            hasMore = flag
        } else {
            hasMore = !(cursor ?? "").isEmpty
        }
        return (records, cursor?.isEmpty == true ? nil : cursor, hasMore)
    }

    /// 月度订阅发放记录：history_type == 1、trade_source == "VIP_GIFT"、标题含「订阅积分」、金额 > 0。
    static func subscriptionGrants(in records: [[String: Any]]) -> [(amount: Double, at: Date)] {
        records.compactMap { record in
            guard intValue(in: record, keys: ["history_type", "historyType"]) == 1,
                  string(in: record, keys: ["trade_source", "tradeSource"])?.uppercased() == "VIP_GIFT",
                  (string(in: record, keys: ["title", "name"]) ?? "").contains("订阅积分"),
                  let amount = number(in: record, keys: ["amount", "credit", "credit_amount"]),
                  amount > 0, amount.isFinite,
                  let at = timestamp(in: record, keys: ["create_time", "createTime", "time"]) else { return nil }
            return (amount, at)
        }
    }

    /// 下次更新 = 最近一笔订阅发放 + 1 个自然月（上海时区）。没有发放记录时返回 nil，不编日期。
    static func updateEstimate(from records: [[String: Any]], now: Date) -> XiaoyunqueUpdateEstimate? {
        let grants = subscriptionGrants(in: records)
        guard let latest = grants.map(\.at).max() else { return nil }
        guard let next = calendar.date(byAdding: .month, value: 1, to: latest) else { return nil }
        return XiaoyunqueUpdateEstimate(latestGrantAt: latest, nextUpdateAt: next)
    }

    /// 翻页停止条件：已经攒够两笔发放（够推断「按近两月」）。
    static func hasEnoughGrants(_ records: [[String: Any]]) -> Bool {
        subscriptionGrants(in: records).count >= 2
    }

    // MARK: - 接口结论

    /// 上游返回的非成功码转成机器可读原因；1014 单独给「服务忙」，1015 实测为登录会话失效。
    static func failureReason(from data: Data) -> String? {
        guard let root = jsonObject(data) else { return "小云雀接口返回异常" }
        guard let code = replyCode(of: root) else {
            // 没有 ret / code 字段时，只有拿到 data 才算成功。
            return payload(of: root) == nil ? "小云雀接口返回异常" : nil
        }
        guard code != 0 else { return nil }
        if code == busyCode { return "小云雀服务忙，请稍后重试" }
        if code == loginExpiredCode {
            return "小云雀会话校验未通过（ret=1015），请先在小云雀客户端打开工作台后重试；仍失败可重新登录小云雀"
        }
        return "小云雀接口返回异常（ret=\(code)）"
    }

    static func replyCode(of root: [String: Any]) -> Int? {
        guard let raw = root["ret"] ?? root["code"] else { return nil }
        if let number = raw as? NSNumber { return number.intValue }
        if let text = raw as? String, let value = Int(text.trimmingCharacters(in: .whitespaces)) { return value }
        return nil
    }

    private static func isOK(_ root: [String: Any]) -> Bool {
        if let code = replyCode(of: root) { return code == 0 }
        return true
    }

    // MARK: - 取值工具

    static func jsonObject(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// `{"ret":0,"data":{...}}` 的 data；没有 data 层时退回根，字段名不同的两种版本都能读。
    static func payload(of root: [String: Any]) -> [String: Any]? {
        if let data = root["data"] as? [String: Any] { return data }
        if let data = root["result"] as? [String: Any] { return data }
        return root
    }

    static func firstDictionary(in value: [String: Any], keys: [String]) -> [String: Any]? {
        for key in keys {
            if let item = value[key] as? [String: Any] { return item }
        }
        return nil
    }

    static func dictionaryArray(in value: [String: Any], key: String) -> [[String: Any]]? {
        value[key] as? [[String: Any]]
    }

    static func string(in value: [String: Any], keys: [String]) -> String? {
        for key in keys {
            guard let raw = value[key] else { continue }
            if let text = raw as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            } else if let number = raw as? NSNumber {
                return number.stringValue
            }
        }
        return nil
    }

    static func number(in value: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            guard let raw = value[key] else { continue }
            if let number = raw as? NSNumber {
                let result = number.doubleValue
                if result.isFinite { return result }
            } else if let text = raw as? String, let result = Double(text), result.isFinite {
                return result
            }
        }
        return nil
    }

    static func intValue(in value: [String: Any], keys: [String]) -> Int? {
        number(in: value, keys: keys).map { Int($0.rounded()) }
    }

    static func boolean(in value: [String: Any], keys: [String]) -> Bool? {
        for key in keys {
            switch value[key] {
            case let flag as Bool: return flag
            case let number as NSNumber: return number.boolValue
            case let text as String:
                if ["true", "1"].contains(text.lowercased()) { return true }
                if ["false", "0"].contains(text.lowercased()) { return false }
            default: continue
            }
        }
        return nil
    }

    /// Unix 秒；上游给毫秒时（> 1e11）折算一次，避免把时间读成 5000 年后。
    static func timestamp(in value: [String: Any], keys: [String]) -> Date? {
        guard let raw = number(in: value, keys: keys), raw > 0 else { return nil }
        let seconds = raw > 100_000_000_000 ? raw / 1_000 : raw
        guard seconds > 0, seconds < 100_000_000_000 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return calendar
    }
}

// MARK: - 请求签名

/// 网页端固定算法：md5("<salt>|<路径末 7 字符>|<pf>|<appvr>|<秒>|<tdid 空>|11ac")，小写十六进制。
/// 只用于只读查询接口；参数全部是常量与路径，不含任何账户信息。
enum XiaoyunqueSigning {
    static let appID = "795647"
    static let pf = "7"
    static let appVersion = "5.8.0"
    static let signVersion = "1"
    static let salt = "9e2c"
    static let tail = "11ac"
    static let pathSuffixLength = 7

    static func canonicalString(path: String, timestamp: Int, tdid: String = "") -> String {
        "\(salt)|\(String(path.suffix(pathSuffixLength)))|\(pf)|\(appVersion)|\(timestamp)|\(tdid)|\(tail)"
    }

    static func signature(path: String, timestamp: Int, tdid: String = "") -> String {
        let raw = canonicalString(path: path, timestamp: timestamp, tdid: tdid)
        let digest = Insecure.MD5.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// 只读查询的公共请求头；Cookie 由调用方传入，签名层不接触凭据。
    static func headers(path: String, timestamp: Int, cookie: String) -> [String: String] {
        let seconds = String(timestamp)
        return ["appid": appID,
                "Appid": appID,
                "pf": pf,
                "appvr": appVersion,
                "entrance-from": "web",
                "sign-ver": signVersion,
                "tdid": "",
                "sign": signature(path: path, timestamp: timestamp),
                "device-time": seconds,
                "Cookie": cookie,
                "Content-Type": "application/json",
                "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
                    + "(KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36",
                "Referer": "https://xyq.jianying.com/home?tab_name=home",
                "Origin": "https://xyq.jianying.com"]
    }
}

// MARK: - 组合成平台读数

/// 纯组合：把解析结果拼成 `VideoPlatformReading`，fixture 测试与客户端共用这一条路径。
enum XiaoyunqueReading {
    static let failureText = "价目读取失败"

    static func make(points: Double?, memberPoints: Double?, bonusPoints: Double?,
                     rates: [String: Double], update: XiaoyunqueUpdateEstimate?,
                     now: Date, failure: String? = nil, quotedAt: Date? = nil) -> VideoPlatformReading {
        let balance = VideoBalance(points: points,
                                   memberPoints: memberPoints,
                                   bonusPoints: bonusPoints,
                                   expiresAt: nil,
                                   nextResetAt: nil,
                                   nextUpdateAt: update?.nextUpdateAt,
                                   updateIsEstimated: update != nil)
        let quotes = VideoQuoteCatalog.xiaoyunque.map { definition -> VideoModelQuote in
            let rate = definition.rate(from: rates)
            let minutes = rate.flatMap { value -> Double? in
                guard let points, value > 0 else { return nil }
                return points / value / 60
            }
            return VideoModelQuote(id: definition.id,
                                   modelID: definition.modelID,
                                   title: definition.title,
                                   resolution: definition.resolution,
                                   pointsPerSecond: rate,
                                   sampleDurationSeconds: VideoQuoteCatalog.xiaoyunqueSampleDurationSeconds,
                                   sampleCost: nil,
                                   minutesRemaining: minutes,
                                   failureReason: rate == nil ? failureText : nil,
                                   quotedAt: rate == nil ? nil : quotedAt)
        }

        var notes: [String] = [VideoComputeText.xiaoyunqueNote]
        if update == nil { notes.append("更新日期未知") }
        if let failure, !failure.isEmpty {
            notes.append("部分数据读取失败：\(VideoComputeText.sanitize(failure))")
        }

        let state: VideoComputeState
        if points != nil {
            state = .ok
        } else {
            state = .failed(VideoComputeText.sanitize(failure ?? "小云雀积分读取失败，请稍后重试"))
        }
        return VideoPlatformReading(id: VideoPlatformReading.xiaoyunqueID,
                                    title: VideoPlatformReading.xiaoyunqueTitle,
                                    kind: .xiaoyunque,
                                    state: state,
                                    balance: balance,
                                    quotes: quotes,
                                    note: notes.joined(separator: " "),
                                    hasPartialFailure: !(failure ?? "").isEmpty)
    }

    /// 未登录 / 本机没有小云雀数据：只给原因，不给积分、不给价目、不给日期。
    static func unconfigured(_ message: String) -> VideoPlatformReading {
        VideoPlatformReading(id: VideoPlatformReading.xiaoyunqueID,
                             title: VideoPlatformReading.xiaoyunqueTitle,
                             kind: .xiaoyunque,
                             state: .unconfigured(message),
                             quotes: failedQuotes(),
                             note: VideoComputeText.xiaoyunqueNote)
    }

    static func failed(_ message: String) -> VideoPlatformReading {
        VideoPlatformReading(id: VideoPlatformReading.xiaoyunqueID,
                             title: VideoPlatformReading.xiaoyunqueTitle,
                             kind: .xiaoyunque,
                             state: .failed(VideoComputeText.sanitize(message)),
                             quotes: failedQuotes(),
                             note: VideoComputeText.xiaoyunqueNote)
    }

    static func failedQuotes() -> [VideoModelQuote] {
        VideoQuoteCatalog.xiaoyunque.map { definition in
            VideoModelQuote(id: definition.id, modelID: definition.modelID, title: definition.title,
                            resolution: definition.resolution,
                            sampleDurationSeconds: VideoQuoteCatalog.xiaoyunqueSampleDurationSeconds,
                            failureReason: failureText)
        }
    }
}
