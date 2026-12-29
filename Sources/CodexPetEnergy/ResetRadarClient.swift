import AppKit
import Foundation

@MainActor
final class ResetRadarClient {
    var onUpdate: ((ResetRadarSnapshot) -> Void)?
    var onLoading: (() -> Void)?
    private var loop: Task<Void, Never>?
    private var request: Task<Void, Never>?
    private var agRequest: Task<Void, Never>?
    private var agState = ResetRadarSnapshot.AntigravityStatus()
    private var agRetryAfter: Date?
    private var lastAttempt: Date?
    private var pendingRefresh: Task<Void, Never>?
    var onQueued: ((Date) -> Void)?

    // 手动点击与自动轮询合并，冷却期内只保留一次请求。
    func refreshManually() {
        guard request == nil, pendingRefresh == nil else { return }
        let earliest = (lastAttempt ?? .distantPast).addingTimeInterval(60)
        let delay = earliest.timeIntervalSinceNow
        guard delay > 0 else { refresh(); return }
        onQueued?(earliest)
        pendingRefresh = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(min(60, delay) * 1_000_000_000)) }
            catch { return }
            guard let self, !Task.isCancelled else { return }
            self.pendingRefresh = nil
            self.refreshManually()
        }
    }
    private var lastSnapshot: ResetRadarSnapshot?
    private var retryAfter: [Int: Date] = [:]
    private var wakeObserver: NSObjectProtocol?

    func start() {
        guard loop == nil else { return }
        refresh()
        // 休眠唤醒后立刻补一次：否则恢复后最长要等一整个轮询周期才看到新预告。
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.refresh() }
                }
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                // 启动请求异步返回，不能在拿到首份高概率数据之前就睡满 3 分钟。
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { return }
                guard let self else { return }
                if self.lastAttempt.map({ Date().timeIntervalSince($0) >= self.refreshInterval }) ?? true {
                    self.refresh()
                }
            }
        }
    }
    func stop() {
        pendingRefresh?.cancel(); pendingRefresh = nil
        agRequest?.cancel(); agRequest = nil
        loop?.cancel(); loop = nil; request?.cancel(); request = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    /// 平时 3 分钟；高概率提醒或预告前 30 分钟按 1 分钟刷新，避免 15 分钟的迟缓。
    /// `refresh()` 内部仍有 60 秒下限与 Retry-After，限流不会被绕过。
    private var refreshInterval: TimeInterval {
        guard let snapshot = lastSnapshot else { return 180 }
        let now = Date()
        if !snapshot.alertRows(now: now).isEmpty { return 60 }
        if let target = snapshot.countdownTarget(now: now), target.timeIntervalSince(now) <= 1800 { return 60 }
        return 180
    }

    func refresh() {
        // Respect source rate limits even under repeated refresh clicks.
        guard request == nil, lastAttempt.map({ Date().timeIntervalSince($0) >= 60 }) ?? true else { return }
        pendingRefresh?.cancel(); pendingRefresh = nil
        lastAttempt = .now
        onLoading?()
        refreshAntigravity()
        request = Task { [weak self] in
            let endpoints = [
                "https://codex-resets.com/api/v1/status",
                "https://codex-resets.com/api/resets?locale=zh-CN",
                ResetReferenceForecast.endpoint
            ]
            var results: [Int: Data] = [:]
            var errors: [String] = []
            let names = ["Codex Resets 预警", "Codex Resets 消息", "codex-reset.com 参考"]
            let cooldowns = self?.retryAfter ?? [:]
            var retryDates: [Int: Date] = [:]
            await withTaskGroup(of: (Int, Data?, Date?).self) { group in
                for (index, endpoint) in endpoints.enumerated() {
                    if let retry = cooldowns[index], retry > Date() {
                        errors.append("\(names[index])请求受限，\(ResetRadarSources.beijing(retry)) 后可重试")
                        continue
                    }
                    group.addTask {
                        do { return (index, try await Self.fetch(endpoint), nil) }
                        catch let ResetRadarHTTP.Failure.rateLimited(date) { return (index, nil, date) }
                        catch { return (index, nil, nil) }
                    }
                }
                for await (index, data, retry) in group {
                    if let data { results[index] = data } else { errors.append("\(names[index])暂不可用") }
                    if let retry { retryDates[index] = retry }
                }
            }
            guard !Task.isCancelled else { return }
            let decoder = JSONDecoder()
            func decode<T: Decodable>(_ type: T.Type, _ index: Int) -> T? {
                guard let data = results[index] else { return nil }
                do { return try decoder.decode(type, from: data) }
                catch { errors.append("\(names[index])格式已变更"); return nil }
            }
            // Retain recent data only on failure; a successful empty watch clears old signals.
            // Freshness still uses generated_at, so a retry cannot renew an expired reading.
            let primary = decode(ResetRadarSources.Primary.self, 0) ?? self?.lastSnapshot?.primary
            let archive = decode(ResetRadarSources.Archive.self, 1) ?? self?.lastSnapshot?.archive
            // A 200 response can still be a source error payload (e.g. published_copy_unavailable);
            // it decodes into an all-optional struct with no reading, so keep the last good one.
            func decodedReference() -> ResetReferenceForecast? {
                guard let decoded: ResetReferenceForecast = decode(ResetReferenceForecast.self, 2) else { return nil }
                if decoded.updated_at == nil, decoded.probabilities == nil, decoded.official_signal == nil { return nil }
                return decoded
            }
            let reference = decodedReference() ?? self?.lastSnapshot?.reference
            for (index, retry) in retryDates {
                self?.retryAfter[index] = retry
                errors.append("\(names[index])请求受限，\(ResetRadarSources.beijing(retry)) 后可重试")
            }
            let snapshot = ResetRadarSnapshot(primary: primary, archive: archive, reference: reference,
                checkedAt: .now, errors: errors.sorted(), ag: self?.agState ?? .init())
            self?.lastSnapshot = snapshot
            self?.onUpdate?(snapshot)
            self?.request = nil
        }
    }

    // 独立回传，AIReset 慢响应、限流或格式变化均不阻塞 Codex。
    private func refreshAntigravity() {
        guard agRequest == nil, (agRetryAfter ?? .distantPast) <= Date() else { return }
        agRequest = Task { [weak self] in
            var result = self?.agState ?? .init()
            do {
                let data = try await Self.fetch(ResetRadarSnapshot.AntigravityStatus.url.absoluteString, html: true)
                let parsed = await Task.detached(priority: .utility) { AntigravityResetForecast.parse(data) }.value
                if let parsed {
                    result.forecast = parsed
                    result.problem = nil
                } else {
                    result.problem = "AIReset 页面解析失败"
                }
            } catch let ResetRadarHTTP.Failure.rateLimited(date) {
                guard !Task.isCancelled else { return }
                self?.agRetryAfter = date
                result.problem = "AIReset 限流，\(ResetRadarSources.beijing(date)) 后重试"
            } catch {
                result.problem = "AIReset 连接失败"
            }
            guard !Task.isCancelled, let self else { return }
            result.checkedAt = .now
            self.agState = result
            self.agRequest = nil
            // 若同轮 Codex 仍在请求，由它合并结果，避免提前清除 loading。
            if self.request == nil, var snapshot = self.lastSnapshot {
                snapshot.ag = result
                self.lastSnapshot = snapshot
                self.onUpdate?(snapshot)
            }
        }
    }

    nonisolated private static func fetch(_ endpoint: String, html: Bool = false) async throws -> Data {
        var request = URLRequest(url: URL(string: endpoint)!)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("ComputeRing/1.4.0 (+https://github.com/yidiandianzheng/compute-ring)", forHTTPHeaderField: "User-Agent")
        request.setValue(html ? "text/html" : "application/json", forHTTPHeaderField: "Accept")
        // Ephemeral session avoids cookies and credential persistence on third-party sites.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if response.statusCode == 429 {
            throw ResetRadarHTTP.Failure.rateLimited(ResetRadarHTTP.retryDate(response.value(forHTTPHeaderField: "Retry-After")))
        }
        guard response.statusCode == 200,
              data.count <= 2_000_000 else { throw URLError(.badServerResponse) }
        return data
    }
}

enum ResetRadarHTTP {
    enum Failure: Error { case rateLimited(Date) }
    static func retryDate(_ value: String?, now: Date = .now) -> Date {
        if let value, let seconds = Double(value), seconds.isFinite, seconds >= 0,
           seconds <= Date.distantFuture.timeIntervalSince(now) {
            return now.addingTimeInterval(max(60, seconds))
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
        if let value, let date = formatter.date(from: value) { return max(now.addingTimeInterval(60), date) }
        return now.addingTimeInterval(60)
    }
}
