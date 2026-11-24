import Darwin
import Foundation

// 本地只读 HTTP API。
//
// 形态：`energyctl api start` 用同一个可执行文件再拉一个 `--api-serve` 进程，
// 它只监听 127.0.0.1，把请求转成同一条 Unix socket 上的只读命令，再把 JSON 回出去。
// 这样 CLI / HTTP / MCP 三条通道读到的字段完全同源，App 本体也不额外常驻端口。
//
// 边界（写在这一处，调用方不再重复判断）：
//   • 只绑 127.0.0.1，绝不 listen 0.0.0.0；
//   • 只接受 GET / HEAD，其它方法一律 405 + Allow；
//   • 只读：不写文件、不改面板、不触发刷新；
//   • 不装 launchd / 登录项，进程随 `api stop` 或信号退出并清理 pid 文件；
//   • 响应统一过 ReadOnlyPayloads.sanitized，不带 token / Cookie / 路径 / 会话正文。

enum LocalAPI {
    /// 避开 ClaudeBar 已占用的 19848。
    static let defaultPort = 19849
    static let loopbackAddress = "127.0.0.1"
    static let schemaVersion = ReadOnlyPayloads.schemaVersion

    private static var environment: [String: String] { ProcessInfo.processInfo.environment }

    /// 端口可用环境变量覆盖，回归测试靠它并行起多个实例。
    static var port: Int {
        guard let text = environment["CODEX_PET_ENERGY_API_PORT"], let value = Int(text),
              (1...65_535).contains(value) else { return defaultPort }
        return value
    }

    static var controlDirectory: String {
        if let override = environment["CODEX_PET_ENERGY_CONTROL_DIR"], !override.isEmpty { return override }
        return FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Caches/CodexPetEnergy/control"
    }

    static var directory: String {
        if let override = environment["CODEX_PET_ENERGY_API_DIR"], !override.isEmpty { return override }
        return FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Caches/CodexPetEnergy/api"
    }

    static var pidURL: URL { URL(fileURLWithPath: directory + "/api.pid") }
    static var stateURL: URL { URL(fileURLWithPath: directory + "/api.json") }
    static var logURL: URL { URL(fileURLWithPath: directory + "/api.log") }
    static var baseURL: String { "http://\(loopbackAddress):\(port)" }

    static func prepareDirectory() throws {
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var info = stat()
        guard lstat(directory, &info) == 0, info.st_uid == getuid(),
              (info.st_mode & S_IFMT) == S_IFDIR else {
            throw CLIError.message("API 目录所有者或类型不正确")
        }
        chmod(directory, 0o700)
    }

    struct State: Codable {
        let pid: Int
        let port: Int
        let address: String
        let startedAt: TimeInterval
        let socketPath: String
    }

