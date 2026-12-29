import AppKit
import SwiftUI
import AVFoundation

/// 与专注计时分开。真实应用在雷达回调与倒计时更新时调用，测试实例不创建定时器。
@MainActor
final class ResetAlarmController {
    private let defaults: UserDefaults
    private let history: ResetAlarmHistory
    private let sound: RingAudio
    private lazy var phone = ResetPhoneReminder(defaults: defaults)
    private var current: ResetAlarmEvent?
    private var panel: NSPanel?
    private var bell: AVAudioPlayer?
    private var timer: Timer?
    private var started: Date?
    private var strikes = 0
    private var snooze: Date?
    private var testing = false
    private var offscreenCheck = false
    private var mailPending = false
    private var phonePending = false
    private(set) var mailStatus = "等待预告"
    private(set) var phoneStatus = "等待预告"
    var enabled: Bool {
        get { defaults.bool(forKey: "radar.strong.enabled") }
        set {
            defaults.set(newValue, forKey: "radar.strong.enabled")
            if !newValue { reset(); phone.retire(except: nil) }
        }
    }
    var mailEnabled: Bool {
        get { defaults.bool(forKey: "radar.strong.mail") }
        set { defaults.set(newValue, forKey: "radar.strong.mail") }
    }
    var phoneEnabled: Bool {
        get { defaults.bool(forKey: "radar.strong.phone") }
        set {
            defaults.set(newValue, forKey: "radar.strong.phone")
            if !newValue { phone.retire(except: nil) }
        }
    }
    var status: [String: Any] {
        ["enabled": enabled, "alarmVisible": panel?.isVisible == true, "snoozed": snooze != nil,
         "mail": mailEnabled, "mailState": mailStatus, "reminders": phoneEnabled, "reminderState": phoneStatus]
    }
    init(defaults: UserDefaults, audio: RingAudio) {
        self.defaults = defaults
        history = ResetAlarmHistory(defaults)
        sound = audio
        mailStatus = defaults.string(forKey: "radar.strong.mailState") ?? mailStatus
        phoneStatus = defaults.string(forKey: "radar.strong.phoneState") ?? phoneStatus
    }

    func update(_ snapshot: ResetRadarSnapshot, now: Date) {
        guard enabled else { return }
        guard let event = ResetAlarmEvent.current(snapshot, now: now) else {
            if !testing { reset() }
            if phoneEnabled, snapshot.errors.isEmpty, snapshot.primaryIsFresh(now: now),
               snapshot.referenceMetadataIsFresh(now: now) { phone.retire(except: nil) }
            return
        }
        if testing || current?.key != event.key { reset() }
        current = event
        if history.takeAlarm(event, now: now) { present(event, now: now) }
        if mailEnabled && !mailPending && history.take("mail-" + event.key, now: now) {
            mail(event)
        }
        if phoneEnabled && !phonePending && history.take("phone-" + event.key, now: now) {
            schedulePhone(event, test: false)
        }
    }

