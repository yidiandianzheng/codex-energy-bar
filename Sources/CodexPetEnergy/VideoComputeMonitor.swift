import Foundation

/// 每个平台独立单飞，状态只在串行队列内合并，主线程收到按固定顺序排列的完整快照。
final class VideoComputeMonitor {
    typealias Fetch = (VideoPlatformKind, Date) -> VideoPlatformReading
    var onSnapshot: ((VideoComputeSnapshot, Set<VideoPlatformKind>) -> Void)?

    private let queue = DispatchQueue(label: "codex.pet.energy.video")
    private let workers = DispatchQueue(label: "codex.pet.energy.video.fetch", attributes: .concurrent)
    private let fetch: Fetch
    private var timer: DispatchSourceTimer?
    private var inFlight: [VideoPlatformKind: UUID] = [:]
    /// 连续失败次数与按平台排的重试；只影响本平台，不拖慢其它平台。
    private var consecutiveFailures: [VideoPlatformKind: Int] = [:]
    private var retryWork: [VideoPlatformKind: DispatchWorkItem] = [:]
    private var snapshot = VideoComputeSnapshot.loading

    private let refreshInterval: TimeInterval
    private let initialRefreshDelay: TimeInterval
    private let timeout: TimeInterval

    init(refreshInterval: TimeInterval = 900, initialRefreshDelay: TimeInterval = 3,
         timeout: TimeInterval = 75, fetch: @escaping Fetch) {
        self.refreshInterval = max(60, refreshInterval)
        self.initialRefreshDelay = max(0, initialRefreshDelay)
        self.timeout = max(0.01, timeout)
        self.fetch = fetch
    }

    convenience init() {
        let libtv = LibTVVideoComputeClient()
        let xiaoyunque = XiaoyunqueVideoComputeClient()
        let xinpianchang = XinpianchangVideoComputeClient()
        self.init { kind, attempt in
            switch kind {
            case .libtv: libtv.fetch(now: attempt)
            case .xiaoyunque: xiaoyunque.fetch(now: attempt)
            case .xinpianchang: xinpianchang.fetch(now: attempt)
            }
        }
    }

    func start() {
        queue.async { [self] in
            timer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + initialRefreshDelay, repeating: refreshInterval)
            timer.setEventHandler { [weak self] in self?.performRefresh(VideoPlatformKind.allCases) }
            timer.resume()
            self.timer = timer
        }
    }

    func stop() {
        queue.async {
            self.timer?.cancel()
            self.timer = nil
            self.inFlight.removeAll()
            self.retryWork.values.forEach { $0.cancel() }
            self.retryWork.removeAll()
            self.consecutiveFailures.removeAll()
        }
    }

    func refresh(platform: VideoPlatformKind? = nil) {
        let kinds = platform.map { [$0] } ?? VideoPlatformKind.allCases
        queue.async { self.performRefresh(kinds) }
    }

    private func performRefresh(_ kinds: [VideoPlatformKind]) {
        let pending = kinds.filter { inFlight[$0] == nil }
        guard !pending.isEmpty else { return }
        let attempt = Date()
        snapshot.lastAttemptAt = attempt
        for kind in pending {
            // 正常轮询与退避重试可能撞到一起：以正在跑的这次为准。
            retryWork[kind]?.cancel()
            retryWork[kind] = nil
            let token = UUID()
            inFlight[kind] = token
            workers.async { [weak self] in
                guard let self else { return }
                let reading = self.fetch(kind, attempt)
                self.queue.async { self.finish(kind, token: token, reading: reading) }
            }
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.finish(kind, token: token, reading: nil)
            }
        }
        publish()
    }

    private func finish(_ kind: VideoPlatformKind, token: UUID, reading: VideoPlatformReading?) {
        guard inFlight[kind] == token,
              let index = snapshot.platforms.firstIndex(where: { $0.kind == kind }) else { return }
        inFlight.removeValue(forKey: kind)
        let previous = snapshot.platforms[index]
        let now = Date()
        // 客户端没有可核对的账号或空间标识。失败时只继承平台时间，不继承余额或报价。
        var current = reading ?? VideoPlatformReading(id: previous.id, title: previous.title, kind: kind,
                                                      state: .failed("读取超时，请重试"))
        // 重启后仍能说「上次成功是什么时候」：只在开始轮询后读写本机偏好，fixture 测试不受影响。
        let persisted = timer == nil ? nil : Self.persistedLastSuccess(kind)
        current.lastSuccessAt = current.state.isUsable && current.balance?.points != nil
            ? now
            : (previous.lastSuccessAt ?? persisted)
        if timer != nil, current.state.isUsable {
            Self.saveLastSuccess(now, kind: kind)
        }
        snapshot.platforms[index] = current
        snapshot.generatedAt = now
        if current.state.isUsable {
            consecutiveFailures[kind] = 0
        } else {
            let failures = (consecutiveFailures[kind] ?? 0) + 1
            consecutiveFailures[kind] = failures
            scheduleRetry(kind, failures: failures)
        }
        publish()
    }

    /// 失败后先 60 秒重试一次，再 5 分钟，之后回到正常轮询节奏；
    /// 登录失效这类问题不会因为更密集的重试而恢复，所以不做无限快速重试。
    private func scheduleRetry(_ kind: VideoPlatformKind, failures: Int) {
        retryWork[kind]?.cancel()
        retryWork[kind] = nil
        guard timer != nil else { return }
        let delay: TimeInterval
        switch failures {
        case 1: delay = 60
        case 2: delay = 300
        default: delay = refreshInterval
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.timer != nil else { return }
            self.retryWork[kind] = nil
            self.performRefresh([kind])
        }
        retryWork[kind] = work
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func publish() {
        let current = snapshot
        let refreshing = Set(inFlight.keys)
        DispatchQueue.main.async { [weak self] in self?.onSnapshot?(current, refreshing) }
    }

    private static func lastSuccessKey(_ kind: VideoPlatformKind) -> String {
        "video-platform-last-success-\(kind.rawValue)"
    }

    private static func persistedLastSuccess(_ kind: VideoPlatformKind) -> Date? {
        let value = UserDefaults.standard.double(forKey: lastSuccessKey(kind))
        guard value > 0 else { return nil }
        return Date(timeIntervalSince1970: value)
    }

    private static func saveLastSuccess(_ date: Date, kind: VideoPlatformKind) {
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: lastSuccessKey(kind))
    }
}
