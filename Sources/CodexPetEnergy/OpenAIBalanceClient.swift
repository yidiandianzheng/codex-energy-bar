import Foundation
import CryptoKit

/// OpenAI API 平台余额（prepaid / granted credits）。
///
/// OpenAI 没有公开的「查询剩余余额」接口：Admin API 的 `/v1/organization/costs`
/// 只给每日花费桶，不给剩余。这里用的是网页控制台同款的未文档化接口
/// `GET /v1/dashboard/billing/credit_grants`，普通个人账号 Key（`sk-`）可用；
/// 项目 Key（`sk-proj-`）没有 billing 权限，固定返回 403。
///
/// 接口随时可能下线或收紧权限，所以 App 内仍保留手动登记的「API 订阅权益」卡
/// 作为兜底：读取失败时不会让已经登记的读数消失。
enum OpenAICreditParser {
    static func reading(statusCode: Int, data: Data?, now: Date = .now) -> BalanceReading {
        switch statusCode {
        case 200...299:
            guard let data else { return BalanceProvider.openai.failed("接口无响应数据") }
            return reading(from: data, now: now)
        case 401:
            return BalanceProvider.openai.failed("API Key 无效或已过期")
        case 403:
            return BalanceProvider.openai.failed("该 API Key 无法读取余额：项目 Key（sk-proj-）不支持，请改用个人账号 Key（sk-）")
        case 404, 410:
            return BalanceProvider.openai.failed("OpenAI 已下线余额读取接口；可继续用「API 订阅权益」手动登记")
        case 429:
            return BalanceProvider.openai.failed("请求过于频繁，稍后再试")
        default:
            return BalanceProvider.openai.failed("接口返回 HTTP \(statusCode)")
        }
    }

    static func reading(from data: Data, now: Date = .now) -> BalanceReading {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return BalanceProvider.openai.failed("返回数据无法解析")
        }
        if let error = object["error"] as? [String: Any],
           let message = (error["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !message.isEmpty {
            return BalanceProvider.openai.failed("接口报错：\(scrubbed(message))")
        }
        guard let available = amount(object["total_available"]) else {
            return BalanceProvider.openai.failed("返回数据缺少可用余额字段")
        }
        guard available.isFinite, available >= 0, available <= 1e12,
              let valueText = BalanceFormatting.money(String(format: "%.4f", available)) else {
            return BalanceProvider.openai.failed("余额数值无效")
        }
        var parts: [String] = []
        if let granted = amount(object["total_granted"]), granted.isFinite, granted >= 0, granted <= 1e12,
           let text = BalanceFormatting.money(String(format: "%.4f", granted)) {
            parts.append("总额 US$" + text)
        }
        if let used = amount(object["total_used"]), used.isFinite, used >= 0, used <= 1e12,
           let text = BalanceFormatting.money(String(format: "%.4f", used)) {
            parts.append("已用 US$" + text)
        }
        if let expiry = nearestExpiry(in: object["grants"], now: now) {
            parts.append("最近到期 " + dateText(expiry))
        }
        return BalanceReading(
            id: BalanceProvider.openai.id,
            title: BalanceProvider.openai.title,
            systemImage: BalanceProvider.openai.systemImage,
            valueText: valueText,
            unitPrefix: "US$",
            unitSuffix: nil,
            caption: "API 可用余额",
            detail: parts.isEmpty ? nil : parts.joined(separator: " · "),
            percent: nil,
            windows: [],
            state: .ok,
            sourceURL: BalanceProvider.openai.sourceURL,
            updatedAt: now,
            numericValue: available,
            currency: "USD",
            lastAttemptAt: now
        )
    }

    /// 错误正文可能回显密钥片段（如 "Incorrect API key provided: sk-xxxx"），
    /// 先替换成占位符再截断，避免把 key 带进 UI 与日志。
    private static func scrubbed(_ message: String) -> String {
        var text = message
        if let range = text.range(of: #"sk-[A-Za-z0-9_\-*]{4,}"#, options: .regularExpression) {
            text.replaceSubrange(range, with: "sk-…")
        }
        return text.count > 80 ? String(text.prefix(80)) + "…" : text
    }

    /// credit_grants 的数值字段历史上既有数字也有字符串，两种都接受；
    /// 布尔值不是金额。
    private static func amount(_ raw: Any?) -> Double? {
        if let value = raw as? Double { return value }
        if let value = raw as? Int { return Double(value) }
        if let value = raw as? NSNumber, !(value is Bool) { return value.doubleValue }
        if let text = raw as? String { return Double(text.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    /// 最近一笔仍未过期的赠额到期日；接口没给到期时间时返回 nil。
    private static func nearestExpiry(in grants: Any?, now: Date) -> Date? {
        let list = (grants as? [String: Any])?["data"] as? [[String: Any]] ?? []
        let dates = list.compactMap { grant -> Date? in
            guard let raw = grant["expires_at"] else { return nil }
            if raw is NSNull { return nil }
            guard let seconds = amount(raw), seconds.isFinite, seconds > 0, seconds <= 1e11 else { return nil }
            let date = Date(timeIntervalSince1970: seconds)
            return date > now ? date : nil
        }
        return dates.min()
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

final class OpenAIBalanceClient {
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        session = URLSession(configuration: configuration)
    }

    func fetch(apiKey: String, completion: @escaping (BalanceReading) -> Void) {
        guard let url = URL(string: "https://api.openai.com/v1/dashboard/billing/credit_grants") else {
            completion(BalanceProvider.openai.failed("接口地址无效"))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        session.dataTask(with: request) { data, response, error in
            let reading: BalanceReading
            if let error {
                reading = BalanceProvider.openai.failed("请求失败：\(error.localizedDescription)")
            } else if let http = response as? HTTPURLResponse {
                reading = OpenAICreditParser.reading(statusCode: http.statusCode, data: data)
            } else if let data {
                reading = OpenAICreditParser.reading(from: data)
            } else {
                reading = BalanceProvider.openai.failed("接口无响应数据")
            }
            var identified = reading
            identified.sourceIdentity = "openai:" + SHA256.hash(data: Data(apiKey.utf8)).map { String(format: "%02x", $0) }.joined()
            identified.lastAttemptAt = .now
            DispatchQueue.main.async { completion(identified) }
        }.resume()
    }
}
