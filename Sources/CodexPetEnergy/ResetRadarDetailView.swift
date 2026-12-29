import SwiftUI

struct ResetRadarDetailView: View {
    let snapshot: ResetRadarSnapshot?
    let loading: Bool
    let account: BalanceReading?
    @Binding var showAG: Bool
    let queuedUntil: Date?
    let refresh: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: queuedUntil == nil && !showAG && snapshot?.countdownTarget(now: .now) == nil ? 60 : 1)) { context in
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    platform(false, now: context.date)
                    platform(true, now: context.date)
                    refreshButton(now: context.date)
                }
                .padding(.horizontal, EnergyVisualStyle.panelInset)
                ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if showAG {
                        antigravityCard(now: context.date)
                    } else if let snapshot {
                        forecastCard(snapshot, now: context.date)
                        primaryMessages(snapshot, now: context.date)
                        forecastReasons(snapshot, now: context.date)
                        Text("公开预测与个人每周额度独立，实际到账请看账户额度。")
                            .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                    } else {
                        Text(loading ? "正在读取重置雷达…" : "重置雷达暂不可用")
                            .font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, EnergyVisualStyle.panelInset).padding(.bottom, 18)
                }.id(showAG)
            }
        }
        .tint(EnergyVisualStyle.computeAccent)
    }

    private func refreshButton(now: Date) -> some View {
        let wait = queuedUntil.map { max(0, Int(ceil($0.timeIntervalSince(now)))) }
        let title = loading ? "刷新中" : (wait.map { "\($0)秒后刷新" } ?? "立即刷新")
        return Button(action: refresh) {
            HStack(spacing: 3) {
                Image(systemName: wait == nil ? "arrow.clockwise" : "clock")
                Text(title).monospacedDigit()
            }
            .font(EnergyTypography.Detail.label).lineLimit(1).minimumScaleFactor(0.78)
            .foregroundStyle(EnergyVisualStyle.computeAccent)
            .frame(width: 92, height: 31)
            .background(RoundedRectangle(cornerRadius: 8).fill(EnergyVisualStyle.computeAccent.opacity(0.13)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(loading || wait != nil)
        .accessibilityLabel(title)
        .help("刷新重置预测和个人额度。两次预测请求至少间隔 60 秒，等待期间自动排队一次。")
    }

    private func platform(_ ag: Bool, now: Date) -> some View {
        let high = ag ? snapshot?.ag.label(now, alertsOnly: true) != nil : snapshot?.alert(now: now) != nil
        let odds = ag ? snapshot?.ag.label(now) : snapshot?.probability(now: now).map { "\($0)%" }
        let chosen = showAG == ag
        return Button { showAG = ag } label: {
            HStack(spacing: 4) {
                if high { Image(systemName: "exclamationmark.triangle.fill") }
                Text(ag ? "反重力" : "Codex")
                Text(odds ?? "—").monospacedDigit()
            }
            .font(EnergyTypography.Detail.label).lineLimit(1).minimumScaleFactor(0.76)
            .frame(maxWidth: .infinity).frame(height: 31)
            .foregroundStyle(high ? Color.white : (chosen ? EnergyVisualStyle.computeAccent : .secondary))
            .background(RoundedRectangle(cornerRadius: 8).fill(high ? EnergyVisualStyle.railLowBalanceAccent : EnergyVisualStyle.elevatedFill))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(chosen ? EnergyVisualStyle.computeAccent : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func antigravityCard(now: Date) -> some View {
        let state = snapshot?.ag ?? .init()
        let current = state.current(now)
        return VStack(alignment: .leading, spacing: 10) {
            Text("反重力 · 全局重置概率").font(EnergyTypography.Detail.section)
            HStack(spacing: 12) {
                oddsCell(24, current?.percent24)
                oddsCell(48, current?.percent48)
            }
            if current == nil || (current?.percent24 == nil && current?.percent48 == nil) {
                Text(state.forecast != nil && current == nil ? "数据已过期或时间异常，等待更新" :
                    (state.checkedAt == nil ? "等待同步" : "暂无可用概率"))
                    .foregroundStyle(.secondary)
            }
            if let problem = state.problem {
                Text(problem + (current == nil ? "" : "，显示上次有效数据")).foregroundStyle(EnergyVisualStyle.warningAccent)
            }
            Text("暂无确切的全局重置时刻。两个窗口从来源更新时间起算。")
            if let last = state.forecast?.lastReset {
                Text("上次全局重置记录  " + ResetRadarSources.beijing(last)).foregroundStyle(.secondary)
            }
            HStack {
                Link("AIReset ↗", destination: ResetRadarSnapshot.AntigravityStatus.url)
                Spacer()
                Text("来源更新  " + ResetRadarSources.beijing(state.forecast?.updatedAt))
            }
            Text("本机检查  " + ResetRadarSources.beijing(state.checkedAt)).foregroundStyle(.secondary)
            Divider()
            Text("个人额度 · 北京时间").font(EnergyTypography.Detail.section)
            if let account, account.isFresh(at: now), !account.windows.isEmpty {
                ForEach(account.windows) { window in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("\(window.shortTag) 剩余 \(window.remainingPercent)%")
                            Spacer()
                            if let target = window.resetAt {
                                Text(ResetRadarSnapshot.remainingTime(until: target, now: now))
                                    .monospacedDigit().foregroundStyle(EnergyVisualStyle.computeAccent)
                            }
                        }.font(EnergyTypography.Detail.label)
                        Text(window.resetAt.map { "预计重置  " + ResetRadarSnapshot.deadlineText($0, now: now) } ?? "账户未提供重置时间")
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("个人额度待同步，暂不推算重置时间。").foregroundStyle(.secondary)
            }
            Divider()
            Link("历史参考 · 北京时间 06:00–08:00 ↗", destination: URL(string: "https://opentherank.com/antigravity-reset/")!)
            Text("OpenTheRank 截至 2026 年 12 月 24 日（UTC）的最近 10 条重置公告中，6 条发布在这一时段。实际到账时间以账户为准。")
                .foregroundStyle(.secondary)
        }
        .font(EnergyTypography.Detail.caption)
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).energyCardSurface()
    }

    private func oddsCell(_ hours: Int, _ value: Double?) -> some View {
        let high = (value ?? 0) > 80
        return VStack(spacing: 3) {
            Text("未来 \(hours) 小时")
            Text(ResetRadarSnapshot.AntigravityStatus.percent(value)).font(EnergyTypography.Detail.metric)
        }.frame(maxWidth: .infinity).padding(.vertical, 7)
            .foregroundStyle(high ? Color.white : .primary)
            .background(RoundedRectangle(cornerRadius: 8).fill(high ? EnergyVisualStyle.railLowBalanceAccent : EnergyVisualStyle.elevatedFill))
    }

    private func forecastCard(_ snapshot: ResetRadarSnapshot, now: Date) -> some View {
        let activeAlert = snapshot.alert(now: now) != nil
        return VStack(alignment: .leading, spacing: 8) {
            alertBanner(snapshot, now: now)
            if activeAlert {
                alertPriorityMeta(snapshot, now: now)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(snapshot.probabilityTitle(now: now)).font(EnergyTypography.Detail.section)
                Spacer()
                if activeAlert {
                    // 大数字已在红条展示，这里不再重复。
                } else if let probability = snapshot.probability(now: now) {
                    Text("\(probability)%").font(EnergyTypography.Detail.metric).foregroundStyle(.primary)
                } else {
                    Text(snapshot.primaryIsFresh(now: now) ? "暂无概率" : "待同步")
                        .font(EnergyTypography.Detail.section).foregroundStyle(.secondary)
                }
            }
            if snapshot.commitmentProbability(now: now) != nil {
                Text("codex-reset.com 发布的 Tibo 承诺窗口信号：\(snapshot.commitmentWindowDescription(now: now) ?? "来源未给出截止时间")。")
                    .font(EnergyTypography.Detail.body)
                Text("主数字采用该站公开的承诺信号；Codex Resets 的来源预告只说明时间，实际到账以账户额度为准。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            } else if snapshot.usesOfficialConfirmation(now: now) {
                Text("Codex Resets 已发布额度重置预告。")
                    .font(EnergyTypography.Detail.body)
                Text("来源预告与概率独立；实际到账以账户额度为准。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            } else if snapshot.isAveraged(now: now) {
                Text("两站有效的未来 24 小时概率各占 50%，取算术平均。")
                    .font(EnergyTypography.Detail.body)
                Text("综合参考值由本机计算，未经过校准，不代表任一站点的原始预测。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            } else if snapshot.usesReferenceProbability(now: now) {
                Text(snapshot.jointModel
                     ? "未来 24 小时内，发生全局重置或新增存储重置卡的概率。"
                     : "综合预测暂缺，显示 codex-reset.com 的全局重置历史预测。")
                    .font(EnergyTypography.Detail.body)
            } else if snapshot.primaryIsFresh(now: now), let watch = snapshot.activeWatch(now: now) {
                Text("来源窗口：\(watch.forecast_window)").font(EnergyTypography.Detail.body)
                Text("预警截至 \(ResetRadarSources.beijing(ResetRadarSources.date(watch.expires_at))) 北京时间")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                if snapshot.probability(now: now) == nil {
                    Text("主站有预警消息，尚未提供有效概率。")
                        .font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
                }
            } else if snapshot.primaryIsFresh(now: now) {
                Text("Codex Resets 已同步，当前没有有效的重置预警。")
                    .font(EnergyTypography.Detail.body)
                Text(snapshot.officialConfirmation(now: now) == nil
                         ? "暂无下一次概率或预告时间；最新重置消息可在下方查看。"
                         : "已发布的预告时间见下方；概率未提供时不显示倒计时。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            } else {
                Text("Codex Resets 预警状态暂未同步；稍后可刷新。")
                    .font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
            }
            if let schedule = snapshot.scheduleText(now: now) {
                Text(schedule + " · 北京时间").font(EnergyTypography.Detail.label)
            }
            if !activeAlert, let countdown = snapshot.countdownText(now: now) {
                VStack(alignment: .leading, spacing: 3) {
                    if let target = snapshot.countdownTarget(now: now), target > now {
                        Text(snapshot.countdownLabel(now: now)).font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
                    }
                    Text(snapshot.countdownValue(now: now) ?? countdown)
                        .font(EnergyTypography.Detail.countdown)
                        .monospacedDigit().foregroundStyle(.primary)
                }
                Text("按来源给出的时刻倒数，实际到账以账户额度为准。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }
            sourceReadings(snapshot, now: now, showsTimeMeta: !activeAlert)
            Divider().overlay(EnergyVisualStyle.hairline)
            railForecastRows(snapshot, now: now)
            Text("本机检查：\(ResetRadarSources.beijing(snapshot.checkedAt)) · 北京时间")
                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            if !snapshot.errors.isEmpty {
                Text(snapshot.errors.joined(separator: "；")).font(EnergyTypography.Detail.caption).foregroundStyle(EnergyVisualStyle.warningAccent)
            }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).energyCardSurface()
    }

    /// 有效主预测原始值严格大于 80% 时的醒目提醒：高对比红底 + 大号百分比 + 窗口与倒计时。
    @ViewBuilder
    private func alertBanner(_ snapshot: ResetRadarSnapshot, now: Date) -> some View {
        if let percent = snapshot.alertPercentText(now: now) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(EnergyTypography.Reminder.radarTitle)
                    .accessibilityHidden(true)
                Text(percent)
                    .font(EnergyTypography.Detail.metric)
                    .monospacedDigit()
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(snapshot.probabilityTitle(now: now))超过 80%")
                        .font(EnergyTypography.Detail.chip)
                    Text(alertSubtitle(snapshot, now: now))
                        .font(EnergyTypography.Detail.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(EnergyVisualStyle.railLowBalanceAccent))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("重置概率提醒，\(snapshot.probabilityTitle(now: now)) " + percent)
            .accessibilityValue(alertSubtitle(snapshot, now: now))
        }
    }

    private func alertSubtitle(_ snapshot: ResetRadarSnapshot, now: Date) -> String {
        var parts: [String] = []
        if let window = snapshot.commitmentWindowDescription(now: now) {
            parts.append(window)
        } else if let schedule = snapshot.scheduleText(now: now) {
            parts.append(schedule)
        } else {
            parts.append(snapshot.compactForecastDetail(now: now))
        }
        if let target = snapshot.countdownTarget(now: now), target > now,
           let remaining = snapshot.countdownValue(now: now) {
            parts.append("剩余 " + remaining)
        }
        parts.append("来源预测，不代表已确定到账")
        return parts.joined(separator: " · ")
    }

    /// 高概率提醒下方优先展示：来源历史常见时段与两站来源更新时间。
    @ViewBuilder
    private func alertPriorityMeta(_ snapshot: ResetRadarSnapshot, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let timeWindow = snapshot.referenceTimeWindowText(now: now) {
                Text("历史高峰 \(timeWindow)")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("来源更新：Codex Resets \(ResetRadarSources.beijing(ResetRadarSources.date(snapshot.primary?.meta.generated_at)))"
                 + " · codex-reset.com \(ResetRadarSources.beijing(ResetRadarSources.date(snapshot.reference?.modelUpdatedAt)))（北京时间）")
                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func sourceReadings(_ snapshot: ResetRadarSnapshot, now: Date, showsTimeMeta: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                SourceLink("Codex Resets", destination: ResetRadarSources.primaryURL)
                Spacer()
                Text(snapshot.usesOfficialConfirmation(now: now)
                     ? "来源已预告" : sourceValue(snapshot.announcementProbability(now: now)))
            }.font(EnergyTypography.Detail.caption)
            if showsTimeMeta {
                Text("来源更新：\(ResetRadarSources.beijing(ResetRadarSources.date(snapshot.primary?.meta.generated_at))) · 北京时间")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }
            HStack {
                SourceLink(snapshot.jointModel && snapshot.commitmentProbability(now: now) == nil ? "codex-reset.com · 24h 综合" : "codex-reset.com", destination: ResetReferenceForecast.pageURL)
                Spacer()
                Text(sourceValue(snapshot.referenceHeadlineProbability(now: now)))
            }.font(EnergyTypography.Detail.caption)
            if showsTimeMeta {
                Text("来源更新：\(ResetRadarSources.beijing(ResetRadarSources.date(snapshot.reference?.modelUpdatedAt))) · 北京时间")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                if let timeWindow = snapshot.referenceTimeWindowText(now: now) {
                    Text("历史高峰 \(timeWindow)")
                        .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if snapshot.jointModel, snapshot.referenceIsFresh(now: now) {
                let odds48 = snapshot.referenceProbability48h(now: now)
                let confidence = snapshot.confidenceText(now: now)
                let parts: [String?] = [snapshot.commitmentProbability(now: now) == nil ? "综合历史基准" : "综合 24h " + sourceValue(snapshot.referenceProbability(now: now)), odds48.map { "48h " + sourceValue($0) }, confidence]
                Text(parts.compactMap { $0 }.joined(separator: " · "))
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                if !snapshot.usesReferenceProbability(now: now) || snapshot.commitmentProbability(now: now) != nil || snapshot.usesOfficialConfirmation(now: now) {
                    Text("综合预测包含全局重置或新增存储重置卡，单独列出，不与预警取平均。")
                        .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                }
            } else if snapshot.commitmentProbability(now: now) != nil {
                let pace24 = snapshot.referenceProbability(now: now)
                let pace48 = snapshot.referenceProbability48h(now: now)
                if pace24 != nil || pace48 != nil {
                    Text("节奏模型参考：24h \(sourceValue(pace24))" + (pace48.map { " · 48h " + sourceValue($0) } ?? "") + "；仅作趋势参考，不参与承诺预测。")
                        .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                }
            }
            if snapshot.commitmentProbability(now: now) != nil {
                Text("主数字来自 codex-reset.com 的公开承诺信号；预告时间来自 Codex Resets，两者相互独立。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            } else if snapshot.usesOfficialConfirmation(now: now) {
                Text("预告时间来自 Codex Resets；codex-reset.com 的 24 小时数值独立列示，仅供参考。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            } else if snapshot.reference != nil, !snapshot.referenceIsFresh(now: now) {
                Text("参考站读数已过期、数值无效或尚未反映最新重置，未参与计算。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }
            if snapshot.commitmentProbability(now: now) == nil,
               snapshot.announcementProbability(now: now) != nil, snapshot.referenceProbability(now: now) != nil,
               !snapshot.jointModel, !snapshot.announcementIs24h(now: now) {
                Text("两站预测窗口不同，分别列示；主数字采用 Codex Resets，不跨窗口平均。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// 与侧栏两行同源：重置预测（公共额度）与福利预测（可存储重置卡）分开列示，
    /// 个人周期、来源预告与模型预测不混成一个数字。
    private func railForecastRows(_ snapshot: ResetRadarSnapshot, now: Date) -> some View {
        let publicReset = snapshot.publicResetRailForecast(now: now)
        let bankedReward = snapshot.bankedRewardRailForecast(now: now)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(publicReset.kind.rawValue).font(EnergyTypography.Detail.label)
                Spacer(minLength: 8)
                Text(publicReset.value).font(EnergyTypography.Detail.label).monospacedDigit()
            }
            Text(publicReset.detail)
                .font(EnergyTypography.Detail.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline) {
                Text(bankedReward.kind.rawValue).font(EnergyTypography.Detail.label)
                Spacer(minLength: 8)
                Text(bankedReward.value).font(EnergyTypography.Detail.label).monospacedDigit()
            }
            Text(bankedReward.detail)
                .font(EnergyTypography.Detail.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("个人周额度与 5 小时窗口以账户实读为准；公共重置与重置卡福利都只表示公开信号。")
                .font(EnergyTypography.Detail.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private func sourceValue(_ value: Double?) -> String {
        guard let value else { return "暂无有效概率" }
        return value == value.rounded() ? "\(Int(value))%" : String(format: "%.1f%%", value)
    }

    private func primaryMessages(_ snapshot: ResetRadarSnapshot, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("重置消息").font(EnergyTypography.Detail.section)
                Spacer()
                SourceLink("Codex Resets ↗", destination: ResetRadarSources.primaryURL).font(EnergyTypography.Detail.caption)
            }
            if !snapshot.primaryIsFresh(now: now) {
                Text("主站状态暂未同步，以下记录不代表当前预告。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(EnergyVisualStyle.warningAccent)
            }
            if let scheduled = snapshot.officialConfirmation(now: now) {
                RadarMessageRow(title: scheduled.reset_type == "banked" ? "重置卡预告" : "额度重置预告",
                    date: scheduled.announced_at, text: scheduled.text, translation: nil,
                    url: scheduled.source.url, explanation: snapshot.scheduleText(now: now))
            }
            if let banked = snapshot.bankedConfirmation(now: now) {
                let target = ResetRadarSources.date(banked.scheduled_for)
                RadarMessageRow(title: "重置卡福利预告", date: banked.announced_at, text: banked.text,
                    translation: nil, url: banked.source.url,
                    explanation: "福利预告：" + ResetRadarSources.beijing(target)
                        + (target.map { $0 <= now } == true ? "，已到点待确认" : "，待确认"))
            }
            if let events = snapshot.archive?.events, !events.isEmpty {
                ForEach(events.prefix(8)) { event in
                    RadarMessageRow(title: event.reset_type == "banked" ? "重置卡发放记录" : "额度重置记录",
                        date: event.announced_at, text: event.text, translation: event.display_text,
                        url: event.tweet_url, explanation: nil)
                }
            } else if let latest = snapshot.primary?.data.latest_reset {
                RadarMessageRow(title: latest.reset_type == "banked" ? "重置卡发放记录" : "额度重置记录",
                    date: latest.announced_at, text: latest.text, translation: nil,
                    url: latest.source.url, explanation: nil)
            } else {
                Text("消息暂不可用，稍后可点击右上角刷新。")
                    .font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
            }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).energyCardSurface()
    }

    private func forecastReasons(_ snapshot: ResetRadarSnapshot, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("预警依据").font(EnergyTypography.Detail.section)
            if let signal = snapshot.commitmentSignal(now: now) {
                Text("codex-reset.com Tibo 承诺预测 \(sourceValue(signal.percent))")
                    .font(EnergyTypography.Detail.label)
                Text("来源对已发布承诺窗口的公开承诺信号：\(snapshot.commitmentWindowDescription(now: now) ?? "来源未给出截止时间")。该数值由来源发布，本应用只读取并展示，未做校准。")
                    .font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
            }
            if let watch = snapshot.activeWatch(now: now) {
                RadarMessageRow(title: "Codex Resets 预警依据", date: watch.observed_at,
                    text: watch.text, translation: nil, url: watch.source.url, explanation: nil)
            }
            if snapshot.referenceIsFresh(now: now) {
                SourceLink("codex-reset.com \(snapshot.modelName) ↗", destination: ResetReferenceForecast.pageURL)
                    .font(EnergyTypography.Detail.label)
                let pace24 = snapshot.referenceProbability(now: now)
                let pace48 = snapshot.referenceProbability48h(now: now)
                Text("\(snapshot.modelName) · 24h \(sourceValue(pace24))" + (pace48.map { " · 48h " + sourceValue($0) } ?? "")
                     + (snapshot.commitmentProbability(now: now) != nil
                        ? "；仅作趋势参考，主数字采用该站的承诺预测。"
                        : "。"))
                    .font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
                if let confidence = snapshot.confidenceText(now: now) {
                    Text(confidence + "，仅供参考。")
                        .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                }
            } else if snapshot.commitmentProbability(now: now) != nil {
                SourceLink("codex-reset.com 承诺信号 ↗", destination: ResetReferenceForecast.pageURL)
                    .font(EnergyTypography.Detail.label)
            }
            if snapshot.activeWatch(now: now) == nil, !snapshot.referenceIsFresh(now: now),
               snapshot.commitmentProbability(now: now) == nil {
                Text("两站当前都没有有效预测依据；缺失或过期读数不按 0% 处理。")
                    .font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
            }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).energyCardSurface()
    }
}
