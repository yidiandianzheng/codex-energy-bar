import Foundation

/// 「系统」页的数据模型与纯计算。
///
/// 这里只装本机聚合数值：不含进程可执行路径、PID、UID、用户名、硬件序列号，
/// 也不含原始 IOKit 电源字典。派生显示名用的路径只在采样器内存里短暂存在，
/// 不进入以下任何类型。
enum SystemMetricsFormat {
    /// 读不到的值统一显示这个占位符，绝不补 0，避免把「不可用」看成「空闲」。
    static let unavailableText = "—"

    static func percent(_ value: Double?) -> String {
        guard let value else { return unavailableText }
        return "\(Int(value.rounded()))%"
    }

    static func percentOneDigit(_ value: Double?) -> String {
        guard let value else { return unavailableText }
        return String(format: "%.1f%%", value)
    }

    /// 字节数按十进制单位显示（与磁盘容量口径一致）；nil 走占位符。
    static func bytes(_ value: UInt64?) -> String {
        guard let value else { return unavailableText }
        let bytes = Double(value)
        if bytes >= 1_000_000_000 { return trim(rounded(bytes / 1_000_000_000)) + " GB" }
        if bytes >= 1_000_000 { return trim(rounded(bytes / 1_000_000)) + " MB" }
        if bytes >= 1_000 { return trim(rounded(bytes / 1_000)) + " KB" }
        return "\(value) B"
    }

    /// 速率沿用字节口径：KB/s、MB/s 自适应，零速显式写 0 B/s（这是真读数，不是缺值）。
    static func bytesPerSecond(_ value: Double?) -> String {
        guard let value else { return unavailableText }
        if value >= 1_000_000 { return trim(rounded(value / 1_000_000)) + " MB/s" }
        if value >= 1_000 { return trim(rounded(value / 1_000)) + " KB/s" }
        return trim(rounded(value)) + " B/s"
    }

    /// 瓦数保留两位；亚瓦走毫瓦，避免「0.01 W」这种看不出量级的读数。
    static func watts(_ value: Double?) -> String {
        guard let value else { return unavailableText }
        if value >= 1 { return trim(rounded(value, places: 100)) + " W" }
        return trim(rounded(value * 1_000, places: 10)) + " mW"
    }

    static func load(_ value: Double?) -> String {
        guard let value else { return unavailableText }
        return String(format: "%.2f", value)
    }

    static func ratio(_ used: Double?, _ total: Double?) -> Double? {
        guard let used, let total, total > 0 else { return nil }
        return min(1, max(0, used / total))
    }

    /// 先按需要的小数位取整，再交给 trim：单位换算全程用 Double，不用整数除法。
    private static func rounded(_ value: Double, places: Double = 10) -> Double {
        (value * places).rounded() / places
    }

    /// 去掉「6.0 GB」这种尾随的 .0，读数短一格。
    private static func trim(_ value: Double) -> String {
        value == value.rounded() ? "\(Int(value.rounded()))" : String(format: "%.1f", value)
    }
}

/// 热压等级：来自 `ProcessInfo.thermalState`。
/// macOS 只给出这个等级，不给摄氏度；界面与文档都不得把它写成温度。
enum SystemThermalLevel: String, Equatable, CaseIterable {
    case nominal
    case fair
    case serious
    case critical
    case unavailable

    var title: String {
        switch self {
        case .nominal: "正常"
        case .fair: "偏热"
        case .serious: "较热"
        case .critical: "过热"
        case .unavailable: SystemMetricsFormat.unavailableText
        }
    }

    /// 无障碍标签：等级之外补一句口径，避免被读成温度。
    var accessibilityText: String {
        self == .unavailable ? "热压状态不可用" : "热压\(title)"
    }
}

struct SystemCPUMetrics: Equatable {
    /// 0–100 的使用率；nil = 本轮没有有效区间（首次建基线、睡眠唤醒后重建基线）。
    let usedPercent: Double?
    let totalCoreCount: Int?
    let activeCoreCount: Int?
    let load1Minute: Double?

    var usageText: String { SystemMetricsFormat.percent(usedPercent) }

    /// 核心数行：`10 核 · 活跃 8`；活跃数与总数相同或读不到时只报总数。
    var coreCountText: String {
        guard let totalCoreCount else { return SystemMetricsFormat.unavailableText }
        guard let activeCoreCount, activeCoreCount != totalCoreCount else { return "\(totalCoreCount) 核" }
        return "\(totalCoreCount) 核 · 活跃 \(activeCoreCount)"
    }

    var loadText: String { SystemMetricsFormat.load(load1Minute) }

