import Darwin
import Foundation

// 新片场 AIGC（Shotlab）只读客户端：调用本机 shotlab CLI 的 `credits balance --json`。
// 登录态、令牌刷新都由 CLI 自己管理，本模块不读取、不解密、也不保存任何 token；
// 只执行余额查询，不发起生成、上传或消费请求。
// 找不到 CLI 视为未配置；命令失败或响应不可解析视为失败，绝不填 0。

struct XinpianchangCredit: Equatable {
    var points: Double
    var plan: String?
}

enum XinpianchangParsing {
    /// `{ok:true,data:{space:{name},wallet:{balance_atomic,decimal_places,display_amount}}}`
    static func credit(from data: Data) -> XinpianchangCredit? {
        guard let root = jsonObject(data),
              root["ok"] as? Bool == true,
              let payload = root["data"] as? [String: Any],
              let wallet = payload["wallet"] as? [String: Any] else { return nil }

        let points: Double?
        if let atomic = doubleValue(wallet["balance_atomic"]),
           let decimals = intValue(wallet["decimal_places"]) {
            points = atomic / pow(10, Double(max(0, decimals)))
        } else if let display = stringValue(wallet["display_amount"]) {
            points = Double(display)
        } else {
            points = nil
        }
        guard let points, points.isFinite, points >= 0 else { return nil }

        let space = payload["space"] as? [String: Any]
        return XinpianchangCredit(points: points, plan: stringValue(space?["name"]))
    }

    /// CLI 失败时返回 `{ok:false,error:{code,message,retryable}}`；只取文案与可读分类。
    static func failureState(from data: Data) -> VideoComputeState? {
        guard let root = jsonObject(data),
              root["ok"] as? Bool == false,
              let error = root["error"] as? [String: Any] else { return nil }
        let code = (stringValue(error["code"]) ?? "").lowercased()
        if code.contains("auth") || code.contains("login") || code.contains("credential")
            || code.contains("unauthorized") {
            return .unconfigured("Shotlab 登录已失效，请重新登录 Shotlab")
        }
        if code.contains("network") || code.contains("timeout") {
            return .failed("Shotlab 网络请求失败，请稍后重试")
        }
        if code == "upstream_error" {
            return .failed("新片场余额服务返回异常（upstream_error）。可打开官网核对当前空间余额。")
        }
        let message = stringValue(error["message"]) ?? "Shotlab 余额读取失败"
        return .failed(VideoComputeText.sanitize(message))
    }

    static func jsonObject(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func stringValue(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func doubleValue(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber:
            let result = number.doubleValue
            return result.isFinite ? result : nil
        case let text as String:
            guard let result = Double(text), result.isFinite else { return nil }
            return result
        default:
            return nil
        }
    }

    static func intValue(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber: return number.intValue
        case let text as String: return Int(text)
        default: return nil
        }
    }
}

final class XinpianchangVideoComputeClient {
    static var executableCandidates: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".local/bin/shotlab"),
                URL(fileURLWithPath: "/opt/homebrew/bin/shotlab"),
                URL(fileURLWithPath: "/usr/local/bin/shotlab")]
    }

    static let missingCLIMessage = "未找到 Shotlab CLI，请先安装并登录 Shotlab"

    private let executableURL: URL?
    private let timeout: TimeInterval

    init(executableURL: URL? = nil, timeout: TimeInterval = 20) {
        self.executableURL = executableURL ?? Self.executableCandidates.first {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }
        self.timeout = max(5, timeout)
    }

    /// 同步读取；调用方负责放到后台队列。
    func fetch(now: Date = .now) -> VideoPlatformReading {
        guard let executableURL else {
            return Self.makeReading(credit: nil, state: .unconfigured(Self.missingCLIMessage), now: now)
        }
        switch VideoBalanceCommand.run(executableURL: executableURL, arguments: ["credits", "balance", "--json"],
                                       timeout: timeout) {
        case .output(let stdout, let stderr, let status):
            if status == 0, let credit = XinpianchangParsing.credit(from: stdout) {
                return Self.makeReading(credit: credit, state: .ok, now: now)
            }
            let state = XinpianchangParsing.failureState(from: stdout)
                ?? XinpianchangParsing.failureState(from: stderr)
                ?? .failed(status == 0 ? "Shotlab 余额无法解析" : "Shotlab 余额读取失败")
            if Self.executableCandidates.contains(executableURL),
               case .failed(let message) = state, message.contains("upstream_error"),
               let wallet = VideoWebObservation.load()?.shotlab,
               let key = VideoWebObservation.personalKey(tool: executableURL, kind: .xinpianchang),
               let snapshot = wallet.fallback(for: key, now: now, failure: state) {
                return snapshot
            }
            return Self.makeReading(credit: nil, state: state, now: now)
        case .launchFailed:
            return Self.makeReading(credit: nil, state: .failed("Shotlab 无法启动"), now: now)
        case .missing:
            return Self.makeReading(credit: nil, state: .unconfigured(Self.missingCLIMessage), now: now)
        case .timeout:
            return Self.makeReading(credit: nil, state: .failed("Shotlab 余额查询超时"), now: now)
        }
    }

    static func makeReading(credit: XinpianchangCredit?, state: VideoComputeState,
                            now: Date) -> VideoPlatformReading {
        var balance: VideoBalance? = nil
        if let credit {
            balance = VideoBalance(points: credit.points)
        }
        return VideoPlatformReading(id: VideoPlatformReading.xinpianchangID,
                                    title: VideoPlatformReading.xinpianchangTitle,
                                    kind: .xinpianchang,
                                    state: state,
                                    plan: credit?.plan,
                                    balance: balance,
                                    note: VideoComputeText.xinpianchangNote)
    }
}
