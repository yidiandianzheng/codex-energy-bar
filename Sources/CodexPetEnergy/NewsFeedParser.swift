import Foundation

/// 轻量 RSS/Atom 解析：只取标题、链接、摘要与发布时间，不执行任何脚本。
enum NewsFeedParser {
    static func parse(data: Data, source: NewsSource, limit: Int = 24) -> [NewsItem] {
        let delegate = Delegate(source: source, limit: limit)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        _ = parser.parse()
        return delegate.items
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        private struct Draft {
            var title = ""
            var link = ""
            var summary = ""
            var date = ""
        }

        private let source: NewsSource
        private let limit: Int
        private(set) var items: [NewsItem] = []
        private var draft: Draft?
        private var element: String?
        private var buffer = ""

        init(source: NewsSource, limit: Int) {
            self.source = source
            self.limit = limit
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?,
                    attributes attributeDict: [String: String] = [:]) {
            if elementName == "item" || elementName == "entry" {
                draft = Draft()
                element = nil
                buffer = ""
                return
            }
            guard draft != nil else { return }
            if elementName == "link" {
                if let href = attributeDict["href"],
                   attributeDict["rel"] == nil || attributeDict["rel"] == "alternate" {
                    draft?.link = href
                }
                element = "link"
                buffer = ""
                return
            }
            switch elementName {
            case "title", "summary", "description", "content", "content:encoded",
                 "pubDate", "published", "updated", "guid", "id":
                element = elementName
                buffer = ""
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard element != nil else { return }
            buffer += string
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            guard element != nil, let text = String(data: CDATABlock, encoding: .utf8) else { return }
            buffer += text
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?) {
            guard var draft else { return }
            if elementName == "item" || elementName == "entry" {
                finish(draft)
                self.draft = nil
                element = nil
                buffer = ""
                return
            }
            guard elementName == element else { return }
            switch elementName {
            case "title":
                draft.title = buffer
            case "summary", "description":
                if draft.summary.isEmpty { draft.summary = buffer }
            case "content", "content:encoded":
                if draft.summary.isEmpty { draft.summary = buffer }
            case "pubDate", "published", "updated":
                if draft.date.isEmpty { draft.date = buffer }
            case "link":
                if draft.link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draft.link = buffer
                }
            case "guid", "id":
                if draft.link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draft.link = buffer
                }
            default:
                break
            }
            self.draft = draft
            element = nil
            buffer = ""
        }

        private func finish(_ draft: Draft) {
            guard items.count < limit else { return }
            let title = NewsText.clean(draft.title)
            let link = draft.link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty,
                  let url = URL(string: link),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { return }
            let summary = NewsText.summary(draft.summary)
            items.append(NewsItem(
                id: url.absoluteString,
                title: title,
                url: url,
                summary: summary == title ? nil : summary,
                publishedAt: NewsDateParser.parse(draft.date),
                source: source))
        }
    }
}

enum NewsText {
    static func clean(_ raw: String) -> String {
        var text = raw
        for pattern in ["(?is)<script.*?</script>", "(?is)<style.*?</style>", "(?is)<noscript.*?</noscript>"] {
            text = text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        text = decodeEntities(text)
        text = text.replacingOccurrences(of: "[\\s\\u00A0]+", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func summary(_ raw: String, limit: Int = 160) -> String? {
        let text = clean(raw)
        guard !text.isEmpty else { return nil }
        guard text.count > limit else { return text }
        return String(text.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
    }

    private static func decodeEntities(_ text: String) -> String {
        let named = [
            "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'",
            "&nbsp;": " ", "&hellip;": "…", "&mdash;": "—", "&ndash;": "–", "&#39;": "'"
        ]
        var result = text
        for (entity, replacement) in named {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        guard let regex = try? NSRegularExpression(pattern: "&#(x?[0-9A-Fa-f]+);") else { return result }
        let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result),
                  let valueRange = Range(match.range(at: 1), in: result) else { continue }
            let raw = String(result[valueRange])
            let value = raw.hasPrefix("x") ? UInt32(raw.dropFirst(), radix: 16) : UInt32(raw)
            guard let value, let scalar = UnicodeScalar(value) else { continue }
            result.replaceSubrange(range, with: String(scalar))
        }
        return result
    }
}

enum NewsDateParser {
    static func parse(_ raw: String) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: text) { return date }
        let rfc = DateFormatter()
        rfc.locale = Locale(identifier: "en_US_POSIX")
        rfc.timeZone = TimeZone(secondsFromGMT: 0)
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z"] {
            rfc.dateFormat = format
            if let date = rfc.date(from: text) { return date }
        }
        return nil
    }
}
