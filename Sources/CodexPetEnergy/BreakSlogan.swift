import Foundation

/// 休息时的一句话。风格刻意分开，随机抽取，不重复上一句。
enum BreakSloganStyle: String, CaseIterable {
    case sharp
    case gentle
    case zen
    case blunt

    var title: String {
        switch self {
        case .sharp: "毒舌"
        case .gentle: "温柔"
        case .zen: "随缘"
        case .blunt: "直白"
        }
    }
}

struct BreakSlogan: Equatable {
    let text: String
    let style: BreakSloganStyle
}

/// 标语库。文案只谈工作节奏与身体，不评价人；毒舌也只吐槽「卷」这件事本身。
enum BreakSloganBook {
    static let lines: [BreakSloganStyle: [String]] = [
        .sharp: [
            "就一个月赚这么点，这么拼干嘛。",
            "你不休息，老板也不会因此多看你一眼。",
            "屏幕不会跑，命会。",
            "这个 bug 明天还在，你的颈椎不一定。",
            "再拼下去，体检报告比代码先红。",
            "甲方睡觉的时候，你在改第十八版。",
            "卷赢了同事，卷输了腰椎。",
            "这会儿不休息，等会儿咖啡也不管用。",
            "你的效率曲线已经在打哈欠了。",
            "你以为在赶进度，其实在赶自己的极限。",
            "熬夜改出来的东西，明天你自己都看不懂。",
        ],
        .gentle: [
            "已经做得很好了，先歇一会儿。",
            "慢慢来，时间站在你这边。",
            "起身接杯水，回来再看也不迟。",
            "眼睛也需要被温柔对待，看看远处。",
            "你已经比昨天更熟练了。",
            "不用每件事都做到满分。",
            "深呼吸三次，肩膀放松一点。",
            "这一轮辛苦了，值得休息。",
            "世界不会因为这五分钟而塌下来。",
            "把视线从屏幕上挪开一会儿，看看窗外。",
            "允许自己慢一点，进度不会怪你。",
        ],
        .zen: [
            "一切都会过去，包括这个 deadline。",
            "该来的会来，该走的会走，先喝口水。",
            "不着急，反正也快不了多少。",
            "事情是做不完的，休息是可以的。",
            "顺其自然，先让眼睛休息。",
            "五分钟不思考，天不会塌。",
            "今天的进度，交给明天的你。",
            "放空一会儿，灵感自己会回来。",
            "卷与不卷，太阳照常升起。",
            "随缘吧，先歇着。",
            "想不通就先不想，答案不差这五分钟。",
        ],
        .blunt: [
            "休息 5 分钟，效率回来 50%。",
            "连续专注超过 45 分钟，判断力开始下滑。",
            "站起来走两步，比再刷一遍代码有用。",
            "眼睛每 20 分钟该看 6 米外 20 秒。",
            "现在休息，是为了下一轮不返工。",
            "喝水、伸展、远眺，选一件做。",
            "久坐一小时，腰椎压力翻倍。",
            "别用意志力对抗生理规律。",
            "休息不是奖励，是维持输出的成本。",
            "下一轮还有 45 分钟，先把自己调好。",
            "离开椅子两分钟，回来思路更清楚。",
        ],
    ]

    static func all(_ style: BreakSloganStyle) -> [String] { lines[style] ?? [] }

    static var totalCount: Int { lines.values.reduce(0) { $0 + $1.count } }

    /// 按当下时间给风格加权：白天更容易被毒舌扎一下，深夜偏向温柔与随缘。
    /// 权重只是倾向，不是规则——抽到什么算什么。
    static func weights(at date: Date, calendar: Calendar = .current) -> [BreakSloganStyle: Double] {
        let hour = calendar.component(.hour, from: date)
        let isLateNight = hour >= 22 || hour < 6
        return isLateNight
            ? [.sharp: 0.14, .gentle: 0.38, .zen: 0.33, .blunt: 0.15]
            : [.sharp: 0.34, .gentle: 0.24, .zen: 0.20, .blunt: 0.22]
    }

    static func pick(now: Date = .now, avoiding: String? = nil) -> BreakSlogan {
        var generator = SystemRandomNumberGenerator()
        return pick(now: now, avoiding: avoiding, using: &generator)
    }

    static func pick<G: RandomNumberGenerator>(now: Date, avoiding: String?,
                                               using generator: inout G) -> BreakSlogan {
        let style = weightedStyle(at: now, using: &generator)
        var candidates = all(style)
        if let avoiding, candidates.count > 1, let index = candidates.firstIndex(of: avoiding) {
            // 同一风格里换下一句，保证「换一句」一定换掉。
            candidates.remove(at: index)
            if candidates.isEmpty { candidates = all(style) }
        }
        let text = candidates.randomElement(using: &generator) ?? ""
        return BreakSlogan(text: text, style: style)
    }

    private static func weightedStyle<G: RandomNumberGenerator>(at date: Date,
                                                               using generator: inout G) -> BreakSloganStyle {
        let weights = weights(at: date)
        let ordered = BreakSloganStyle.allCases
        let total = ordered.reduce(0.0) { $0 + (weights[$1] ?? 0) }
        var threshold = Double.random(in: 0..<max(total, 0.0001), using: &generator)
        for style in ordered {
            threshold -= weights[style] ?? 0
            if threshold <= 0 { return style }
        }
        return .gentle
    }
}
