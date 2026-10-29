import CryptoKit
import Foundation

/// ZCode（智谱 Z.ai 的编码客户端）把登录态存在 `~/.zcode/v2/credentials.json`，
/// 每个值是 `enc:v1:` + `base64url(iv).base64url(tag).base64url(密文)`。
///
/// 密钥不需要钥匙串：secret 取环境变量 `ZCODE_CREDENTIAL_SECRET`，没有时退回
/// `zcode-credential-fallback:<平台>:<home>:<用户名>`，再做一次 SHA-256 得到
/// AES-256-GCM 的 32 字节密钥。所以读取登录态不会弹系统授权框。
///
/// 只取 `zcodejwttoken`，用于向官方套餐接口认证；token 只在内存中存在，
/// 不写盘、不发给 zcode.z.ai 以外的服务。
struct ZCodeVaultError: Error {
    let message: String
}

struct ZCodeCredentials {
    var jwt: String
}

enum ZCodeCredentialVault {
    static let jwtKey = "zcodejwttoken"
    static let cipherPrefix = "enc:v1:"
    static let secretEnvironmentKey = "ZCODE_CREDENTIAL_SECRET"

    static func dataDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".zcode/v2", isDirectory: true)
    }

    static func credentialsFile() -> URL {
        dataDirectory().appendingPathComponent("credentials.json", isDirectory: false)
    }

    /// ZCode 客户端自己拼的兜底密钥；用户名取登录账户名而不是 `NSUserName()`，
    /// 两者在普通桌面会话里一致。
    static func fallbackSecret(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let override = environment[secretEnvironmentKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            return override
        }
        let user = NSUserName()
        return "zcode-credential-fallback:darwin:\(NSHomeDirectory()):\(user)"
    }

    static func credentials() throws -> ZCodeCredentials {
        guard let data = try? Data(contentsOf: credentialsFile()),
              let store = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ZCodeVaultError(message: "找不到 ZCode 登录数据，请先打开并登录 ZCode 客户端")
        }
        guard let encoded = store[jwtKey] as? String, !encoded.isEmpty else {
            throw ZCodeVaultError(message: "ZCode 登录数据里没有 zcodejwttoken，请重新登录 ZCode 客户端后重试")
        }
        let jwt: String
        if encoded.hasPrefix(cipherPrefix) {
            guard let plain = decrypt(encoded) else {
                throw ZCodeVaultError(message: "无法解密 ZCode 登录数据，请重新登录 ZCode 客户端后重试")
            }
            jwt = plain
        } else {
            jwt = encoded
        }
        let trimmed = jwt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ZCodeVaultError(message: "ZCode 登录数据为空，请重新登录 ZCode 客户端后重试")
        }
        return ZCodeCredentials(jwt: trimmed)
    }

    static func decrypt(_ value: String, secret: String? = nil) -> String? {
        let payload = value.dropFirst(cipherPrefix.count)
        let parts = payload.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let iv = base64URL(String(parts[0])), iv.count == 12,
              let tag = base64URL(String(parts[1])), tag.count == 16,
              let ciphertext = base64URL(String(parts[2])) else { return nil }
        let material = secret ?? fallbackSecret()
        let key = SymmetricKey(data: Data(SHA256.hash(data: Data(material.utf8))))
        guard let box = try? AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: iv),
                                               ciphertext: ciphertext, tag: tag),
              let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return String(data: plain, encoding: .utf8)
    }

    private static func base64URL(_ text: String) -> Data? {
        var value = text.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = value.count % 4
        if remainder > 0 { value += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: value)
    }
}

