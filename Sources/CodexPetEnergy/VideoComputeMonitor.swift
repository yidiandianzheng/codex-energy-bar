import Foundation

// 视频算力的刷新调度：15 分钟一次、单飞、整体超时、主线程回调。
// 风格与 BalanceMonitor 一致：所有状态只在自有的串行队列上改，
// 回调切回主线程，网络请求跑在并发工作队列，绝不阻塞 UI。
final class VideoComputeMonitor {
    var onLoading: (() -> Void)?
    var onSnapshot: ((VideoComputeSnapshot) -> Void)?

    private let queue = DispatchQueue(label: "codex.pet.energy.video")
    private let workers = DispatchQueue(label: "codex.pet.energy.video.fetch", attributes: .concurrent)
    private let libtv: LibTVVideoComputeClient
    private let xiaoyunque: XiaoyunqueVideoComputeClient

    private var timer: DispatchSourceTimer?
    /// 非 nil 表示已有一轮在跑；单飞靠它，不靠时间窗猜测。
    private var inFlight: UUID?
    /// 上一次可用的平台读数，只用于网络失败时标记 stale，不伪造新值。
    private var lastReadings: [String: VideoPlatformReading] = [:]

    private let refreshInterval: TimeInterval
    private let initialRefreshDelay: TimeInterval
    private let timeout: TimeInterval

    init(refreshInterval: TimeInterval = 900,
         initialRefreshDelay: TimeInterval = 3,
         timeout: TimeInterval = 75,
         libtv: LibTVVideoComputeClient = LibTVVideoComputeClient(),
         xiaoyunque: XiaoyunqueVideoComputeClient = XiaoyunqueVideoComputeClient()) {
        self.refreshInterval = max(60, refreshInterval)
        self.initialRefreshDelay = max(0, initialRefreshDelay)
        self.timeout = max(5, timeout)
        self.libtv = libtv
        self.xiaoyunque = xiaoyunque
    }

    func start() {
        queue.async { [self] in
            timer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + initialRefreshDelay, repeating: refreshInterval)
            timer.setEventHandler { [weak self] in self?.performRefresh() }
            timer.resume()
            self.timer = timer
        }
    }

    func stop() {
        queue.async {
            self.timer?.cancel()
            self.timer = nil
            self.inFlight = nil
        }
    }

    /// 顶部刷新顺带调用；正在跑就忽略，避免并发打接口。
    func refresh() {
        queue.async { self.performRefresh() }
    }

    private func performRefresh() {
        guard inFlight == nil else { return }
        let token = UUID()
        inFlight = token
        let attempt = Date()
        DispatchQueue.main.async { [weak self] in self?.onLoading?() }

        var collected: [String: VideoPlatformReading] = [:]
        let group = DispatchGroup()

        group.enter()
        workers.async { [weak self] in
            guard let self else { group.leave(); return }
            let reading = self.libtv.fetch(now: attempt)
            self.queue.async {
                collected[reading.id] = reading
                group.leave()
            }
        }
        group.enter()
        workers.async { [weak self] in
            guard let self else { group.leave(); return }
            let reading = self.xiaoyunque.fetch(now: attempt)
            self.queue.async {
                collected[reading.id] = reading
                group.leave()
            }
        }
        group.notify(queue: queue) { [weak self] in
            self?.publish(token: token, attempt: attempt, collected: collected, timedOut: false)
        }
        // 整体超时：迟到的结果会被 token 拦下，不会覆盖已经发布的超时状态。
        queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
            self?.publish(token: token, attempt: attempt, collected: collected, timedOut: true)
        }
    }

    private func publish(token: UUID, attempt: Date,
                         collected: [String: VideoPlatformReading], timedOut: Bool) {
        guard inFlight == token else { return }
        inFlight = nil
        let build = { (id: String) -> VideoPlatformReading in
            if let reading = collected[id] {
                return self.resolved(reading)
            }
            return self.timeoutReading(id: id, timedOut: timedOut)
        }
        let platforms = [VideoPlatformReading.libtvID, VideoPlatformReading.xiaoyunqueID].map(build)
        let snapshot = VideoComputeSnapshot(generatedAt: Date(), lastAttemptAt: attempt, platforms: platforms)
        DispatchQueue.main.async { [weak self] in self?.onSnapshot?(snapshot) }
    }

    /// 网络失败保留上次成功读数并标记 stale；未配置不冒充旧数据。
    private func resolved(_ reading: VideoPlatformReading) -> VideoPlatformReading {
        if reading.state.isUsable {
            lastReadings[reading.id] = reading
            return reading
        }
        if case .failed(let message) = reading.state,
           let previous = lastReadings[reading.id], previous.state.isUsable {
            return previous.withState(.stale(message))
        }
        return reading
    }

    private func timeoutReading(id: String, timedOut: Bool) -> VideoPlatformReading {
        let message = timedOut ? "读取超时，请重试" : "本次没有返回结果，请重试"
        if let previous = lastReadings[id], previous.state.isUsable {
            return previous.withState(.stale(message + "；显示上次读数"))
        }
        switch id {
        case VideoPlatformReading.xiaoyunqueID:
            return VideoPlatformReading(id: id, title: VideoPlatformReading.xiaoyunqueTitle,
                                        kind: .xiaoyunque, state: .failed(message),
                                        quotes: XiaoyunqueReading.failedQuotes(),
                                        note: VideoComputeText.xiaoyunqueNote)
        default:
            return VideoPlatformReading(id: id, title: VideoPlatformReading.libtvTitle, kind: .libtv,
                                        state: .failed(message),
                                        quotes: VideoQuoteCatalog.libtv.map { definition in
                                            VideoModelQuote(id: definition.id, modelID: definition.modelID,
                                                            title: definition.title, resolution: definition.resolution,
                                                            sampleDurationSeconds: VideoQuoteCatalog.sampleDurationSeconds,
                                                            failureReason: "试算失败")
                                        },
                                        note: VideoComputeText.libtvNote)
        }
    }
}
