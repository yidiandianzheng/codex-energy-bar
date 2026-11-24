import Foundation

/// 「系统」页数据内核回归：CPU tick 增量、内存 / 磁盘公式、网络回绕、能耗瓦数、
/// 进程归并、Top 5 并集与稳定排序、缺值格式化、脱敏。
/// 只依赖 Foundation + SystemMetricsModels.swift，既能挂进 App 的 --self-test，
/// 也能由 scripts/test-system.sh 独立编译运行。
enum SystemMetricsSelfTest {
    private static func check(_ condition: @autoclosure () -> Bool, _ message: String, into failures: inout [String]) {
        if !condition() { failures.append(message) }
    }

    static func check(into failures: inout [String]) {
        checkCPU(into: &failures)
        checkMemory(into: &failures)
        checkDisk(into: &failures)
        checkNetwork(into: &failures)
        checkEnergy(into: &failures)
        checkGrouping(into: &failures)
        checkRanking(into: &failures)
        checkFormatting(into: &failures)
        checkRedaction(into: &failures)
    }

    // MARK: CPU

    private static func checkCPU(into failures: inout [String]) {
        let previous = SystemMetricsLogic.CPUTicks(user: 100, system: 50, nice: 0, idle: 850)
        // 忙碌 tick 前进 100、总 tick 前进 200 → 50%。
        let current = SystemMetricsLogic.CPUTicks(user: 180, system: 70, nice: 0, idle: 950)
        let percent = SystemMetricsLogic.cpuUsedPercent(previous: previous, current: current)
        check(abs((percent ?? 0) - 50) < 0.001, "cpu percent should come from tick deltas", into: &failures)

        // 计数器回退（不该发生，但绝不能算出负数）。
        let regressed = SystemMetricsLogic.cpuUsedPercent(previous: current, current: previous)
        check(regressed == nil || regressed! >= 0, "cpu percent must never be negative", into: &failures)

        // 没有任何推进：睡眠中或读数是旧值，宁可不给数字。
        check(SystemMetricsLogic.cpuUsedPercent(previous: current, current: current) == nil,
              "a stalled counter must not produce a rate", into: &failures)

        let cores = [previous, previous.addingTicks(busy: 40, idle: 60)]
        let nextCores = [current, current.addingTicks(busy: 40, idle: 60)]
        check(SystemMetricsLogic.cpuUsedPercent(previous: cores, current: nextCores) != nil,
              "multi-core ticks should aggregate into one rate", into: &failures)
        // CPU 上下线会让两次核心数不同，这一轮速率作废。
        check(SystemMetricsLogic.cpuUsedPercent(previous: cores, current: [current]) == nil,
              "core count change must invalidate the rate", into: &failures)
        check(SystemMetricsLogic.cpuUsedPercent(previous: [SystemMetricsLogic.CPUTicks](), current: []) == nil,
              "an empty core list must not produce a rate", into: &failures)

        // 单进程口径：两秒里用满一核 = 100%，多线程可以超过 100%。
        check(abs(SystemMetricsLogic.cpuPercent(deltaNanoseconds: 2_000_000_000, elapsed: 2) - 100) < 0.001,
              "one full core over two seconds is 100%", into: &failures)
        check(abs(SystemMetricsLogic.cpuPercent(deltaNanoseconds: 4_000_000_000, elapsed: 2) - 200) < 0.001,
              "multi-threaded process may exceed a single core", into: &failures)
        check(SystemMetricsLogic.cpuPercent(deltaNanoseconds: 1_000, elapsed: 0) == 0,
              "zero elapsed must not divide", into: &failures)

        check(SystemMetricsLogic.elapsedIsValid(2), "the 2 s cadence is a valid interval", into: &failures)
        check(!SystemMetricsLogic.elapsedIsValid(0), "zero interval is invalid", into: &failures)
        check(!SystemMetricsLogic.elapsedIsValid(-1), "negative interval is invalid", into: &failures)
        check(SystemMetricsLogic.elapsedIsValid(10), "ten seconds is still usable", into: &failures)
        check(!SystemMetricsLogic.elapsedIsValid(10.5),
              "a long gap means sleep/wake: rebuild the baseline instead", into: &failures)
    }

    // MARK: 内存 / 磁盘

