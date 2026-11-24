import Foundation

// MCP stdio server：让 Codex / Qoder 这类宿主直接把算力环当工具用。
//
// 传输：JSON-RPC 2.0，stdin 一行一条请求、stdout 一行一条响应。
// stdout 只写协议消息，任何日志一律走 stderr，否则宿主解析会当场坏掉。
// 只读：所有工具都只是把 Unix socket 上的只读命令换个封装，
// 不暴露凭据、Cookie、项目路径与会话正文，也不提供写操作。
// 不开网络端口：宿主按需 `CodexPetEnergy --cli mcp` 起进程，退出即结束。

enum MCPServer {
    static let protocolVersion = "2024-11-05"
    static let serverName = "compute-ring"
    static var serverVersion: String {
        let info = AppVersionInfo.current
        return info.isPackaged ? info.shortVersion : "development"
    }

    private struct Tool {
        let name: String
        let description: String
        let command: String
        let argumentKey: String?
        let argumentDescription: String?
        let enumValues: [String]?
        /// 正文里哪一段是给人读的主要结果（导出工具会把 content 当纯文本返回）。
        let rawContentField: String?
    }

    private static let tools: [Tool] = [
        Tool(name: "get_status", description: "算力环当前状态：窗口、账户额度摘要、雷达、用量洞察与建议（只读，已脱敏）。",
             command: "status", argumentKey: nil, argumentDescription: nil, enumValues: nil, rawContentField: nil),
        Tool(name: "get_advice", description: "AI 用量调度建议：推荐用哪个账户、各账户紧张程度、是否该等窗口重置或换账户。",
             command: "advise", argumentKey: nil, argumentDescription: nil, enumValues: nil, rawContentField: nil),
        Tool(name: "get_quota", description: "每个账户的额度语义：百分比窗口 / 现金余额 / 积分 / 不可用，四类分开，互不换算。",
             command: "quota", argumentKey: nil, argumentDescription: nil, enumValues: nil, rawContentField: nil),
        Tool(name: "get_forecast", description: "每个额度窗口的耗尽预测与使用节奏（按窗口真实长度计算）。",
             command: "forecast", argumentKey: nil, argumentDescription: nil, enumValues: nil, rawContentField: nil),
        Tool(name: "get_video_compute", description: "视频算力：LibTV 积分余额与到期倒计时、按官方试算价折算的 Seedance / Wan 可生成分钟数，以及小云雀官方只读积分、每秒价目与预计更新日期（只读，不含任何账户信息）。",
             command: "video", argumentKey: nil, argumentDescription: nil, enumValues: nil, rawContentField: nil),
        Tool(name: "get_usage_days", description: "最近 N 天的每日用量聚合（token、轮次、成本下界）。",
             command: "days", argumentKey: "days", argumentDescription: "回看天数，1..730，默认 30",
             enumValues: nil, rawContentField: nil),
        Tool(name: "export_usage", description: "返回本机用量归档正文（json 或 csv 文本）。只读，不写任何文件。",
             command: "usage", argumentKey: "format", argumentDescription: "导出格式",
             enumValues: ["json", "csv"], rawContentField: "content"),
    ]

    // MARK: - 入口

    /// 工具表快照，供回归测试核对「只读集合」没有变大。
    static var toolNames: [String] { tools.map(\.name) }
    static var toolDescriptions: [[String: Any]] { tools.map(toolDescription) }
    static var toolCommands: [String] { tools.map(\.command) }

