import Foundation

/// Local, per-user configuration for the extra balance sources.
///
/// Secrets live only in `~/.config/codex-energy-bar/sources.json` (0600) and are
/// never written to the repository or uploaded anywhere. The file is optional:
/// DeepSeek can be discovered from keys the machine already stores, WorkBuddy
/// and 千问办公 use their own local channels, and Gemini、豆包、Qoder CN、Trae CN、
/// ZCode、Grok Bot 读自己的客户端登录状态。
struct BalanceConfig: Equatable {
    var deepSeekAPIKey: String?
    /// OpenAI 平台余额（`credit_grants`）读取用；个人账号 Key（sk-），
    /// 项目 Key（sk-proj-）无 billing 权限。可选：未配置时该账户按未配置处理。
    var openaiAPIKey: String?
    var doubaoCookie: String?
    var doubaoProductLine: String?
    var geminiEnabled: Bool
    var workBuddyEnabled: Bool
    var workBuddyIntlEnabled: Bool
    var duMateEnabled: Bool
    var qwenWorkEnabled: Bool
    var qoderEnabled: Bool
    var traeEnabled: Bool
    var zcodeEnabled: Bool
    var grokBotEnabled: Bool
    var antigravityEnabled: Bool
    /// Antigravity 桌面端的 OAuth 客户端密钥。它随第三方 App 公开分发，但密钥
    /// 扫描仍会拦截公开仓库推送，所以只从本机配置或环境变量读取，不进仓库。
    var antigravityClientSecret: String?

    static let empty = BalanceConfig(deepSeekAPIKey: nil, openaiAPIKey: nil, doubaoCookie: nil, doubaoProductLine: nil,
                                     geminiEnabled: true, workBuddyEnabled: true, workBuddyIntlEnabled: true,
                                     duMateEnabled: true, qwenWorkEnabled: true,
                                     qoderEnabled: true, traeEnabled: true,
                                     zcodeEnabled: true, grokBotEnabled: true,
                                     antigravityEnabled: true, antigravityClientSecret: nil)

