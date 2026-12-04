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
        current.lastSuccessAt = current.state.isUsable && current.balance?.points != nil ? now : previous.lastSuccessAt
        snapshot.platforms[index] = current
        snapshot.generatedAt = now
        publish()
    }

    private func publish() {
        let current = snapshot
        let refreshing = Set(inFlight.keys)
        DispatchQueue.main.async { [weak self] in self?.onSnapshot?(current, refreshing) }
    }
}