    static func run() -> Int32 {
        log("stdio server ready (read-only)")
        while let line = readLine() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            respond(to: trimmed)
        }
        log("stdin closed")
        return 0
    }

    private static func respond(to line: String) {
        guard let data = line.data(using: .utf8) else {
            send(error: rpcError(id: nil, code: -32700, message: "请求不是合法 UTF-8"))
            return
        }
        let object: Any?
        do { object = try JSONSerialization.jsonObject(with: data) }
        catch {
            send(error: rpcError(id: nil, code: -32700, message: "解析失败：JSON-RPC 请求不是合法 JSON"))
            return
        }
        // 批处理：宿主偶尔一次写多条，逐条回。
        if let batch = object as? [[String: Any]] {
            for item in batch { handle(item) }
            return
        }
        guard let request = object as? [String: Any] else {
            send(error: rpcError(id: nil, code: -32600, message: "请求必须是 JSON 对象"))
            return
        }
        handle(request)
    }

    private static func handle(_ request: [String: Any]) {
        guard let method = request["method"] as? String else {
            send(error: rpcError(id: request["id"], code: -32600, message: "缺少 method"))
            return
        }
        let id = request["id"]
        // 通知没有 id，也不该有响应。
        if id == nil {
            if method != "notifications/initialized" && method != "notifications/cancelled" {
                log("ignoring notification \(method)")
            }
            return
        }
        switch method {
        case "initialize":
            send(result: [
                "protocolVersion": protocolVersion,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": serverName, "title": "算力环", "version": serverVersion],
                "instructions": "算力环是只读的本地 AI 额度观测工具。所有工具都不修改状态、不写文件、不联网；"
                    + "应用没在运行时会返回明确的错误，请先打开应用。",
            ], id: id)
        case "ping":
            send(result: [:], id: id)
        case "tools/list":
            send(result: ["tools": tools.map(toolDescription)], id: id)
        case "tools/call":
            call(request, id: id)
        default:
            send(error: rpcError(id: id, code: -32601, message: "未知方法：\(method)"), id: id)
        }
    }

    private static func call(_ request: [String: Any], id: Any?) {
        guard let params = request["params"] as? [String: Any],
              let name = params["name"] as? String else {
            send(error: rpcError(id: id, code: -32602, message: "tools/call 需要 params.name"), id: id)
            return
        }
        guard let tool = tools.first(where: { $0.name == name }) else {
            send(error: rpcError(id: id, code: -32602, message: "未知工具：\(name)"), id: id)
            return
        }
        let arguments = params["arguments"] as? [String: Any] ?? [:]
        var cli = EnergyCLIRequest(command: tool.command)
        if let key = tool.argumentKey {
            switch key {
            case "days":
                let text: String
                if let number = arguments[key] as? Int { text = String(number) }
                else if let raw = arguments[key] as? String { text = raw }
                else { text = "30" }
                guard let count = Int(text), (1...730).contains(count) else {
                    send(error: rpcError(id: id, code: -32602, message: "days 必须是 1..730 的整数"), id: id)
                    return
                }
                cli.value = String(count)
            default:
                let format = (arguments[key] as? String) ?? "json"
                guard tool.enumValues?.contains(format) == true else {
                    send(error: rpcError(id: id, code: -32602,
                                          message: "format 只能是 \(tool.enumValues?.joined(separator: " / ") ?? "")"),
                          id: id)
                    return
                }
                cli.value = format
            }
        }
        guard let response = try? LocalControlServer.call(cli) else {
            // 工具级错误走 content/isError，而不是协议层错误，宿主才会在对话里念出来。
            send(result: ["content": [["type": "text", "text": "算力环未运行，请先打开应用"]],
                          "isError": true], id: id)
            return
        }
        guard let object = try? JSONSerialization.jsonObject(with: response),
              let dictionary = object as? [String: Any] else {
            send(result: ["content": [["type": "text", "text": "算力环返回了无法解析的内容"]],
                          "isError": true], id: id)
            return
        }
        let cleaned = ReadOnlyPayloads.sanitized(dictionary) as? [String: Any] ?? dictionary
        // 导出工具的正文是「整段数据」：从原始响应里取，只脱敏、不截断，否则 JSON / CSV 会被截坏。
        if let raw = tool.rawContentField, dictionary["ok"] as? Bool == true,
           let value = dictionary[raw] as? String {
            var text = ReadOnlyPayloads.redactedText(value)
            if raw == "content", let format = dictionary["format"] as? String {
                // CSV 的 UTF-8 BOM 会被 JSON 解析器吞掉，按格式补回，和 CLI / HTTP 逐字节一致。
                text = ReadOnlyPayloads.archiveText(text, format: format)
            }
            var payload: [String: Any] = ["content": [["type": "text", "text": text]], "isError": false]
            if raw == "content", let format = dictionary["format"] as? String, format == "json",
               let parsed = try? JSONSerialization.jsonObject(with: Data(text.utf8)) {
                payload["structuredContent"] = parsed
            }
            send(result: payload, id: id)
            return
        }
        var payload: [String: Any] = [
            "content": [["type": "text", "text": jsonString(cleaned)]],
            "isError": cleaned["ok"] as? Bool == false,
        ]
        payload["structuredContent"] = cleaned
        send(result: payload, id: id)
    }

    // MARK: - 描述与序列化

    private static func toolDescription(_ tool: Tool) -> [String: Any] {
        var properties: [String: Any] = [:]
        if let key = tool.argumentKey {
            var schema: [String: Any] = ["type": key == "days" ? "integer" : "string",
                                         "description": tool.argumentDescription ?? ""]
            if let values = tool.enumValues {
                schema["enum"] = values
                schema["default"] = "json"
            } else {
                schema["minimum"] = 1
                schema["maximum"] = 730
                schema["default"] = 30
            }
            properties[key] = schema
        }
        return ["name": tool.name, "description": tool.description,
                "inputSchema": ["type": "object", "properties": properties, "additionalProperties": false]]
    }

    private static func rpcError(id: Any?, code: Int, message: String) -> [String: Any] {
        var payload: [String: Any] = ["code": code, "message": String(message.prefix(200))]
        // 协议层错误码语义要稳定，附带一句可操作的提示。
        if code == -32601 { payload["data"] = ["hint": "支持的方法：initialize / ping / tools/list / tools/call"] }
        return payload
    }

    private static func jsonString(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return "{\"ok\":false,\"error\":\"序列化失败\"}"
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func send(result: [String: Any], id: Any?) {
        write(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result])
    }

    private static func send(error: [String: Any], id: Any? = nil) {
        write(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": error])
    }

    /// stdout 只写协议帧；每个响应单独一行，写完立刻落盘。
    private static func write(_ payload: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else {
            log("响应序列化失败")
            return
        }
        var line = data
        line.append(10)
        try? FileHandle.standardOutput.write(contentsOf: line)
    }

    private static func log(_ message: String) {
        FileHandle.standardError.write(Data("mcp: \(message)\n".utf8))
    }
}
