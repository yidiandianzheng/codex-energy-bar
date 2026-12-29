import Foundation

/// 公开页面 reset-board 中 Antigravity 一行的 24h / 48h 预测与更新时间。
/// 只解析公开 HTML 片段，不读取账户、凭据或配置；页面结构异常时返回 nil，
/// 单个窗口缺值或无效时只把该窗口置 nil，不按 0 处理。
internal struct AntigravityResetForecast: Equatable {
    let percent24: Double?
    let percent48: Double?
    let updatedAt: Date
    let lastReset: Date?

    static func parse(_ data: Data) -> AntigravityResetForecast? {
        guard let html = String(data: data, encoding: .utf8),
              let board = resetBoard(in: html),
              let table = antigravityTable(in: board),
              let row = antigravityRow(in: table),
              let updated = updatedAt(in: board) else { return nil }
        let cells = cellTexts(in: row)
        guard cells.count == 4 else { return nil }
        return AntigravityResetForecast(
            percent24: parsePercent(cells[2]),
            percent48: parsePercent(cells[3]),
            updatedAt: updated,
            lastReset: parseUTCDate(cells[1])
        )
    }

    /// 30 分钟时间门槛，未来最多容忍 5 分钟。
    func isFresh(now: Date) -> Bool {
        let age = now.timeIntervalSince(updatedAt)
        return age <= 1800 && age >= -300
    }

    /// 仅在新鲜且任一窗口原始值严格大于 80 时返回：优先 24h，48h 单独有效也提醒。
    func alertPercent(now: Date) -> Double? {
        guard isFresh(now: now) else { return nil }
        if let value = percent24, value.isFinite, (0...100).contains(value), value > 80 { return value }
        if let value = percent48, value.isFinite, (0...100).contains(value), value > 80 { return value }
        return nil
    }
}

private extension AntigravityResetForecast {
    static func resetBoard(in html: String) -> String? {
        let ns = html as NSString
        guard let open = firstMatch(#"(?is)<section\b[^>]*\bid\s*=\s*(?:"reset-board"|'reset-board'|reset-board(?=\s|>))[^>]*>"#, in: ns) else {
            return nil
        }
        let afterOpen = open.range.location + open.range.length
        let close = ns.range(of: "</section>", options: [.caseInsensitive],
                             range: NSRange(location: afterOpen, length: ns.length - afterOpen))
        guard close.location != NSNotFound else { return nil }
        return ns.substring(with: NSRange(location: open.range.location,
                                          length: close.location + close.length - open.range.location))
    }

