import Foundation

// 独立回归入口：由 scripts/test-system.sh 复制成 main.swift 后，与系统指标模块一起用 swiftc 编译。
// 输出只有 PASS / FAIL 与断言名：不打印真实进程名、路径、PID 或用户名。
var failures: [String] = []
SystemMetricsSelfTest.check(into: &failures)
for failure in failures { print("FAIL logic: \(failure)") }
print(failures.isEmpty ? "PASS system metrics logic self-test" : "FAIL system metrics logic self-test (\(failures.count) assertions)")

// 真机采样冒烟测：只验证「读到的是合理数值、标签里没有路径」。
// 别人机器上的具体读数本来就该不同，这里不断言大小。
var sampling: [String] = []
var received: SystemMetricsSnapshot?
let sampler = SystemMetricsSampler()
sampler.onSnapshot = { snapshot in received = snapshot }
sampler.start()
// 首轮只建基线，0.5 秒后补一次；最多等 10 秒，期间跑主循环让回调落地。
for _ in 0..<40 where received == nil {
    RunLoop.main.run(until: Date().addingTimeInterval(0.25))
}
sampler.shutdown()
RunLoop.main.run(until: Date().addingTimeInterval(0.3))

if let snapshot = received {
    if let percent = snapshot.cpu.usedPercent, !(0...100).contains(percent) { sampling.append("cpu percent out of range") }
    if snapshot.cpu.totalCoreCount.map({ $0 < 1 }) == true { sampling.append("cpu core count is empty") }
    if let used = snapshot.memory.usedBytes, let total = snapshot.memory.totalBytes, used > total {
        sampling.append("memory used exceeds total")
    }
    if let used = snapshot.disk.usedBytes, let total = snapshot.disk.totalBytes, used > total || total == 0 {
        sampling.append("disk used outside 0…total")
    }
    if snapshot.network.downBytesPerSecond.map({ $0 < 0 }) == true { sampling.append("negative download rate") }
    if snapshot.network.upBytesPerSecond.map({ $0 < 0 }) == true { sampling.append("negative upload rate") }
    if snapshot.processEnergy.totalWatts.map({ $0 < 0 }) == true { sampling.append("negative wattage") }
    if snapshot.processEnergy.readableProcessCount <= 1 { sampling.append("process list looks unreadable") }
    if snapshot.applications.isEmpty { sampling.append("no application rows after a full pass") }
    if snapshot.applications.count > SystemMetricsSampler.topApplicationLimit * 3 {
        sampling.append("top-5 union exceeded its cap")
    }
    for application in snapshot.applications {
        if application.displayName.contains("/") { sampling.append("application label contains a path") }
        if SystemMetricsLogic.containsAbsolutePath(application.displayName) { sampling.append("application label looks absolute") }
        if application.processCount < 1 { sampling.append("application row without a process") }
        if application.cpuPercent.map({ $0 < 0 || $0.isNaN }) == true { sampling.append("negative application cpu") }
        if application.memoryBytes == nil { sampling.append("application without memory reading") }
    }
    let labels = [snapshot.cpu.usageText, snapshot.cpu.coreCountText, snapshot.cpu.loadText,
                  snapshot.memory.usedText, snapshot.memory.totalText, snapshot.disk.usedText, snapshot.disk.totalText,
                  snapshot.network.downText, snapshot.network.upText, snapshot.processEnergy.totalText,
                  snapshot.power.summaryText, snapshot.thermal.levelText] + (snapshot.note.map { [$0] } ?? [])
    for label in labels where SystemMetricsLogic.containsAbsolutePath(label) { sampling.append("a formatted label contains a path") }
} else {
    sampling.append("no snapshot arrived within ten seconds")
}

for failure in sampling { print("FAIL sampling: \(failure)") }
print(sampling.isEmpty ? "PASS live sampling sanity (values in range, labels free of paths)" : "FAIL live sampling (\(sampling.count) checks)")

if !failures.isEmpty || !sampling.isEmpty { exit(1) }