    static func readState() -> State? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? JSONDecoder().decode(State.self, from: data)
    }

    static func isRunning(pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    static func livePID() -> Int32? {
        guard let text = try? String(contentsOf: pidURL, encoding: .utf8),
              let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return isRunning(pid: pid) ? pid : nil
    }

    static func clearState() {
        try? FileManager.default.removeItem(at: pidURL)
        try? FileManager.default.removeItem(at: stateURL)
    }

    // MARK: - energyctl api start|stop|status

    static func start() -> [String: Any] {
        if let pid = livePID(), probeHealth() != nil {
            return result("start", ["alreadyRunning": true, "pid": Int(pid)])
        }
        // pid 文件在但探不通：上一次没停干净，先清掉再重开。
        clearState()
        do {
            try prepareDirectory()
        } catch {
            return failure("start", String(describing: error))
        }
        guard let executable = currentExecutable() else {
            return failure("start", "找不到当前可执行文件路径")
        }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--api-serve"]
        var env = ProcessInfo.processInfo.environment
        env["CODEX_PET_ENERGY_API_PORT"] = String(port)
        env["CODEX_PET_ENERGY_CONTROL_DIR"] = controlDirectory
        env["CODEX_PET_ENERGY_API_DIR"] = directory
        process.environment = env
        let log = logFileHandle()
        process.standardOutput = log
        process.standardError = log
        do {
            try process.run()
        } catch {
            return failure("start", "无法启动 API 进程：\(String(describing: error))")
        }
        defer { try? log?.close() }
        var listening = false
        for _ in 0..<40 {
            if !isRunning(pid: Int32(process.processIdentifier)) { break }
            if probeHealth() != nil { listening = true; break }
            usleep(50_000)
        }
        guard listening else {
            let tail = logTail()
            kill(Int32(process.processIdentifier), SIGTERM)
            clearState()
            return failure("start", "API 未能监听 \(Self.loopbackAddress):\(port)"
                + "（端口被占用？）\(tail.isEmpty ? "" : "；日志：\(tail)")")
        }
        return result("start", ["alreadyRunning": false, "pid": Int(Int32(process.processIdentifier))])
    }

    static func stop() -> [String: Any] {
        guard let pid = livePID() else {
            clearState()
            return result("stop", ["running": false])
        }
        kill(pid, SIGTERM)
        for _ in 0..<20 {
            if !isRunning(pid: pid) { break }
            usleep(50_000)
        }
        let alive = isRunning(pid: pid)
        if alive { kill(pid, SIGKILL) }
        clearState()
        return alive
            ? failure("stop", "API 进程 \(pid) 未能退出，已发 SIGKILL")
            : result("stop", ["running": false, "pid": Int(pid)])
    }

    static func status() -> [String: Any] {
        let pid = livePID()
        let state = readState()
        // 只探一次：桥没在监听时探不到应用，此时 appRunning 如实给 null（未知），不冒充「应用没运行」。
        let probe = probeHealth()
        let listening = probe != nil
        let appRunning: Any = probe.flatMap { jsonDictionary($0)?["appRunning"] as? Bool } ?? NSNull()
        let body: [String: Any] = [
            "running": pid != nil,
            "pid": pid.map { Int($0) as Any } ?? NSNull(),
            "port": state?.port ?? port,
            "address": loopbackAddress,
            "baseUrl": baseURL,
            "endpoints": Routes.paths,
            "apiListening": listening,
            "appRunning": appRunning,
            "statePath": stateURL.path,
            "logPath": logURL.path,
            "readOnly": true,
            "methodPolicy": "GET/HEAD only; other methods return 405 with Allow",
        ]
        return result("status", body)
    }

    private static func result(_ action: String, _ extra: [String: Any]) -> [String: Any] {
        var payload: [String: Any] = ["ok": true, "schemaVersion": schemaVersion, "action": action,
                                      "port": port, "address": loopbackAddress, "baseUrl": baseURL]
        for (key, value) in extra { payload[key] = value }
        return payload
    }

    private static func failure(_ action: String, _ message: String) -> [String: Any] {
        ["ok": false, "schemaVersion": schemaVersion, "action": action, "error": message,
         "port": port, "address": loopbackAddress]
    }

    private static func currentExecutable() -> URL? {
        if let url = Bundle.main.executableURL, FileManager.default.isExecutableFile(atPath: url.path) { return url }
        let path = CommandLine.arguments.first ?? ""
        guard !path.isEmpty, FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    private static func logFileHandle() -> FileHandle? {
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
            chmod(logURL.path, 0o600)
        }
        return try? FileHandle(forWritingTo: logURL)
    }

    private static func logTail() -> String {
        guard let data = try? Data(contentsOf: logURL) else { return "" }
        return String(decoding: data.suffix(300), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 用 /health 判断 API 是否真的在监听，而不是只信 pid 文件。
    static func probeHealth() -> Data? {
        let semaphore = DispatchSemaphore(value: 0)
        var received: Data?
        let task = URLSession(configuration: .ephemeral).dataTask(
            with: URLRequest(url: URL(string: "\(baseURL)/health")!, timeoutInterval: 0.6)) { data, response, _ in
            if let http = response as? HTTPURLResponse, (200...599).contains(http.statusCode), let data {
                received = data
            }
            semaphore.signal()
        }
        task.resume()
        guard semaphore.wait(timeout: .now() + 0.8) == .success else {
            task.cancel()
            return nil
        }
        return received
    }

    static func jsonDictionary(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// 路径 → 只读 socket 命令的映射。列在一处，方便文档与测试对齐。
enum Routes {
    static let paths = ["/health", "/status", "/advice", "/quota", "/forecast", "/video",
                        "/usage/days?days=30", "/export/usage.json", "/export/usage.csv"]

    struct Request {
        let command: String
        let value: String?
        /// 导出端点把归档正文原样回出去，而不是套一层 JSON。
        let rawBody: Bool
        let contentType: String
        /// rawBody 时建议的文件名后缀。
        let fileExtension: String
    }

    enum Decision {
        case ok(Request)
        case badRequest(String)
        case notFound
    }

    static func route(path: String, query: [String: String]) -> Decision {
        switch path {
        case "/status": return .ok(Request(command: "status", value: nil, rawBody: false,
                                           contentType: "application/json; charset=utf-8", fileExtension: "json"))
        case "/advice": return .ok(Request(command: "advise", value: nil, rawBody: false,
                                           contentType: "application/json; charset=utf-8", fileExtension: "json"))
        case "/quota": return .ok(Request(command: "quota", value: nil, rawBody: false,
                                          contentType: "application/json; charset=utf-8", fileExtension: "json"))
        case "/forecast": return .ok(Request(command: "forecast", value: nil, rawBody: false,
                                              contentType: "application/json; charset=utf-8", fileExtension: "json"))
        case "/video": return .ok(Request(command: "video", value: nil, rawBody: false,
                                          contentType: "application/json; charset=utf-8", fileExtension: "json"))
        case "/usage/days":
            let text = query["days"] ?? "30"
            guard let days = Int(text), (1...730).contains(days) else {
                return .badRequest("days 必须是 1..730 的整数")
            }
            return .ok(Request(command: "days", value: String(days), rawBody: false,
                               contentType: "application/json; charset=utf-8", fileExtension: "json"))
        case "/export/usage.json":
            return .ok(Request(command: "usage", value: "json", rawBody: true,
                               contentType: "application/json; charset=utf-8", fileExtension: "json"))
        case "/export/usage.csv":
            return .ok(Request(command: "usage", value: "csv", rawBody: true,
                               contentType: "text/csv; charset=utf-8", fileExtension: "csv"))
        default: return .notFound
        }
    }
}

/// 单线程 accept 循环：本机、只读、连接短命，不值得为并发引入更多状态。
final class LocalAPIServer {
    private let port: Int
    private let startedAt = Date()
    private var listenFD: Int32 = -1
    private let queue = DispatchQueue(label: "com.compute-ring.local-api")
    private var running = false

    init(port: Int) { self.port = port }

    func start() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw CLIError.message("无法创建 API socket") }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout.size(ofValue: reuse)))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(UInt16(port).bigEndian)
        // 硬编码回环地址：不读配置、不接参数，杜绝误绑 0.0.0.0。
        guard inet_pton(AF_INET, LocalAPI.loopbackAddress, &address.sin_addr) == 1 else {
            close(fd)
            throw CLIError.message("回环地址不合法")
        }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            close(fd)
            throw CLIError.message("无法绑定 \(LocalAPI.loopbackAddress):\(port)（端口被占用？）")
        }
        guard listen(fd, 16) == 0 else {
            close(fd)
            throw CLIError.message("无法监听 \(LocalAPI.loopbackAddress):\(port)")
        }
        listenFD = fd
        running = true
        queue.async { [weak self] in self?.acceptLoop() }
    }

    func stop() {
        running = false
        if listenFD >= 0 {
            shutdown(listenFD, SHUT_RDWR)
            close(listenFD)
            listenFD = -1
        }
    }

    private func acceptLoop() {
        while running {
            let client = accept(listenFD, nil, nil)
            guard client >= 0 else {
                if errno == EINTR { continue }
                break
            }
            Self.configure(client)
            handle(client)
            close(client)
        }
    }

    private static func configure(_ fd: Int32) {
        var noSignal: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout.size(ofValue: noSignal)))
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout)))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout)))
    }

    // MARK: - 请求处理

    private func handle(_ fd: Int32) {
        guard let raw = readRequest(fd), let head = Self.parse(raw) else {
            Self.write(fd, status: 400, body: Self.json(["ok": false, "schemaVersion": LocalAPI.schemaVersion,
                                                          "error": "请求行格式不正确"]),
                       headOnly: false, contentType: "application/json; charset=utf-8")
            return
        }
        guard head.method == "GET" || head.method == "HEAD" else {
            // 只读接口：POST/PUT/DELETE/PATCH 一律 405，并明确告诉调用方允许什么。
            Self.write(fd, status: 405,
                       body: Self.json(["ok": false, "schemaVersion": LocalAPI.schemaVersion,
                                        "error": "只读 API 仅支持 GET / HEAD",
                                        "method": head.method]),
                       headOnly: false, contentType: "application/json; charset=utf-8",
                       extraHeaders: ["Allow: GET, HEAD"])
            return
        }
        let headOnly = head.method == "HEAD"
        if head.path == "/health" {
            health(fd, headOnly: headOnly)
            return
        }
        switch Routes.route(path: head.path, query: head.query) {
        case .notFound:
            Self.write(fd, status: 404,
                       body: Self.json(["ok": false, "schemaVersion": LocalAPI.schemaVersion,
                                        "error": "未知路径", "endpoints": Routes.paths]),
                       headOnly: headOnly, contentType: "application/json; charset=utf-8")
        case .badRequest(let message):
            Self.write(fd, status: 400,
                       body: Self.json(["ok": false, "schemaVersion": LocalAPI.schemaVersion, "error": message]),
                       headOnly: headOnly, contentType: "application/json; charset=utf-8")
        case .ok(let route):
            forward(fd, route: route, headOnly: headOnly)
        }
    }

    private func health(_ fd: Int32, headOnly: Bool) {
        let version = AppVersionInfo.current
        let app = Self.call(EnergyCLIRequest(command: "status"))
        let appRunning = app != nil
        var body: [String: Any] = [
            "ok": appRunning,
            "schemaVersion": LocalAPI.schemaVersion,
            "version": version.isPackaged ? version.shortVersion : "development",
            "build": version.isPackaged ? version.buildNumber : "development",
            // 与 /status、energyctl status 同一口径：buildDate 输出 yyyy-MM-dd 文本，未知为 null。
            "buildDate": version.buildDateText.map { $0 as Any } ?? NSNull(),
            "appRunning": appRunning,
            "apiListening": true,
            "address": LocalAPI.loopbackAddress,
            "port": port,
            "uptimeSeconds": max(0, Date().timeIntervalSince(startedAt).rounded()),
            "readOnly": true,
        ]
        if !appRunning { body["error"] = "算力环未运行，请先打开应用" }
        Self.write(fd, status: appRunning ? 200 : 503, body: Self.json(body), headOnly: headOnly,
                   contentType: "application/json; charset=utf-8")
    }

    private func forward(_ fd: Int32, route: Routes.Request, headOnly: Bool) {
        var request = EnergyCLIRequest(command: route.command)
        request.value = route.value
        guard let response = Self.call(request) else {
            Self.write(fd, status: 503,
                       body: Self.json(["ok": false, "schemaVersion": LocalAPI.schemaVersion,
                                        "error": "算力环未运行，请先打开应用", "command": route.command]),
                       headOnly: headOnly, contentType: "application/json; charset=utf-8")
            return
        }
        guard let object = try? JSONSerialization.jsonObject(with: response),
              let dictionary = object as? [String: Any] else {
            Self.write(fd, status: 502,
                       body: Self.json(["ok": false, "schemaVersion": LocalAPI.schemaVersion,
                                        "error": "本地 CLI 返回了无法解析的内容"]),
                       headOnly: headOnly, contentType: "application/json; charset=utf-8")
            return
        }
        let cleaned = ReadOnlyPayloads.sanitized(dictionary) as? [String: Any] ?? dictionary
        if cleaned["ok"] as? Bool == false {
            // 命令本身报错（例如 days 参数没被 App 接受）：状态码如实给 500。
            Self.write(fd, status: 500, body: Self.json(cleaned), headOnly: headOnly,
                       contentType: "application/json; charset=utf-8")
            return
        }
        if route.rawBody, let content = dictionary["content"] as? String {
            // 导出正文只脱敏、不截断（截一段会让 JSON 不再合法、CSV 丢掉后续行）；
            // CSV 的 UTF-8 BOM 由 archiveBody 按格式补回，JSON 解析器不会保留它。
            let body = ReadOnlyPayloads.archiveBody(text: ReadOnlyPayloads.redactedText(content),
                                                    format: route.fileExtension)
            Self.write(fd, status: 200, body: body, headOnly: headOnly,
                       contentType: route.contentType,
                       extraHeaders: ["Content-Disposition: inline; filename=\"usage.\(route.fileExtension)\""])
            return
        }
        Self.write(fd, status: 200, body: Self.json(cleaned), headOnly: headOnly,
                   contentType: route.contentType)
    }

    /// App 侧的只读 socket 调用。连不上就是 503，不做任何本地兜底猜测。
    private static func call(_ request: EnergyCLIRequest) -> Data? {
        try? LocalControlServer.call(request)
    }

    private func readRequest(_ fd: Int32) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        // 只读请求头，最多 32 KB；本 API 不接受请求体。
        while data.count < 32_768 {
            let count = read(fd, &buffer, buffer.count)
            if count <= 0 { break }
            data.append(contentsOf: buffer.prefix(count))
            if data.range(of: Self.headerEnd) != nil { break }
        }
        return data.isEmpty ? nil : data
    }

    private static let headerEnd = Data([13, 10, 13, 10])

    struct Head {
        let method: String
        let path: String
        let query: [String: String]
    }

    static func parse(_ data: Data) -> Head? {
        guard let text = String(data: data, encoding: .utf8),
              let line = text.components(separatedBy: "\r\n").first else { return nil }
        let parts = line.split(whereSeparator: { $0 == " " }).map(String.init)
        guard parts.count >= 2 else { return nil }
        let target = parts[1]
        let pieces = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let rawPath = String(pieces.first ?? "")
        var query: [String: String] = [:]
        if pieces.count == 2 {
            for pair in pieces[1].split(separator: "&") where pair.contains("=") {
                let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
                guard kv.count == 2, let key = kv[0].removingPercentEncoding,
                      let value = kv[1].removingPercentEncoding else { continue }
                query[key] = value
            }
        }
        let decoded = rawPath.removingPercentEncoding ?? rawPath
        guard decoded.hasPrefix("/") else { return nil }
        let path = decoded.count > 1 && decoded.hasSuffix("/") ? String(decoded.dropLast()) : decoded
        return Head(method: parts[0].uppercased(), path: path, query: query)
    }

    static func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
            ?? Data("{\"ok\":false,\"error\":\"序列化失败\"}".utf8)
    }

    static func write(_ fd: Int32, status: Int, body: Data, headOnly: Bool, contentType: String,
                      extraHeaders: [String] = []) {
        var headers = "HTTP/1.1 \(status) \(statusText(status))\r\n"
            + "Content-Type: \(contentType)\r\n"
            + "Content-Length: \(headOnly ? 0 : body.count)\r\n"
            + "Cache-Control: no-store\r\n"
            + "X-Content-Type-Options: nosniff\r\n"
            + "Connection: close\r\n"
        for header in extraHeaders { headers += "\(header)\r\n" }
        headers += "\r\n"
        var payload = Data(headers.utf8)
        if !headOnly { payload.append(body) }
        payload.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var offset = 0
            while offset < bytes.count {
                let written = Darwin.write(fd, base.advanced(by: offset), bytes.count - offset)
                guard written > 0 else { break }
                offset += written
            }
        }
    }

    private static func statusText(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 400: return "Bad Request"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 500: return "Internal Server Error"
        case 502: return "Bad Gateway"
        case 503: return "Service Unavailable"
        default: return "Unknown"
        }
    }
}

