import Foundation
import AVFoundation

@MainActor
enum RingAudioSelfTest {
    static func check(into failures: inout [String]) {
        func expect(_ value: Bool, _ note: String) { if !value { failures.append("sound: " + note) } }
        let suite = "ring.sound.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let deadline = Date(timeIntervalSince1970: 1_800_000_000)
        var heard: [RingAudio.Cue] = []
        let sound = RingAudio(defaults: defaults) { heard.append($0) }
        expect(sound.radarEnabled && sound.musicEnabled && sound.volume == 60, "defaults")
        func tick(_ remaining: Double) { sound.tick(target: deadline, now: deadline.addingTimeInterval(-remaining)) }
        tick(14400.1)
        sound.tick(target: nil, now: deadline.addingTimeInterval(-14000))
        expect(heard.isEmpty, "no early or undated cue")
        for seconds in [14400,10800,7200,3600,1800,600,300,60,0] {
            tick(Double(seconds))
            tick(Double(seconds) - 0.8)
        }
        expect(heard == [.notice,.hours,.hours,.hours,.near,.near,.final,.final,.deadline], "one cue per milestone")
        let relaunched = RingAudio(defaults: defaults) { heard.append($0) }
        relaunched.tick(target: deadline, now: deadline.addingTimeInterval(-6000))
        relaunched.tick(target: deadline, now: deadline)
        expect(heard.count == 9, "relaunch and clock rollback")
        let overlapped = deadline.addingTimeInterval(43200)
        relaunched.tick(target: overlapped, now: overlapped.addingTimeInterval(-600), alarmRinging: true)
        relaunched.tick(target: overlapped, now: overlapped.addingTimeInterval(-599))
        expect(heard.count == 9, "strong alarm replaces coincident chime without replay")
        heard.removeAll()
        let next = deadline.addingTimeInterval(86400)
        for remaining in [12800, 599, 900, -12] {
            relaunched.tick(target: next, now: next.addingTimeInterval(-Double(remaining)))
        }
        expect(heard == [.notice,.near], "late arrival, sleep and overdue")
        relaunched.radarEnabled = false
        relaunched.tick(target: next, now: next.addingTimeInterval(-280))
        relaunched.radarEnabled = true
        relaunched.tick(target: next, now: next.addingTimeInterval(-250))
        relaunched.musicEnabled = false
        heard.removeAll()
        relaunched.beginBreak(duration: 300)
        expect(heard == [.cup] && !RingAudio(defaults: defaults).musicEnabled, "cue alone")
        relaunched.reminderEnabled = false
        relaunched.beginBreak(duration: 300)
        expect(heard == [.cup], "both disabled")
        relaunched.musicEnabled = true
        heard.removeAll()
        relaunched.beginBreak(duration: 600)
        relaunched.pauseBreak()
        expect(relaunched.musicPaused && heard == [.bamboo1], "pause first track")
        relaunched.updateBreak(remaining: 570)
        relaunched.tick(target: next, now: next.addingTimeInterval(-30))
        expect(!relaunched.musicPaused && heard == [.bamboo1,.final], "resume and radar")
        for seconds in [453,451,450,449,300,150,1,0] {
            relaunched.updateBreak(remaining: Double(seconds))
        }
        expect(heard == [.bamboo1,.final,.sea1,.pine1,.cat1] && relaunched.musicCue == nil, "long break")
        let restart = RingAudio(defaults: defaults) { heard.append($0) }
        restart.reminderEnabled = true
        heard.removeAll()
        for _ in 0..<5 {
            restart.beginBreak(duration: 300)
            restart.updateBreak(remaining: 150)
            restart.updateBreak(remaining: 0)
        }
        expect(heard.filter { $0 == .cup }.count == 5, "one cue per break")
        let order = RingAudio.Cue.playlist
        expect(Set(order).count == 12 && heard.filter { $0.isMusic } == Array(order.dropFirst(4)) + Array(order.prefix(2)), "resume across restart and wrap")
        restart.beginBreak(duration: 300)
        restart.stop()
        heard.removeAll()
        restart.updateBreak(remaining: 120)
        expect(heard.isEmpty && restart.musicCue == nil, "manual stop stays silent")
        restart.beginBreak(duration: 300)
        restart.musicEnabled = false
        expect(restart.musicCue == nil, "disable while playing")
        restart.musicEnabled = true
        restart.volume = 0
        heard.removeAll()
        restart.beginBreak(duration: 300)
        restart.play(.deadline)
        expect(heard.isEmpty, "volume zero mutes all clips")
        if Bundle.main.bundleURL.pathExtension == "app" {
            let includesMusic = RingAudio.Cue.playlist.contains { $0.url != nil }
            for cue in RingAudio.Cue.allCases where includesMusic || !cue.isMusic {
                guard let url = cue.url, let player = try? AVAudioPlayer(contentsOf: url) else {
                    failures.append("sound: missing or invalid " + cue.rawValue)
                    continue
                }
                if cue.isMusic {
                    expect(player.duration >= 150 && player.numberOfChannels == 2, cue.rawValue + " stereo music")
                } else {
                    expect(abs(player.duration - (cue == .teaBreak ? 9 : 1.6)) < 0.01, cue.rawValue + " duration")
                }
            }
        }
    }
}
