import Foundation
import SQLite3

// 小云雀只读客户端：积分余额、每秒价目、积分流水（用来推断下次更新时间）。
// 登录态来自小云雀桌面端自己的 Chromium Cookie 库，本机只读：
//   1) 先把 Cookies（连 -wal / -shm）复制到临时目录，再用只读模式打开副本，原库绝不写回，用完删除副本；
//   2) 只取 host_key 命中 jianying.com 的 name / value 两列，按 name 去重拼成 Cookie 请求头；
//   3) 会话用 ephemeral，Cookie 手动带上，不落盘、不共享，也不写进任何日志或文案。
//
// 只调用三个查询接口，不含生成 / 购买 / 领取 / 加速 / 付费下载；官方试算不扣积分，
// 本模块不会发起任何消耗积分的请求。
//
// 错误文案只描述「哪一步失败」，永远不带 Cookie 值、uid、昵称、头像、邮箱或本机绝对路径。

enum XiaoyunqueCookieOutcome {
    /// 取到了可用的 Cookie 请求头。
    case available(String)
    /// 本机没有小云雀数据，或库里没有 jianying.com 的 Cookie：需要用户去客户端登录。
    case missing
    /// 库存在但打不开 / 表结构不对：读取失败，不能当成「未登录」。
    case unreadable
}

enum XiaoyunqueCookies {
    static let databaseFileName = "Cookies"
    static let directoryName = "小云雀"
    /// 只匹配这个域，其它站点（含字节其它产品）一概不取。
    static let hostPattern = "%jianying.com%"
    static let query = "SELECT name, value FROM cookies WHERE host_key LIKE ? ORDER BY name"

    static let notLoggedInMessage = "未检测到小云雀本机登录数据，请先在小云雀客户端登录"
    static let unreadableMessage = "小云雀本机登录数据无法读取"

    static var defaultDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(directoryName, isDirectory: true)
            .appendingPathComponent(databaseFileName)
    }

    /// 便捷入口：只关心「能不能拿到 Cookie」的调用方用这个。
    static func header(from url: URL = defaultDatabaseURL) -> String? {
        if case .available(let value) = outcome(from: url) { return value }
        return nil
    }

    static func outcome(from url: URL = defaultDatabaseURL) -> XiaoyunqueCookieOutcome {
        let manager = FileManager.default
        guard manager.fileExists(atPath: url.path) else { return .missing }

        // 复制一份再打开：避免和小云雀客户端抢锁，也保证只读。
        let staging = manager.temporaryDirectory
            .appendingPathComponent("codex-energy-xiaoyunque-\(UUID().uuidString)", isDirectory: true)
        guard (try? manager.createDirectory(at: staging, withIntermediateDirectories: true)) != nil else {
            return .unreadable
        }
        defer { try? manager.removeItem(at: staging) }
        let copy = staging.appendingPathComponent(databaseFileName)
        do {
            try manager.copyItem(at: url, to: copy)
        } catch {
            return .unreadable
        }
        for suffix in ["-wal", "-shm", "-journal"] {
            let extra = URL(fileURLWithPath: url.path + suffix)
            guard manager.fileExists(atPath: extra.path) else { continue }
            try? manager.copyItem(at: extra, to: URL(fileURLWithPath: copy.path + suffix))
        }

        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(copy.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let database else { return .unreadable }
        sqlite3_busy_timeout(database, 1_000)

        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else { return .unreadable }
        sqlite3_bind_text(statement, 1, hostPattern, -1, xiaoyunqueTransientDestructor)

        // 只拼 name=value；同名 Cookie（多域）取第一条，值本身从不外流。
        var pairs: [String] = []
        var seen: Set<String> = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let nameCString = sqlite3_column_text(statement, 0) else { continue }
            let name = String(cString: nameCString)
            let value = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
            guard !name.isEmpty, !value.isEmpty, seen.insert(name).inserted else { continue }
            pairs.append("\(name)=\(value)")
        }
        guard !pairs.isEmpty else { return .missing }
        return .available(pairs.joined(separator: "; "))
    }
}

final class XiaoyunqueVideoComputeClient {
    struct Endpoints {
        var credit: URL
        var metadata: URL
        var history: URL

        static let production = Endpoints(
            credit: URL(string: "https://xyq.jianying.com/commerce/v1/benefits/user_credit")!,
            metadata: URL(string: "https://xyq.jianying.com/commerce/v3/resource/benefit_metadata")!,
            history: URL(string: "https://xyq.jianying.com/commerce/v1/benefits/user_credit_history")!
        )
    }

    /// 流水每页最多 20 条；20 条约覆盖 10 天，所以要翻页。
    static let historyPageCount = 20
    static let historyPageLimit = 8
    static let historyPageDelay: TimeInterval = 0.25
    /// 瞬时网络错误重试一次即可，避免把「服务忙」放大成请求风暴。
    static let retryBackoff: TimeInterval = 1.5
    static let loginExpiredMessage = "小云雀登录已失效，请重新登录"

