import Foundation

/// Decides which account cells belong on the compact Mini bar.
///
/// The Mini bar is a glance surface, not the account manager: an account whose
/// desktop client is not open only adds a "—" placeholder there. The balance
/// page keeps the full list, so a hidden account never becomes unreachable.
///
/// Client-bound accounts (Gemini, 豆包, WorkBuddy, WorkBuddy AI, 百度搭子,
/// 千问办公, Qoder CN, Trae CN, Grok Bot) are hidden only while their client is
/// not running. Once the client is open the account stays on the bar even if
/// the read fails or it looks unconfigured — opening the client is the user's
/// signal that the account should be visible. Accounts without a client
/// (DeepSeek) hide only when unconfigured; Codex is never hidden.
///
/// Gemini 的凭据在本机磁盘/钥匙串，技术上客户端不开也能读；跟随客户端只是
/// “没开就不占格”的显示偏好，不是技术依赖。不要改回“始终显示”。
enum AccountVisibility {
    /// Account id → bundle identifier of the client app whose local state is
    /// read. Kept pure here (no AppKit) so the policy is unit-testable.
    ///
    /// 归属判据：账户的读数来自某个本机 App 的登录态 / 本地进程时才算「客户端绑定」。
    /// Grok Bot 的 bundle id 是从本机 `Grok Bot.app/Contents/Info.plist` 读出来的
    /// （com.anysphere.sand，与它自己写的 `~/Library/Application Support/Grok Bot/sand-secrets.json`
    /// 同一套命名），不是猜的。
    ///
    /// ZCode 故意**不**登记，原因写在 `unmanagedProviderIDs` 上方：它的桌面 App
    /// （`dev.zcode.app`）在本机已不存在，而额度是直接用 `~/.zcode/v2/credentials.json`
    /// 走 HTTPS 读的，登记后会让一个还能读到数的账户永久消失。
    static let clientBundleIdentifiers: [String: String] = [
        "gemini": "com.google.GeminiMacOS",
        "doubao": "com.work.pc.doubao",
        "workbuddy": "com.tencent.workbuddy.mac",
        "workbuddyintl": "com.workbuddy.workbuddy-ai",
        "dumate": "com.baidu.qianfan.desktop",
        "qwenwork": "cn.qwenwork.desktop.mac",
        "qoder": "com.qodercn.app",
        "trae": "cn.trae.app",
        "grokbot": "com.anysphere.sand",
        "antigravity": "com.google.antigravity",
    ]

    /// 同一个账户可能有第二个入口 App。Gemini 应用的额度与 Antigravity 的额度
    /// 是两份独立的池子，所以不共用账户；这里只登记 Antigravity 自己的启动器。
    /// 本机 `~/Applications/Antigravity 中文版.app` 的 bundle id 是
    /// `local.zheng.antigravity.zhlauncher`，它启动的是 `/Applications/Antigravity.app`。
    static let additionalClientBundleIdentifiers: [String: [String]] = [
        "antigravity": ["local.zheng.antigravity.zhlauncher"],
    ]

    /// 没有登记桌面客户端的来源，走「未配置才隐藏」这一支。
    ///
    /// - `deepseek`：纯服务端余额（API Key），本机没有对应 App。
    /// - `zcode`：智谱 Z.ai 的编码方案。它的桌面 App 用 `dev.zcode.app` 这个
    ///   bundle id（本机 `~/Library/Preferences/dev.zcode.app.plist` 2026-11-05
    ///   仍在更新，`~/Library/HTTPStorages/dev.zcode.app` 也在），但 **2026-11-23
    ///   在 /Applications、~/Applications 与 Spotlight 里都找不到这个 App**；
    ///   而额度读取只用 `~/.zcode/v2/credentials.json` + `https://zcode.z.ai`，
    ///   桌面 App 根本不用开。把 `dev.zcode.app` 登记成开关，等于「只要不装回
    ///   那个 App，ZCode 就永远从 Mini 条消失」——那是把能读到的数据藏起来，
    ///   不是我们想要的效果。所以宁可留在这一支：未配置时隐藏，能读到时显示。
    ///   若将来确认用户常驻 ZCode 桌面 App，把它加进 `clientBundleIdentifiers`
    ///   即可，判据函数不用改。
    ///   - `openai`：OpenAI API 平台余额（credit_grants），纯服务端 Key 读取，
    ///     本机没有对应桌面 App；未配置 `openai.apiKey` 时隐藏，配置后常驻。
    static let unmanagedProviderIDs: [String] = ["deepseek", "zcode", "openai"]

