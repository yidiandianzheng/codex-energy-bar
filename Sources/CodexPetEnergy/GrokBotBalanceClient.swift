import CryptoKit
import Foundation
import Security

struct GrokBotVaultError: Error {
    let message: String
    var sourceIdentity: String? = nil
}

/// Reads only Grok Bot's active account. Never falls back to Cursor's account,
/// never refreshes credentials, and never retains a token between fetches.
enum GrokBotCredentialVault {
    struct StoredAccount {
        let accountKey: String
        let encryptedToken: Data
        let teamID: String?
        var sourceIdentity: String { GrokBotUsageParser.identity(accountKey: accountKey, teamID: teamID) }
    }

    struct Credential {
        let token: String
        let teamID: String?
        let sourceIdentity: String
    }

    static func storedAccount(from data: Data) throws -> StoredAccount {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              GrokBotUsageParser.number(root["version"]) == 1,
              let serialized = root["cursor-accounts"] as? String,
              let innerData = serialized.data(using: .utf8),
              let inner = (try? JSONSerialization.jsonObject(with: innerData)) as? [String: Any],
              let active = inner["active"] as? String, !active.isEmpty,
              let accounts = inner["accounts"] as? [String: Any],
              let account = accounts[active] as? [String: Any] else {
            throw GrokBotVaultError(message: "找不到 Grok Bot 活动账户，请先打开并登录 Grok Bot")
        }
        // Native RPC adds x-cursor-team-id only for a positive safe integer.
        // Do not silently request the personal account if a stored team is invalid.
        let teamID: String?
        if let raw = account["cursor-selected-team-id"], !(raw is NSNull), (raw as? String) != "" {
            // Native main-core.cjs Ybe encrypts all three auth secrets via
            // gf -> safeStorage.encryptString(...).toString("base64"). Current
            // personal-only support fails closed on encrypted selected-team IDs.
            guard let number = GrokBotUsageParser.number(raw), number > 0,
                  number <= 9_007_199_254_740_991, number.rounded() == number else {
                throw GrokBotVaultError(message: "Grok Bot 当前团队标识已加密或无法识别，暂不支持该团队额度；请切至个人账户后刷新")
            }
            teamID = String(format: "%.0f", number)
        } else {
            teamID = nil
        }
        let identity = GrokBotUsageParser.identity(accountKey: active, teamID: teamID)
        guard let stored = account["cursor-access-token"] as? String,
              let encrypted = Data(base64Encoded: stored), encrypted.count > 3,
              encrypted.prefix(3) == Data("v10".utf8) else {
            throw GrokBotVaultError(message: "Grok Bot 登录态格式不受支持，请重新登录客户端", sourceIdentity: identity)
        }
        return StoredAccount(accountKey: active, encryptedToken: encrypted, teamID: teamID)
    }

    static var secretsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Grok Bot/sand-secrets.json")
    }

    /// Called after the network response without another keychain access. A
    /// changed active account/team must not publish the departed account as current.
    static func responseScopeFailure(expectedIdentity: String, currentSecrets: Data?, now: Date) -> BalanceReading? {
        guard let currentSecrets else {
            return GrokBotUsageParser.unavailable("Grok Bot 当前账户无法确认，请打开客户端后刷新", identity: nil, now: now)
        }
        do {
            let current = try storedAccount(from: currentSecrets)
            guard current.sourceIdentity == expectedIdentity else {
                return GrokBotUsageParser.failure("Grok Bot 账户或团队已切换，请刷新", identity: current.sourceIdentity, now: now)
            }
            return nil
        } catch let error as GrokBotVaultError {
            return GrokBotUsageParser.unavailable(error.message, identity: error.sourceIdentity, now: now)
        } catch {
            return GrokBotUsageParser.unavailable("Grok Bot 当前账户无法确认，请刷新", identity: nil, now: now)
        }
    }

    static func credential() throws -> Credential {
        guard let data = try? Data(contentsOf: secretsURL) else {
            throw GrokBotVaultError(message: "找不到 Grok Bot 登录数据，请先打开并登录 Grok Bot")
        }
        let account = try storedAccount(from: data)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Grok Bot Safe Storage",
            kSecAttrAccount as String: "Grok Bot Key",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let password = item as? Data else {
            let message: String
            switch status {
            case errSecUserCanceled, errSecAuthFailed:
                message = "未获准读取 Grok Bot 登录密钥，请在系统弹窗中允许后重试"
            case errSecInteractionNotAllowed:
                message = "Grok Bot 登录钥匙串当前不可用，请解锁后重试"
            case errSecItemNotFound:
                message = "找不到 Grok Bot 登录密钥，请打开并重新登录 Grok Bot"
            default:
                message = "无法读取 Grok Bot 登录密钥（系统状态 \(status)）"
            }
            throw GrokBotVaultError(message: message, sourceIdentity: account.sourceIdentity)
        }
        let key: Data
        do { key = try CursorCredentialVault.deriveKey(from: password) }
        catch { throw GrokBotVaultError(message: "无法派生 Grok Bot 登录密钥", sourceIdentity: account.sourceIdentity) }
        guard let token = CursorCredentialVault.decrypt(account.encryptedToken, key: key),
              !token.isEmpty, !token.contains("\r"), !token.contains("\n") else {
            throw GrokBotVaultError(message: "无法解密 Grok Bot 登录态，请在 Grok Bot 重新登录后重试", sourceIdentity: account.sourceIdentity)
        }
        return Credential(token: token, teamID: account.teamID, sourceIdentity: account.sourceIdentity)
    }
}