    static let unavailable = SystemCPUMetrics(usedPercent: nil, totalCoreCount: nil, activeCoreCount: nil, load1Minute: nil)
}

struct SystemMemoryMetrics: Equatable {
    let usedBytes: UInt64?
    let totalBytes: UInt64?

    var usedText: String { SystemMetricsFormat.bytes(usedBytes) }
    var totalText: String { SystemMetricsFormat.bytes(totalBytes) }
    var usedRatio: Double? { SystemMetricsFormat.ratio(usedBytes.map(Double.init), totalBytes.map(Double.init)) }
}

struct SystemDiskMetrics: Equatable {
    let usedBytes: UInt64?
    let totalBytes: UInt64?

    var usedText: String { SystemMetricsFormat.bytes(usedBytes) }
    var totalText: String { SystemMetricsFormat.bytes(totalBytes) }
    var usedRatio: Double? { SystemMetricsFormat.ratio(usedBytes.map(Double.init), totalBytes.map(Double.init)) }
}

struct SystemNetworkMetrics: Equatable {
    let downBytesPerSecond: Double?
    let upBytesPerSecond: Double?

    var downText: String { SystemMetricsFormat.bytesPerSecond(downBytesPerSecond) }
    var upText: String { SystemMetricsFormat.bytesPerSecond(upBytesPerSecond) }
}

struct SystemThermalMetrics: Equatable {
    let level: SystemThermalLevel
    let isLowPowerMode: Bool

    var levelText: String { level.title }
}

struct SystemPowerMetrics: Equatable {
    /// 没有任何内置电池（台式机 / 读不到电池）时为 false，界面显示「外接电源」。
    let hasBattery: Bool
    let chargePercent: Int?
    let isCharging: Bool
    /// 电源字典整体读失败：显示「电源状态不可用」，不猜成外接电源。
    let isAvailable: Bool

    static let unavailable = SystemPowerMetrics(hasBattery: false, chargePercent: nil, isCharging: false, isAvailable: false)

    var summaryText: String {
        guard isAvailable else { return "电源状态不可用" }
        guard hasBattery else { return "外接电源" }
        guard let chargePercent else { return "电池供电" }
        return isCharging ? "电池 \(chargePercent)% · 充电中" : "电池 \(chargePercent)%"
    }
}

struct SystemProcessEnergyMetrics: Equatable {
    /// 可读进程合计功率；nil = 能量计数器不可用或本轮无有效区间，不补 0。
    let totalWatts: Double?
    /// 本轮成功读到资源用量的进程数，页面用它说明「合计」覆盖了多大范围。
    let readableProcessCount: Int

    var totalText: String { SystemMetricsFormat.watts(totalWatts) }
}

/// 按最外层 .app 归并后的一个应用行。
struct SystemApplicationMetrics: Equatable, Identifiable {
    let id: String
    /// 展示名：来自最外层 .app 的目录名，已确认不含路径分隔符。
    let displayName: String
    let processCount: Int
    let cpuPercent: Double?
    let memoryBytes: UInt64?
    let watts: Double?

    var processCountText: String { processCount == 1 ? "1 个进程" : "\(processCount) 个进程" }
}

/// 进程卡的分段选择器。
enum SystemProcessSortKey: String, Equatable, CaseIterable {
    case cpu
    case memory
    case energy

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "内存"
        case .energy: "能耗"
        }
    }

    func value(of application: SystemApplicationMetrics) -> Double? {
        switch self {
        case .cpu: application.cpuPercent
        case .memory: application.memoryBytes.map(Double.init)
        case .energy: application.watts
        }
    }

    func valueText(of application: SystemApplicationMetrics) -> String {
        switch self {
        case .cpu: SystemMetricsFormat.percentOneDigit(application.cpuPercent)
        case .memory: SystemMetricsFormat.bytes(application.memoryBytes)
        case .energy: SystemMetricsFormat.watts(application.watts)
        }
    }
}

/// 一次完整采样。任一维度读失败只让那一格显示占位符，整页不空白。
struct SystemMetricsSnapshot: Equatable {
    let sampledAt: Date
    let cpu: SystemCPUMetrics
    let memory: SystemMemoryMetrics
    let disk: SystemDiskMetrics
    let network: SystemNetworkMetrics
    let thermal: SystemThermalMetrics
    let power: SystemPowerMetrics
    let processEnergy: SystemProcessEnergyMetrics
    /// CPU / 内存 / 能耗三个 Top 5 的并集，界面再按当前选择排序取前 5。
    let applications: [SystemApplicationMetrics]
    /// 一次提示就够：哪一类读数本机拿不到，不逐格铺错误文案。
    let note: String?
}

