import Foundation

@MainActor
enum NewsSelfTest {
    static func check(into failures: inout [String]) {
        func expect(_ condition: Bool, _ message: String) {
            if !condition { failures.append("news: " + message) }
        }

        let rss = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0"><channel><title>Demo</title>
        <item><title><![CDATA[GPT-6 &amp; more]]></title><link>https://example.com/a</link>
        <description><![CDATA[<p>Hello <b>world</b></p>]]></description>
        <pubDate>Wed, 28 Oct 2026 10:00:00 +0000</pubDate></item>
        <item><title>No link</title><description>x</description></item>
        <item><title>Bad scheme</title><link>javascript:alert(1)</link></item>
        </channel></rss>
        """
        let rssItems = NewsFeedParser.parse(data: Data(rss.utf8), source: .openai)
        expect(rssItems.count == 1, "RSS keeps only items with http(s) links")
        expect(rssItems.first?.title == "GPT-6 & more", "CDATA titles are cleaned and entities decoded")
        expect(rssItems.first?.summary == "Hello world", "HTML summaries are stripped to plain text")
        expect(rssItems.first?.url.absoluteString == "https://example.com/a", "item links are preserved")
        expect(rssItems.first?.publishedAt == Date(timeIntervalSince1970: 1_793_181_600),
               "RFC 822 dates parse in UTC")

        let atom = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom"><title>Demo</title>
        <entry><title type="html">Open &amp; shut</title>
        <link rel="alternate" href="https://example.com/atom"/>
        <published>2026-10-27T08:00:00Z</published>
        <summary>Brief</summary><id>tag:example.com,2026:1</id></entry>
        </feed>
        """
        let atomItems = NewsFeedParser.parse(data: Data(atom.utf8), source: .huggingFace)
        expect(atomItems.count == 1, "Atom entries parse")
        expect(atomItems.first?.title == "Open & shut", "Atom titles decode entities")
        expect(atomItems.first?.url.absoluteString == "https://example.com/atom", "Atom link href wins over the id")
        expect(atomItems.first?.publishedAt == Date(timeIntervalSince1970: 1_793_088_000),
               "ISO 8601 timestamps parse")

        let now = Date(timeIntervalSince1970: 1_793_200_000)
        func item(_ title: String, _ link: String, _ offset: TimeInterval?) -> NewsItem {
            NewsItem(id: link, title: title, url: URL(string: link)!,
                     summary: nil, publishedAt: offset.map { now.addingTimeInterval($0) }, source: .openai)
        }
        let digest = NewsDigest.build(feedItems: [
            .openai: [item("Older", "https://example.com/1", -3_600), item("Shared", "https://example.com/2", -600)],
            .hackerNews: [item("Shared", "https://example.com/3", -300), item("Undated", "https://example.com/4", nil)],
        ], checkedAt: now, failures: ["The Verge AI"], limit: 10)
        expect(digest.items.map(\.title) == ["Shared", "Older", "Undated"],
               "digest dedupes by title and sorts dated items before undated ones")
        expect(digest.failures == ["The Verge AI"], "source failures are kept for the page header")

        expect(item("Recent", "https://example.com/5", -120).timeText(now: now) == "2 分钟前",
               "relative minutes")
        expect(item("Hours", "https://example.com/6", -3 * 3_600).timeText(now: now) == "3 小时前",
               "relative hours")
        expect(item("Yesterday", "https://example.com/7", -30 * 3_600).timeText(now: now) == "昨天",
               "yesterday label")
        expect(item("Earlier", "https://example.com/9", -48 * 3_600).timeText(now: now) == "10月26日",
               "items two days back use a month-day label instead of 昨天")
        expect(item("Unknown", "https://example.com/8", nil).timeText(now: now) == "时间未知",
               "missing dates stay explicit")

        let store = SelfTest.makeStore(now: now)
        store.setMode(.leaderboard)
        store.setMode(.balance)
        store.selectDashboardTab(.intel)
        expect(store.mode == .leaderboard, "情报 restores the last sub-page")
        store.setMode(.news)
        store.setMode(.quota)
        store.selectDashboardTab(.intel)
        expect(store.mode == .news, "资讯 is remembered as an intel sub-page")
        store.selectDashboardTab(.pricing)
        expect(store.mode == .pricing, "省钱灯 is a first-level tab")
        expect(EnergyRefreshRequest.forPage(.news, accountID: "codex").news,
               "资讯 page refreshes the news client")
        store.setMode(.news)
        store.beginNewsRefresh()
        expect(store.currentPageIsRefreshing, "news refresh flags the page")
        store.markNewsUnavailable()
        expect(store.newsError != nil, "failure keeps a visible message")
        expect(!store.currentPageIsRefreshing, "failure finishes the news refresh state")
    }
}
