import Foundation
import Security

/// Antigravity（Google 的代理式开发工具）把 Google 登录态写在登录钥匙串的
/// 「gemini / antigravity」条目里，值是 `go-keyring-base64:` + base64(JSON)。
/// 额度来自它自己的 `retrieveUserQuotaSummary` 接口，返回每周与 5 小时两个
/// 配额桶以及各自的重置时间 —— 与 Gemini 应用（robin GetUsageInfo）不是同一
/// 份额度，所以单独成一个账户。
///
/// 只在内存里使用 access token；refresh token 不写回、不落盘。请求头必须带
/// `antigravity` 的 User-Agent，否则服务端把请求当成非 Antigravity 客户端并
/// 返回 403 SUBSCRIPTION_REQUIRED。
struct AntigravityVaultError: Error {
    let message: String
}

enum AntigravityTokenVault {
    static let keychainService = "gemini"
    static let keychainAccount = "antigravity"
    static let payloadPrefix = "go-keyring-base64:"

    /// Antigravity 桌面端内置的 OAuth 客户端（installed app 类型）。客户端 ID 不是
    /// 用户凭据，可以随源码公开；配套的 client secret 虽由第三方 App 公开分发，
    /// 公开仓库的密钥扫描仍会拦截，所以只从本机 `sources.json` 或环境变量读取。
    static let oauthClientID = "1071006060591-tmhssin2h21lcre235vtolojh4g403ep.apps.googleusercontent.com"
    static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!

    static func oauthClientSecret() throws -> String {
        if let secret = BalanceConfig.load().antigravityClientSecret, !secret.isEmpty { return secret }
        throw AntigravityVaultError(message: "未配置 Antigravity 客户端密钥：请在 ~/.config/codex-energy-bar/sources.json 的 antigravity.oauthClientSecret 填入，或设置环境变量 ANTIGRAVITY_OAUTH_CLIENT_SECRET")
    }

    struct Token: Decodable {
        let accessToken: String
        let refreshToken: String
        let expiry: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiry
        }
    }

    private struct Payload: Decodable {
        let token: Token
    }

    static func load() throws -> Token {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let stored = item as? Data else {
            switch status {
            case errSecItemNotFound:
                throw AntigravityVaultError(message: "未找到 Antigravity 登录态：请先打开并登录 Antigravity")
            case errSecAuthFailed, errSecUserCanceled:
                throw AntigravityVaultError(message: "未授权读取 Antigravity 登录态：请在系统弹窗中选择允许后重试")
            case errSecInteractionNotAllowed:
                throw AntigravityVaultError(message: "钥匙串当前不可用，请解锁后重试")
            default:
                throw AntigravityVaultError(message: "读取 Antigravity 登录态失败（\(status)）")
            }
        }
        guard let text = String(data: stored, encoding: .utf8),
              text.hasPrefix(payloadPrefix),
              let decoded = Data(base64Encoded: String(text.dropFirst(payloadPrefix.count))),
              let payload = try? JSONDecoder().decode(Payload.self, from: decoded),
              !payload.token.accessToken.isEmpty, !payload.token.refreshToken.isEmpty else {
            throw AntigravityVaultError(message: "Antigravity 登录数据无法解析，请重新登录 Antigravity 后重试")
        }
        return payload.token
    }

    static func expiryDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }
}

/// `retrieveUserQuotaSummary` 的返回：groups[].buckets[] 里是每周 / 5 小时配额桶。
/// 只保留官方给的 bucketId、剩余比例与重置时间，不猜别的口径。
struct AntigravityQuotaSummary: Decodable {
    struct Group: Decodable {
        let buckets: [Bucket]?
    }

    struct Bucket: Decodable {
        let bucketId: String?
        let displayName: String?
        let window: String?
        let resetTime: String?
        let description: String?
        let remainingFraction: Double?
    }

    let groups: [Group]?

    static let fiveHourBucketID = "gemini-5h"
    static let weeklyBucketID = "gemini-weekly"

    /// 返回里有两组：`Gemini Models`（gemini-5h / gemini-weekly）与
    /// `Claude and GPT models`（3p-*）。这是 Gemini 账户，只取 Gemini 组；
    /// 第三方模型额度不混进同一行，避免把两份额度加在一起。
    var geminiBuckets: [Bucket] {
        let all = (groups ?? []).flatMap { $0.buckets ?? [] }
        let gemini = all.filter {
            $0.bucketId == Self.fiveHourBucketID || $0.bucketId == Self.weeklyBucketID
        }
        return gemini.isEmpty ? all : gemini
    }
}

enum AntigravityQuotaParser {
    static let fiveHourBucketID = AntigravityQuotaSummary.fiveHourBucketID
    static let weeklyBucketID = AntigravityQuotaSummary.weeklyBucketID

