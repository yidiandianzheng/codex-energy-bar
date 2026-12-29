import Carbon
import EventKit
import Foundation

/// 只在本机用户目录读取收发地址，不在分发包和状态接口里携带个人地址。
struct ResetMailRoute: Decodable {
    let sender: String
    let recipients: [String]

    static func load() -> Self? {
        guard let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
                .first?.appendingPathComponent("CodexPetEnergy/reset-mail.json"),
              let data = try? Data(contentsOf: url), let route = try? JSONDecoder().decode(Self.self, from: data),
              route.recipients.count == 2, Set(route.recipients).count == 2,
              route.recipients.contains(route.sender),
              route.recipients.allSatisfy({ $0.range(of: #"^[a-zA-Z0-9._+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]+$"#, options: .regularExpression) != nil })
        else { return nil }
        return route
    }

    /// 通过 macOS「邮件」原生发送命令提交。固定脚本只接受文本参数，禁止拼接来源内容。
    /// 限定已配置的同一发件账户。应用提交成功不等于两个邮箱都收到了邮件。
    func submit(subject: String, body: String) -> String {
        let code = """
        on deliver(fromAddress, toAddress, otherAddress, mailSubject, mailBody)
            tell application id "com.apple.mail"
                set ready to false
                repeat with acct in accounts
                    if enabled of acct then
                        if email addresses of acct contains fromAddress then set ready to true
                    end if
                end repeat
                if not ready then return "unavailable"
                set msg to make new outgoing message with properties {visible:false, subject:mailSubject, content:mailBody, sender:fromAddress}
                tell msg
                    make new to recipient at end of to recipients with properties {address:toAddress}
                    make new bcc recipient at end of bcc recipients with properties {address:otherAddress}
                end tell
                if send msg then return "submitted"
                return "unknown"
            end tell
        end deliver
        """
        guard let script = NSAppleScript(source: code) else { return "邮件通道不可用" }
        let args = NSAppleEventDescriptor.list()
        for (i, value) in [sender, recipients[0], recipients[1], subject, body].enumerated() {
            args.insert(NSAppleEventDescriptor(string: value), at: i + 1)
        }
        let call = NSAppleEventDescriptor(eventClass: AEEventClass(kASAppleScriptSuite),
                                          eventID: AEEventID(kASSubroutineEvent), targetDescriptor: nil,
                                          returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        call.setParam(NSAppleEventDescriptor(string: "deliver"), forKeyword: AEKeyword(keyASSubroutineName))
        call.setParam(args, forKeyword: AEKeyword(keyDirectObject))
        var error: NSDictionary?
        let result = script.executeAppleEvent(call, error: &error)
        if let number = error?[NSAppleScript.errorNumber] as? Int {
            return number == -1743 ? "未获控制「邮件」权限" : "邮件未确认（错误 \(number)）"
        }
        switch result.stringValue {
        case "submitted": return "已提交给「邮件」"
        case "unavailable": return "「邮件」未启用指定发件账户"
        default: return "邮件提交状态未知"
        }
    }
}

@MainActor
final class ResetPhoneReminder {
    private let store = EKEventStore()
    private let defaults: UserDefaults
    private let listID = "radar.strong.list"
    private let itemID = "radar.strong.item"
    private let eventKey = "radar.strong.event"
    init(defaults: UserDefaults) { self.defaults = defaults }

    private var authorized: Bool {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if #available(macOS 14, *) { return status == .fullAccess }
        return status == .authorized
    }
    func request() async -> Bool {
        if authorized { return true }
        guard EKEventStore.authorizationStatus(for: .reminder) == .notDetermined else { return false }
        if #available(macOS 14, *) { return (try? await store.requestFullAccessToReminders()) == true }
        return (try? await store.requestAccess(to: .reminder)) == true
    }
    private func privateList() throws -> EKCalendar? {
        func isPersonalCloud(_ source: EKSource) -> Bool {
            !source.isDelegate && source.title.lowercased() == "icloud"
                && (source.sourceType == .calDAV || source.sourceType == .mobileMe)
        }
        if let id = defaults.string(forKey: listID), let list = store.calendar(withIdentifier: id),
           isPersonalCloud(list.source), list.allowsContentModifications { return list }
        let sources = store.sources.filter { isPersonalCloud($0) && !$0.calendars(for: .reminder).isEmpty }
        guard sources.count == 1, let source = sources.first else { return nil }
        let list = EKCalendar(for: .reminder, eventStore: store)
        list.title = "算力环 · 重置提醒"
        list.source = source
        try store.saveCalendar(list, commit: true)
        defaults.set(list.calendarIdentifier, forKey: listID)
        return list
    }
    /// 仅撤销本应用自己创建且未到期的提醒，保留完成记录。
    func retire(except current: String?) {
        guard authorized, let key = defaults.string(forKey: eventKey), key != current,
              let id = defaults.string(forKey: itemID),
              let reminder = store.calendarItem(withIdentifier: id) as? EKReminder,
              reminder.calendar.calendarIdentifier == defaults.string(forKey: listID),
              reminder.url?.absoluteString == "computering://reset/" + key,
              !reminder.isCompleted, reminder.alarms?.first?.absoluteDate.map({ $0 > Date() }) == true else { return }
        reminder.isCompleted = true
        try? store.save(reminder, commit: true)
    }
    func schedule(_ event: ResetAlarmEvent, isTest: Bool = false) -> String {
        guard authorized else { return "需允许访问提醒事项" }
        do {
            guard let list = try privateList() else { return "未找到可用的 iCloud 提醒事项" }
            let now = Date()
            guard isTest || event.expiresAt > now else { return "预告已到期" }
            let when = event.phoneTime(now: now)
            let reminder = EKReminder(eventStore: store)
            reminder.calendar = list
            reminder.title = event.headline
            reminder.notes = event.message
            reminder.url = URL(string: "computering://reset/" + event.key)
            reminder.priority = 1
            reminder.dueDateComponents = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second], from: when)
            reminder.addAlarm(EKAlarm(absoluteDate: when))
            try store.save(reminder, commit: true)
            if !isTest {
                defaults.set(reminder.calendarItemIdentifier, forKey: itemID)
                defaults.set(event.key, forKey: eventKey)
            }
            return "已写入 iCloud 列表"
        } catch { return "提醒事项写入失败（\((error as NSError).code)）" }
    }
}
