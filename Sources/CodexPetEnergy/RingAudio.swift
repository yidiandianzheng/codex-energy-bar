import AVFoundation
import Foundation

/// 以预告截止时刻区分事件，记录已走到的最短档。时钟回拨或预告短暂消失不重复播放。
struct RadarMilestones {
    static let thresholds = [14400, 10800, 7200, 3600, 1800, 600, 300, 60, 0]
    private static let key = "radar.audio.milestones.v1"
    private let defaults: UserDefaults
    private var history: [String: Int]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        history = defaults.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
    }

    mutating func take(target: Date?, now: Date) -> Int? {
        guard let target else { return nil }
        let seconds = target.timeIntervalSince(now)
        guard seconds >= -10, seconds <= 14400,
              let band = Self.thresholds.last(where: { seconds <= Double($0) }) else { return nil }
        let key = String(Int(target.timeIntervalSince1970.rounded()))
        guard band > 0 || history[key] != nil, band < (history[key] ?? Int.max) else { return nil }
        history[key] = band
        if history.count > 32, let oldest = history.keys.filter({ $0 != key }).min() {
            history.removeValue(forKey: oldest)
        }
        defaults.set(history, forKey: Self.key)
        return band
    }
}

@MainActor
final class RingAudio {
    enum Cue: String, CaseIterable {
        case notice = "Notice", hours = "Hours", near = "Near", final = "Final"
        case deadline = "Deadline", teaBreak = "TeaBreak"
        case window = "TeaWindow", breeze = "TeaBreeze"

        case cup = "CupTap"
        case bamboo1 = "Bamboo1"
        case sea1 = "Sea1"
        case pine1 = "Pine1"
        case cat1 = "Cat1"
        case cloud1 = "Cloud1"
        case bamboo2 = "Bamboo2"
        case sea2 = "Sea2"
        case pine2 = "Pine2"
        case cat2 = "Cat2"
        case cloud2 = "Cloud2"

        static let playlist: [Cue] = [
            .bamboo1, .sea1, .pine1, .cat1, .cloud1, .window,
            .cat2, .bamboo2, .sea2, .cloud2, .breeze, .pine2
        ]
        static let hasPlaylist = playlist.allSatisfy { $0.url != nil }
        var isMusic: Bool { Self.playlist.contains(self) }

        var title: String {
            switch self {
            case .bamboo1: return "竹影浮杯 · 其一（Mureka AI 生成）"
            case .sea1: return "绕海慢行 · 其一（Mureka AI 生成）"
            case .pine1: return "松林小径 · 其一（Mureka AI 生成）"
            case .cat1: return "午后橘猫 · 其一（Mureka AI 生成）"
            case .cloud1: return "云舟入梦 · 其一（Mureka AI 生成）"
            case .bamboo2: return "竹影浮杯 · 其二（Mureka AI 生成）"
            case .sea2: return "绕海慢行 · 其二（Mureka AI 生成）"
            case .pine2: return "松林小径 · 其二（Mureka AI 生成）"
            case .cat2: return "午后橘猫 · 其二（Mureka AI 生成）"
            case .cloud2: return "云舟入梦 · 其二（Mureka AI 生成）"
            case .cup: return "休息到点 · 瓷杯轻碰"
            case .notice: return "4 小时 · 轻敲"
            case .hours: return "3、2、1 小时 · 双音"
            case .near: return "30、10 分钟 · 临近"
            case .final: return "5、1 分钟 · 最后提醒"
            case .deadline: return "预告到点 · 等待确认"
            case .teaBreak: return "茶歇 · 9 秒短音"
            case .window: return "风过茶窗 · 其一（Mureka AI 生成）"
            case .breeze: return "风过茶窗 · 其二（Mureka AI 生成）"
            }
        }

        static func radar(_ seconds: Int) -> Cue {
            switch seconds {
            case 14400: return .notice
            case 10800, 7200, 3600: return .hours
            case 1800, 600: return .near
            case 300, 60: return .final
            default: return .deadline
            }
        }

        var url: URL? {
            Bundle.main.url(forResource: rawValue, withExtension: isMusic ? "mp3" : "wav", subdirectory: "Sounds")
        }
    }

    private let defaults: UserDefaults
    private var schedule: RadarMilestones
    private var player: AVAudioPlayer?
    private var activeCue: Cue?
    // 休息计时器提供进度。短提示另用 player，避免打断背景音乐。
    private var musicPlayer: AVAudioPlayer?
    private var breakLength: TimeInterval?
    private var firstIndex = 0
    private let nextKey = "ring.break.nextTrack"
    private var currentSlot: Int?
    private var fading = false
    private(set) var musicCue: Cue?
    private(set) var musicPaused = false
    private var musicLevel: Float { Float(volume) / 100 * 0.24 }
    private(set) var lastPlayed: Cue?
    private(set) var lastMilestone: Int?
    private(set) var playbackIssue: String?
    private let testSink: ((Cue) -> Void)?