    static func resetDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }

    static func title(for bucket: AntigravityQuotaSummary.Bucket) -> (String, Int?) {
        switch bucket.bucketId {
        case fiveHourBucketID: return ("5 小时剩余额度", 300)
        case weeklyBucketID: return ("每周剩余额度", 10_080)
        default:
            let name = bucket.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (name?.isEmpty == false ? name! : "额度窗口", nil)
        }
    }

    static func reading(from summary: AntigravityQuotaSummary, now: Date = .now) -> BalanceReading {
        struct Candidate {
            let id: String
            let title: String
            let remaining: Int
            let resetAt: Date?
            let order: Int
            let durationMins: Int?
        }
        var candidates: [Candidate] = []
        for (index, bucket) in summary.geminiBuckets.enumerated() {
            guard let fraction = bucket.remainingFraction, fraction.isFinite else { continue }
            let clamped = min(max(fraction, 0), 1)
            let (title, duration) = title(for: bucket)
            let order: Int
            if bucket.bucketId == fiveHourBucketID { order = 0 }
            else if bucket.bucketId == weeklyBucketID { order = 1 }
            else { order = 2 + index }
            candidates.append(Candidate(
                id: bucket.bucketId ?? "antigravity-\(index)",
                title: title,
                remaining: BalanceFormatting.percent(clamped * 100),
                resetAt: resetDate(bucket.resetTime),
                order: order,
                durationMins: duration
            ))
        }
        candidates.sort { $0.order < $1.order }
        guard let primary = candidates.first else {
            return BalanceProvider.antigravity.failed("Antigravity 未返回可用的额度窗口")
        }
        let windows = candidates.map { candidate in
            BalanceWindowReading(
                id: candidate.id,
                title: candidate.title,
                remainingPercent: candidate.remaining,
                resetAt: candidate.resetAt,
                isPrimary: candidate.id == primary.id,
                durationMins: candidate.durationMins
            )
        }
        let weekly = candidates.first { $0.id == weeklyBucketID }
        var details: [String] = []
        if let weekly, weekly.id != primary.id { details.append("每周剩余 \(weekly.remaining)%") }
        if let reset = primary.resetAt {
            details.insert("\(primary.durationMins == 300 ? "5 小时窗口" : primary.title)将于 \(Self.detailDateText(reset)) 重置", at: 0)
        }
        return BalanceReading(
            id: BalanceProvider.antigravity.id,
            title: BalanceProvider.antigravity.title,
            systemImage: BalanceProvider.antigravity.systemImage,
            valueText: String(primary.remaining),
            unitPrefix: nil,
            unitSuffix: "%",
            caption: primary.title,
            detail: details.isEmpty ? nil : details.joined(separator: " · "),
            percent: primary.remaining,
            usedText: "\(100 - primary.remaining)%",
            windows: windows,
            state: .ok,
            sourceURL: BalanceProvider.antigravity.sourceURL,
            updatedAt: now,
            numericValue: Double(primary.remaining),
            numericUsedValue: Double(100 - primary.remaining),
            currency: "percent",
            lastAttemptAt: now
        )
    }

    static func detailDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }
}

private final class AntigravityHTTPBox {
    var status = -1
    var data = Data()
    var error: Error?
}

final class AntigravityQuotaClient {
    private static let quotaURL = URL(string: "https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary")!
    private let queue = DispatchQueue(label: "codex.pet.energy.balance.antigravity")
    private let session: URLSession
    private var cachedAccess: (token: String, expiry: Date)?

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    func fetch(completion: @escaping (BalanceReading) -> Void) {
        queue.async {
            let attemptedAt = Date()
            let reading = self.reading(now: attemptedAt)
            DispatchQueue.main.async { completion(reading) }
        }
    }

