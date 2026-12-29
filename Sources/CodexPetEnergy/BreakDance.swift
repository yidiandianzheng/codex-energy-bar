import Foundation

enum BreakDance: String, CaseIterable, Codable {
    case sway, stretch, hop, wave, reach, heart, salute, tea, wing
    var bird: Bool { self == .tea || self == .wing }
    var hero: Bool { Self.poses.contains(self) }
    static let poses: [BreakDance] = [.wave,.reach,.heart,.salute]
    var sequenceIndex: Int { Self.poses.firstIndex(of: self) ?? 0 }
    var title: String {
        switch self {
        case .sway: return "月下摇摆"
        case .stretch: return "伸个懒腰"
        case .hop: return "水花小跳"
        case .tea: return "小乌 · 喝口茶"
        case .wing: return "小乌 · 伸伸翅膀"
        case .wave: return "女主 · 招手问好"
        case .reach: return "女主 · 向上舒展"
        case .heart: return "女主 · 歪头比心"
        case .salute: return "女主 · 俏皮敬礼"
        }
    }
    var lines: (String, String, String, String) {
        switch self {
        case .sway: return ("陪我晃两下？","肩膀放松一点。","左一下，右一下。","轻轻松松，接着来。")
        case .stretch: return ("一起伸个懒腰。","慢慢吸气。","抬抬手，伸伸腰。","伸展完毕，出发！")
        case .hop: return ("起来活动一下。","准备，弯弯膝盖。","轻轻跳，稳稳落。","脚步放轻，继续吧。")
        case .tea: return ("茶泡好了。","先吹一吹。","慢慢喝一口。","下次再泡。")
        case .wing: return ("好困啊。","眯一会儿。","伸伸翅膀，松松肩。","精神啦。")
        case .wave: return ("嗨，看看我。","肩膀放松。","挥挥手，歇一会儿。","待会儿见。")
        case .reach: return ("一起伸展吧。","放松肩膀。","慢慢向上伸展。","准备好啦。")
        case .heart: return ("辛苦啦。","慢慢呼吸。","送你一颗小心心。","继续加油。")
        case .salute: return ("休息小队集合。","坐直一点。","今天也辛苦了。","出发！")
        }
    }
    var palette: (Int, Int, Int, Int) {
        switch self {
        case .sway: return (0x071929,0x167c88,0x86d2d4,0xc4f3de)
        case .stretch: return (0x201b34,0x726592,0xf0ad9e,0xffd6b2)
        case .hop: return (0x071e31,0x2376ae,0x71bfe0,0xb9e7f6)
        case .reach: return (0x142744,0x355b98,0xa8cdf2,0xe5f4fc)
        case .tea: return (0x132c27,0x486c47,0xc1d297,0xffe8b6)
        case .wing: return (0x291e35,0x795977,0xf2b28a,0xffe8ce)
        case .wave: return (0x0a2426,0x307965,0x9bd0a2,0xe2efba)
        case .salute: return (0x211938,0x514a83,0xb6a1ff,0xffe1b3)
        case .heart: return (0x24172c,0x91537c,0xe2a456,0xffdc92)
        }
    }
}

/// 预览不消耗正式轮次。推迟、恢复及重建窗口都沿用同一套动作。
final class BreakDanceDeck {
    private struct Bag: Codable {
        var round: Int?
        var last: BreakDance?
        var rest: [BreakDance] = []
    }
    private let key = "energy-break-dance-v3"
    private let defaults: UserDefaults?
    private var bag: Bag
    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        bag = defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(Bag.self, from: $0) } ?? Bag()
    }
    // 暂停女主。正式提醒、预览和旧版已保存的队列共享同一份名单。
    static let enabled: [BreakDance] = [.sway, .stretch, .hop, .tea, .wing]

    func pick(round: Int?) -> BreakDance {
        let choices = Self.enabled
        if let round, bag.round == round, let last = bag.last, choices.contains(last) { return last }
        bag.rest.removeAll { !choices.contains($0) }
        if bag.rest.isEmpty {
            bag.rest = choices.shuffled()
            if bag.rest.count > 1 && bag.rest.last == bag.last { bag.rest.swapAt(0, bag.rest.count - 1) }
        }
        let dance = bag.rest.removeLast()
        bag.last = dance
        bag.round = round
        if let defaults, let data = try? JSONEncoder().encode(bag) { defaults.set(data, forKey: key) }
        return dance
    }
}
