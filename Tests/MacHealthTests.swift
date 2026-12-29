// 用 qa/mac-health/check.sh 编译。仅输出检查结果，不记录进程名称、标识和路径。
import Foundation
func snapshot(_ pressure: Int32?, _ speed: UInt64?) -> MacHealth.Snapshot {
    .init(date: .now, pressure: pressure, swap: nil, speed: speed, ranking: [], heavy: [])
}
precondition(snapshot(nil,nil).alerts.isEmpty)
precondition(snapshot(nil,nil).rows.contains("Swap 已用  —"))
precondition(snapshot(1,5_000_000_000).alerts.isEmpty)
precondition(snapshot(2,480_000_000).alerts.count == 2)
precondition(snapshot(4,nil).alerts == ["内存压力严重"])
precondition(!snapshot(1,0).slow)
func read(_ bytes: UInt64, _ seconds: UInt64, _ start: UInt64 = 1) -> MacHealth.Reading {
    .init(identity: .init(pid: 1, startAbsTime: start), bytes: bytes, cpu: seconds * 1_000_000_000)
}
var history = MacHealth.History()
func warned(_ time: Double, _ reading: MacHealth.Reading) -> Bool {
    !history.warnings([reading], now: time, ram: 400).isEmpty
}
precondition(!warned(0, read(1,0)))
precondition(!warned(30, read(1,28)))
precondition(warned(60, read(1,56)))
precondition(!warned(90, read(100,57)))
precondition(warned(120, read(100,58)))
precondition(!warned(150, read(100,59,2)))
precondition(!warned(270, read(100,200,2)))
precondition(!warned(300, read(10,200,2)))
print("PASS pressure / swap / USB / persistent usage / PID reuse / sleep gap")
let monitor = MacHealth()
let start = Date()
let s = monitor.sample()
let duration = Date().timeIntervalSince(start) * 1000
precondition((1...5).contains(s.ranking.count))
precondition(s.ranking.allSatisfy { !$0.contains("/") })
precondition(s.heavy.isEmpty)
precondition(s.pressure != nil && s.swap != nil)
print("PASS live sample · ms", duration, "pressure", s.pressure as Any, "swap", s.swap as Any, "link", s.speed as Any, "rows", s.ranking.count)
var received = false
monitor.start { _ in received = Thread.isMainThread }
let limit = Date().addingTimeInterval(3)
while !received && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
precondition(received)
print("PASS async timer and main-thread delivery")