    private func reading(now: Date) -> BalanceReading {
        let token: AntigravityTokenVault.Token
        do { token = try AntigravityTokenVault.load() }
        catch let error as AntigravityVaultError {
            return BalanceProvider.antigravity.unconfigured(error.message).stamped(at: now)
        }
        catch {
            return BalanceProvider.antigravity.failed("读取 Antigravity 登录态失败").stamped(at: now)
        }
        do {
            let access = try accessToken(token: token, now: now)
            var response = try quotaSummary(accessToken: access)
            if response.status == 401 {
                // 缓存的 access token 可能刚过期；强制刷新一次再试。
                cachedAccess = nil
                let refreshed = try accessToken(token: token, now: now, forceRefresh: true)
                response = try quotaSummary(accessToken: refreshed)
            }
            guard (200...299).contains(response.status) else {
                switch response.status {
                case 401, 403:
                    return BalanceProvider.antigravity.failed("Antigravity 额度接口拒绝访问（HTTP \(response.status)），请确认账号仍然登录").stamped(at: now)
                default:
                    return BalanceProvider.antigravity.failed("Antigravity 额度接口未成功返回（HTTP \(response.status)）").stamped(at: now)
                }
            }
            guard let summary = try? JSONDecoder().decode(AntigravityQuotaSummary.self, from: response.data) else {
                return BalanceProvider.antigravity.failed("Antigravity 额度数据无法解析").stamped(at: now)
            }
            return AntigravityQuotaParser.reading(from: summary, now: now)
        } catch let error as AntigravityVaultError {
            return BalanceProvider.antigravity.failed(error.message).stamped(at: now)
        } catch {
            let message = (error as NSError).code == NSURLErrorTimedOut
                ? "Antigravity 额度请求超时，请稍后刷新"
                : "Antigravity 额度连接失败，请检查网络后刷新"
            return BalanceProvider.antigravity.failed(message).stamped(at: now)
        }
    }

    private func accessToken(token: AntigravityTokenVault.Token, now: Date, forceRefresh: Bool = false) throws -> String {
        if !forceRefresh, let cached = cachedAccess, cached.expiry.timeIntervalSince(now) > 60 {
            return cached.token
        }
        if !forceRefresh,
           let expiry = AntigravityTokenVault.expiryDate(token.expiry),
           expiry.timeIntervalSince(now) > 60 {
            cachedAccess = (token.accessToken, expiry)
            return token.accessToken
        }
        let refreshed = try refresh(token: token)
        cachedAccess = refreshed
        return refreshed.token
    }

    private func refresh(token: AntigravityTokenVault.Token) throws -> (token: String, expiry: Date) {
        var request = URLRequest(url: AntigravityTokenVault.tokenURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "client_id", value: AntigravityTokenVault.oauthClientID),
            URLQueryItem(name: "client_secret", value: try AntigravityTokenVault.oauthClientSecret()),
            URLQueryItem(name: "refresh_token", value: token.refreshToken),
            URLQueryItem(name: "grant_type", value: "refresh_token"),
        ]
        // `URLComponents` 不会把 `+` 编成 `%2B`，而表单解码会把裸 `+` 当成空格；        // refresh token 里出现 `+` 时登录会直接失效，所以这里统一按表单规则编码。
        let formAllowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let form = (components.queryItems ?? []).map { item in
            let name = item.name.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? item.name
            let value = (item.value ?? "").addingPercentEncoding(withAllowedCharacters: formAllowed) ?? ""
            return name + "=" + value
        }.joined(separator: "&")
        request.httpBody = Data(form.utf8)
        let response = try send(request)
        guard (200...299).contains(response.status),
              let object = try? JSONSerialization.jsonObject(with: response.data) as? [String: Any],
              let access = object["access_token"] as? String, !access.isEmpty else {
            throw AntigravityVaultError(message: "Antigravity 登录已失效，请重新登录 Antigravity 后重试")
        }
        let lifetime = (object["expires_in"] as? NSNumber)?.doubleValue ?? 3_600
        return (access, Date().addingTimeInterval(max(60, lifetime)))
    }

    private func quotaSummary(accessToken: String) throws -> (status: Int, data: Data) {
        var request = URLRequest(url: Self.quotaURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("antigravity/\(Self.appVersion)", forHTTPHeaderField: "User-Agent")
        request.httpBody = Data("{}".utf8)
        let response = try send(request)
        return (response.status, response.data)
    }

    private func send(_ request: URLRequest) throws -> (status: Int, data: Data) {
        let box = AntigravityHTTPBox()
        let semaphore = DispatchSemaphore(value: 0)
        session.dataTask(with: request) { data, response, error in
            box.status = (response as? HTTPURLResponse)?.statusCode ?? -1
            box.data = data ?? Data()
            box.error = error
            semaphore.signal()
        }.resume()
        if semaphore.wait(timeout: .now() + 25) == .timedOut {
            throw AntigravityVaultError(message: "Antigravity 额度请求超时，请稍后刷新")
        }
        if let error = box.error { throw error }
        return (box.status, box.data)
    }

    /// 服务端用 User-Agent 判断客户端身份；版本号跟随本机 Antigravity。
    static var appVersion: String {
        let homes = [URL(fileURLWithPath: "/Applications/Antigravity.app"),
                     URL(fileURLWithPath: NSHomeDirectory() + "/Applications/Antigravity.app")]
        for url in homes {
            if let version = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
               !version.isEmpty {
                return version
            }
        }
        return "2.40.0"
    }
}

private extension BalanceReading {
    func stamped(at date: Date) -> BalanceReading {
        var value = self
        value.lastAttemptAt = date
        return value
    }
}
