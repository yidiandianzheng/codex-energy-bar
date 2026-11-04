import Foundation

/// 资讯来源；只收录免密钥的 RSS/Atom 源，失败时保留上次缓存。
enum NewsSource: String, CaseIterable, Codable, Identifiable, Sendable {
    case openai
    case huggingFace
    case hackerNews
    case techCrunch
    case theVerge
    case qbitai

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openai: "OpenAI"
        case .huggingFace: "Hugging Face"
        case .hackerNews: "Hacker News"
        case .techCrunch: "TechCrunch AI"
        case .theVerge: "The Verge AI"
        case .qbitai: "量子位"
        }
    }

    var feedURL: URL {
        switch self {
        case .openai: URL(string: "https://openai.com/news/rss.xml")!
        case .huggingFace: URL(string: "https://huggingface.co/blog/feed.xml")!
        case .hackerNews: URL(string: "https://news.ycombinator.com/rss")!
        case .techCrunch: URL(string: "https://techcrunch.com/category/artificial-intelligence/feed/")!
        case .theVerge: URL(string: "https://www.theverge.com/rss/ai-artificial-intelligence/index.xml")!
        case .qbitai: URL(string: "https://www.qbitai.com/feed")!
        }
    }
}

struct NewsItem: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let url: URL
    let summary: String?
    let publishedAt: Date?
    let source: NewsSource

    /// 列表里的相对时间；与详情页的“昨天 / 更早”分组共用日历日判断。
    func timeText(now: Date) -> String {
        guard let publishedAt else { return "时间未知" }
        let calendar = Calendar.current
        let delta = max(0, now.timeIntervalSince(publishedAt))
        if calendar.isDate(publishedAt, inSameDayAs: now) {
            if delta < 60 { return "刚刚" }
            if delta < 3_600 { return "\(Int(delta / 60)) 分钟前" }
            return "\(Int(delta / 3_600)) 小时前"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(publishedAt, inSameDayAs: yesterday) {
            return "昨天"
        }
        let parts = calendar.dateComponents([.month, .day], from: publishedAt)
        guard let month = parts.month, let day = parts.day else { return "较早" }
        return "\(month)月\(day)日"
    }
}

struct NewsSnapshot: Codable, Equatable, Sendable {
    var items: [NewsItem]
    var checkedAt: Date
    /// 单源失败不会清空整页，只记录在页头。
    var failures: [String]
}

enum NewsDigest {
    /// 合并多源、按链接与标题去重、按发布时间倒序；无日期的条目排在最后。
    static func build(feedItems: [NewsSource: [NewsItem]], checkedAt: Date,
                      failures: [String], limit: Int = 60) -> NewsSnapshot {
        var seenLinks = Set<String>()
        var seenTitles = Set<String>()
        var merged: [NewsItem] = []
        for source in NewsSource.allCases {
            for item in feedItems[source] ?? [] {
                let link = item.url.absoluteString.lowercased()
                let title = item.title.lowercased()
                guard !seenLinks.contains(link), !seenTitles.contains(title) else { continue }
                seenLinks.insert(link)
                seenTitles.insert(title)
                merged.append(item)
            }
        }
        merged.sort { lhs, rhs in
            switch (lhs.publishedAt, rhs.publishedAt) {
            case let (left?, right?): return left > right
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return lhs.title < rhs.title
            }
        }
        return NewsSnapshot(items: Array(merged.prefix(limit)), checkedAt: checkedAt, failures: failures)
    }
}

struct NewsCache {
    private static var fileURL: URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return appSupport.appendingPathComponent("CodexPetEnergy/news-cache.json", isDirectory: false)
    }

    func load() -> NewsSnapshot? {
        guard let url = Self.fileURL, let data = FileManager.default.contents(atPath: url.path) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(NewsSnapshot.self, from: data)
    }

    func save(_ snapshot: NewsSnapshot) {
        guard let url = Self.fileURL else { return }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(snapshot)
            try data.write(to: url, options: .atomic)
        } catch {
            NSLog("资讯缓存写入失败：%@", String(describing: error))
        }
    }
}