    // 直接使用 npm 包附带的官方可执行文件，Finder 启动时无需用户终端的 Node PATH。
    static var personalCreditTool: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".local/lib/node_modules/@pippit-dev/cli/bin/pippit-tool-cli"),
                home.appendingPathComponent(".local/bin/pippit-tool-cli"),
                URL(fileURLWithPath: "/opt/homebrew/bin/pippit-tool-cli"),
                URL(fileURLWithPath: "/usr/local/bin/pippit-tool-cli")].first {
                    FileManager.default.isExecutableFile(atPath: $0.path)
                }
    }

    private let creditTool: URL?
    private let cookieDatabaseURL: URL
    private let endpoints: Endpoints
    private let timeout: TimeInterval
    private let session: URLSession

    init(cookieDatabaseURL: URL = XiaoyunqueCookies.defaultDatabaseURL,
         endpoints: Endpoints = .production,
         timeout: TimeInterval = 15,
         creditTool: URL? = XiaoyunqueVideoComputeClient.personalCreditTool) {
        self.creditTool = creditTool
        self.cookieDatabaseURL = cookieDatabaseURL
        self.endpoints = endpoints
        self.timeout = max(1, timeout)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = self.timeout
        configuration.timeoutIntervalForResource = self.timeout * 2
        // Cookie 手动带，不让会话自己存或复用。
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpAdditionalHeaders = ["Accept": "application/json"]
        self.session = URLSession(configuration: configuration)
    }

    /// 同步读取；调用方负责放到后台队列。三个接口各自独立：
    /// 价目或流水失败只让对应行显示未知，不拖垮积分；只有积分读不到才算平台失败。
    func fetch(now: Date = .now) -> VideoPlatformReading {
        switch XiaoyunqueCookies.outcome(from: cookieDatabaseURL) {
        case .missing:
            return personalReading(now: now) ?? XiaoyunqueReading.unconfigured(XiaoyunqueCookies.notLoggedInMessage)
        case .unreadable:
            return personalReading(now: now) ?? XiaoyunqueReading.failed(XiaoyunqueCookies.unreadableMessage)
        case .available(let cookie):
            return read(cookie: cookie, now: now)
        }
    }

    // 只取个人空间总额，不改变 CLI 默认空间，不把桌面端订阅、流水或过期时间拼到另一份余额上。
    private func personalReading(now: Date, rates: [String: Double] = [:],
                                 quotedAt: Date? = nil) -> VideoPlatformReading? {
        guard let creditTool,
              case .output(let data, _, 0) = VideoBalanceCommand.run(
                executableURL: creditTool, arguments: ["get-credit-balance", "--team-id", "0"], timeout: 10),
              let points = XiaoyunqueParsing.personalBalance(from: data) else { return nil }
        var reading = XiaoyunqueReading.make(points: points, memberPoints: nil, bonusPoints: nil,
                                             rates: rates, update: nil, now: now, quotedAt: quotedAt)
        reading.note = "积分来自小云雀官方 CLI 个人空间。积分分项、到期和更新日期未取得。"
        if creditTool == Self.personalCreditTool, let grants = VideoWebObservation.load()?.xiaoyunque,
           let key = VideoWebObservation.personalKey(tool: creditTool, kind: .xiaoyunque),
           let day = grants.nextDay(for: key, now: now) {
            reading.balance?.estimatedUpdateDay = day
            reading.balance?.updateIsEstimated = true
            reading.note = "个人空间积分来自官方 CLI。更新日期按官网最近两次订阅发放推算，实际以到账为准。"
        }
        return reading
    }

    private func read(cookie: String, now: Date) -> VideoPlatformReading {
        let start = ProcessInfo.processInfo.systemUptime
        let deadline = start + 65
        var failures: [String] = []

        var credit: XiaoyunqueCredit?
        switch post(endpoints.credit, body: Data("{}".utf8), cookie: cookie, deadline: start + 23) {
        case .success(let data):
            credit = XiaoyunqueParsing.credit(from: data)
            if credit == nil {
                failures.append(XiaoyunqueParsing.failureReason(from: data) ?? "小云雀积分无法解析")
            }
        case .failure(let failure):
            failures.append(failure.message)
        }

        var prices: [String: Double] = [:]
        var quotedAt: Date?
        switch post(endpoints.metadata, body: metadataBody, cookie: cookie, deadline: start + 48) {
        case .success(let data):
            prices = XiaoyunqueParsing.prices(from: data)
            if !prices.isEmpty { quotedAt = Date() }
            if prices.isEmpty {
                failures.append(XiaoyunqueParsing.failureReason(from: data) ?? "小云雀价目无法解析")
            }
        case .failure(let failure):
            failures.append(failure.message)
        }

        if credit == nil, let fallback = personalReading(now: now, rates: prices, quotedAt: quotedAt) {
            return fallback
        }
        let update = estimateUpdate(cookie: cookie, now: now, deadline: deadline)
        if let reason = update.failure { failures.append(reason) }

        let bonus = [credit?.gift, credit?.purchase].compactMap { $0 }
        return XiaoyunqueReading.make(points: credit?.total,
                                      memberPoints: credit?.vip,
                                      bonusPoints: bonus.isEmpty ? nil : bonus.reduce(0, +),
                                      rates: prices,
                                      update: update.estimate,
                                      now: now,
                                      failure: failures.first, quotedAt: quotedAt)
    }

    // MARK: - 流水翻页

    /// 翻到攒够两笔订阅发放就停；读不到发放记录只让「更新日期未知」，不算失败。
    private func estimateUpdate(cookie: String, now: Date, deadline: TimeInterval)
        -> (estimate: XiaoyunqueUpdateEstimate?, failure: String?) {
        var collected: [[String: Any]] = []
        var cursor = ""
        for page in 0..<Self.historyPageLimit {
            if page > 0 { Thread.sleep(forTimeInterval: Self.historyPageDelay) }
            let body = historyBody(cursor: cursor)
            switch post(endpoints.history, body: body, cookie: cookie, deadline: deadline) {
            case .failure(let failure):
                return (XiaoyunqueParsing.updateEstimate(from: collected, now: now), failure.message)
            case .success(let data):
                guard let result = XiaoyunqueParsing.historyPage(from: data) else {
                    return (XiaoyunqueParsing.updateEstimate(from: collected, now: now),
                            XiaoyunqueParsing.failureReason(from: data) ?? "小云雀积分流水无法解析")
                }
                collected.append(contentsOf: result.records)
                if XiaoyunqueParsing.hasEnoughGrants(collected) {
                    return (XiaoyunqueParsing.updateEstimate(from: collected, now: now), nil)
                }
                guard result.hasMore, let next = result.cursor, !next.isEmpty else { break }
                cursor = next
            }
        }
        // 翻完了：有发放记录就照常推断，一条都没有也只是未知。
        return (XiaoyunqueParsing.updateEstimate(from: collected, now: now), nil)
    }

    // MARK: - 请求体（只读查询，字段固定）

    private var metadataBody: Data? {
        let queryList = Self.metadataResourceIDs.map { resource in
            ["resource_type": "aigc", "resource_id": resource, "benefit_type_list": [String]()]
        }
        return jsonBody(["query_list": queryList])
    }

    /// 目录里声明的小云雀资源，去重后保持声明顺序。
    static var metadataResourceIDs: [String] {
        var seen: Set<String> = []
        return VideoQuoteCatalog.xiaoyunque.compactMap { definition in
            guard let resource = definition.resourceID, seen.insert(resource).inserted else { return nil }
            return resource
        }
    }

    private func historyBody(cursor: String) -> Data? {
        jsonBody(["cursor": cursor,
                  "count": Self.historyPageCount,
                  "need_with_hold": true])
    }

    private func jsonBody(_ value: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
    }

    private struct RequestFailure: Error {
        let message: String
        /// 只有传输层错误值得重试；业务失败重试也还是同样结果。
        let retryable: Bool

        init(_ message: String, retryable: Bool = false) {
            self.message = message
            self.retryable = retryable
        }
    }

    private func post(_ url: URL, body: Data?, cookie: String, deadline: TimeInterval) -> Result<Data, RequestFailure> {
        var result = attempt(url, body: body, cookie: cookie, deadline: deadline)
        if case .failure(let failure) = result, failure.retryable,
           deadline - ProcessInfo.processInfo.systemUptime > Self.retryBackoff + 2 {
            Thread.sleep(forTimeInterval: Self.retryBackoff)
            result = attempt(url, body: body, cookie: cookie, deadline: deadline)
        }
        return result
    }

    private func attempt(_ url: URL, body: Data?, cookie: String, deadline: TimeInterval) -> Result<Data, RequestFailure> {
        guard let body else { return .failure(RequestFailure("小云雀请求构造失败")) }
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 2 else { return .failure(RequestFailure("请求超时")) }
        let timeout = min(self.timeout, remaining - 2)
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        let seconds = Int(Date().timeIntervalSince1970.rounded())
        for (field, value) in XiaoyunqueSigning.headers(path: url.path, timestamp: seconds, cookie: cookie) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        request.httpBody = body

        let semaphore = DispatchSemaphore(value: 0)
        var outcome = Result<Data, RequestFailure>.failure(RequestFailure("网络请求失败", retryable: true))
        let task = session.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                let code = (error as NSError).code
                if code == NSURLErrorTimedOut {
                    outcome = .failure(RequestFailure("请求超时", retryable: true))
                } else {
                    outcome = .failure(RequestFailure("网络请求失败", retryable: true))
                }
                return
            }
            guard let http = response as? HTTPURLResponse else {
                outcome = .failure(RequestFailure("接口响应异常"))
                return
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                outcome = .failure(RequestFailure(Self.loginExpiredMessage))
                return
            }
            guard (200..<300).contains(http.statusCode), let data else {
                outcome = .failure(RequestFailure("接口返回 HTTP \(http.statusCode)"))
                return
            }
            outcome = .success(data)
        }
        task.resume()
        if semaphore.wait(timeout: .now() + timeout + 2) != .success {
            task.cancel()
            return .failure(RequestFailure("请求超时", retryable: true))
        }
        return outcome
    }
}

/// sqlite3_bind_text 要求析构函数；与 CursorBalanceClient 同一写法。
private let xiaoyunqueTransientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
