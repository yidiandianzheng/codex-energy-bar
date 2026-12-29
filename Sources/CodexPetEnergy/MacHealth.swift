import Foundation
import IOKit

/// 仅在正常启动后由菜单栏持有。全程只读，进程标识仅用于相邻读数配对。
final class MacHealth {
    struct Snapshot {
        let date: Date
        let pressure: Int32?
        let swap: UInt64?
        let speed: UInt64?
        let ranking: [String]
        let heavy: [String]

        var slow: Bool { speed.map { $0 > 0 && $0 <= 480_000_000 } ?? false }
        var alerts: [String] {
            var items = [String]()
            if pressure == 4 { items.append("内存压力严重") }
            if pressure == 2 { items.append("内存压力偏高") }
            if slow { items.append("SSD 连接仅 USB 2.0 或更低") }
            if let first = heavy.first { items.append("持续高占用 · " + first) }
            return items
        }

        var rows: [String] {
            let level = [1:"正常", 2:"偏高", 4:"严重"][Int(pressure ?? -1)] ?? "未知"
            let link = speed.map { "\($0 / 1_000_000) Mb/s" } ?? "未挂载或速率未知"
            var items = ["内存压力  " + level, "Swap 已用  " + SystemMetricsFormat.bytes(swap),
                         "USB 外置盘  " + link]
            if slow { items.append("⚠ USB 2.0 或更低 · 检查线材与扩展坞") }
            items.append("进程内存前五 · " + date.formatted(date: .omitted, time: .standard))
            items += ranking.isEmpty ? ["读数不可用"] : ranking
            if !heavy.isEmpty { items += ["⚠ 持续高占用 · 仅提醒"] + heavy }
            return items
        }
    }

    struct Reading {
        let identity: SystemMetricsSampler.ProcessIdentity
        let bytes: UInt64
        let cpu: UInt64
    }

    struct History {
        var previous: [SystemMetricsSampler.ProcessIdentity: Reading] = [:]
        var hot = Set<SystemMetricsSampler.ProcessIdentity>()
        var time: TimeInterval?
        mutating func warnings(_ readings: [Reading], now: TimeInterval, ram: UInt64) -> [Reading] {
            let elapsed = now - (time ?? now)
            var next = Set<SystemMetricsSampler.ProcessIdentity>()
            var result = [Reading]()
            if (20...75).contains(elapsed) {
                for r in readings {
                    guard let old = previous[r.identity] else { continue }
                    let sustainedMemory = ram > 0 && min(old.bytes, r.bytes) >= ram / 4
                    let busy = r.cpu >= old.cpu && Double(r.cpu - old.cpu) >= 0.9e9 * elapsed
                    if busy { next.insert(r.identity) }
                    if sustainedMemory || (busy && hot.contains(r.identity)) { result.append(r) }
                }
            }
            hot = next
            time = now
            previous = Dictionary(readings.map { ($0.identity, $0) }, uniquingKeysWith: { _, last in last })
            return result
        }
    }

    private let sampler = SystemMetricsSampler()
    private var history = History()
    private var timer: DispatchSourceTimer?

    func start(_ receive: @escaping (Snapshot) -> Void) {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "ring.macHealth", qos: .utility))
        source.schedule(deadline: .now(), repeating: .seconds(30), leeway: .seconds(3))
        source.setEventHandler { [weak self] in
            guard let snapshot = self?.sample() else { return }
            DispatchQueue.main.async { receive(snapshot) }
        }
        timer = source
        source.resume()
    }

    deinit { timer?.cancel() }

    func sample() -> Snapshot {
        let readings = sampler.listPIDs().compactMap { pid -> Reading? in
            guard let usage = sampler.readRusage(pid) else { return nil }
            return Reading(identity: .init(pid: pid, startAbsTime: usage.ri_proc_start_abstime),
                           bytes: usage.ri_phys_footprint > 0 ? usage.ri_phys_footprint : usage.ri_resident_size,
                           cpu: usage.ri_system_time &+ usage.ri_user_time)
        }.sorted { $0.bytes > $1.bytes }
        func label(_ reading: Reading) -> String {
            SystemMetricsLogic.sanitizeDisplayName(sampler.readProcessName(reading.identity.pid) ?? "") +
                "  ·  " + SystemMetricsFormat.bytes(reading.bytes)
        }
        let heavy = history.warnings(readings, now: Date().timeIntervalSinceReferenceDate, ram: ProcessInfo.processInfo.physicalMemory)
        var pressure = Int32()
        var size = MemoryLayout.size(ofValue: pressure)
        let known = sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &size, nil, 0) == 0
        var swap = xsw_usage()
        size = MemoryLayout.size(ofValue: swap)
        let readable = sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0
        return Snapshot(date: Date(), pressure: known ? pressure : nil, swap: readable ? swap.xsu_used : nil,
                        speed: Self.linkSpeed(), ranking: readings.prefix(5).map(label),
                        heavy: heavy.prefix(3).map { label($0) + ($0.bytes >= ProcessInfo.processInfo.physicalMemory / 4 ? " · 内存" : " · CPU") })
    }

    /// 从挂载卷向上查最近的 USB 设备，不能用同一集线器上其他设备的速率。
    static func linkSpeed() -> UInt64? {
        var mounts: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&mounts, MNT_NOWAIT)
        guard let mounts else { return nil }
        defer { free(mounts) }
        for i in 0..<Int(count) {
            var entry = mounts[i]
            let path = withUnsafeBytes(of: &entry.f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            guard path.hasPrefix("/Volumes/") else { continue }
            let device = withUnsafeBytes(of: &entry.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            guard device.hasPrefix("/dev/disk"), let match = IOBSDNameMatching(kIOMainPortDefault, 0, String(device.dropFirst(5))) else { continue }
            var node = IOServiceGetMatchingService(kIOMainPortDefault, match)
            while node != 0 {
                let current = node
                defer { IOObjectRelease(current) }
                if IOObjectConformsTo(current, "IOUSBHostDevice") != 0 {
                    let rate = IORegistryEntryCreateCFProperty(current, "UsbLinkSpeed" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber
                    return rate.flatMap { $0.int64Value > 0 ? $0.uint64Value : nil }
                }
                guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &node) == KERN_SUCCESS else { break }
            }
        }
        return nil
    }
}