    private func reset() { dismiss(); current = nil; snooze = nil; testing = false }
    private func dismiss() {
        timer?.invalidate(); timer = nil
        bell?.stop(); bell = nil
        panel?.orderOut(nil); panel = nil
        started = nil
    }
    private func armTimer() {
        timer?.invalidate()
        let next = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick(now: Date()) }
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }
    private func tick(now: Date) {
        guard let event = current, now < event.expiresAt else { reset(); return }
        if let snooze, now >= snooze { present(event, now: now); return }
        guard let started else { return }
        let elapsed = now.timeIntervalSince(started)
        if testing && elapsed >= 12 { reset(); return }
        if !sound.radarEnabled || sound.volume == 0 { bell?.stop() }
        if !testing && strikes < 6 && elapsed < 60 && elapsed >= Double(strikes * 10) {
            // 唤醒后跳过已经错过的档位，避免每秒追响。
            strikes = Int(elapsed / 10)
            ring()
        }
    }
    func ringing(at now: Date) -> Bool {
        guard !testing, let started else { return false }
        return (0..<60).contains(now.timeIntervalSince(started))
    }
    private func ring() {
        strikes += 1
        guard sound.radarEnabled, sound.volume > 0, let url = RingAudio.Cue.deadline.url,
              let player = try? AVAudioPlayer(contentsOf: url) else { return }
        player.volume = Float(sound.volume) / 100
        bell = player
        player.play()
    }

    private func present(_ event: ResetAlarmEvent, now: Date) {
        dismiss()
        snooze = nil
        let canWait = !testing && event.expiresAt.timeIntervalSince(now) > 300
        let view = ResetAlarmCard(event: event, canWait: canWait,
            stop: { [weak self] in self?.dismiss(); self?.testing = false },
            later: { [weak self] in
                guard let self else { return }
                self.dismiss()
                self.snooze = Date().addingTimeInterval(300)
                self.armTimer()
            })
        let host = NSHostingView(rootView: view)
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                             styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isFloatingPanel = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
        window.level = .statusBar
        window.contentView = host
        if let frame = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: frame.midX - window.frame.width / 2, y: frame.maxY - window.frame.height - 32))
        }
        panel = window
        if !offscreenCheck { window.orderFrontRegardless() }
        started = now
        strikes = 0
        ring()
        armTimer()
    }

    func preview() {
        guard panel == nil && snooze == nil else { return }
        testing = true
        let event = Self.testEvent()
        current = event
        present(event, now: .now)
    }
    static func testEvent() -> ResetAlarmEvent {
        ResetAlarmEvent(key: "test", target: nil, headline: "算力环 · 通道测试",
                        detail: "这是一条测试提醒。没有触发新的 Codex 重置预告，无需操作。",
                        source: "本机测试", checkedAt: .now)
    }
    func testChannels() {
        guard enabled else { return }
        let event = Self.testEvent()
        if mailEnabled && !mailPending { mail(event) }
        if phoneEnabled && !phonePending { schedulePhone(event, test: true) }
    }

    /// 只在右键自测实例中构建真实卡片，关闭声音、网络通道和上屏显示。
    static func checkPanel(into failures: inout [String]) {
        let suite = "ring.alarm.panel." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let audio = RingAudio(defaults: prefs)
        audio.volume = 0
        let alarm = ResetAlarmController(defaults: prefs, audio: audio)
        alarm.offscreenCheck = true
        defer { alarm.reset() }
        let now = Date()
        let test = testEvent()
        alarm.current = test
        alarm.present(test, now: now)
        guard let window = alarm.panel,
              let content = window.contentView as? NSHostingView<ResetAlarmCard>,
              !window.isVisible, window.styleMask.contains(.nonactivatingPanel),
              window.frame.width >= 400, window.frame.height > 120, content.rootView.canWait else {
            failures.append("Alarm: panel frame or presentation"); return
        }
        for second in [0, 9, 10, 11, 20, 30, 40, 50, 60, 70] {
            alarm.tick(now: now.addingTimeInterval(Double(second)))
            if alarm.strikes != min(6, 1 + second / 10) {
                failures.append("Alarm: bell schedule at \(second)s")
            }
        }
        content.rootView.later()
        guard let later = alarm.snooze, alarm.panel == nil,
              abs(later.timeIntervalSinceNow - 300) < 2 else {
            failures.append("Alarm: snooze"); return
        }
        alarm.tick(now: later.addingTimeInterval(-1))
        if alarm.panel != nil { failures.append("Alarm: premature replay") }
        alarm.tick(now: later)
        guard let next = alarm.panel?.contentView as? NSHostingView<ResetAlarmCard>,
              alarm.snooze == nil, alarm.strikes == 1 else {
            failures.append("Alarm: replay"); return
        }
        next.rootView.stop()
        if alarm.panel != nil || alarm.timer != nil || alarm.bell != nil { failures.append("Alarm: stop") }
        print("闹钟离屏测试  \(window.frame.size)  6 档响铃、延后 5 分钟、停铃")
    }

    private func schedulePhone(_ event: ResetAlarmEvent, test: Bool) {
        phonePending = true
        phoneStatus = "正在检查提醒事项权限"
        Task { [weak self] in
            guard let self else { return }
            defer { phonePending = false }
            let allowed = await phone.request()
            guard enabled, phoneEnabled, test || current?.key == event.key else {
                phoneStatus = "已取消"; return
            }
            if !test { phone.retire(except: event.key) }
            phoneStatus = allowed ? phone.schedule(event, isTest: test) : "未获提醒事项权限"
            defaults.set(phoneStatus, forKey: "radar.strong.phoneState")
        }
    }

    private func mail(_ event: ResetAlarmEvent) {
        guard ResetMailRoute.load() != nil else { mailStatus = "未配置双邮箱"; return }
        mailStatus = "正在提交"
        mailPending = true
        // 在同一应用的无界面子进程中执行，等待邮件服务时主线程仍能响应停铃。
        let executable = Bundle.main.executableURL
        let payload = [event.headline, event.message]
        Task.detached {
            let outcome = Self.runMail(executable, payload)
            await self.completedMail(outcome)
        }
    }
    private func completedMail(_ outcome: String) {
        mailPending = false
        mailStatus = outcome
        defaults.set(outcome, forKey: "radar.strong.mailState")
    }

    nonisolated private static func runMail(_ url: URL?, _ content: [String]) -> String {
        guard let url, let data = try? JSONEncoder().encode(content) else { return "邮件未提交" }
        let child = Process(), input = Pipe(), output = Pipe()
        child.executableURL = url
        child.arguments = ["--dispatch-reset-notice"]
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        do { try child.run() } catch { return "邮件服务无法启动" }
        input.fileHandleForWriting.write(data)
        input.fileHandleForWriting.closeFile()
        child.waitUntilExit()
        let result = output.fileHandleForReading.readDataToEndOfFile()
        return String(data: result, encoding: .utf8)?.split(separator: "\n").last.map(String.init) ?? "邮件结果未知"
    }
}

private struct ResetAlarmCard: View {
    let event: ResetAlarmEvent
    let canWait: Bool
    let stop: () -> Void
    let later: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 9) {
                Image(systemName: "alarm.fill").foregroundStyle(EnergyVisualStyle.reminderAccent).font(EnergyTypography.Reminder.icon)
                Text(event.headline).font(EnergyTypography.Reminder.heading.bold())
            }
            Text(event.detail).font(EnergyTypography.Reminder.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            Text(event.source + " · " + ResetRadarSources.beijing(event.checkedAt) + " 检查")
                .font(EnergyTypography.Reminder.caption).foregroundStyle(.secondary)
            HStack {
                if canWait { Button("5 分钟后提醒", action: later) }
                Spacer()
                Button("知道了，停铃", action: stop).buttonStyle(.borderedProminent)
            }.controlSize(.large)
        }
        .padding(20).frame(width: 408)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(EnergyVisualStyle.reminderAccent.opacity(0.5), lineWidth: 1))
    }
}
