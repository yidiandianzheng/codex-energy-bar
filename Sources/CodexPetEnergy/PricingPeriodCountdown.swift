import SwiftUI

/// DeepSeek 峰谷倒计时的共享口径：横条与竖条用同一份数据和文案，
/// 布局各自按可用宽度降级，避免两处出现含义不一致的「优惠」行。
/// 视觉沿用 Mini 条既有的单色体系与价格灯语义，不引入独立装饰。
enum PricingPeriodCountdown {
    static func quote(in snapshot: PricingSnapshot) -> PricingQuote? {
        snapshot.deepSeekQuote
    }

    static func light(in snapshot: PricingSnapshot) -> PricingLight {
        quote(in: snapshot)?.light ?? .unknown
    }

    static func periodTitle(in snapshot: PricingSnapshot) -> String {
        guard let kind = quote(in: snapshot)?.kind else { return "价格待更新" }
        switch kind {
        case .offPeak: return "谷时"
        case .peak: return "峰时"
        case .flat: return "常态价"
        }
    }

    /// 谷时是便宜时段，沿用价格灯的绿色语义；峰时与缺数据回归中性色。
    static func periodColor(in snapshot: PricingSnapshot) -> Color {
        quote(in: snapshot)?.kind == .offPeak ? EnergyVisualStyle.pricingGreen : .secondary
    }

    /// 固定 8 位 `HH:MM:SS`；没有下一次变价时用等宽占位，避免布局跳动。
    static func text(in snapshot: PricingSnapshot, now: Date) -> String {
        guard let target = quote(in: snapshot)?.nextTransition?.date else { return "--:--:--" }
        return PricingFormatting.preciseCountdownText(until: target, now: now)
    }

    static func help(in snapshot: PricingSnapshot, now: Date) -> String {
        var parts: [String] = []
        if let quote = quote(in: snapshot) {
            parts.append("DeepSeek Flash 当前\(quote.tierLabel)（\(PricingFormatting.mixedPriceText(quote.mixedPrice))）。")
            if let transition = quote.nextTransition {
                let moment = PricingFormatting.relativeMoment(transition.date, now: now, timeZone: snapshot.timeZone)
                parts.append("距\(moment)\(transition.label)还有 \(text(in: snapshot, now: now))。")
            }
        } else {
            parts.append("DeepSeek 时段暂无数据。")
        }
        if snapshot.recommendations.isEmpty {
            parts.append("当前没有达标的强模型优惠。")
        } else {
            parts.append("强模型优惠：" + snapshot.recommendations.map(\.detail).joined(separator: " "))
        }
        if snapshot.isStale { parts.append("价格超过 30 天未核对。") }
        parts.append("单击查看全部折扣、免费时段和下次变价。")
        return parts.joined(separator: "")
    }

    static func accessibilityValue(in snapshot: PricingSnapshot, now: Date) -> String {
        var parts: [String] = []
        if let quote = quote(in: snapshot) {
            let discount = quote.discountLabel.map { " \($0)" } ?? ""
            parts.append("DeepSeek \(periodTitle(in: snapshot))\(discount)，距下次变价 \(text(in: snapshot, now: now))")
        } else {
            parts.append("DeepSeek 时段暂无数据")
        }
        parts.append("绿灯 \(snapshot.greenCount) 个，黄灯 \(snapshot.yellowCount) 个，红灯 \(snapshot.redCount) 个")
        return parts.joined(separator: "；")
    }
}
