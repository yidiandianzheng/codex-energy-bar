import CommonCrypto
import Foundation
import Security
import SQLite3

/// Grok Bot 是 Cursor 系的桌面客户端，用量和 Cursor 套餐共用一份账。
/// 它的 token 只封在自家钥匙串里，所以这里读 Cursor 自己的登录态：
///
/// `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb` 的
/// `cursorAuth/accessToken` 是 `cursor-safe-storage:v1:` + base64(Electron
/// safeStorage 密文)。密文是 Chromium 的 `v10` 方案：钥匙串条目
/// 「Cursor Safe Storage / Cursor Key」里的口令经 PBKDF2-HMAC-SHA1
/// （salt `saltysalt`、1003 轮、16 字节）派生出 AES-128-CBC 密钥，
/// IV 是 16 个空格。token 只在内存中存在，只发给 api2.cursor.sh。
struct CursorVaultError: Error {
    let message: String
}

enum CursorCredentialVault {
    static let keychainService = "Cursor Safe Storage"
    static let keychainAccount = "Cursor Key"
    static let tokenKey = "cursorAuth/accessToken"
    static let cipherPrefix = "cursor-safe-storage:v1:"

    private static let lock = NSLock()
    private static var cachedToken: String?

    static func stateDatabase() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb",
                                    isDirectory: false)
    }

    static func accessToken() throws -> String {
        lock.lock()
        defer { lock.unlock() }
        if let cachedToken { return cachedToken }
        let stored = try storedValue()
        guard stored.hasPrefix(cipherPrefix) else {
            // 关掉「加密存储」时客户端会直接写明文。
            guard !stored.isEmpty else {
                throw CursorVaultError(message: "Cursor 登录态为空，请在 Cursor 客户端重新登录")
            }
            cachedToken = stored
            return stored
        }
        let key = try keychainKey()
        guard let blob = Data(base64Encoded: String(stored.dropFirst(cipherPrefix.count))) else {
            throw CursorVaultError(message: "Cursor 登录态格式不受支持，请重新登录 Cursor 客户端")
        }
        guard let plain = decrypt(blob, key: key), !plain.isEmpty else {
            throw CursorVaultError(message: "无法解密 Cursor 登录态，请在 Cursor 客户端重新登录后重试")
        }
        cachedToken = plain
        return plain
    }

    static func resetCache() {
        lock.lock()
        cachedToken = nil
        lock.unlock()
    }

    private static func storedValue() throws -> String {
        let url = stateDatabase()
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw CursorVaultError(message: "找不到 Cursor 登录数据，请先打开并登录 Cursor 客户端")
        }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            throw CursorVaultError(message: "Cursor 登录数据库无法打开，请确认 Cursor 客户端已登录")
        }
        defer { sqlite3_close(handle) }
        sqlite3_busy_timeout(handle, 800)
        let sql = "SELECT value FROM ItemTable WHERE key = ? LIMIT 1;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw CursorVaultError(message: "Cursor 登录数据库结构不受支持")
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, tokenKey, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(statement) == SQLITE_ROW, let pointer = sqlite3_column_text(statement, 0) else {
            throw CursorVaultError(message: "Cursor 登录态里没有访问令牌，请在 Cursor 客户端重新登录")
        }
        return String(cString: pointer)
    }

    private static func keychainKey() throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let password = item as? Data else {
            switch status {
            case errSecItemNotFound:
                throw CursorVaultError(message: "找不到 Cursor 登录密钥，请先打开并登录 Cursor 客户端")
            case errSecAuthFailed, errSecUserCanceled:
                throw CursorVaultError(message: "未授权读取 Cursor 登录密钥：请在系统弹窗中选择允许后重试")
            case errSecInteractionNotAllowed:
                throw CursorVaultError(message: "钥匙串当前不可用，请解锁后重试")
            default:
                throw CursorVaultError(message: "读取 Cursor 登录密钥失败（\(status)）")
            }
        }
        return try deriveKey(from: password)
    }

    /// PBKDF2-HMAC-SHA1(password, "saltysalt", 1003, 16)。
    static func deriveKey(from password: Data) throws -> Data {
        let salt = Data("saltysalt".utf8)
        var key = Data(count: 16)
        let status = key.withUnsafeMutableBytes { keyBytes -> Int32 in
            password.withUnsafeBytes { passwordBytes in
                salt.withUnsafeBytes { saltBytes in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                         passwordBytes.baseAddress?.assumingMemoryBound(to: Int8.self), password.count,
                                         saltBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003,
                                         keyBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), 16)
                }
            }
        }
        guard status == kCCSuccess else {
            throw CursorVaultError(message: "派生 Cursor 解密密钥失败")
        }
        return key
    }

    /// Chromium 的 `v10` 容器：3 字节前缀 + AES-128-CBC(PKCS7)、IV 为 16 个空格。
    static func decrypt(_ blob: Data, key: Data) -> String? {
        guard blob.count > 3, blob.prefix(3) == Data("v10".utf8) else { return nil }
        let ciphertext = blob.subdata(in: 3..<blob.count)
        let iv = Data(repeating: 0x20, count: kCCBlockSizeAES128)
        var output = Data(count: ciphertext.count + kCCBlockSizeAES128)
        var outputLength = 0
        let capacity = output.count
        let status = output.withUnsafeMutableBytes { outputBytes in
            ciphertext.withUnsafeBytes { ciphertextBytes in
                iv.withUnsafeBytes { ivBytes in
                    key.withUnsafeBytes { keyBytes in
                        CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES128), CCOptions(kCCOptionPKCS7Padding),
                                keyBytes.baseAddress, key.count, ivBytes.baseAddress,
                                ciphertextBytes.baseAddress, ciphertext.count,
                                outputBytes.baseAddress, capacity, &outputLength)
                    }
                }
            }
        }
        guard status == CCCryptorStatus(kCCSuccess), outputLength > 0, outputLength <= output.count else { return nil }
        output.removeSubrange(outputLength..<output.count)
        return String(data: output, encoding: .utf8)
    }
}