    private static func checkMemory(into failures: inout [String]) {
        let pageSize: UInt64 = 16_384
        let total: UInt64 = 16 * 1_000_000_000
        // 空闲 + 非活跃 + 投机 = 可回收缓存，其余算已用。
        let used = SystemMetricsLogic.memoryUsedBytes(free: 100_000, inactive: 200_000, speculative: 50_000,
                                                      pageSize: pageSize, totalBytes: total)
        let expected = total - 350_000 * pageSize
        check(used == expected, "memory used must exclude reclaimable pages", into: &failures)
        check(used > 0 && used < total, "memory used must stay inside 0…total", into: &failures)

        // 缓存页超过总量（计数器抖动 / 外部内存压力）时收敛到 0，不给下溢的巨值。
        let overflow = SystemMetricsLogic.memoryUsedBytes(free: UInt64.max / 2, inactive: UInt64.max / 2, speculative: 0,
                                                          pageSize: pageSize, totalBytes: total)
        check(overflow == 0, "page overflow must clamp to zero, never wrap", into: &failures)
        check(SystemMetricsLogic.memoryUsedBytes(free: 0, inactive: 0, speculative: 0, pageSize: pageSize, totalBytes: total) == total,
              "no reclaimable pages means fully used", into: &failures)
    }

    private static func checkDisk(into failures: inout [String]) {
        let blockSize: UInt64 = 4096
        guard let usage = SystemMetricsLogic.diskUsage(blockCount: 1_000_000, availableBlockCount: 250_000, blockSize: blockSize) else {
            failures.append("disk usage should be computable")
            return
        }
        check(usage.total == 1_000_000 * blockSize, "total = blocks * bsize", into: &failures)
        check(usage.used == 750_000 * blockSize, "used = total - available blocks", into: &failures)
        check(SystemMetricsLogic.diskUsage(blockCount: 0, availableBlockCount: 0, blockSize: blockSize) == nil,
              "a zero-sized volume is unreadable, not '0 used'", into: &failures)
        // 快照 / purgeable 空间可能让可用块数大于总块数，已用只能收敛到 0。
        if let flipped = SystemMetricsLogic.diskUsage(blockCount: 100, availableBlockCount: 200, blockSize: blockSize) {
            check(flipped.used == 0, "used must never wrap when free exceeds total", into: &failures)
        } else {
            failures.append("flipped disk values should still compute")
        }
    }

    // MARK: 网络

    private static func checkNetwork(into failures: inout [String]) {
        check(SystemMetricsLogic.networkDelta(current: 5_000, previous: 1_000) == 4_000,
              "normal counter delta", into: &failures)
        check(SystemMetricsLogic.networkDelta(current: 0, previous: 0) == 0,
              "no traffic is a real zero, not a missing value", into: &failures)
        // 32 位计数器回绕：上次 4,294,967,200，本次 1,000 → 差值 9,294…不是负数。
        let nearWrap = UInt64(4_294_967_296) - 96
        check(SystemMetricsLogic.networkDelta(current: 1_000, previous: nearWrap) == 1_096,
              "counter wrap must be corrected once", into: &failures)

        check(SystemMetricsLogic.networkBytesPerSecond(current: 4_000, previous: 1_000, elapsed: 2) == 1_500,
              "rate = delta / elapsed", into: &failures)
        check(SystemMetricsLogic.networkBytesPerSecond(current: 4_000, previous: 1_000, elapsed: 0) == nil,
              "invalid elapsed must yield nil", into: &failures)
        check(SystemMetricsLogic.networkBytesPerSecond(current: 4_000, previous: 1_000, elapsed: 11) == nil,
              "stale baseline must yield nil", into: &failures)
        // 计数器被清零（接口重建）会得到一次巨大的差值：当作不可信，不画假峰值。
        check(SystemMetricsLogic.networkBytesPerSecond(current: UInt64.max - 1, previous: 10, elapsed: 2) == nil,
              "implausible rate after a counter reset must yield nil", into: &failures)
    }

    // MARK: 能耗

    private static func checkEnergy(into failures: inout [String]) {
        // 2 秒用了 4 纳焦×10⁹ = 4 J → 2 W。
        let watts = SystemMetricsLogic.watts(energyDeltaNanojoules: 2_000_000_000, elapsed: 2)
        check(abs((watts ?? 0) - 1) < 0.001, "nanojoule delta must convert to watts", into: &failures)
        check(SystemMetricsLogic.watts(energyDeltaNanojoules: 1_000, elapsed: 0) == nil,
              "no elapsed means no wattage", into: &failures)
        check(SystemMetricsLogic.energyDelta(current: 10, previous: 5) == 5, "energy counter advances", into: &failures)
        check(SystemMetricsLogic.energyDelta(current: 5, previous: 10) == nil,
              "PID reuse must reset the energy baseline instead of reporting a delta", into: &failures)
    }

