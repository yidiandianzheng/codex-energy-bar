import Foundation

// LibTV（用户口中的 LiveTV）只读客户端。
// 凭据文件 ~/.libtv/credentials.json 里只解码 usertoken 一个字段，不读取其它字段，
// 任何日志、错误文案和 payload 都不带 token。
// 请求头只用 `token: <usertoken>`；已验证 Authorization / Cookie 都返回未登录。
// 只做三件只读的事：查账户、查积分明细、调官方免费试算接口（5 秒样本，不扣积分）。

struct LibTVCredentialsFile: Decodable {
    /// 只声明这一个字段：其余字段即使存在也不会被解码进内存模型。
    let usertoken: String
}

enum LibTVCredentials {
    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".libtv", isDirectory: true)
            .appendingPathComponent("credentials.json")
    }

    static func load(from url: URL = defaultURL) -> String? {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(LibTVCredentialsFile.self, from: data) else { return nil }
        let token = file.usertoken.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }
}

enum LibTVParsing {
    struct Account: Equatable {
        var plan: String?
        var rechargeUsablePower: Double?
        var freeUsablePower: Double?
        var totalPower: Double?
        var usedPower: Double?
    }

    struct MemberPower: Equatable {
        var memberPoints: Double?
        var totalPoints: Double?
        var expiresAt: Date?
        var nextResetAt: Date?
        var packageName: String?
    }

    /// GET /api/www/member/account。endTime 是会员到期，不是积分到期，这里不采用。
    static func account(from data: Data) -> Account? {
        guard let root = jsonObject(data), intValue(root["code"]) == 0,
              let payload = root["data"] as? [String: Any] else { return nil }
        let attr = payload["attr"] as? [String: Any] ?? [:]
        return Account(plan: stringValue(payload["accountLevelName"]),
                       rechargeUsablePower: doubleValue(attr["rechargeUsablePower"]),
                       freeUsablePower: doubleValue(attr["freeUsablePower"]),
                       totalPower: doubleValue(attr["totalPower"]),
                       usedPower: doubleValue(attr["usedPower"]))
    }

    /// GET /api/www/member/memberPower/list。
    /// 优先选 expireTime 在未来的第一项；都不在未来时退回第一项。
    static func memberPower(from data: Data, now: Date) -> MemberPower? {
        guard let root = jsonObject(data), intValue(root["code"]) == 0,
              let payload = root["data"] as? [String: Any],
              let list = payload["list"] as? [[String: Any]], !list.isEmpty else { return nil }
        let selected = list.first { item in
            guard let power = item["currentPower"] as? [String: Any],
                  let expire = doubleValue(power["expireTime"]) else { return false }
            return Date(timeIntervalSince1970: expire) > now
        } ?? list[0]
        let power = selected["currentPower"] as? [String: Any] ?? [:]
        return MemberPower(memberPoints: doubleValue(power["balance"]),
                           totalPoints: doubleValue(power["total"]),
                           expiresAt: doubleValue(power["expireTime"]).map(Date.init(timeIntervalSince1970:)),
                           nextResetAt: doubleValue(power["nextResetTime"]).map(Date.init(timeIntervalSince1970:)),
                           packageName: stringValue(selected["packageName"]))
    }

    /// POST /api/task/generation/power/calculator。data.power 是样本总消耗，不是每秒价。
    static func sampleCost(from data: Data) -> Double? {
        guard let root = jsonObject(data), intValue(root["code"]) == 0,
              let payload = root["data"] as? [String: Any],
              let power = doubleValue(payload["power"]), power > 0, power.isFinite else { return nil }
        return power
    }

    static func pointsPerSecond(from data: Data, sampleDurationSeconds: Int) -> Double? {
        guard sampleDurationSeconds > 0, let cost = sampleCost(from: data) else { return nil }
        let rate = cost / Double(sampleDurationSeconds)
        return rate.isFinite && rate > 0 ? rate : nil
    }

    // MARK: - JSON 取值

    static func jsonObject(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func intValue(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber: return number.intValue
        case let text as String: return Int(text)
        default: return nil
        }
    }

