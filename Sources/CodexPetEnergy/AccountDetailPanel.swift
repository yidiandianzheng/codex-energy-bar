import SwiftUI

/// 账户页：顶部在各账户之间切换，下方只看选中账户的额度细节。
///
/// 十个账户通过单行菜单切换，保留完整账户名称。
///
/// - Codex：复用现有额度卡（周窗口/5 小时窗口 + 重置券）。
/// - Gemini：当前 5 小时窗口与每周限额两个窗口。
/// - 豆包：当前时段与近 7 天两个窗口。
/// - DeepSeek：余额（无额度周期）。
/// - WorkBuddy：积分（未运行/读取失败时给出恢复提示）。
/// - 千问办公：积分余额；有套餐总额时显示剩余百分比，否则只显示余额。
/// - Qoder CN / Trae CN：积分余额与套餐明细，登录态只在本机内存中解密使用。
struct AccountDetailPanel: View {
    let readings: [BalanceReading]
    let advice: UsageAdvice
    let todayUsage: TodayUsageSnapshot
    let quotaLimits: [QuotaLimitReading]
    let resetCredits: RateLimitResetCreditsSummary?
    let selectedAccountID: String
    let select: (String) -> Void
    let quotaLastUpdated: Date?
    let quotaRefreshError: String?
    let balanceLastUpdated: Date?
    let balanceRefreshError: String?
    let quotaIsRefreshing: Bool
    let balanceIsRefreshing: Bool

    private var selected: BalanceReading? {
        readings.first { $0.id == selectedAccountID } ?? readings.first
    }

