import Foundation
import CryptoKit

/// 官网核对到的两次订阅发放、一次余额。仅供本机匹配的个人空间使用。
/// 不访问浏览器。如账号、来源、时间无法核实，沿用原来的未知或失败状态。
struct VideoWebObservation: Decodable {
    struct Grants: Decodable {
        let account: String
        let previous: Date
        let latest: Date

        func nextDay(for key: String, now: Date) -> String? {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
            guard key == account, latest <= now, previous < latest,
                  let following = cal.date(byAdding: .month, value: 1, to: previous),
                  cal.isDate(following, inSameDayAs: latest),
                  let next = cal.date(byAdding: .month, value: 1, to: latest),
                  cal.startOfDay(for: now) <= cal.startOfDay(for: next) else { return nil }
            return String(VideoComputeText.railDate(next).prefix(10))
        }
    }

    struct Wallet: Decodable {
        let account: String
        let checkedAt: Date
        let points: Double

        func fallback(for key: String, now: Date, failure: VideoComputeState) -> VideoPlatformReading? {
            guard key == account, case .failed(let message) = failure, message.contains("upstream_error"),
                  points.isFinite, points >= 0, (0..<86400).contains(now.timeIntervalSince(checkedAt)) else { return nil }
            let text = "官网核对 " + VideoComputeText.railDate(checkedAt) + "，非实时余额。" + message
            var reading = XinpianchangVideoComputeClient.makeReading(
                credit: XinpianchangCredit(points: points, plan: "官网记录"),
                state: .stale(text), now: now)
            reading.webVerifiedAt = checkedAt
            reading.note = "官网个人空间记录，仅供参考，不参与预算或提醒。"
            return reading
        }
    }

    let xiaoyunque: Grants?
    let shotlab: Wallet?

    static func load() -> Self? {
        let file = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodexPetEnergy/video-web-observation.json")
        guard let data = try? Data(contentsOf: file) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(Self.self, from: data)
    }

    /// 只用官方工具提供的登录状态比对账号，不保存原始输出或用户编号。
    static func personalKey(tool: URL, kind: VideoPlatformKind) -> String? {
        guard kind == .xiaoyunque || kind == .xinpianchang else { return nil }
        let args = kind == .xiaoyunque ? ["status"] : ["account", "list", "--json"]
        guard case .output(let data, _, 0) = VideoBalanceCommand.run(
            executableURL: tool, arguments: args, timeout: 4),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let key: String
        if kind == .xiaoyunque {
            guard root["logged_in"] as? Bool == true, let uid = root["uid"] as? String, !uid.isEmpty else { return nil }
            key = "xyq:personal:" + uid
        } else {
            guard root["ok"] as? Bool == true, let payload = root["data"] as? [String: Any],
                  let active = payload["default_account"] as? String,
                  let accounts = payload["accounts"] as? [[String: Any]],
                  let row = accounts.first(where: { $0["id"] as? String == active }),
                  row["space"] as? String == "personal", row["available_in_build"] as? Bool == true,
                  let env = row["environment"] as? [String: Any], env["name"] as? String == "prod",
                  let uid = row["user_id"] as? NSNumber else { return nil }
            key = "shotlab:prod:personal:" + uid.stringValue
        }
        return Data(SHA256.hash(data: Data(key.utf8))).base64EncodedString()
    }
}
