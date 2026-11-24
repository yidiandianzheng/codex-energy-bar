import Foundation
import IOKit.ps

/// 「系统」页的只读采样器：一次采样本机 CPU / 内存 / 磁盘 / 网络 / 热压 / 进程能耗。
///
/// 边界（与隐私说明一致）：
/// - 只调用公开的 Darwin 与 IOKit 电源接口，不 shell out、不联网、不落盘、不需要 root；
/// - 进程路径与 `proc_name` 只用来派生显示名，派生结果之外不保留、不打印、不进快照；
/// - 只在系统页可见时运行；`start()` / `stop()` 幂等，停掉后不保留任何基线。
final class SystemMetricsSampler {
    /// 页面可见时的采样节奏：2 秒。低占用优先于数值平滑。
    static let samplingInterval: TimeInterval = 2
    /// 首轮只建基线（没有区间就算不出速率），半秒后补一次真读数。
    static let baselineFollowUpInterval: TimeInterval = 0.5
    static let topApplicationLimit = 5

    /// 快照回主线程发布；调用方（EnergyStore）负责只在页面可见时接受。
    var onSnapshot: ((SystemMetricsSnapshot) -> Void)?

    /// 进程身份：PID 会被复用，配上启动时刻才不会把新进程接在旧基线上。
    struct ProcessIdentity: Hashable {
        let pid: Int32
        let startAbsTime: UInt64
    }

    private struct ProcessBaseline {
        let cpuNanoseconds: UInt64
        let energyNanojoules: UInt64
    }

    private struct NetworkCounters {
        var inBytes = UInt64(0)
        var outBytes = UInt64(0)
        var sawInterface = false
    }

    private struct ApplicationAggregate {
        var processCount = 0
        var cpuPercent: Double?
        var memoryBytes: UInt64?
        var energyDeltaNanojoules: UInt64 = 0
        var hasEnergySample = false
    }

    private let queue = DispatchQueue(label: "com.compute-ring.system-metrics", qos: .utility)
    private var isRunning = false
    private var isSampling = false
    private var previousCPUTicks: [SystemMetricsLogic.CPUTicks] = []
    private var previousNetwork: NetworkCounters?
    private var previousProcessBaselines: [ProcessIdentity: ProcessBaseline] = [:]
    private var displayNameByIdentity: [ProcessIdentity: String] = [:]
    private var displayNameByPath: [String: String] = [:]
    private var lastSampledAt: Date?

    // MARK: 生命周期

    /// 进入系统页或面板重新显示。首轮只建基线，半秒后就有真读数。
    func start() {
        queue.async {
            guard !self.isRunning else { return }
            self.isRunning = true
            self.schedule(after: 0)
        }
    }

    /// 离开系统页或面板隐藏：立刻停表，进程列表这类昂贵读取不再执行。
    func stop() {
        queue.async {
            self.isRunning = false
        }
    }

    /// 退出应用：除了停表还丢掉全部基线与缓存。
    func shutdown() {
        queue.async {
            self.isRunning = false
            self.isSampling = false
            self.resetBaselines()
        }
    }

