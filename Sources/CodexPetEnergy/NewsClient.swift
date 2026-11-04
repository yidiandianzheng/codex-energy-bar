import Foundation

/// 资讯客户端：并发抓取免密钥 RSS/Atom，合并去重后发布；失败时保留缓存。
private enum NewsEndpoint {
    static let autoInterval: TimeInterval = 30 * 60
    static let manualInterval: TimeInterval = 60
}

@MainActor
final class NewsClient {
    var onLoading: (() -> Void)?
    var onUpdate: ((NewsSnapshot) -> Void)?
    var onError: ((String) -> Void)?

    private var loop: Task<Void, Never>?
    private var request: Task<Void, Never>?
    private var lastAttempt: Date?

    func start() {
        guard loop == nil else { return }
        refresh()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: UInt64(NewsEndpoint.autoInterval) * 1_000_000_000) } catch { return }
                self?.refresh()
            }
        }
    }

    func stop() { loop?.cancel(); loop = nil; request?.cancel(); request = nil }

    func refresh() {
        guard request == nil,
              lastAttempt.map({ Date().timeIntervalSince($0) >= NewsEndpoint.manualInterval }) ?? true else { return }
        lastAttempt = .now
        onLoading?()
        request = Task { [weak self] in
            var feedItems: [NewsSource: [NewsItem]] = [:]
            var failures: [String] = []
            await withTaskGroup(of: (NewsSource, [NewsItem]?).self) { group in
                for source in NewsSource.allCases {
                    group.addTask {
                        do { return (source, try await Self.fetch(source)) }
                        catch { return (source, nil) }
                    }
                }
                for await (source, items) in group {
                    if let items { feedItems[source] = items } else { failures.append(source.title) }
                }
            }
            guard !Task.isCancelled else { return }
            if feedItems.isEmpty {
                self?.onError?("资讯源暂不可用，显示上次数据")
            } else {
                let snapshot = NewsDigest.build(
                    feedItems: feedItems,
                    checkedAt: .now,
                    failures: failures.sorted())
                self?.onUpdate?(snapshot)
            }
            self?.request = nil
        }
    }

    private nonisolated static func fetch(_ source: NewsSource) async throws -> [NewsItem] {
        var request = URLRequest(url: source.feedURL)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("ComputeRing/1.4.0 (+https://github.com/yidiandianzheng/compute-ring)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/rss+xml, application/atom+xml, application/xml, text/xml;q=0.9, */*;q=0.8", forHTTPHeaderField: "Accept")
        // Ephemeral session avoids cookies and credential persistence on third-party sites.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 25
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard http.statusCode == 200, data.count <= 4_000_000 else { throw URLError(.badServerResponse) }
        let items = NewsFeedParser.parse(data: data, source: source)
        guard !items.isEmpty else { throw URLError(.zeroByteResource) }
        return items
    }
}