/// `GET /api/v1/zcode-plan/billing/current` 只返回套餐与权益（额度上限、周期），
/// 不含用量；用量只在 `/billing/balance` 里，而那个接口需要客户端内部参数，
/// 外部调用一律 400。所以用量改从客户端自己的日志快照里读（见 `ZCodeLogSnapshot`），
/// 两者按 `entitlement_id` 对齐。
enum ZCodeUsageParser {
    static func reading(plans payload: Data,
                        snapshot: ZCodeLogSnapshot?,
                        now: Date = .now) -> BalanceReading {
        guard let object = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any] else {
            return BalanceProvider.zcode.failed("ZCode 返回数据无法解析")
        }
        return reading(payload: object, snapshot: snapshot, now: now)
    }

    static func reading(payload: [String: Any],
                        snapshot: ZCodeLogSnapshot?,
                        now: Date = .now) -> BalanceReading {
        if let code = numberValue(payload["code"]), code != 0 {
            let message = (payload["msg"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return BalanceProvider.zcode.failed("ZCode 返回错误：\(message?.isEmpty == false ? message! : "code \(Int(code))")")
        }
        let data = payload["data"] as? [String: Any]
        let serverTime = numberValue(data?["server_time"]).map { Date(timeIntervalSince1970: $0) } ?? now
        let plans = (data?["plans"] as? [[String: Any]]) ?? []
        let active = plans.filter { plan in
            let status = (plan["status"] as? String)?.lowercased() ?? ""
            guard status == "active" else { return false }
            if let ends = numberValue(plan["ends_at"]), ends > 0 { return ends > serverTime.timeIntervalSince1970 }
            return true
        }
        guard !active.isEmpty else {
            return BalanceProvider.zcode.unconfigured("ZCode 当前没有生效中的套餐；领取体验额度后可在客户端刷新读取")
        }

        let balances = snapshot?.balances ?? []
        let serverSeconds = serverTime.timeIntervalSince1970

        /// 同一模型可能在多个套餐里各有一份额度（例如限时活动包 + 每日包），
        /// 卡片只留一份：取剩余比例最低的那份，避免标题重复、也避免把
        /// 还没生效的活动额度算成可用量。
        struct Candidate {
            let plan: String
            let identifier: String
            let name: String
            let total: Double
            let remaining: Double
            let percent: Int
            let reset: Date?
            let hasUsage: Bool
            let effective: Bool
        }

        var candidates: [Candidate] = []
        for plan in active {
            let planName = (plan["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "ZCode 套餐"
            let planEnd = numberValue(plan["ends_at"]).map { Date(timeIntervalSince1970: $0) }
            for entitlement in (plan["entitlements"] as? [[String: Any]]) ?? [] {
                guard let identifier = entitlement["entitlement_id"] as? String else { continue }
                let name = (entitlement["show_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "额度"
                let grant = numberValue(entitlement["grant_units"]) ?? 0
                let match = balances.first { $0.entitlementID == identifier }
                let total = max(match?.totalUnits ?? grant, 0)
                guard total > 0 else { continue }
                let remaining = max(match?.remainingUnits ?? total, 0)
                let effectiveAt = numberValue(entitlement["effective_at"]) ?? 0
                candidates.append(Candidate(plan: planName,
                                            identifier: identifier,
                                            name: name,
                                            total: total,
                                            remaining: remaining,
                                            percent: BalanceFormatting.percent(remaining / total * 100),
                                            reset: match?.periodEnd ?? planEnd,
                                            hasUsage: match != nil,
                                            effective: effectiveAt <= serverSeconds))
            }
        }
        // 还没到生效时间的额度不参与展示；若全都未生效则退回全部，至少不空卡。
        let usable = candidates.contains(where: \.effective) ? candidates.filter(\.effective) : candidates

        var windows: [BalanceWindowReading] = []
        var details: [String] = []
        var seenNames: Set<String> = []
        let ordered = usable.sorted { $0.percent < $1.percent }
        for candidate in ordered where !seenNames.contains(candidate.name) {
            seenNames.insert(candidate.name)
            windows.append(BalanceWindowReading(id: candidate.identifier, title: candidate.name,
                                                remainingPercent: candidate.percent,
                                                resetAt: candidate.reset, isPrimary: false))
            details.append(candidate.hasUsage
                           ? "\(candidate.name) \(TokenFormatting.compact(Int(candidate.remaining)))/\(TokenFormatting.compact(Int(candidate.total)))"
                           : "\(candidate.name) 额度 \(TokenFormatting.compact(Int(candidate.total)))")
        }

        guard let headline = ordered.first, !windows.isEmpty else {
            return BalanceProvider.zcode.unconfigured("ZCode 套餐里没有可读取的额度权益，请在客户端确认套餐状态")
        }

        if let primary = windows.indices.min(by: { windows[$0].remainingPercent < windows[$1].remainingPercent }) {
            windows[primary].isPrimary = true
        }
        let syncText = snapshot.map { "用量同步于 " + clockText($0.capturedAt) }
        let detailParts = [headline.plan] + details + (syncText.map { [$0] } ?? [])

        let caption: String
        let state: BalanceState
        if snapshot == nil {
            caption = "额度用量待同步"
            state = .stale("ZCode 未运行时只能读到额度上限；打开一次 ZCode 客户端后刷新即可显示剩余量")
        } else if headline.percent <= 0 {
            caption = "\(headline.name) 已用尽"
            state = .ok
        } else {
            caption = "\(headline.name) 剩余"
            state = .ok
        }

        return BalanceReading(
            id: BalanceProvider.zcode.id,
            title: BalanceProvider.zcode.title,
            systemImage: BalanceProvider.zcode.systemImage,
            valueText: TokenFormatting.compact(Int(headline.remaining)),
            unitPrefix: nil,
            unitSuffix: " tokens",
            caption: caption,
            detail: detailParts.joined(separator: " · "),
            percent: headline.percent,
            usedText: nil,
            windows: windows,
            state: state,
            sourceURL: BalanceProvider.zcode.sourceURL,
            updatedAt: now,
            numericValue: headline.remaining,
            numericUsedValue: nil,
            currency: "tokens",
            sourceIdentity: nil,
            lastAttemptAt: now
        )
    }

    private static func clockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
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
        guard let parsed, parsed.isFinite, abs(parsed) <= 1e15 else { return nil }
        return parsed
    }
}

/// ZCode 客户端每次查询额度都会往 `~/.zcode/v2/logs/<日期>.log` 写一行
/// `billing/balance 请求完成`，里面带完整响应（含每个权益的已用/剩余）。
/// 这是唯一能拿到的用量来源，所以按「最新日志、最后一条、payload 完整 JSON」解析。
struct ZCodeBalanceEntry: Equatable {
    var entitlementID: String
    var totalUnits: Double
    var usedUnits: Double
    var remainingUnits: Double
    var periodEnd: Date?
}

struct ZCodeLogSnapshot: Equatable {
    var capturedAt: Date
    var balances: [ZCodeBalanceEntry]
}

enum ZCodeLogSnapshotReader {
    static func logsDirectory() -> URL {
        ZCodeCredentialVault.dataDirectory().appendingPathComponent("logs", isDirectory: true)
    }

    static func latest() -> ZCodeLogSnapshot? {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(atPath: logsDirectory().path) else { return nil }
        let logs = names.filter { $0.hasSuffix(".log") }.sorted(by: >)
        for name in logs {
            let url = logsDirectory().appendingPathComponent(name)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            if let snapshot = snapshot(in: text, fileURL: url) { return snapshot }
        }
        return nil
    }

    /// 单文件解析：从文件末尾往前找第一条带 balances 的记录。
    static func snapshot(in text: String, fileURL: URL? = nil) -> ZCodeLogSnapshot? {
        let marker = "billing/balance 请求完成"
        var lines = text.components(separatedBy: .newlines)
        while let line = lines.popLast() {
            guard line.contains(marker), let payload = payloadJSON(in: line) else { continue }
            guard let object = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] else { continue }
            let data = object["data"] as? [String: Any]
            let rawBalances = (data?["balances"] as? [[String: Any]]) ?? []
            var entries: [ZCodeBalanceEntry] = []
            for item in rawBalances {
                guard let identifier = item["entitlement_id"] as? String else { continue }
                let total = numberValue(item["total_units"]) ?? 0
                let used = numberValue(item["used_units"]) ?? 0
                let remaining = numberValue(item["remaining_units"]) ?? max(total - used, 0)
                let end = numberValue(item["period_end"]).map { Date(timeIntervalSince1970: $0) }
                entries.append(ZCodeBalanceEntry(entitlementID: identifier, totalUnits: total,
                                                 usedUnits: used, remainingUnits: remaining, periodEnd: end))
            }
            guard !entries.isEmpty else { continue }
            return ZCodeLogSnapshot(capturedAt: timestamp(ofLine: line, fileURL: fileURL), balances: entries)
        }
        return nil
    }

    /// 行首形如 `[2026-10-29 17:39:05.111]`；解析不到时退回文件修改时间。
    private static func timestamp(ofLine line: String, fileURL: URL?) -> Date {
        if line.hasPrefix("["), let close = line.firstIndex(of: "]") {
            let stamp = String(line[line.index(after: line.startIndex)..<close])
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone.current
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
            if let date = formatter.date(from: stamp) { return date }
        }
        if let fileURL, let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
           let modified = attributes[.modificationDate] as? Date {
            return modified
        }
        return .now
    }

    /// 取出 `"payload":{...}` 的完整 JSON 对象：日志后面还跟着别的字段，
    /// 所以按括号配平截取，而不是找下一个引号。
    static func payloadJSON(in line: String) -> String? {
        guard let keyRange = line.range(of: "\"payload\":") else { return nil }
        let rest = line[keyRange.upperBound...]
        guard let start = rest.firstIndex(of: "{") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < rest.endIndex {
            let character = rest[index]
            if inString {
                if escaped { escaped = false }
                else if character == "\\" { escaped = true }
                else if character == "\"" { inString = false }
            } else if character == "\"" {
                inString = true
            } else if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 { return String(rest[start...index]) }
            }
            index = rest.index(after: index)
        }
        return nil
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
        guard let parsed, parsed.isFinite, abs(parsed) <= 1e15 else { return nil }
        return parsed
    }
}

final class ZCodeBalanceClient {
    private let queue = DispatchQueue(label: "codex.pet.energy.balance.zcode")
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
        let credentials: ZCodeCredentials
        do {
            credentials = try ZCodeCredentialVault.credentials()
        } catch let error as ZCodeVaultError {
            return BalanceProvider.zcode.unconfigured(error.message)
        } catch {
            return BalanceProvider.zcode.failed("读取 ZCode 登录态失败：\(error.localizedDescription)")
        }

        let snapshot = ZCodeLogSnapshotReader.latest()
        switch request(jwt: credentials.jwt) {
        case .success(let data):
            return ZCodeUsageParser.reading(plans: data, snapshot: snapshot)
        case .unauthorized:
            return BalanceProvider.zcode.unconfigured("ZCode 登录已过期，请在 ZCode 客户端重新登录后重试")
        case .failure(let message):
            // 网络失败时退到本地日志快照：至少还能显示上次同步的剩余量。
            if let snapshot, let local = localReading(snapshot: snapshot) { return local }
            return BalanceProvider.zcode.failed("读取 ZCode 额度失败：\(message)")
        }
    }

    private func localReading(snapshot: ZCodeLogSnapshot) -> BalanceReading? {
        guard let entry = snapshot.balances.min(by: { lhs, rhs in
            let left = lhs.totalUnits > 0 ? lhs.remainingUnits / lhs.totalUnits : 1
            let right = rhs.totalUnits > 0 ? rhs.remainingUnits / rhs.totalUnits : 1
            return left < right
        }), entry.totalUnits > 0 else { return nil }
        let percent = BalanceFormatting.percent(entry.remainingUnits / entry.totalUnits * 100)
        return BalanceReading(
            id: BalanceProvider.zcode.id,
            title: BalanceProvider.zcode.title,
            systemImage: BalanceProvider.zcode.systemImage,
            valueText: TokenFormatting.compact(Int(entry.remainingUnits)),
            unitPrefix: nil,
            unitSuffix: " tokens",
            caption: "本地快照剩余",
            detail: "离线读取 ZCode 日志快照，联网后刷新可恢复实时额度",
            percent: percent,
            windows: [BalanceWindowReading(id: entry.entitlementID, title: "额度",
                                           remainingPercent: percent, resetAt: entry.periodEnd,
                                           isPrimary: true)],
            state: .stale("无法连接 ZCode 接口，显示本地日志快照"),
            sourceURL: BalanceProvider.zcode.sourceURL,
            updatedAt: snapshot.capturedAt,
            numericValue: entry.remainingUnits,
            currency: "tokens",
            lastAttemptAt: .now
        )
    }

    private enum Outcome {
        case success(Data)
        case unauthorized
        case failure(String)
    }

    /// 与客户端一致：`Authorization` 直接放 JWT，不带 Bearer 前缀。
    private func request(jwt: String) -> Outcome {
        let version = ZCodeBalanceClient.appVersion()
        guard let url = URL(string: "https://zcode.z.ai/api/v1/zcode-plan/billing/current?app_version=\(version)") else {
            return .failure("接口地址无效")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(jwt, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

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
            outcome = .success(data ?? Data())
        }
        task.resume()
        if semaphore.wait(timeout: .now() + 20) == .timedOut {
            task.cancel()
            return .failure("读取超时")
        }
        return outcome
    }

    /// 客户端自己的版本号：接口把 `app_version` 当参数校验，跟着安装版本走最稳。
    static func appVersion() -> String {
        let bundle = Bundle(url: URL(fileURLWithPath: "/Applications/ZCode.app"))
        if let version = bundle?.infoDictionary?["CFBundleShortVersionString"] as? String,
           !version.isEmpty {
            return version
        }
        return "3.16.3"
    }
}