/// The same GetSandUsageStatus fields used by Grok Bot's native weekly widget.
/// GetCurrentPeriodUsage.planUsage.totalPercentUsed is a different meter.
enum GrokBotUsageParser {
    static func identity(accountKey: String, teamID: String?) -> String {
        let scoped = ["grokbot", accountKey, teamID ?? "personal"]
        // Length-prefixed encoding avoids collisions between component boundaries.
        let input = scoped.map { "\($0.utf8.count):\($0)" }.joined()
        return "grokbot:" + SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func reading(from data: Data, sourceIdentity: String, now: Date = .now) -> BalanceReading {
        guard let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return failure("Grok Bot 返回数据无法解析", identity: sourceIdentity, now: now)
        }
        return reading(payload: payload, sourceIdentity: sourceIdentity, now: now)
    }

    static func reading(payload: [String: Any], sourceIdentity: String, now: Date = .now) -> BalanceReading {
        guard boolean(payload["usesPooledEnterpriseAllowance"]) != true else {
            return unavailable("当前为企业共用额度，Grok Bot 尚未提供可核验的个人剩余比例", identity: sourceIdentity, now: now)
        }
        guard boolean(payload["hasNonZeroIncludedLimit"]) == true else {
            return unavailable("当前账户没有可确认的套餐内额度，不能按 100% 可用显示", identity: sourceIdentity, now: now)
        }
        guard let used = number(payload["usagePercent"]), used >= 0 else {
            return failure("Grok Bot 未返回有效用量比例，请稍后刷新", identity: sourceIdentity, now: now)
        }
        let unified = boolean(payload["isUnified"]) == true
        let reset = timestamp(payload["nextResetTimestampUtc"])
        let start = timestamp(payload["currentPeriodStart"])
        let remainingRaw = max(0, 100 - used)
        let remaining = BalanceFormatting.percent(remainingRaw)
        let plan = (payload["grokPlanLabel"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cursorPlan = (payload["cursorPlanName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        var details = [String]()
        if let plan, !plan.isEmpty { details.append(plan) }
        if unified {
            details.append("Grok Bot 与 Cursor 共用额度")
            if let cursorPlan, !cursorPlan.isEmpty { details.append(cursorPlan) }
        }
        details.append("\(unified ? "本周" : "本期")已用 \(BalanceFormatting.percent(used))%")
        let resetStatus: String
        if let reset {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss zzz"
            resetStatus = reset > now
                ? "服务器预计于 \(formatter.string(from: reset)) 恢复"
                : "重置时间已到，待刷新确认"
            details.append(resetStatus)
        } else {
            resetStatus = "服务器未提供有效恢复时间"
            details.append(resetStatus)
        }
        details.append("服务器未提供临时刷新概率")
        return BalanceReading(
            id: BalanceProvider.grokbot.id, title: BalanceProvider.grokbot.title,
            systemImage: BalanceProvider.grokbot.systemImage, valueText: String(remaining),
            unitPrefix: nil, unitSuffix: "%", caption: unified ? "本周剩余" : "本期剩余",
            detail: details.joined(separator: " · "), percent: remaining,
            usedText: String(BalanceFormatting.percent(used)),
            windows: [BalanceWindowReading(id: "included", title: unified ? "本周额度" : "本期额度",
                                          remainingPercent: remaining, resetAt: reset, isPrimary: true,
                                          // Only the unified plan states a weekly cycle; a legacy
                                          // "本期" window must stay unknown rather than borrow 7 days.
                                          durationMins: unified ? 10_080 : nil)],
            state: .ok, sourceURL: unified ? URL(string: "https://grok.com/dashboard") : BalanceProvider.grokbot.sourceURL, updatedAt: now,
            numericValue: remainingRaw, numericUsedValue: used, currency: "percent",
            sourceIdentity: sourceIdentity, lastAttemptAt: now,
            // Do not fabricate period start by subtracting seven days. Legacy plans
            // and mid-period plan changes need their own server-provided boundary.
            billingCycleStart: start, billingCycleEnd: reset, resetStatusText: resetStatus
        )
    }

    static func failure(_ text: String, identity: String?, now: Date) -> BalanceReading {
        var value = BalanceProvider.grokbot.failed(text)
        value.sourceIdentity = identity
        value.lastAttemptAt = now
        return value
    }

    static func unavailable(_ text: String, identity: String?, now: Date) -> BalanceReading {
        var value = BalanceProvider.grokbot.unconfigured(text)
        value.sourceIdentity = identity
        value.lastAttemptAt = now
        return value
    }

    static func number(_ value: Any?) -> Double? {
        let result: Double?
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            result = number.doubleValue
        } else if let string = value as? String { result = Double(string) }
        else { result = nil }
        guard let result, result.isFinite else { return nil }
        return result
    }

    private static func boolean(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    static func timestamp(_ raw: Any?) -> Date? {
        var seconds: Double?
        if let string = raw as? String {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: string) { return validDate(date) }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: string) { return validDate(date) }
        }
        if let object = raw as? [String: Any], let value = number(object["seconds"]) {
            let nanos: Double
            if let rawNanos = object["nanos"] {
                guard let parsed = number(rawNanos) else { return nil }
                nanos = parsed
            } else { nanos = 0 }
            guard value.rounded() == value, nanos >= 0, nanos < 1_000_000_000, nanos.rounded() == nanos else { return nil }
            seconds = value + nanos / 1_000_000_000
        } else if let numeric = number(raw) {
            // Accept Unix seconds and milliseconds only; reject micro/nanoseconds.
            seconds = numeric >= 100_000_000_000 ? numeric / 1000 : numeric
        }
        guard let seconds else { return nil }
        return validDate(Date(timeIntervalSince1970: seconds))
    }

    private static func validDate(_ date: Date) -> Date? {
        // Bound malformed epochs without pretending a zero/invalid time is real.
        (946_684_800...7_258_118_400).contains(date.timeIntervalSince1970) ? date : nil
    }
}

private final class GrokBotRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // Refuse all redirects so no credential can be forwarded to another host.
        completionHandler(nil)
    }
}