    var body: some View {
        VStack(spacing: 10) {
            switcher
            if let selected {
                detail(selected)
            } else if selectedAccountID == BalanceReading.codexID {
                ScrollView { codexDetail }
            } else {
                PanelEmptyState(
                    title: "正在读取账户",
                    systemImage: "person.crop.circle",
                    description: "账户额度会在读取完成后显示。"
                )
            }
        }
        .padding(.horizontal, EnergyVisualStyle.panelInset)
        .padding(.bottom, EnergyVisualStyle.panelInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - 账户切换

    private var switcher: some View {
        Menu {
            ForEach(readings) { reading in
                Button { select(reading.id) } label: {
                    if reading.id == selectedAccountID {
                        Label(reading.title, systemImage: "checkmark")
                    } else {
                        Text(reading.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: selected?.systemImage ?? "person.crop.circle")
                Text(selected?.title ?? "选择账户")
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
            }
            .font(EnergyTypography.Detail.label)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(EnergyVisualStyle.subtleFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel("选择账户，当前\(selected?.title ?? "未选择")")
    }

    // MARK: - 详情

    @ViewBuilder
    private func detail(_ reading: BalanceReading) -> some View {
        ScrollView {
            if reading.id == BalanceReading.codexID {
                VStack(alignment: .leading, spacing: 8) {
                    if let message = reading.stateMessage {
                        Text((reading.hasReading ? "旧数据 · " : "") + message)
                            .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                    }
                    codexDetail
                }
            } else {
                genericDetail(reading)
            }
        }
    }

    private var codexDetail: some View {
        VStack(spacing: 10) {
            if quotaLimits.isEmpty {
                PanelEmptyState(
                    title: quotaRefreshError == nil ? "正在读取账户额度" : "暂无可用额度",
                    systemImage: "gauge",
                    description: quotaRefreshError ?? "等待 Codex 返回账户额度。"
                )
                .frame(height: 220)
            } else {
                ForEach(quotaLimits) { limit in
                    QuotaLimitRow(
                        reading: limit,
                        subtitle: "\(EnergyLogic.windowDurationText(limit.windowDurationMins))周期",
                        systemImage: "gauge.with.dots.needle.50percent",
                        identityColor: EnergyVisualStyle.computeAccent
                    )
                }
                QuotaResetCreditsCard(summary: resetCredits)
            }
            APIBenefitCard()
        }
    }

    private func genericDetail(_ reading: BalanceReading) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: reading.systemImage)
                    .font(EnergyTypography.Detail.label)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(reading.title).font(EnergyTypography.Detail.section)
                Spacer(minLength: 4)
                stateChip(reading)
            }

            switch reading.state {
            case .loading:
                Text("正在读取…").font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
            case let .unconfigured(message):
                Text(message)
                    .font(EnergyTypography.Detail.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case let .failed(message):
                Text(message)
                    .font(EnergyTypography.Detail.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(recoveryHint(reading))
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .ok, .stale:
                if case .stale(let message) = reading.state {
                    Text("旧数据 · " + message).font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                }
                headlineValue(reading)
                if let percent = reading.referencePercent {
                    progressBar(percent: percent)
                }
                let secondaryWindows = reading.windows.filter { window in
                    !(window.isPrimary && window.remainingPercent == reading.percent)
                }
                if !secondaryWindows.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(secondaryWindows) { window in
                            windowRow(window)
                        }
                    }
                }
                HStack(spacing: 4) {
                    Text(isWindowUsageAccount(reading) ? "本窗口已用" : "今日已用·本机").font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text(usageText(reading))
                        .font(EnergyTypography.Detail.label.monospacedDigit())
                }
                if let detail = reading.detail, !detail.isEmpty {
                    Text(detail)
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if reading.id == BalanceProvider.grokbot.id {
                    grokRecovery(reading)
                }
            }

            Text(sourceNote(reading))
                .font(EnergyTypography.Detail.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func headlineValue(_ reading: BalanceReading) -> some View {
        // 积分余额是用户核对的主数字；百分比只作为下方进度条的辅助，
        // 避免 100% 把实际余额盖掉。
        if let percent = reading.percent, !reading.isCreditBalance {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(percent)").font(EnergyTypography.Detail.heroMetric)
                    .foregroundStyle(reading.hasLowBalance ? EnergyVisualStyle.railLowBalanceAccent : Color.primary)
                Text("%").font(EnergyTypography.Detail.unit).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if let caption = reading.caption {
                    Text(caption).font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                if let prefix = reading.unitPrefix {
                    Text(prefix).font(EnergyTypography.Detail.unit).foregroundStyle(.secondary)
                }
                Text(reading.displayValueText ?? "—").font(EnergyTypography.Detail.heroMetric)
                    .foregroundStyle(reading.hasLowBalance ? EnergyVisualStyle.railLowBalanceAccent : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let suffix = reading.unitSuffix {
                    Text(suffix).font(EnergyTypography.Detail.unit).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let caption = reading.caption {
                    Text(caption).font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func windowRow(_ window: BalanceWindowReading) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(window.title).font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if let reset = window.resetAt {
                    Text("\(Self.relativeReset(reset))重置")
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                }
                Text("\(window.remainingPercent)%")
                    .font(EnergyTypography.Detail.label.monospacedDigit())
            }
            progressBar(percent: window.remainingPercent)
        }
    }

    private func progressBar(percent: Int) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(EnergyVisualStyle.hairline)
                Capsule()
                    .fill(EnergyToneStyle.color(for: percent))
                    .frame(width: max(2, proxy.size.width * CGFloat(percent) / 100))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func stateChip(_ reading: BalanceReading) -> some View {
        switch reading.state {
        case .loading:
            chip("读取中")
        case .unconfigured:
            chip("未配置")
        case .failed:
            chip("读取失败")
        case .stale:
            chip("旧数据")
        case .ok:
            if advice.recommendedID == reading.id {
                Text("推荐")
                    .font(EnergyTypography.Detail.chip)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(EnergyVisualStyle.selectedFill, in: Capsule())
            } else {
                chip(advice.level(for: reading.id).title)
            }
        }
    }

    private func chip(_ title: String) -> some View {
        Text(title)
            .font(EnergyTypography.Detail.chip)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background {
                Capsule().strokeBorder(EnergyVisualStyle.statusChipStroke, lineWidth: 1)
            }
    }

    private func isWindowUsageAccount(_ reading: BalanceReading) -> Bool {
        reading.id == "doubao" || reading.id == "gemini" || reading.id == "grokbot"
            || reading.id == "antigravity"
    }

    private func grokRecovery(_ reading: BalanceReading) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("恢复预测与观测").font(EnergyTypography.Detail.section)
            if let reset = reading.billingCycleEnd {
                Text("预计恢复 · \(Self.resetDateText(reset))（上海时间）")
                    .font(EnergyTypography.Detail.body)
                Text(reset > Date.now
                     ? "依据账户返回的恢复时间；到期后自动复查，以最新额度为准。"
                     : "重置时间已到，待刷新确认；时间到达不代表额度已恢复。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            } else {
                Text("账户尚未返回下一次恢复时间。")
                    .font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
            }
            Text(reading.resetStatusText ?? "尚未观测到周期重置；需要同一账户的前后读数。")
                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            Text("每 5 分钟自动刷新，也可手动刷新。额外赠送或临时重置暂无可靠概率数据。")
                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            if let date = reading.updatedAt {
                Text("最近成功同步 · \(Self.resetDateText(date))")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private static func resetDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }

    private func usageText(_ reading: BalanceReading) -> String {
        if isWindowUsageAccount(reading), let percent = reading.percent { return "\(100 - percent)%" }
        guard let value = todayUsage.valueText(for: reading.id) else {
            return (reading.id == "workbuddy" || reading.id == "workbuddyintl"
                || reading.id == "dumate" || reading.id == "qwenwork"
                || reading.id == "qoder" || reading.id == "trae") ? "今日观测未知" : "采样不足"
        }
        if reading.id == "workbuddy" || reading.id == "workbuddyintl" || reading.id == "dumate" { return value + " 积分" }
        if reading.id == "qwenwork" || reading.id == "qoder" || reading.id == "trae" { return value + " 积分" }
        let prefix = todayUsage.currencyPrefixes[reading.id] ?? reading.unitPrefix ?? ""
        return prefix.isEmpty || value.hasPrefix(prefix) ? value : prefix + value
    }

    private func recoveryHint(_ reading: BalanceReading) -> String {
        switch reading.id {
        case "workbuddy": "打开 WorkBuddy 客户端后会自动恢复读取。"
        case "workbuddyintl": "打开 WorkBuddy AI 客户端后会自动恢复读取。"
        case "dumate": "打开百度搭子客户端并保持登录后重试。"
        case "qwenwork": "打开千问办公客户端并保持登录后重试。"
        case "qoder": "打开 Qoder CN 客户端并保持登录后重试。"
        case "trae": "打开 Trae CN 客户端并保持登录后重试。"
        case "doubao": "打开豆包客户端并保持登录后重试。"
        case "gemini": "打开 Gemini 应用并保持登录后重试；首次读取可能需要在系统弹窗中允许钥匙串访问。"
        case "grokbot": "打开 Grok Bot 并保持登录后重试；首次读取需允许“Grok Bot Safe Storage”钥匙串访问。"
        case "antigravity": "打开 Antigravity 并保持登录后重试；首次读取需在系统弹窗中允许读取「gemini」钥匙串条目。"
        case "deepseek": "在 sources.json 配置 API Key 后重试。"
        case "openai": "在 ~/.config/codex-energy-bar/sources.json 的 openai.apiKey 填入个人账号 Key（sk-）后重试；项目 Key（sk-proj-）不支持读取余额。"
        default: "检查本机客户端状态后重试。"
        }
    }

    private func sourceNote(_ reading: BalanceReading) -> String {
        switch reading.id {
        case "doubao": "使用当前登录态读取豆包官方额度接口，Cookie 不额外落盘。"
        case "deepseek": "按余额计费，没有额度窗口与重置时间。"
        case "openai": "读取 OpenAI API 平台余额（含赠额）：用个人账号 API Key 调网页控制台同款余额接口；接口未文档化，可能随时失效，届时可继续在 Codex 页手动登记「API 订阅权益」。Key 只保存在本机，只随请求发往 api.openai.com。"
        case "workbuddy": "需要 WorkBuddy 客户端保持运行；不读取或保存其 token。"
        case "workbuddyintl": "需要 WorkBuddy AI 客户端保持运行；通过其本机 IPC 只读查询积分，不读取或保存 token。"
        case "dumate": "读取百度搭子客户端本机登录态后查询官方积分接口；Cookie 只在内存中解密使用，不落盘、不外传。"
        case "qwenwork": "通过千问办公客户端本机 MCP 通道只读积分用量；不读取或保存登录 token。"
        case "qoder": "读取 Qoder CN 本机登录态后查询官方积分用量；token 只在内存中解密使用，不落盘、不外传。"
        case "trae": "读取 Trae CN 本机登录态后查询官方积分用量；token 只在内存中解密使用，不落盘、不外传。"
        case "gemini": "读取 Gemini 应用本机登录态后查询官方用量窗口；refresh token 只在内存中解密使用，不落盘、不外传。"
        case "grokbot": "读取 Grok Bot 当前活动账户并查询其官方额度接口；与同账户 Cursor 共用的额度以服务端为准。登录 token 只在内存中使用。"
        case "antigravity": "读取 Antigravity 本机登录态后查询它的官方额度接口（5 小时 + 每周两个窗口）；access token 只在内存中刷新使用，不写回钥匙串、不外传。"
        default: reading.id == BalanceReading.codexID
            ? "来自本机 Codex 账户额度，与本地 Token 独立计量。"
            : "只读本机账户数据。"
        }
    }

    // MARK: - 页脚

    private func footer(_ reading: BalanceReading) -> some View {
        Text(footerText(reading))
            .font(EnergyTypography.Detail.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func footerText(_ reading: BalanceReading) -> String {
        if reading.id == BalanceReading.codexID {
            if quotaIsRefreshing { return "正在刷新账户额度…" }
            if let quotaRefreshError { return quotaRefreshError }
            if let quotaLastUpdated {
                return "更新于 \(Self.clockText(quotaLastUpdated)) · 账户额度与本地 Token 独立计量"
            }
            return "账户额度与本地 Token 独立计量"
        }
        if balanceIsRefreshing { return "正在刷新账户余额…" }
        if case .ok = reading.state {} else if let balanceRefreshError { return balanceRefreshError }
        if let date = reading.updatedAt ?? balanceLastUpdated {
            return "更新于 \(Self.clockText(date)) · 只读本机账户数据"
        }
        return "只读本机账户数据"
    }

    private static func relativeReset(_ date: Date, now: Date = .now) -> String {
        let interval = date.timeIntervalSince(now)
        guard interval > 0 else { return "即将" }
        if interval < 3_600 { return "\(max(1, Int(interval / 60))) 分钟后" }
        if interval < 86_400 { return "\(Int(interval / 3_600)) 小时后" }
        return "\(Int(interval / 86_400)) 天后"
    }

    private static func clockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
