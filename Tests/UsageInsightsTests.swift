import Foundation

// 独立回归入口：由 scripts/test-usage-insights.sh 复制成 main.swift 后，
// 与两个纯 Foundation 模块一起用 swiftc 编译，不需要完整 App / SwiftUI SDK。
var failures: [String] = []
UsageInsightsSelfTest.check(into: &failures)
if failures.isEmpty {
    print("usage-insights: PASS")
} else {
    for failure in failures { print("FAIL: \(failure)") }
    print("usage-insights: FAIL (\(failures.count) assertions)")
    exit(1)
}
