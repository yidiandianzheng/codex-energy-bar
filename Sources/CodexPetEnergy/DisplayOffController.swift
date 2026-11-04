import AppKit
import Carbon
import Darwin

struct DisplayDimmingStatus: Codable, Equatable {
    let id: String
    let name: String
    let method: String
    let state: String
    let message: String
}

struct DisplayBrightnessRecovery: Codable, Equatable {
    let id: String
    let method: String
    let brightness: Double
}

/// Only controls display brightness. Never covers windows, activates the app or consumes input.
@MainActor
final class DisplayOffController {
    static let recoveryKey = "energy-display-brightness-recovery-v1"
    private let defaults: UserDefaults
    private(set) var isOff = false
    private(set) var statuses: [DisplayDimmingStatus] = []
    var onRestoreRequested: (() -> Void)?
    private var hotKey: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private(set) var shortcutAvailable = false

    init(defaults: UserDefaults = .standard, registerShortcut: Bool = true) {
        self.defaults = defaults
        if registerShortcut { installShortcut() }
    }

    var recovery: [DisplayBrightnessRecovery] {
        guard let data = defaults.data(forKey: Self.recoveryKey),
              let values = try? JSONDecoder().decode([DisplayBrightnessRecovery].self, from: data) else { return [] }
        return values
    }

    private func save(_ records: [DisplayBrightnessRecovery]) {
        if records.isEmpty { defaults.removeObject(forKey: Self.recoveryKey) }
        else if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Self.recoveryKey) }
        // Persist before touching hardware, including when the app is subsequently killed.
        defaults.synchronize()
    }

    static func identity(_ displayID: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    func show() {
        guard !isOff else { return }
        // Unresolved recovery records must not be overwritten by a new dimming session.
        guard recovery.isEmpty else {
            statuses = [DisplayDimmingStatus(id: "recovery", name: "屏幕亮度", method: "recovery",
                state: "failed", message: "有待恢复的亮度，请先使用恢复屏幕亮度")]
            return
        }
        isOff = true
        statuses = []
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let key = Self.identity(id) else { continue }
            var method = "unsupported"
            var success = false
            var saved: DisplayBrightnessRecovery?
            if CGDisplayIsBuiltin(id) != 0, let api = DisplayServices.shared,
               api.canChange(id), let value = api.getBrightness(id) {
                method = "builtin"
                saved = DisplayBrightnessRecovery(id: key, method: method, brightness: Double(value))
                save(recovery + [saved!])
                success = api.setBrightness(id, 0) && (api.getBrightness(id).map { $0 <= 0.001 } ?? false)
            } else if let service = DDCDisplay.avService(for: id), let value = DDCDisplay.readLuminance(service) {
                method = "ddc"
                saved = DisplayBrightnessRecovery(id: key, method: method, brightness: Double(value.current))
                save(recovery + [saved!])
                success = DDCDisplay.writeLuminance(service, value: 0)
                    && DDCDisplay.readLuminance(service).map { $0.current == 0 } == true
            }
            statuses.append(DisplayDimmingStatus(id: key, name: screen.localizedName, method: method,
                state: success ? "dimmed" : "failed",
                message: success ? "亮度已设为 0（接口回读确认）" : (saved == nil ? "不支持亮度控制，保持原样" : "设置或回读失败，可使用恢复屏幕亮度")))
        }
    }

    func hide() {
        isOff = false
        restorePending()
    }

    /// Explicit recovery only: never restore another monitor just because its transient display ID matches.
    func restorePending() {
        var remaining = recovery
        var reports: [DisplayDimmingStatus] = []
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let key = Self.identity(id), let record = remaining.first(where: { $0.id == key }) else { continue }
            let restored: Bool
            if record.method == "builtin", let api = DisplayServices.shared {
                restored = api.setBrightness(id, Float(record.brightness))
                    && (api.getBrightness(id).map { abs(Double($0) - record.brightness) <= 0.01 } ?? false)
            } else if record.method == "ddc", let service = DDCDisplay.avService(for: id) {
                restored = DDCDisplay.writeLuminance(service, value: Int(record.brightness))
                    && (DDCDisplay.readLuminance(service).map { $0.current == Int(record.brightness) } ?? false)
            } else { restored = false }
            if restored { remaining.removeAll { $0.id == key }; save(remaining) }
            reports.append(DisplayDimmingStatus(id: key, name: screen.localizedName, method: record.method,
                state: restored ? "restored" : "failed", message: restored ? "原亮度已恢复" : "恢复失败，已保留恢复记录，可重试"))
        }
        statuses = reports
    }

    private func installShortcut() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, _, pointer in
            guard let pointer else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<DisplayOffController>.fromOpaque(pointer).takeUnretainedValue()
            Task { @MainActor in owner.onRestoreRequested?() }
            return noErr
        }, 1, &event, pointer, &eventHandler)
        guard result == noErr else { return }
        let identifier = EventHotKeyID(signature: 0x43525253, id: 1)
        shortcutAvailable = RegisterEventHotKey(15, UInt32(cmdKey | optionKey | controlKey), identifier,
                                               GetApplicationEventTarget(), 0, &hotKey) == noErr
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }
}

/// 私有 DisplayServices 框架（dyld 共享缓存里，运行时 dlopen）：
/// 只对内置屏生效，外接屏 canChange 为 false。
final class DisplayServices {
    static let shared = DisplayServices()
    private let canChangeFn: @convention(c) (CGDirectDisplayID) -> Bool
    private let getFn: @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private let setFn: @convention(c) (CGDirectDisplayID, Float) -> Int32

    private init?() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let canChangeSym = dlsym(handle, "DisplayServicesCanChangeBrightness"),
              let getSym = dlsym(handle, "DisplayServicesGetBrightness"),
              let setSym = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        canChangeFn = unsafeBitCast(canChangeSym, to: (@convention(c) (CGDirectDisplayID) -> Bool).self)
        getFn = unsafeBitCast(getSym, to: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self)
        setFn = unsafeBitCast(setSym, to: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self)
    }

    func canChange(_ displayID: CGDirectDisplayID) -> Bool { canChangeFn(displayID) }
    func getBrightness(_ displayID: CGDirectDisplayID) -> Float? {
        var value: Float = -1
        guard getFn(displayID, &value) == 0, value >= 0 else { return nil }
        return value
    }
    @discardableResult
    func setBrightness(_ displayID: CGDirectDisplayID, _ value: Float) -> Bool {
        setFn(displayID, value) == 0
    }
}