    static var directoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/codex-energy-bar", isDirectory: true)
    }

    static var fileURL: URL {
        directoryURL.appendingPathComponent("sources.json")
    }

    static func load() -> BalanceConfig {
        var config = BalanceConfig.empty
        if let data = try? Data(contentsOf: fileURL),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let deepseek = object["deepseek"] as? [String: Any],
               let key = (deepseek["apiKey"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !key.isEmpty {
                config.deepSeekAPIKey = key
            }
            if let openai = object["openai"] as? [String: Any],
               let key = (openai["apiKey"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !key.isEmpty {
                config.openaiAPIKey = key
            }
            if let doubao = object["doubao"] as? [String: Any] {
                if let cookie = (doubao["cookie"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !cookie.isEmpty {
                    config.doubaoCookie = cookie
                }
                if let line = (doubao["productLine"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty {
                    config.doubaoProductLine = line
                }
            }
            if let workbuddy = object["workbuddy"] as? [String: Any],
               let enabled = workbuddy["enabled"] as? Bool {
                config.workBuddyEnabled = enabled
            }
            if let gemini = object["gemini"] as? [String: Any],
               let enabled = gemini["enabled"] as? Bool {
                config.geminiEnabled = enabled
            }
            if let intl = object["workbuddyintl"] as? [String: Any],
               let enabled = intl["enabled"] as? Bool {
                config.workBuddyIntlEnabled = enabled
            }
            if let dumate = object["dumate"] as? [String: Any],
               let enabled = dumate["enabled"] as? Bool {
                config.duMateEnabled = enabled
            }
            if let qwenwork = object["qwenwork"] as? [String: Any],
               let enabled = qwenwork["enabled"] as? Bool {
                config.qwenWorkEnabled = enabled
            }
            if let qoder = object["qoder"] as? [String: Any],
               let enabled = qoder["enabled"] as? Bool {
                config.qoderEnabled = enabled
            }
            if let trae = object["trae"] as? [String: Any],
               let enabled = trae["enabled"] as? Bool {
                config.traeEnabled = enabled
            }
            if let zcode = object["zcode"] as? [String: Any],
               let enabled = zcode["enabled"] as? Bool {
                config.zcodeEnabled = enabled
            }
            if let grokbot = object["grokbot"] as? [String: Any],
               let enabled = grokbot["enabled"] as? Bool {
                config.grokBotEnabled = enabled
            }
            if let antigravity = object["antigravity"] as? [String: Any] {
                if let enabled = antigravity["enabled"] as? Bool {
                    config.antigravityEnabled = enabled
                }
                if let secret = (antigravity["oauthClientSecret"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines), !secret.isEmpty {
                    config.antigravityClientSecret = secret
                }
            }
        }
        if config.antigravityClientSecret == nil {
            let secret = ProcessInfo.processInfo.environment["ANTIGRAVITY_OAUTH_CLIENT_SECRET"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            config.antigravityClientSecret = secret.flatMap { $0.isEmpty ? nil : $0 }
        }
        if config.deepSeekAPIKey == nil {
            config.deepSeekAPIKey = discoverDeepSeekKey()
        }
        if config.openaiAPIKey == nil {
            config.openaiAPIKey = discoverOpenAIKey()
        }
        return config
    }

    /// OpenAI API Key：优先 `sources.json` 的 `openai.apiKey`（由 load 处理），
    /// 其次环境变量 `OPENAI_API_KEY`。不从其它文件猜，避免把第三方代理 key
    /// 误当成 OpenAI 官方 Key。GUI 应用通常不继承 shell 环境变量，所以
    /// 主要配置入口仍是 `sources.json`。
    static func discoverOpenAIKey() -> String? {
        if let env = ProcessInfo.processInfo.environment["OPENAI_API_KEY"]?
            .trimmingCharacters(in: .whitespacesAndNewlines), !env.isEmpty {
            return env
        }
        return nil
    }

    /// DeepSeek key discovery, in priority order:
    /// 1. `sources.json` (handled by the caller),
    /// 2. `DEEPSEEK_API_KEY` environment variable,
    /// 3. a DeepSeek model entry that WorkBuddy already stores locally.
    static func discoverDeepSeekKey() -> String? {
        if let env = ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"],
           !env.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return env.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let modelsURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".workbuddy/models.json")
        guard let data = try? Data(contentsOf: modelsURL),
              let models = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        for model in models {
            let vendor = (model["vendor"] as? String)?.lowercased() ?? ""
            let url = (model["url"] as? String)?.lowercased() ?? ""
            guard vendor == "deepseek" || url.contains("api.deepseek.com") else { continue }
            if let key = (model["apiKey"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
                return key
            }
        }
        return nil
    }

    /// Creates an empty template with 0600 permissions when the user asks for
    /// the config file (menu item). Existing files are left untouched.
    @discardableResult
    static func prepareTemplateFile() -> URL? {
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if !fileManager.fileExists(atPath: fileURL.path) {
                let template = """
                {
                  "_comment": "算力环额外账户配置。只保存在本机，权限 0600。",
                  "deepseek": { "apiKey": "" },
                  "openai": { "apiKey": "" },
                  "doubao": { "cookie": "", "productLine": "" },
                  "gemini": { "enabled": true },
                  "workbuddy": { "enabled": true },
                  "workbuddyintl": { "enabled": true },
                  "dumate": { "enabled": true },
                  "qwenwork": { "enabled": true },
                  "qoder": { "enabled": true },
                  "trae": { "enabled": true },
                  "zcode": { "enabled": true },
                  "grokbot": { "enabled": true },
                  "antigravity": { "enabled": true, "oauthClientSecret": "" }
                }
                """
                try template.write(to: fileURL, atomically: true, encoding: .utf8)
                try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            }
            return fileURL
        } catch {
            return nil
        }
    }
}