/// `energyctl api start` 拉起的子进程主循环：监听 → 写 pid → 等信号 → 清场。
enum LocalAPIRunner {
    static func serve() -> Int32 {
        do {
            try LocalAPI.prepareDirectory()
        } catch {
            FileHandle.standardError.write(Data("api: \(error)\n".utf8))
            return 1
        }
        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        let server = LocalAPIServer(port: LocalAPI.port)
        let finish = DispatchSemaphore(value: 0)
        var finished = false
        // 只生效一次：信号与看门狗可能同时触发。
        let stop: () -> Void = {
            guard !finished else { return }
            finished = true
            server.stop()
            LocalAPI.clearState()
            finish.signal()
        }
        // 信号处理必须跑在别的队列上：主线程此时正阻塞在 finish.wait()，
        // 挂到 main queue 的话 SIGTERM 永远进不来。
        let handler = DispatchQueue(label: "com.compute-ring.local-api.signals")
        let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: handler)
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: handler)
        term.setEventHandler(handler: stop)
        interrupt.setEventHandler(handler: stop)
        term.resume()
        interrupt.resume()
        do {
            try server.start()
        } catch {
            FileHandle.standardError.write(Data("api: \(error)\n".utf8))
            return 1
        }
        let pid = ProcessInfo.processInfo.processIdentifier
        let state = LocalAPI.State(pid: Int(pid), port: LocalAPI.port, address: LocalAPI.loopbackAddress,
                                   startedAt: Date().timeIntervalSince1970,
                                   socketPath: LocalControlServer.path)
        try? String(pid).write(to: LocalAPI.pidURL, atomically: true, encoding: .utf8)
        chmod(LocalAPI.pidURL.path, 0o600)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: LocalAPI.stateURL)
            chmod(LocalAPI.stateURL.path, 0o600)
        }
        FileHandle.standardError.write(Data("api: listening on http://\(LocalAPI.loopbackAddress):\(LocalAPI.port)\n".utf8))
        // 自愈：状态文件被外部清掉（例如调用方的临时目录被回收）时主动退出。
        // 否则留下一个没有 pid 文件、谁也没法 stop 的孤儿监听进程。
        let watchdog = DispatchSource.makeTimerSource(queue: handler)
        watchdog.schedule(deadline: .now() + 5, repeating: 5)
        watchdog.setEventHandler {
            let text = try? String(contentsOf: LocalAPI.pidURL, encoding: .utf8)
            let recorded = text.map { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            if recorded != pid {
                FileHandle.standardError.write(Data("api: 状态文件已不在，主动退出\n".utf8))
                stop()
            }
        }
        watchdog.resume()
        finish.wait()
        FileHandle.standardError.write(Data("api: stopped\n".utf8))
        return 0
    }
}