    init(defaults: UserDefaults, testSink: ((Cue) -> Void)? = nil) {
        self.defaults = defaults
        self.schedule = RadarMilestones(defaults: defaults)
        self.testSink = testSink
    }

    var radarEnabled: Bool {
        get { defaults.object(forKey: "radar.audio.enabled") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "radar.audio.enabled")
            if !newValue && activeCue != .teaBreak && activeCue != .cup { stopCue() }
        }
    }
    var reminderEnabled: Bool {
        get { defaults.object(forKey: "ring.break.cup") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "ring.break.cup")
            if !newValue && activeCue == .cup { stopCue() }
        }
    }
    var musicEnabled: Bool {
        get { defaults.object(forKey: "radar.audio.break") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "radar.audio.break")
            if !newValue { stopBreak() }
        }
    }
    var volume: Int {
        get { defaults.object(forKey: "radar.audio.volume") as? Int ?? 60 }
        set {
            defaults.set(min(100, max(0, newValue)), forKey: "radar.audio.volume")
            player?.volume = Float(volume) / 100
            if !fading { musicPlayer?.volume = musicLevel }
            if volume == 0 { stop() }
        }
    }

    func tick(target: Date?, now: Date, alarmRinging: Bool = false) {
        // 静音时也消耗档位，恢复声音不会补播已错过的提醒。
        guard let band = schedule.take(target: target, now: now) else { return }
        lastMilestone = band
        if radarEnabled && !alarmRinging { play(.radar(band)) }
    }
    func beginBreak(duration: TimeInterval) {
        stopBreak()
        guard volume > 0, duration > 0 else { return }
        if reminderEnabled { play(.cup) }
        guard musicEnabled, testSink != nil || Cue.hasPlaylist else { return }
        breakLength = duration
        firstIndex = max(0, defaults.integer(forKey: nextKey)) % Cue.playlist.count
        updateBreak(remaining: duration)
    }

    func updateBreak(remaining: TimeInterval) {
        guard let breakLength else { return }
        guard remaining > 0 else { stopBreak(); return }
        // 以本轮实际时长为准，中途改下轮设置不会触发跳曲。
        let elapsed = max(0, breakLength - remaining)
        let slot = Int(elapsed / 150)
        let offset = elapsed - Double(slot) * 150
        let left = min(remaining, 150 - offset)
        if slot != currentSlot {
            currentSlot = slot
            let index = (firstIndex + slot) % Cue.playlist.count
            startMusic(Cue.playlist[index], offset: offset)
            if musicCue != nil { defaults.set((index + 1) % Cue.playlist.count, forKey: nextKey) }
        } else if musicPaused {
            musicPaused = false
            if musicPlayer?.play() == false {
                playbackIssue = "休息音乐未能继续"
                stopBreak()
                return
            }
            fading = false
            musicPlayer?.setVolume(musicLevel, fadeDuration: 0.4)
        }
        if left <= 3 && !fading {
            fading = true
            musicPlayer?.setVolume(0, fadeDuration: left)
        }
    }

    func pauseBreak() {
        if activeCue == .cup { stopCue() }
        guard breakLength != nil else { return }
        musicPaused = true
        musicPlayer?.pause()
    }

    func stopBreak() {
        musicPlayer?.stop()
        musicPlayer = nil
        breakLength = nil
        currentSlot = nil
        musicCue = nil
        musicPaused = false
        fading = false
        if activeCue == .teaBreak || activeCue == .cup { stopCue() }
    }

    private func startMusic(_ cue: Cue, offset: TimeInterval) {
        musicPlayer?.stop()
        musicPaused = false
        fading = false
        playbackIssue = nil
        if let testSink {
            testSink(cue)
        } else {
            guard let url = cue.url, let next = try? AVAudioPlayer(contentsOf: url) else {
                playbackIssue = "休息音乐无法读取"
                stopBreak()
                return
            }
            next.currentTime = offset
            next.volume = 0
            guard next.play() else {
                playbackIssue = "休息音乐未能播放"
                stopBreak()
                return
            }
            next.setVolume(musicLevel, fadeDuration: 1.5)
            musicPlayer = next
        }
        musicCue = cue
        lastPlayed = cue
    }

    private func stopCue() {
        player?.stop()
        player = nil
        activeCue = nil
    }
    func stop() {
        stopCue()
        stopBreak()
    }
    func play(_ cue: Cue) {
        guard volume > 0 else { return }
        stopCue()
        if cue.isMusic {
            stopBreak()
            startMusic(cue, offset: 0)
            return
        }
        playbackIssue = nil
        if let testSink {
            testSink(cue)
        } else {
            guard let url = cue.url, let next = try? AVAudioPlayer(contentsOf: url) else {
                playbackIssue = "声音资源无法读取"
                return
            }
            next.volume = Float(volume) / 100
            guard next.play() else { playbackIssue = "声音未能播放"; return }
            player = next
        }
        lastPlayed = cue
        activeCue = cue
    }
}