/// `POST /aiserver.v1.DashboardService/GetCurrentPeriodUsage` 给出本计费周期
/// 的已用百分比（自动选模型与 API 分开），`GET /auth/full_stripe_profile`
/// 给出会员类型。两个都是 Cursor 桌面端自己用的接口。
enum CursorUsageParser {
    static func reading(usage: Data, profile: Data?, now: Date = .now) -> BalanceReading {
        guard let object = (try? JSONSerialization.jsonObject(with: usage)) as? [String: Any] else {
            return BalanceProvider.grokbot.failed("Cursor 返回数据无法解析")
        }
        let profileObject = profile.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
        return reading(payload: object, profile: profileObject, now: now)
    }

    static func reading(payload: [String: Any], profile: [String: Any]?, now: Date = .now) -> BalanceReading {
        let planUsage = payload["planUsage"] as? [String: Any]
        let totalUsed = numberValue(planUsage?["totalPercentUsed"])
        let autoUsed = numberValue(planUsage?["autoPercentUsed"])
        let apiUsed = numberValue(planUsage?["apiPercentUsed"])
        guard totalUsed != nil || autoUsed != nil || apiUsed != nil else {
            return BalanceProvider.grokbot.unconfigured("Cursor 账户没有返回套餐用量；免费额度用尽或未订阅时无法读取")
        }

        let total = clamp(totalUsed ?? max(autoUsed ?? 0, apiUsed ?? 0))
        let remaining = max(0, 100 - BalanceFormatting.percent(total))
        let cycleEnd = numberValue(payload["billingCycleEnd"]).map { Date(timeIntervalSince1970: $0 / 1000) }
        let membership = membershipTitle((profile?["membershipType"] as? String)?.lowercased())

        var windows: [BalanceWindowReading] = []
        if let autoUsed {
            windows.append(BalanceWindowReading(id: "auto", title: "自动选模型",
                                                remainingPercent: max(0, 100 - BalanceFormatting.percent(autoUsed)),
                                                resetAt: cycleEnd, isPrimary: true))
        }
        if let apiUsed, apiUsed > 0 {
            windows.append(BalanceWindowReading(id: "api", title: "API",
                                                remainingPercent: max(0, 100 - BalanceFormatting.percent(apiUsed)),
                                                resetAt: cycleEnd, isPrimary: false))
        }

        var details: [String] = ["Grok Bot 与 Cursor 共用套餐"]
        if let membership { details.append(membership) }
        details.append("本期已用 \(BalanceFormatting.percent(total))%")
        if let reset = resetText(cycleEnd, now: now) { details.append(reset) }

        let caption = remaining == 0 ? "本期额度已用尽" : "本期剩余"
        return BalanceReading(
            id: BalanceProvider.grokbot.id,
            title: BalanceProvider.grokbot.title,
            systemImage: BalanceProvider.grokbot.systemImage,
            valueText: String(remaining),
            unitPrefix: nil,
            unitSuffix: "%",
            caption: caption,
            detail: details.joined(separator: " · "),
            percent: remaining,
            usedText: String(BalanceFormatting.percent(total)),
            windows: windows,
            state: .ok,
            sourceURL: BalanceProvider.grokbot.sourceURL,
            updatedAt: now,
            numericValue: Double(remaining),
            numericUsedValue: total,
            currency: "percent",
            sourceIdentity: nil,
            lastAttemptAt: now
        )
    }