    private func schedule(after delay: TimeInterval) {
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.tick()
        }
    }

    private func tick() {
        guard isRunning else { return }
        // 上一轮还没返回就跳过本轮，绝不让两次进程遍历重叠。
        guard !isSampling else {
            schedule(after: Self.samplingInterval)
            return
        }
        isSampling = true
        let outcome = autoreleasepool { sample(now: Date()) }
        isSampling = false
        guard isRunning else { return }
        switch outcome {
        case .snapshot(let snapshot):
            DispatchQueue.main.async { [weak self] in self?.onSnapshot?(snapshot) }
            schedule(after: Self.samplingInterval)
        case .baselineOnly:
            schedule(after: Self.baselineFollowUpInterval)
        }
    }

    private enum SampleOutcome {
        case snapshot(SystemMetricsSnapshot)
        /// 只建立了基线：这一轮没有速率，界面继续显示「采样中…」。
        case baselineOnly
    }

    private func resetBaselines() {
        previousCPUTicks = []
        previousNetwork = nil
        previousProcessBaselines = [:]
        displayNameByIdentity = [:]
        displayNameByPath = [:]
        lastSampledAt = nil
    }

    // MARK: 一次采样

    private func sample(now: Date) -> SampleOutcome {
        let elapsed = lastSampledAt.map { now.timeIntervalSince($0) } ?? 0
        // ≤0 是时钟异常，>10 秒多半是睡眠唤醒：两种都重建基线，这一轮不给速率。
        let ratesValid = lastSampledAt != nil && SystemMetricsLogic.elapsedIsValid(elapsed)
        let hadProcessBaseline = !previousProcessBaselines.isEmpty

        let cpuTicks = readCPUTicks()
        let cpuBaseline = previousCPUTicks
        previousCPUTicks = cpuTicks
        let cpu = SystemCPUMetrics(
            usedPercent: ratesValid ? SystemMetricsLogic.cpuUsedPercent(previous: cpuBaseline, current: cpuTicks) : nil,
            totalCoreCount: coreCount(ProcessInfo.processInfo.processorCount),
            activeCoreCount: coreCount(ProcessInfo.processInfo.activeProcessorCount),
            load1Minute: readLoadAverage()
        )

        let memory = readMemory()
        let disk = readDisk()
        let network = readNetwork(elapsed: ratesValid ? elapsed : nil)
        let processes = readProcesses(elapsed: ratesValid && hadProcessBaseline ? elapsed : nil)
        lastSampledAt = now

        guard ratesValid, hadProcessBaseline else { return .baselineOnly }

        let thermal = SystemThermalMetrics(level: thermalLevel(),
                                           isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
        let power = readPower()

        var missing = 0
        if cpu.usedPercent == nil { missing += 1 }
        if memory.usedBytes == nil { missing += 1 }
        if disk.usedBytes == nil { missing += 1 }
        if network.downBytesPerSecond == nil && network.upBytesPerSecond == nil { missing += 1 }
        if processes.energy.totalWatts == nil { missing += 1 }
        if !power.isAvailable { missing += 1 }

        return .snapshot(SystemMetricsSnapshot(sampledAt: now,
                                               cpu: cpu,
                                               memory: memory,
                                               disk: disk,
                                               network: network,
                                               thermal: thermal,
                                               power: power,
                                               processEnergy: processes.energy,
                                               applications: processes.applications,
                                               note: SystemMetricsLogic.partialNote(missingCount: missing)))
    }

    private func coreCount(_ value: Int) -> Int? { value > 0 ? value : nil }

    // MARK: CPU

    /// 一次读所有核心的四态 tick；核心数变化（睡眠唤醒）时长度不同，速率自然作废。
    private func readCPUTicks() -> [SystemMetricsLogic.CPUTicks] {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else { return [] }
        // CPU_STATE_COUNT 没导出到 Swift，按 <sys/proc_info.h> 的枚举固定为 4。
        let states = 4
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.size))
        }
        guard cpuCount > 0, Int(infoCount) >= Int(cpuCount) * states else { return [] }
        return (0..<Int(cpuCount)).map { core in
            let base = core * states
            func value(_ state: Int32) -> UInt64 {
                UInt64(bitPattern: Int64(Int(info[base + Int(state)])))
            }
            return SystemMetricsLogic.CPUTicks(user: value(CPU_STATE_USER), system: value(CPU_STATE_SYSTEM),
                                               nice: value(CPU_STATE_NICE), idle: value(CPU_STATE_IDLE))
        }
    }

    private func readLoadAverage() -> Double? {
        var loads = [Double](repeating: 0, count: 3)
        guard getloadavg(&loads, 3) == 3 else { return nil }
        return loads[0]
    }

    // MARK: 内存 / 磁盘

    private func readMemory() -> SystemMemoryMetrics {
        let total = UInt64(ProcessInfo.processInfo.physicalMemory)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard result == KERN_SUCCESS, host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS, pageSize > 0 else {
            return SystemMemoryMetrics(usedBytes: nil, totalBytes: total > 0 ? total : nil)
        }
        let used = SystemMetricsLogic.memoryUsedBytes(free: UInt64(stats.free_count),
                                                      inactive: UInt64(stats.inactive_count),
                                                      speculative: UInt64(stats.speculative_count),
                                                      pageSize: UInt64(pageSize),
                                                      totalBytes: total)
        return SystemMemoryMetrics(usedBytes: used, totalBytes: total > 0 ? total : nil)
    }

    private func readDisk() -> SystemDiskMetrics {
        var stats = statfs()
        guard statfs(NSHomeDirectory(), &stats) == 0 else {
            return SystemDiskMetrics(usedBytes: nil, totalBytes: nil)
        }
        guard let usage = SystemMetricsLogic.diskUsage(blockCount: stats.f_blocks,
                                                       availableBlockCount: stats.f_bavail,
                                                       blockSize: UInt64(max(0, Int64(stats.f_bsize)))) else {
            return SystemDiskMetrics(usedBytes: nil, totalBytes: nil)
        }
        return SystemDiskMetrics(usedBytes: usage.used, totalBytes: usage.total)
    }

    // MARK: 网络

    /// 汇总所有物理网卡的收发字节（排除回环），两次差值除以实际间隔得到速率。
    /// 建立基线的那一轮只返回 nil 速率，但仍把本次累计值写进基线。
    private func readNetwork(elapsed: TimeInterval?) -> SystemNetworkMetrics {
        let counters = readInterfaceCounters()
        guard counters.sawInterface else {
            return SystemNetworkMetrics(downBytesPerSecond: nil, upBytesPerSecond: nil)
        }
        let previous = previousNetwork
        previousNetwork = counters
        guard let elapsed, let previous else {
            return SystemNetworkMetrics(downBytesPerSecond: nil, upBytesPerSecond: nil)
        }
        return SystemNetworkMetrics(
            downBytesPerSecond: SystemMetricsLogic.networkBytesPerSecond(current: counters.inBytes,
                                                                         previous: previous.inBytes, elapsed: elapsed),
            upBytesPerSecond: SystemMetricsLogic.networkBytesPerSecond(current: counters.outBytes,
                                                                       previous: previous.outBytes, elapsed: elapsed)
        )
    }

    private func readInterfaceCounters() -> NetworkCounters {
        var counters = NetworkCounters()
        var addressPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addressPointer) == 0, let first = addressPointer else { return counters }
        defer { freeifaddrs(addressPointer) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }
            guard let address = current.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  let rawName = current.pointee.ifa_name else { continue }
            // lo0 是回环：计入会把本进程自己的读写当成「网速」。
            guard String(cString: rawName) != "lo0", let data = current.pointee.ifa_data else { continue }
            let link = data.assumingMemoryBound(to: if_data.self).pointee
            counters.inBytes &+= UInt64(link.ifi_ibytes)
            counters.outBytes &+= UInt64(link.ifi_obytes)
            counters.sawInterface = true
        }
        return counters
    }

    // MARK: 热压 / 电源

    private func thermalLevel() -> SystemThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .unavailable
        }
    }

    /// 只读电源字典里的安全键：供电来源、当前 / 最大容量、是否充电。
    /// 不读序列号、型号、固件版本等字段，也不把字典本身带出去。
    private func readPower() -> SystemPowerMetrics {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return .unavailable
        }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let percent: Int?
            if let current = description[kIOPSCurrentCapacityKey] as? Int,
               let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 {
                percent = Int((Double(current) / Double(maximum) * 100).rounded())
            } else {
                percent = nil
            }
            return SystemPowerMetrics(hasBattery: true,
                                      chargePercent: percent,
                                      isCharging: description[kIOPSIsChargingKey] as? Bool ?? false,
                                      isAvailable: true)
        }
        // 电源列表里没有内置电池：桌面 Mac，稳定外接。
        return SystemPowerMetrics(hasBattery: false, chargePercent: nil, isCharging: false, isAvailable: true)
    }

    // MARK: 进程

    private struct ProcessRead {
        let energy: SystemProcessEnergyMetrics
        let applications: [SystemApplicationMetrics]
    }

    /// 遍历一次进程列表：CPU 时间、物理占用与累计能耗都来自 `proc_pid_rusage`。
    /// 读不到的进程直接跳过、不计入合计；名称按最外层 `.app` 归并。
    private func readProcesses(elapsed: TimeInterval?) -> ProcessRead {
        var baselines: [ProcessIdentity: ProcessBaseline] = [:]
        var aggregates: [String: ApplicationAggregate] = [:]
        var order: [String] = []
        var readable = 0
        var totalEnergyDelta: UInt64 = 0
        var sawEnergySample = false

        for pid in listPIDs() {
            guard let usage = readRusage(pid) else { continue }
            readable += 1
            let identity = ProcessIdentity(pid: pid, startAbsTime: usage.ri_proc_start_abstime)
            let cpuNanoseconds = usage.ri_user_time &+ usage.ri_system_time
            let memoryBytes = usage.ri_phys_footprint > 0 ? usage.ri_phys_footprint : usage.ri_resident_size
            let energy = usage.ri_energy_nj
            let previous = previousProcessBaselines[identity]
            baselines[identity] = ProcessBaseline(cpuNanoseconds: cpuNanoseconds, energyNanojoules: energy)

            let name = displayName(for: identity, pid: pid)
            var aggregate = aggregates[name] ?? ApplicationAggregate()
            if aggregate.processCount == 0 { order.append(name) }
            aggregate.processCount += 1
            aggregate.memoryBytes = (aggregate.memoryBytes ?? 0) &+ memoryBytes

            if let elapsed, let previous {
                let cpuDelta = cpuNanoseconds >= previous.cpuNanoseconds ? cpuNanoseconds - previous.cpuNanoseconds : 0
                aggregate.cpuPercent = (aggregate.cpuPercent ?? 0) + SystemMetricsLogic.cpuPercent(deltaNanoseconds: cpuDelta, elapsed: elapsed)
                // 能耗计数器回退 = 进程换过（PID 复用），这一轮该进程不计能耗。
                if let delta = SystemMetricsLogic.energyDelta(current: energy, previous: previous.energyNanojoules) {
                    aggregate.energyDeltaNanojoules &+= delta
                    aggregate.hasEnergySample = true
                    totalEnergyDelta &+= delta
                    sawEnergySample = true
                }
            }
            aggregates[name] = aggregate
        }
        // 每轮重建基线：消失的进程连同它的名称缓存一起掉出去，不会越积越多。
        previousProcessBaselines = baselines
        displayNameByIdentity = displayNameByIdentity.filter { baselines.keys.contains($0.key) }
        prunePathCache()

        let applications = order.compactMap { name -> SystemApplicationMetrics? in
            guard let aggregate = aggregates[name] else { return nil }
            return SystemApplicationMetrics(
                id: name,
                displayName: name,
                processCount: aggregate.processCount,
                cpuPercent: aggregate.cpuPercent,
                memoryBytes: aggregate.memoryBytes,
                watts: elapsed.flatMap { SystemMetricsLogic.watts(energyDeltaNanojoules: aggregate.energyDeltaNanojoules, elapsed: $0) }
                    ?? (aggregate.hasEnergySample ? 0 : nil)
            )
        }
        let totalWatts = elapsed.flatMap { seconds -> Double? in
            guard sawEnergySample else { return nil }
            return SystemMetricsLogic.watts(energyDeltaNanojoules: totalEnergyDelta, elapsed: seconds)
        }
        return ProcessRead(energy: SystemProcessEnergyMetrics(totalWatts: totalWatts, readableProcessCount: readable),
                           applications: SystemMetricsLogic.topApplications(applications, limit: Self.topApplicationLimit))
    }

    /// 路径 → 显示名只在内存里缓存这一次派生结果，路径本身不出这个函数。
    private func displayName(for identity: ProcessIdentity, pid: pid_t) -> String {
        if let cached = displayNameByIdentity[identity] { return cached }
        let name: String
        if let path = readProcessPath(pid), !path.isEmpty {
            if let cachedPath = displayNameByPath[path] {
                name = cachedPath
            } else {
                name = SystemMetricsLogic.applicationName(forPath: path, processName: readProcessName(pid) ?? "")
                displayNameByPath[path] = name
            }
        } else {
            // 没有权限的进程读不到路径（返回 0），退到 proc_name，只拿名字、永远不拿路径。
            name = SystemMetricsLogic.sanitizeDisplayName(readProcessName(pid) ?? "")
        }
        displayNameByIdentity[identity] = name
        return name
    }

    private func prunePathCache() {
        guard displayNameByPath.count > 128 else { return }
        let live = Set(displayNameByIdentity.values)
        displayNameByPath = displayNameByPath.filter { live.contains($0.value) }
    }

    private func listPIDs() -> [pid_t] {
        var capacity = 512
        while true {
            var buffer = [pid_t](repeating: 0, count: capacity)
            let bytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &buffer, Int32(buffer.count * MemoryLayout<pid_t>.size))
            guard bytes > 0 else { return [] }
            let written = Int(bytes) / MemoryLayout<pid_t>.size
            if written >= capacity {
                capacity *= 2
                continue
            }
            return Array(buffer.prefix(written)).filter { $0 > 0 }
        }
    }

    private func readRusage(_ pid: pid_t) -> rusage_info_v6? {
        var usage = rusage_info_v6()
        // C 侧的第三个形参是 `rusage_info_t *`（指向结构体缓冲区的指针），
        // Swift 里把结构体自身的地址按指针类型改写一次传进去。
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            proc_pid_rusage(pid, RUSAGE_INFO_V6, UnsafeMutablePointer<UnsafeMutableRawPointer?>(OpaquePointer(pointer)))
        }
        return result == 0 ? usage : nil
    }

    /// 路径只用于派生最外层 `.app` 名称：不返回给上层、不进快照、不打日志。
    private func readProcessPath(_ pid: pid_t) -> String? {
        // PROC_PIDPATHINFO_MAXSIZE 宏没导入 Swift，按头文件等于 4 * MAXPATHLEN。
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    private func readProcessName(_ pid: pid_t) -> String? {
        // proc_name 的缓冲长度是 2*MAXCOMNAME+1，MAXCOMNAME 没导入 Swift，按头文件取 65。
        var buffer = [CChar](repeating: 0, count: 65)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }
}
