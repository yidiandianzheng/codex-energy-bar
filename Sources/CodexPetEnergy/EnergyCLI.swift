import Foundation

struct EnergyCLIRequest: Codable {
    let command: String
    var value: String?
    var x: Double?
    var y: Double?

    static func parse(_ args: [String]) throws -> Self {
        guard let command = args.first else { throw CLIError.message("缺少命令，请使用 --cli help") }
        switch command {
        case "status", "hide", "refresh", "snapshot":
            guard args.count == 1 else { throw CLIError.message("该命令不接受额外参数") }
            return Self(command: command)
        case "night-watch":
            guard args.count == 2, ["on", "off", "restore", "mode-dark", "mode-visible"].contains(args[1]) else {
                throw CLIError.message("用法：night-watch on|off|restore|mode-dark|mode-visible")
            }
            return Self(command: command, value: args[1])
        case "focus":
            guard args.count == 2, ["start", "pause", "resume", "skip", "postpone", "preview", "reset"].contains(args[1]) else {
                throw CLIError.message("用法：focus start|pause|resume|skip|postpone|preview|reset")
            }
            return Self(command: command, value: args[1])
        case "export":
            guard args.count == 2, ["json", "csv"].contains(args[1]) else {
                throw CLIError.message("用法：export json|csv")
            }
            return Self(command: command, value: args[1])
        // 只读数据命令：与本地 HTTP API、MCP 工具同源，不改动应用状态。
        case "advise", "quota", "forecast", "video":
            guard args.count == 1 else { throw CLIError.message("该命令不接受额外参数") }
            return Self(command: command)
        case "days":
            guard args.count <= 2 else { throw CLIError.message("用法：days [1..730]") }
            guard args.count == 2 else { return Self(command: command) }
            guard let count = Int(args[1]), (1...730).contains(count) else {
                throw CLIError.message("用法：days 1..730")
            }
            return Self(command: command, value: args[1])
        case "usage":
            guard args.count == 2, ["json", "csv"].contains(args[1]) else {
                throw CLIError.message("用法：usage json|csv")
            }
            return Self(command: command, value: args[1])
        case "show":
            guard args.count == 2, ["compact", "quota", "balance", "projects", "trends", "system", "radar", "leaderboard", "pricing", "news"].contains(args[1]) else {
                throw CLIError.message("用法：show compact|quota|balance|projects|trends|system|radar|leaderboard|pricing|news")
            }
            return Self(command: command, value: args[1])
        case "size":
            guard args.count == 2, let level = Int(args[1]), (0...5).contains(level) else {
                throw CLIError.message("用法：size 0..5")
            }
            return Self(command: command, value: "level\(level)")
        case "form":
            guard args.count == 2, ["bar", "rail"].contains(args[1]) else {
                throw CLIError.message("用法：form bar|rail")
            }
            return Self(command: command, value: args[1])
        case "move":
            guard args.count == 3, let x = Double(args[1]), let y = Double(args[2]),
                  x.isFinite, y.isFinite, abs(x) <= 1_000_000, abs(y) <= 1_000_000 else {
                throw CLIError.message("用法：move X Y；屏幕逻辑点，原点在主屏左下角")
            }
            return Self(command: command, x: x, y: y)
        default: throw CLIError.message("未知命令：\(command)")
        }
    }

    // Validate socket requests as strictly as local command-line arguments.
    func validated() throws -> Self {
        switch command {
        case "night-watch": return try Self.parse([command, value ?? ""])
        case "focus": return try Self.parse([command, value ?? ""])
        case "show": return try Self.parse([command, value ?? ""])
        case "export": return try Self.parse([command, value ?? ""])
        case "usage", "days":
            return try Self.parse(value.map { [command, $0] } ?? [command])
        case "size":
            guard let value, CompactPanelSize(rawValue: value) != nil else { throw CLIError.message("无效尺寸") }
            return self
        case "form": return try Self.parse([command, value ?? ""])
        case "move": return try Self.parse([command, x.map(String.init(describing:)) ?? "", y.map(String.init(describing:)) ?? ""])
        default: return try Self.parse([command])
        }
    }
}

enum CLIError: Error, CustomStringConvertible {
    case message(String)
    var description: String { switch self { case let .message(text): return text } }
}