    // MARK: 进程归并

    private static func checkGrouping(into failures: inout [String]) {
        check(SystemMetricsLogic.applicationName(forPath: "/Applications/Safari.app/Contents/MacOS/Safari",
                                                 processName: "Safari") == "Safari",
              "outermost .app gives the application name", into: &failures)
        // 框架与 XPC 助手里的 .app 归并到宿主应用，不能各列一行。
        check(SystemMetricsLogic.applicationName(forPath: "/Applications/Foo.app/Contents/Frameworks/Bar Helper.app/Contents/MacOS/Bar Helper",
                                                 processName: "Bar Helper") == "Foo",
              "nested .app must merge into the outer application", into: &failures)
        check(SystemMetricsLogic.applicationName(forPath: "/usr/sbin/cfprefsd", processName: "cfprefsd") == "cfprefsd",
              "daemons without .app fall back to the process name", into: &failures)
        check(SystemMetricsLogic.applicationName(forPath: "", processName: "") == "未知应用",
              "an unnamed process still gets a placeholder", into: &failures)
        let leaked = SystemMetricsLogic.applicationName(forPath: "/Users/example/Desktop/My Tool.app/Contents/MacOS/x",
                                                        processName: "x")
        check(leaked == "My Tool", "name keeps its spaces but drops the path", into: &failures)
        check(!SystemMetricsLogic.containsAbsolutePath(leaked), "derived names must never look like a path", into: &failures)
        check(SystemMetricsLogic.sanitizeDisplayName(String(repeating: "长", count: 60)).count == 28,
              "display names are capped so the row never grows", into: &failures)
        check(SystemMetricsLogic.sanitizeDisplayName("/Users/x/App.app").contains("/") == false,
              "sanitize must strip any path shape", into: &failures)
    }

    // MARK: 排序与 Top 5

    private static func checkRanking(into failures: inout [String]) {
        let applications: [SystemApplicationMetrics] = (1...12).map { index in
            SystemApplicationMetrics(id: "app\(index)", displayName: "应用\(index)", processCount: index,
                                     cpuPercent: index.isMultiple(of: 3) ? nil : Double(index),
                                     memoryBytes: index.isMultiple(of: 4) ? nil : UInt64(index) * 1_000_000,
                                     watts: index.isMultiple(of: 5) ? nil : Double(index) / 10)
        }
        let top = SystemMetricsLogic.topApplications(applications)
        check(top.count > 5 && top.count <= 15, "the snapshot carries the union of three top-5 lists", into: &failures)
        check(Set(top.map(\.id)).count == top.count, "the union must deduplicate", into: &failures)
        let byCPU = SystemMetricsLogic.sortedApplications(top, by: .cpu)
        let values = byCPU.compactMap(\.cpuPercent)
        check(values == values.sorted(by: >), "cpu ordering is descending", into: &failures)
        check(byCPU.last.map { $0.cpuPercent == nil } ?? true, "missing values sort last", into: &failures)
        check(SystemMetricsLogic.topApplications(applications, limit: 0).isEmpty,
              "a zero limit yields no rows instead of the full list", into: &failures)

        // 同值必须按名字稳定排序，否则 2 秒一次会看到行来回跳。
        let tied = [SystemApplicationMetrics(id: "b", displayName: "B", processCount: 1, cpuPercent: 5, memoryBytes: 5, watts: 5),
                    SystemApplicationMetrics(id: "a", displayName: "A", processCount: 1, cpuPercent: 5, memoryBytes: 5, watts: 5)]
        check(SystemMetricsLogic.sortedApplications(tied, by: .cpu).map(\.id) == ["a", "b"],
              "equal values fall back to the name", into: &failures)
        check(SystemMetricsLogic.sortedApplications(tied.reversed(), by: .cpu).map(\.id) == ["a", "b"],
              "the order must not depend on input order", into: &failures)
    }

    // MARK: 格式化