    private static func membershipTitle(_ raw: String?) -> String? {
        switch raw {
        case "pro": "Cursor Pro"
        case "pro_plus": "Cursor Pro+"
        case "ultra": "Cursor Ultra"
        case "business": "Cursor Business"
        case "team": "Cursor Team"
        case "free": "Cursor Free"
        case .some(let other) where !other.isEmpty: "Cursor \(other.capitalized)"
        default: nil
        }
    }

    private static func resetText(_ reset: Date?, now: Date) -> String? {
        guard let reset else { return nil }
        let interval = reset.timeIntervalSince(now)
        guard interval > 0 else { return "即将重置" }
        if interval < 86_400 { return "\(max(1, Int(interval / 3600))) 小时后重置" }
        return "\(Int(interval / 86_400)) 天后重置"
    }

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 100)
    }

    private static func numberValue(_ value: Any?) -> Double? {
        let parsed: Double?
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            parsed = number.doubleValue
        } else if let string = value as? String {
            parsed = Double(string)
        } else {
            parsed = nil
        }
        guard let parsed, parsed.isFinite else { return nil }
        return parsed
    }
}

final class CursorBalanceClient {
    private let queue = DispatchQueue(label: "codex.pet.energy.balance.grokbot")
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        session = URLSession(configuration: configuration)
    }

    func fetch(completion: @escaping (BalanceReading) -> Void) {
        queue.async {
            let reading = self.capture()
            DispatchQueue.main.async { completion(reading) }
        }
    }

    private func capture() -> BalanceReading {
        let token: String
        do {
            token = try CursorCredentialVault.accessToken()
        } catch let error as CursorVaultError {
            return BalanceProvider.grokbot.unconfigured(error.message)
        } catch {
            return BalanceProvider.grokbot.failed("读取 Cursor 登录态失败：\(error.localizedDescription)")
        }

        switch request(token: token) {
        case .success(let usage, let profile):
            return CursorUsageParser.reading(usage: usage, profile: profile)
        case .unauthorized:
            CursorCredentialVault.resetCache()
            return BalanceProvider.grokbot.unconfigured("Cursor 登录已过期，请在 Cursor 客户端重新登录后重试")
        case .failure(let message):
            return BalanceProvider.grokbot.failed("读取 Cursor 套餐用量失败：\(message)")
        }
    }

    private enum Outcome {
        case success(Data, Data?)
        case unauthorized
        case failure(String)
    }

    private func request(token: String) -> Outcome {
        let usage: Outcome = post(token: token,
                                  url: "https://api2.cursor.sh/aiserver.v1.DashboardService/GetCurrentPeriodUsage",
                                  body: "{}")
        switch usage {
        case .success(let data, _):
            // 会员类型只是说明文字，取不到不影响用量。
            let profile: Data?
            if case .success(let profileData, _) = get(token: token, url: "https://api2.cursor.sh/auth/full_stripe_profile") {
                profile = profileData
            } else {
                profile = nil
            }
            return .success(data, profile)
        case .unauthorized:
            return .unauthorized
        case .failure(let message):
            return .failure(message)
        }
    }

    private func get(token: String, url: String) -> Outcome {
        send(token: token, url: url, method: "GET", body: nil)
    }

    private func post(token: String, url: String, body: String) -> Outcome {
        send(token: token, url: url, method: "POST", body: body)
    }

    private func send(token: String, url: String, method: String, body: String?) -> Outcome {
        guard let url = URL(string: url) else { return .failure("接口地址无效") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(body.utf8)
        }

        let semaphore = DispatchSemaphore(value: 0)
        var outcome: Outcome = .failure("读取超时")
        let task = session.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                outcome = .failure(error.localizedDescription)
                return
            }
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 401 || http.statusCode == 403 {
                    outcome = .unauthorized
                    return
                }
                guard (200...299).contains(http.statusCode) else {
                    outcome = .failure("接口返回 HTTP \(http.statusCode)")
                    return
                }
            }
            outcome = .success(data ?? Data(), nil)
        }
        task.resume()
        if semaphore.wait(timeout: .now() + 20) == .timedOut {
            task.cancel()
            return .failure("读取超时")
        }
        return outcome
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