    /// 校验表头顺序：Service / Last global reset / 24 h / 48 h，错列或缺失则整体返回 nil。
    static func antigravityTable(in board: String) -> String? {
        let ns = board as NSString
        for match in allMatches(#"(?is)<table\b[^>]*>(.*?)</table>"#, in: ns) {
            guard match.numberOfRanges >= 2 else { continue }
            let table = ns.substring(with: match.range(at: 1))
            guard let thead = firstGroup(#"(?is)<thead\b[^>]*>(.*?)</thead>"#, in: table as NSString) else { continue }
            let headers = allGroups(#"(?is)<th\b[^>]*>(.*?)</th>"#, in: thead as NSString)
                .map { normalizedText($0) }
            guard headers.count == 4,
                  headers[0] == "service",
                  headers[1].contains("last"), headers[1].contains("reset"),
                  compact(headers[2]) == "24h",
                  compact(headers[3]) == "48h" else { continue }
            return table
        }
        return nil
    }

    static func antigravityRow(in table: String) -> String? {
        let ns = table as NSString
        let pattern = #"(?is)<tr\b[^>]*\bdata-provider\s*=\s*(?:"antigravity"|'antigravity'|antigravity(?=\s|>))[^>]*>(.*?)</tr>"#
        guard let match = firstMatch(pattern, in: ns), match.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    static func cellTexts(in row: String) -> [String] {
        let ns = row as NSString
        let pattern = #"(?is)<(th|td)\b[^>]*>(.*?)</\1\s*>"#
        return allMatches(pattern, in: ns).compactMap { match in
            guard match.numberOfRanges >= 3 else { return nil }
            return normalizedText(ns.substring(with: match.range(at: 2)))
        }
    }

    /// 只认 reset-board 板块内 class 含独立 rb-updated 元素的 UTC 时间。
    static func updatedAt(in board: String) -> Date? {
        let ns = board as NSString
        let pattern = #"(?is)<([a-z][a-z0-9]*)\b[^>]*\bclass\s*=\s*(?:"(?:[^"]*\s)?rb-updated(?:\s[^"]*)?"|'(?:[^']*\s)?rb-updated(?:\s[^']*)?')[^>]*>(.*?)</\1\s*>"#
        guard let match = firstMatch(pattern, in: ns), match.numberOfRanges >= 3 else { return nil }
        let text = normalizedText(ns.substring(with: match.range(at: 2)))
        return parseUTCDate(text)
    }

    static func parsePercent(_ text: String) -> Double? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.hasSuffix("%") {
            value.removeLast()
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let number = Double(value), number.isFinite, (0...100).contains(number) else { return nil }
        return number
    }

    static func parseUTCDate(_ text: String) -> Date? {
        let ns = text as NSString
        let pattern = #"(?i)(\d{1,2})\.(\d{1,2})\.(\d{4})\s+(\d{1,2}):(\d{2})\s*utc(?![a-z0-9+-])"#
        guard let match = firstMatch(pattern, in: ns), match.numberOfRanges >= 6,
              let day = Int(ns.substring(with: match.range(at: 1))),
              let month = Int(ns.substring(with: match.range(at: 2))),
              let year = Int(ns.substring(with: match.range(at: 3))),
              let hour = Int(ns.substring(with: match.range(at: 4))),
              let minute = Int(ns.substring(with: match.range(at: 5))),
              (1...31).contains(day), (1...12).contains(month),
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: 0)
        guard let date = calendar.date(from: components) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard check.year == year, check.month == month, check.day == day,
              check.hour == hour, check.minute == minute else { return nil }
        return date
    }

    static func normalizedText(_ html: String) -> String {
        let stripped = html.replacingOccurrences(of: #"(?is)<[^>]+>"#, with: " ", options: .regularExpression)
        let decoded = decodeEntities(stripped)
        return decoded.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
    }

    static func compact(_ text: String) -> String {
        text.replacingOccurrences(of: " ", with: "")
    }

    static func decodeEntities(_ text: String) -> String {
        var result = text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&ndash;", with: "–")
        guard let regex = try? NSRegularExpression(pattern: #"&#(x?[0-9a-fA-F]+);"#) else { return result }
        let ns = result as NSString
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            guard match.numberOfRanges >= 2 else { continue }
            let token = ns.substring(with: match.range(at: 1))
            let value: UInt32?
            if token.lowercased().hasPrefix("x") {
                value = UInt32(token.dropFirst(), radix: 16)
            } else {
                value = UInt32(token, radix: 10)
            }
            guard let value, let scalar = UnicodeScalar(value),
                  let range = Range(match.range, in: result) else { continue }
            result.replaceSubrange(range, with: String(Character(scalar)))
        }
        return result
    }

    static func firstMatch(_ pattern: String, in text: NSString) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        return regex.firstMatch(in: text as String, options: [], range: NSRange(location: 0, length: text.length))
    }

    static func allMatches(_ pattern: String, in text: NSString) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        return regex.matches(in: text as String, options: [], range: NSRange(location: 0, length: text.length))
    }

    static func firstGroup(_ pattern: String, in text: NSString) -> String? {
        guard let match = firstMatch(pattern, in: text), match.numberOfRanges >= 2 else { return nil }
        return text.substring(with: match.range(at: 1))
    }

    static func allGroups(_ pattern: String, in text: NSString) -> [String] {
        allMatches(pattern, in: text).compactMap { match in
            guard match.numberOfRanges >= 2 else { return nil }
            return text.substring(with: match.range(at: 1))
        }
    }
}