    static func doubleValue(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber:
            let result = number.doubleValue
            return result.isFinite ? result : nil
        case let text as String:
            guard let result = Double(text), result.isFinite else { return nil }
            return result
        default: return nil
        }
    }

    static func stringValue(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// 一次试算的结果：成功时有样本总消耗与每秒价，失败时只留一句「试算失败」。
struct LibTVQuoteOutcome: Equatable {
    let definition: VideoQuoteDefinition
    let sampleDurationSeconds: Int
    var sampleCost: Double? = nil
    var pointsPerSecond: Double? = nil
    var failure: String? = nil
}

final class LibTVVideoComputeClient {
    struct Endpoints {
        var account: URL
        var memberPower: URL
        var calculator: URL

        static let production = Endpoints(
            account: URL(string: "https://api2.liblib.art/api/www/member/account")!,
            memberPower: URL(string: "https://api2.liblib.art/api/www/member/memberPower/list")!,
            calculator: URL(string: "https://api.liblib.tv/api/task/generation/power/calculator")!
        )
    }

    private let credentialsURL: URL
    private let endpoints: Endpoints
    private let timeout: TimeInterval
    private let session: URLSession

    init(credentialsURL: URL = LibTVCredentials.defaultURL,
         endpoints: Endpoints = .production,
         timeout: TimeInterval = 15) {
        self.credentialsURL = credentialsURL
        self.endpoints = endpoints
        self.timeout = max(1, timeout)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = self.timeout
        configuration.timeoutIntervalForResource = self.timeout * 2
        configuration.httpAdditionalHeaders = ["Accept": "application/json"]
        self.session = URLSession(configuration: configuration)
    }

    /// 同步读取；调用方负责放到后台队列。失败只返回可读原因，绝不抛 token 或路径。
    func fetch(now: Date = .now) -> VideoPlatformReading {
        guard let token = LibTVCredentials.load(from: credentialsURL) else {
            return VideoPlatformReading(
                id: VideoPlatformReading.libtvID,
                title: VideoPlatformReading.libtvTitle,
                kind: .libtv,
                state: .unconfigured("未找到 LibTV 登录凭据，请先在 LibTV 客户端登录"),
                quotes: VideoQuoteCatalog.libtv.map(Self.failedQuote),
                note: VideoComputeText.libtvNote
            )
        }

        var failures: [String] = []
        var account: LibTVParsing.Account?
        switch request(endpoints.account, token: token) {
        case .success(let data):
            account = LibTVParsing.account(from: data)
            if account == nil { failures.append("账户信息无法解析") }
        case .failure(let failure):
            failures.append(failure.message)
        }

        var power: LibTVParsing.MemberPower?
        switch request(endpoints.memberPower, token: token) {
        case .success(let data):
            power = LibTVParsing.memberPower(from: data, now: now)
            if power == nil { failures.append("积分明细无法解析") }
        case .failure(let failure):
            failures.append(failure.message)
        }

        var outcomes: [LibTVQuoteOutcome] = []
        for definition in VideoQuoteCatalog.libtv {
            guard let body = quoteBody(definition) else {
                outcomes.append(Self.failedOutcome(definition))
                continue
            }
            switch request(endpoints.calculator, method: "POST", token: token, body: body) {
            case .success(let data):
                let cost = LibTVParsing.sampleCost(from: data)
                let rate = LibTVParsing.pointsPerSecond(from: data,
                                                        sampleDurationSeconds: VideoQuoteCatalog.sampleDurationSeconds)
                if let cost, let rate {
                    outcomes.append(LibTVQuoteOutcome(definition: definition,
                                                      sampleDurationSeconds: VideoQuoteCatalog.sampleDurationSeconds,
                                                      sampleCost: cost,
                                                      pointsPerSecond: rate))
                } else {
                    // 单个报价失败不影响其它项，也不让整个平台失败。
                    outcomes.append(Self.failedOutcome(definition))
                }
            case .failure:
                outcomes.append(Self.failedOutcome(definition))
            }
        }

        return Self.makeReading(account: account, power: power, outcomes: outcomes, now: now,
                                failure: failures.first)
    }

    // MARK: - 组合（纯函数，fixture 测试直接调用）

    static func makeReading(account: LibTVParsing.Account?, power: LibTVParsing.MemberPower?,
                            outcomes: [LibTVQuoteOutcome], now: Date,
                            failure: String? = nil) -> VideoPlatformReading {
        let points: Double?
        let memberPoints: Double?
        let bonusPoints: Double?
        let expiresAt: Date?
        let nextResetAt: Date?
        var notes: [String] = []

        if let power, let balance = power.memberPoints {
            // 可用积分 = 会员积分余额 + 充值可用 + 免费可用。
            memberPoints = balance
            let bonus = [account?.rechargeUsablePower, account?.freeUsablePower].compactMap { $0 }
            bonusPoints = bonus.isEmpty ? nil : bonus.reduce(0, +)
            points = balance + (bonusPoints ?? 0)
            expiresAt = power.expiresAt
            nextResetAt = power.nextResetAt
            if account == nil {
                notes.append("账户信息读取失败，仅显示积分余额")
            }
        } else if let account, let total = account.totalPower, let used = account.usedPower {
            // memberPower 失败时回退 totalPower - usedPower；此时到期时间必须显示未知。
            points = max(0, total - used)
            memberPoints = nil
            bonusPoints = nil
            expiresAt = nil
            nextResetAt = nil
            notes.append("积分明细接口暂不可用，按账户总额回退；到期时间未知")
        } else {
            points = nil
            memberPoints = nil
            bonusPoints = nil
            expiresAt = nil
            nextResetAt = nil
        }

        // LibTV 的下次额度更新直接取官方 nextResetTime，不是推断值。
        let balance = VideoBalance(points: points, memberPoints: memberPoints, bonusPoints: bonusPoints,
                                   expiresAt: expiresAt, nextResetAt: nextResetAt,
                                   nextUpdateAt: nextResetAt, updateIsEstimated: false)
        let quotes = outcomes.map { outcome -> VideoModelQuote in
            let minutes = outcome.pointsPerSecond.flatMap { rate -> Double? in
                guard let points, rate > 0 else { return nil }
                return points / rate / 60
            }
            return VideoModelQuote(id: outcome.definition.id,
                                   modelID: outcome.definition.modelID,
                                   title: outcome.definition.title,
                                   resolution: outcome.definition.resolution,
                                   pointsPerSecond: outcome.pointsPerSecond,
                                   sampleDurationSeconds: outcome.sampleDurationSeconds,
                                   sampleCost: outcome.sampleCost,
                                   minutesRemaining: minutes,
                                   failureReason: outcome.failure ?? (outcome.pointsPerSecond == nil ? "试算失败" : nil))
        }

        guard points != nil else {
            let reason = failure ?? "LibTV 积分读取失败，请稍后重试"
            return VideoPlatformReading(id: VideoPlatformReading.libtvID,
                                        title: VideoPlatformReading.libtvTitle,
                                        kind: .libtv,
                                        state: .failed(VideoComputeText.sanitize(reason)),
                                        plan: account?.plan,
                                        balance: balance,
                                        quotes: quotes,
                                        note: VideoComputeText.libtvNote)
        }

        if let failure, !failure.isEmpty {
            notes.append("部分数据读取失败：\(VideoComputeText.sanitize(failure))")
        }
        return VideoPlatformReading(id: VideoPlatformReading.libtvID,
                                    title: VideoPlatformReading.libtvTitle,
                                    kind: .libtv,
                                    state: .ok,
                                    plan: account?.plan,
                                    balance: balance,
                                    quotes: quotes,
                                    note: ([VideoComputeText.libtvNote] + notes).joined(separator: " "))
    }

    static func failedOutcome(_ definition: VideoQuoteDefinition) -> LibTVQuoteOutcome {
        LibTVQuoteOutcome(definition: definition,
                          sampleDurationSeconds: VideoQuoteCatalog.sampleDurationSeconds,
                          failure: "试算失败")
    }

    private static func failedQuote(_ definition: VideoQuoteDefinition) -> VideoModelQuote {
        VideoModelQuote(id: definition.id, modelID: definition.modelID, title: definition.title,
                        resolution: definition.resolution,
                        sampleDurationSeconds: VideoQuoteCatalog.sampleDurationSeconds,
                        failureReason: "试算失败")
    }

    // MARK: - 网络

    private func quoteBody(_ definition: VideoQuoteDefinition) -> Data? {
        let params: [String: Any] = ["prompt": "compute-quote",
                                     "resolution": definition.resolution,
                                     "duration": VideoQuoteCatalog.sampleDurationSeconds,
                                     "ratio": "16:9",
                                     "enableSound": "on"]
        // taskType 必须是 video；text2video 会被接口以 10021 拒绝。
        let body: [String: Any] = ["taskType": "video",
                                   "model": definition.modelID,
                                   "params": params]
        return try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    private struct RequestFailure: Error {
        let message: String
    }

    private func request(_ url: URL, method: String = "GET", token: String,
                         body: Data? = nil) -> Result<Data, RequestFailure> {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue(token, forHTTPHeaderField: "token")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        request.httpBody = body

        let semaphore = DispatchSemaphore(value: 0)
        var outcome: Result<Data, RequestFailure> = .failure(RequestFailure(message: "网络请求失败"))
        let task = session.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                let code = (error as NSError).code
                outcome = .failure(RequestFailure(message: code == NSURLErrorTimedOut ? "请求超时" : "网络请求失败"))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                outcome = .failure(RequestFailure(message: "接口响应异常"))
                return
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                outcome = .failure(RequestFailure(message: "LibTV 登录凭据已失效，请重新登录"))
                return
            }
            guard (200..<300).contains(http.statusCode), let data else {
                outcome = .failure(RequestFailure(message: "接口返回 HTTP \(http.statusCode)"))
                return
            }
            outcome = .success(data)
        }
        task.resume()
        if semaphore.wait(timeout: .now() + timeout + 2) != .success {
            task.cancel()
            return .failure(RequestFailure(message: "请求超时"))
        }
        return outcome
    }
}