/// 纯计算集合：CPU tick 增量、内存公式、磁盘公式、网络回绕、能耗瓦数、
/// 进程归并、Top 5 并集与稳定排序、格式化。全部不碰系统调用，便于自检。
enum SystemMetricsLogic {
    /// 32 位计数器回绕一次的最大值；网卡计数用 UInt32，回绕后差值会变成一个巨大负数。
    static let networkCounterWrap = UInt64(1) << 32

    // MARK: CPU

    /// 四个状态（user / system / nice / idle）的 tick 累加值。
    struct CPUTicks: Equatable {
        var user: UInt64 = 0
        var system: UInt64 = 0
        var nice: UInt64 = 0
        var idle: UInt64 = 0

        var busy: UInt64 { user &+ system &+ nice }
        var total: UInt64 { busy &+ idle }

        /// 多核相加：饱和运算，长时间运行的计数器不怕溢出成负数。
        static func + (lhs: CPUTicks, rhs: CPUTicks) -> CPUTicks {
            var result = lhs
            result.user = result.user &+ rhs.user
            result.system = result.system &+ rhs.system
            result.nice = result.nice &+ rhs.nice
            result.idle = result.idle &+ rhs.idle
            return result
        }
    }

    /// 用两次采样的差值算使用率：瞬时 tick 数没有意义，只有区间内的占比可信。
    static func cpuUsedPercent(previous: CPUTicks, current: CPUTicks) -> Double? {
        let busyDelta = current.busy >= previous.busy ? current.busy - previous.busy : 0
        let totalDelta = current.total >= previous.total ? current.total - previous.total : 0
        guard totalDelta > 0 else { return nil }
        return min(100, max(0, Double(busyDelta) / Double(totalDelta) * 100))
    }

    /// 把所有核心的 busy 与 idle 各自相加，得到一个跨核总占比（0–100）。
    /// 基线不再单独传：核心数变化（睡眠唤醒、CPU 上下线）会让两次不可比，直接返回 nil。
    static func cpuUsedPercent(previous: [CPUTicks], current: [CPUTicks]) -> Double? {
        guard previous.count == current.count, !current.isEmpty else { return nil }
        return cpuUsedPercent(previous: previous.reduce(into: CPUTicks()) { $0 = $0 + $1 },
                              current: current.reduce(into: CPUTicks()) { $0 = $0 + $1 })
    }

    /// 单个进程的 CPU 占用：`ri_user_time + ri_system_time` 的差值除以实际间隔，
    /// 单核满载算 100%，多线程应用可以超过 100%（与活动监视器同一口径）。
    static func cpuPercent(deltaNanoseconds: UInt64, elapsed: TimeInterval) -> Double {
        guard elapsed > 0 else { return 0 }
        return max(0, Double(deltaNanoseconds) / 1_000_000_000 / elapsed * 100)
    }

    // MARK: 内存

    /// 已用内存 = 总内存 −（空闲页 + 非活跃页 + 投机页）× 页大小，与活动监视器
    /// 「已使用内存 = 应用内存 + 联动 + 已压缩」同口径：非活跃与投机算可回收缓存，
    /// 剩下的就是活跃页、联动页与压缩池；压缩页只存在于压缩池，不会被再减一次。
    /// 结果强制落在 0…totalBytes，页计数异常时宁可显示满也不给负数。
    static func memoryUsedBytes(free: UInt64, inactive: UInt64, speculative: UInt64,
                                pageSize: UInt64, totalBytes: UInt64) -> UInt64 {
        let cachedBytes = (free &+ inactive &+ speculative) &* pageSize
        return cachedBytes >= totalBytes ? 0 : totalBytes - cachedBytes
    }

    // MARK: 磁盘

    /// total = 块数 × 块大小；free 用 `f_bavail`（普通用户真正可写的量），
    /// 已用即 total − free，包含本地快照等系统占用。
    static func diskUsage(blockCount: UInt64, availableBlockCount: UInt64, blockSize: UInt64) -> (used: UInt64, total: UInt64)? {
        let total = blockCount &* blockSize
        guard total > 0 else { return nil }
        let free = availableBlockCount &* blockSize
        return (total > free ? total - free : 0, total)
    }

    // MARK: 网络

    /// 32 位计数器差值：小于上次读数按回绕一次处理；正好相等视为没有流量。
    static func networkDelta(current: UInt64, previous: UInt64) -> UInt64 {
        current >= previous ? current - previous : (networkCounterWrap - previous) + current
    }