    static let autoHideDefaultsKey = "energy-auto-hide-inactive-accounts"

    /// Accounts that are hidden from the compact bar right now.
    ///
    /// - Client-bound accounts hide only while their client app is closed;
    ///   a running client keeps its account visible even after a failed read
    ///   or an unconfigured state.
    /// - Unconfigured accounts without a client (DeepSeek) are noise on the
    ///   glance surface and hide.
    /// - Codex is never hidden.
    static func hiddenIDs(
        readings: [BalanceReading],
        runningClients: Set<String>,
        autoHide: Bool
    ) -> Set<String> {
        guard autoHide else { return [] }
        var hidden: Set<String> = []
        for reading in readings where reading.id != BalanceReading.codexID {
            if clientBundleIdentifiers[reading.id] != nil {
                if !runningClients.contains(reading.id) {
                    hidden.insert(reading.id)
                }
                continue
            }
            if case .unconfigured = reading.state {
                hidden.insert(reading.id)
            }
        }
        return hidden
    }

    static func visibleReadings(
        _ readings: [BalanceReading],
        runningClients: Set<String>,
        autoHide: Bool
    ) -> [BalanceReading] {
        let hidden = hiddenIDs(readings: readings, runningClients: runningClients, autoHide: autoHide)
        return readings.filter { !hidden.contains($0.id) }
    }

    /// 菜单项 tooltip，由策略本身生成，文案不会再和代码脱节。
    ///
    /// 1.5.19 的 tooltip 是手写的，只列了豆包 / WorkBuddy / 千问办公 / Qoder CN /
    /// Trae CN 五个应用，而策略当时已经覆盖 8 个来源、现在覆盖 9 个 —— 加一次来源
    /// 就得记着改一次文案，必然再次过期。这里改成从 `BalanceProvider.allCases`
    /// 推导，来源增减时菜单说明自动跟上。
    static var autoHideMenuToolTip: String {
        let clients = orderedTitles { clientBundleIdentifiers[$0.id] != nil }
        let unmanaged = orderedTitles { clientBundleIdentifiers[$0.id] == nil }
        let clientPart = clients.isEmpty
            ? "已登记桌面客户端的账户"
            : "已登记桌面客户端的账户（\(clients.joined(separator: "、"))）"
        let unmanagedPart = unmanaged.isEmpty
            ? ""
            : "；没有桌面客户端的账户（\(unmanaged.joined(separator: "、"))）只在未配置时隐藏"
        return clientPart + "在客户端未运行时不再为它们占位" + unmanagedPart
            + "；Codex 始终显示。总览页仍显示全部账户。"
    }

    /// 按 `BalanceProvider.allCases` 的声明顺序取标题，文案顺序才不会随字典遍历抖动。
    private static func orderedTitles(where matches: (BalanceProvider) -> Bool) -> [String] {
        BalanceProvider.allCases.filter(matches).map(\.title)
    }
}

/// Local, non-secret preference for the compact bar. Defaults to on: the whole
/// point of the Mini bar is showing the accounts that are actually in use.
enum AccountVisibilityPreference {
    static func load(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: AccountVisibility.autoHideDefaultsKey) as? Bool ?? true
    }

    static func save(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: AccountVisibility.autoHideDefaultsKey)
    }
}