final class GrokBotBalanceClient {
    private let queue = DispatchQueue(label: "codex.pet.energy.balance.grokbot.native")
    private let session: URLSession
    private let redirectGuard = GrokBotRedirectGuard()

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 15
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: redirectGuard, delegateQueue: nil)
    }

    func fetch(completion: @escaping (BalanceReading) -> Void) {
        queue.async {
            let attemptedAt = Date()
            let credentials: GrokBotCredentialVault.Credential
            do { credentials = try GrokBotCredentialVault.credential() }
            catch let error as GrokBotVaultError {
                let reading = GrokBotUsageParser.unavailable(error.message, identity: error.sourceIdentity, now: attemptedAt)
                DispatchQueue.main.async { completion(reading) }
                return
            } catch {
                let reading = GrokBotUsageParser.failure("读取 Grok Bot 登录态失败", identity: nil, now: attemptedAt)
                DispatchQueue.main.async { completion(reading) }
                return
            }
            var request = URLRequest(url: URL(string: "https://api2.cursor.sh/aiserver.v1.DashboardService/GetSandUsageStatus")!)
            request.httpMethod = "POST"
            request.timeoutInterval = 15
            request.setValue("Bearer \(credentials.token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
            if let teamID = credentials.teamID { request.setValue(teamID, forHTTPHeaderField: "x-cursor-team-id") }
            request.httpBody = Data("{}".utf8)
            let requestedAt = Date()
            self.session.dataTask(with: request) { data, response, error in
                let reading: BalanceReading
                if let error = error as NSError? {
                    let message = error.code == NSURLErrorTimedOut ? "Grok Bot 用量请求超时，请稍后刷新" : "Grok Bot 用量连接失败，请检查网络后刷新"
                    reading = GrokBotUsageParser.failure(message, identity: credentials.sourceIdentity, now: requestedAt)
                } else if let http = response as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
                    reading = GrokBotUsageParser.unavailable("Grok Bot 登录已过期或无权读取用量，请在 Grok Bot 重新登录后重试", identity: credentials.sourceIdentity, now: requestedAt)
                } else if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                          http.url?.scheme == "https", http.url?.host == "api2.cursor.sh", let data {
                    if let scopeFailure = GrokBotCredentialVault.responseScopeFailure(
                        expectedIdentity: credentials.sourceIdentity,
                        currentSecrets: try? Data(contentsOf: GrokBotCredentialVault.secretsURL), now: requestedAt) {
                        reading = scopeFailure
                    } else {
                        reading = GrokBotUsageParser.reading(from: data, sourceIdentity: credentials.sourceIdentity, now: requestedAt)
                    }
                } else {
                    let status = (response as? HTTPURLResponse).map { "（HTTP \($0.statusCode)）" } ?? ""
                    reading = GrokBotUsageParser.failure("Grok Bot 用量接口未成功返回\(status)", identity: credentials.sourceIdentity, now: requestedAt)
                }
                DispatchQueue.main.async { completion(reading) }
            }.resume()
        }
    }
}