    /// 速率 = 差值 ÷ 实际间隔。间隔不合法或算出荒谬速率（计数器被清零）时返回 nil。
    static func networkBytesPerSecond(current: UInt64, previous: UInt64, elapsed: TimeInterval) -> Double? {
        guard elapsedIsValid(elapsed) else { return nil }
        let delta = networkDelta(current: current, previous: previous)
        let rate = Double(delta) / elapsed
        // 回绕之外的清零会算出天文数字；本机最宽的链路也到不了 10 GB/s。
        guard rate <= 10_000_000_000 else { return nil }
        return rate
    }

    // MARK: 进程能耗

    /// `ri_energy_nj` 是累计纳焦：差值除以实际间隔就是这一轮的瓦数。
    /// 间隔不合法时返回 nil，让界面显示「—」而不是 0 W。
    static func watts(energyDeltaNanojoules: UInt64, elapsed: TimeInterval) -> Double? {
        guard elapsedIsValid(elapsed) else { return nil }
        return Double(energyDeltaNanojoules) / 1_000_000_000 / elapsed
    }

    /// 单个进程能量计数器只增不减；回退说明进程换过（PID 复用）或计数器重置。
    static func energyDelta(current: UInt64, previous: UInt64) -> UInt64? {
        current >= previous ? current - previous : nil
    }

    /// 采样间隔的合法区间：≤0 是时钟异常，>10 秒多半是睡眠唤醒，都要重建基线而不是给速率。
    static func elapsedIsValid(_ elapsed: TimeInterval) -> Bool {
        elapsed > 0 && elapsed <= 10
    }

    // MARK: 进程归并

    /// 取路径里最外层 `.app` 的目录名作为应用名；没有 `.app`（守护进程、命令行工具）
    /// 时退回进程名。返回值保证不含任何路径片段，调用方可以安全显示。
    static func applicationName(forPath path: String, processName: String) -> String {
        let fallback = sanitizeDisplayName(processName)
        guard path.contains("/") else { return sanitizeDisplayName(processName) }
        for component in path.split(separator: "/", omittingEmptySubsequences: true) {
            guard component.hasSuffix(".app") else { continue }
            let name = sanitizeDisplayName(String(component.dropLast(4)))
            // 最外层 .app 才是「应用」：内部 Frameworks / XPC Services 里的 .app 归并进同一个名字。
            return name == "未知应用" ? fallback : name
        }
        return fallback
    }

    /// 显示名兜底脱敏：砍掉任何路径形状、限长，空串换成占位名。
    static func sanitizeDisplayName(_ raw: String) -> String {
        let cleaned = raw
            .split(separator: "/")
            .last
            .map(String.init)?
            .replacingOccurrences(of: "\u{0}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !cleaned.isEmpty else { return "未知应用" }
        return String(cleaned.prefix(28))
    }

    // MARK: 排序与 Top 5

    /// 稳定排序：当前指标缺值的排最后，同值按显示名、再按标识，保证两次采样的顺序一致。
    static func sortedApplications(_ applications: [SystemApplicationMetrics],
                                  by key: SystemProcessSortKey) -> [SystemApplicationMetrics] {
        applications.sorted { lhs, rhs in
            switch (key.value(of: lhs), key.value(of: rhs)) {
            case (nil, nil): return lhs.displayName == rhs.displayName ? lhs.id < rhs.id : lhs.displayName < rhs.displayName
            case (nil, _?): return false
            case (_?, nil): return true
            case let (left?, right?):
                if left == right {
                    return lhs.displayName == rhs.displayName ? lhs.id < rhs.id : lhs.displayName < rhs.displayName
                }
                return left > right
            }
        }
    }

    /// 快照里放的是三个维度各自 Top N 的并集：UI 换排序键时不用重采。
    static func topApplications(_ applications: [SystemApplicationMetrics], limit: Int = 5) -> [SystemApplicationMetrics] {
        guard limit > 0 else { return [] }
        var seen = Set<String>()
        var picked: [SystemApplicationMetrics] = []
        for key in SystemProcessSortKey.allCases {
            for application in sortedApplications(applications, by: key).prefix(limit) where !seen.contains(application.id) {
                seen.insert(application.id)
                picked.append(application)
            }
        }
        return picked
    }

    // MARK: 展示

    /// 三个读数各自的「取不到」是常态（首次采样、无权限、机器无该传感器），
    /// 合成一条简短提示，避免每个格子都挂一句错误。
    static func partialNote(missingCount: Int) -> String? {
        guard missingCount > 0 else { return nil }
        return missingCount == 1 ? "有一项读数本机暂时取不到" : "有 \(missingCount) 项读数本机暂时取不到"
    }

    /// 文案红线：任何展示字符串都不能带绝对路径形状。
    static func containsAbsolutePath(_ text: String) -> Bool {
        text.contains("/Users/") || text.contains("/Volumes/") || text.contains("/private/var/") || text.contains("~/")
    }
}