    private static func checkFormatting(into failures: inout [String]) {
        check(SystemMetricsFormat.percent(nil) == SystemMetricsFormat.unavailableText, "nil percent shows the placeholder", into: &failures)
        check(SystemMetricsFormat.percent(62.4) == "62%", "percent rounds to whole numbers", into: &failures)
        check(SystemMetricsFormat.percentOneDigit(62.44) == "62.4%", "process cpu keeps one decimal", into: &failures)
        check(SystemMetricsFormat.bytes(nil) == SystemMetricsFormat.unavailableText, "nil bytes shows the placeholder", into: &failures)
        check(SystemMetricsFormat.bytes(8 * 1_000_000_000) == "8 GB", "gigabytes drop the trailing .0", into: &failures)
        check(SystemMetricsFormat.bytes(1_500_000_000) == "1.5 GB", "gigabytes keep one decimal", into: &failures)
        check(SystemMetricsFormat.bytes(512 * 1_000_000) == "512 MB", "megabytes", into: &failures)
        check(SystemMetricsFormat.bytes(999) == "999 B", "bytes", into: &failures)
        check(SystemMetricsFormat.bytesPerSecond(nil) == SystemMetricsFormat.unavailableText, "nil rate shows the placeholder", into: &failures)
        check(SystemMetricsFormat.bytesPerSecond(0) == "0 B/s", "an idle link reads as zero, not missing", into: &failures)
        check(SystemMetricsFormat.bytesPerSecond(3_400_000) == "3.4 MB/s", "rate units adapt", into: &failures)
        check(SystemMetricsFormat.watts(nil) == SystemMetricsFormat.unavailableText, "nil wattage shows the placeholder, never 0 W", into: &failures)
        check(SystemMetricsFormat.watts(2.0) == "2 W", "whole watts", into: &failures)
        check(SystemMetricsFormat.watts(0.034) == "34 mW", "sub-watt shows milliwatts", into: &failures)
        check(SystemMetricsFormat.load(nil) == SystemMetricsFormat.unavailableText, "nil load shows the placeholder", into: &failures)
        check(SystemMetricsFormat.load(2.5) == "2.50", "load keeps two decimals", into: &failures)
        check(SystemMetricsLogic.partialNote(missingCount: 0) == nil, "a complete reading needs no note", into: &failures)
        check(SystemMetricsLogic.partialNote(missingCount: 1) == "有一项读数本机暂时取不到", "single missing note", into: &failures)
        check((SystemMetricsLogic.partialNote(missingCount: 3) ?? "").contains("3"), "counted note", into: &failures)
    }

    // MARK: 脱敏

    private static func checkRedaction(into failures: inout [String]) {
        let sample = SystemApplicationMetrics(id: "com.example.tool", displayName: "示例工具", processCount: 3,
                                              cpuPercent: 12.5, memoryBytes: 2_000_000_000, watts: 0.8)
        let texts = [sample.displayName, sample.processCountText,
                     SystemProcessSortKey.cpu.valueText(of: sample),
                     SystemProcessSortKey.memory.valueText(of: sample),
                     SystemProcessSortKey.energy.valueText(of: sample),
                     SystemPowerMetrics.unavailable.summaryText,
                     SystemPowerMetrics(hasBattery: true, chargePercent: 75, isCharging: false, isAvailable: true).summaryText,
                     SystemThermalLevel.serious.title, SystemThermalLevel.unavailable.accessibilityText]
        for text in texts {
            check(!SystemMetricsLogic.containsAbsolutePath(text), "display text must hide absolute paths: \(text)", into: &failures)
            check(!text.contains("/Applications/"), "display text must hide application paths", into: &failures)
        }
        check(SystemThermalLevel.allCases.map(\.title).joined().contains("°") == false,
              "thermal levels must never look like degrees", into: &failures)
        check(SystemCPUMetrics.unavailable.usageText == SystemMetricsFormat.unavailableText,
              "unavailable cpu renders the placeholder", into: &failures)
        check(SystemCPUMetrics(usedPercent: 10, totalCoreCount: 10, activeCoreCount: 10, load1Minute: nil).coreCountText == "10 核",
              "equal active/total cores shows only the total", into: &failures)
        check(SystemCPUMetrics(usedPercent: 10, totalCoreCount: 10, activeCoreCount: 6, load1Minute: nil).coreCountText.contains("6"),
              "throttled cores are shown", into: &failures)
        check(SystemProcessEnergyMetrics(totalWatts: nil, readableProcessCount: 0).totalText == SystemMetricsFormat.unavailableText,
              "unreadable energy must not read as 0 W", into: &failures)
    }
}

private extension SystemMetricsLogic.CPUTicks {
    func addingTicks(busy: UInt64, idle: UInt64) -> SystemMetricsLogic.CPUTicks {
        var copy = self
        copy.user = copy.user &+ busy
        copy.idle = copy.idle &+ idle
        return copy
    }
}