enum EnergyCLI {
    static let help = """
    算力环本地 CLI（控制已经运行的应用；JSON 输出）
      energyctl night-watch on|off|restore|mode-dark|mode-visible   开关待命、切换熄屏/可视、恢复旧版亮度
      energyctl focus start|pause|resume|skip|postpone|preview|reset   专注倒计时：开始/暂停/继续/跳过休息/推迟 5 分钟/预览休息动画/重置
      energyctl status                       查询窗口、额度摘要、雷达状态、调度建议
      energyctl advise                       只读调度建议 JSON：推荐账户、紧张程度、是否该换账户/等重置
      energyctl quota                        只读：每个账户的额度语义（百分比窗口 / 余额 / 积分 / 不可用）
      energyctl forecast                     只读：每个窗口的耗尽预测与使用节奏（按窗口真实长度）
      energyctl video                        只读视频算力：LibTV、小云雀与新片场 AIGC
      energyctl video --check                只读健康检查：每平台状态 / 上次成功 / 失败原因，任一未成功时退出码 1
      energyctl days [1..730]                只读：每日用量归档，默认 30 天
      energyctl usage json|csv               只读：把归档正文打到 stdout，不写文件
      energyctl show compact|quota|balance|projects|trends|system|pricing|radar|leaderboard|news
                                             打开对应页面；system 是只读本机系统监测页，不调网络
      energyctl export json|csv                导出本机用量归档（JSON / CSV）
      energyctl hide                         隐藏浮窗
      energyctl size 0..5                     设置界面大小（0 档最小，1 档标准）
      energyctl form bar|rail                 切换 Mini 形态：横条 / 贴边竖条
      energyctl move X Y                      移动并保存位置（屏幕逻辑点，左下原点）
      energyctl refresh                      请求刷新当前页（不等待网络完成）
      energyctl snapshot                     将当前浮窗渲染为 PNG（开发检查用）
      energyctl api start|stop|status         本机只读 HTTP API，默认 http://127.0.0.1:19849（不绑 0.0.0.0，默认关闭，不装后台服务）
      energyctl mcp                          MCP stdio 服务（JSON-RPC over stdin/stdout，只读工具）
      energyctl help
    控制类命令走本地 Unix socket，只允许同一用户访问；API / MCP 也只监听或转发只读数据，不含凭据。
    """

    static func run(_ args: [String]) -> Int32 {
        if args == ["help"] || args == ["--help"] { print(help); return 0 }
        // 健康检查只读 video 的命令输出，再在本机汇总；不走应用的新命令。
        if args == ["video", "--check"] { return videoCheck() }
        // api / mcp 是进程级命令，不经过应用 socket，也就不受请求校验约束。
        if args.first == "api" { return api(Array(args.dropFirst())) }
        if args.first == "mcp" {
            guard args.count == 1 else {
                print(String(decoding: errorJSON("mcp 不接受额外参数"), as: UTF8.self))
                return 1
            }
            return MCPServer.run()
        }
        do {
            let request = try EnergyCLIRequest.parse(args)
            let response = try LocalControlServer.call(request)
            print(String(decoding: response, as: UTF8.self))
            let result = try JSONSerialization.jsonObject(with: response) as? [String: Any]
            return result?["ok"] as? Bool == true ? 0 : 1
        } catch {
            print(String(decoding: errorJSON(String(describing: error)), as: UTF8.self))
            return 1
        }
    }

    /// 视频算力健康检查：复用只读 `video` 输出，汇成「每平台状态 + 上次成功 + 失败原因」。
    /// 任一平台不是 ok 时退出码为 1，方便 launchd / 定时任务直接判断。
    private static func videoCheck() -> Int32 {
        do {
            let response = try LocalControlServer.call(EnergyCLIRequest(command: "video", value: nil))
            guard let root = try JSONSerialization.jsonObject(with: response) as? [String: Any],
                  let platforms = root["platforms"] as? [[String: Any]] else {
                print(String(decoding: errorJSON("视频健康报告无法解析"), as: UTF8.self))
                return 1
            }
            let now = Date()
            var healthy = !platforms.isEmpty
            var rows: [[String: Any]] = []
            for platform in platforms {
                let state = platform["state"] as? String ?? "unknown"
                if state != "ok" { healthy = false }
                var item: [String: Any] = [
                    "id": platform["id"] as? String ?? "",
                    "title": platform["title"] as? String ?? "",
                    "state": state,
                ]
                if let message = platform["message"] as? String { item["message"] = message }
                if let balance = platform["balance"] as? [String: Any],
                   let points = balance["points"], !(points is NSNull) {
                    item["points"] = points
                }
                if let last = platform["lastSuccessAt"] as? Double {
                    item["lastSuccessAt"] = last
                    item["lastSuccessAgoSeconds"] = max(0, Int(now.timeIntervalSince1970 - last))
                }
                rows.append(item)
            }
            let payload: [String: Any] = [
                "ok": healthy,
                "checkedAt": Int(now.timeIntervalSince1970),
                "platforms": rows,
            ]
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            print(String(decoding: data, as: UTF8.self))
            return healthy ? 0 : 1
        } catch {
            print(String(decoding: errorJSON(String(describing: error)), as: UTF8.self))
            return 1
        }
    }

    private static func api(_ args: [String]) -> Int32 {
        let payload: [String: Any]
        switch args {
        case ["start"]: payload = LocalAPI.start()
        case ["stop"]: payload = LocalAPI.stop()
        case ["status"]: payload = LocalAPI.status()
        default:
            print(String(decoding: errorJSON("用法：energyctl api start|stop|status"), as: UTF8.self))
            return 1
        }
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]))
            ?? Data("{\"ok\":false,\"error\":\"序列化失败\"}".utf8)
        print(String(decoding: data, as: UTF8.self))
        return payload["ok"] as? Bool == true ? 0 : 1
    }

    private static func errorJSON(_ message: String) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["ok": false, "error": message], options: [.sortedKeys]))
            ?? Data("{\"ok\":false}".utf8)
    }
}
