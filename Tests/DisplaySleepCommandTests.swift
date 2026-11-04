import Foundation
import Darwin

// The only custom executable is this test's controlled, sleeping child.
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--ignore-term-child" {
    signal(SIGTERM, SIG_IGN)
    FileManager.default.createFile(atPath: CommandLine.arguments[2], contents: Data())
    sleep(30)
    _exit(0)
}
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--probe-fd-child",
   let descriptor = Int32(CommandLine.arguments[2]) {
    errno = 0
    let result = fcntl(descriptor, F_GETFD)
    _exit(result == -1 && errno == EBADF ? 0 : 1)
}

// Returning through this function guarantees deferred child cleanup even on test failure.
func runTests() -> Bool {
var failures: [String] = []
func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { failures.append(message) }
}

final class Results {
    private let lock = NSLock()
    private var values: [DisplaySleepOutcome] = []
    func append(_ value: DisplaySleepOutcome) {
        lock.lock(); values.append(value); lock.unlock()
    }
    var outcomes: [DisplaySleepOutcome] {
        lock.lock(); defer { lock.unlock() }; return values
    }
}

@discardableResult
func wait(_ seconds: TimeInterval = 3, until condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition(), Date() < deadline {
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
    }
    return condition()
}

func pump(_ seconds: TimeInterval) {
    _ = wait(seconds) { false }
}

func assertReaped(_ pid: Int32?, _ label: String) {
    guard let pid else { return } // Cancellation may prevent launch altogether.
    expect(wait { Darwin.kill(pid, 0) == -1 && errno == ESRCH }, "\(label): child disappeared")
    var status: Int32 = 0
    errno = 0
    let result = waitpid(pid, &status, WNOHANG)
    expect(result == -1 && errno == ECHILD, "\(label): runner already reaped child")
}

// The runner remains the sole reaper; even failure cleanup uses its cancellation API.
var commands: [DisplaySleepCommand] = []
var observedPIDs: [Int32] = []
defer {
    commands.forEach { $0.cancel() }
    _ = wait { observedPIDs.allSatisfy { Darwin.kill($0, 0) == -1 && errno == ESRCH } }
}

func launch(_ path: String, arguments: [String] = [], timeout: TimeInterval = 2) -> (DisplaySleepCommand, Results) {
    let results = Results()
    let command = DisplaySleepCommand.run(timeout: timeout, executableURL: URL(fileURLWithPath: path),
                                          arguments: arguments) { results.append($0) }
    commands.append(command)
    return (command, results)
}

func check(_ command: DisplaySleepCommand, _ results: Results,
           _ expected: DisplaySleepOutcome, _ label: String) {
    expect(wait { !results.outcomes.isEmpty }, "\(label): completed")
    expect(results.outcomes == [expected], "\(label): expected single \(expected), got \(results.outcomes)")
    if let pid = command.processIdentifier { observedPIDs.append(pid) }
    assertReaped(command.processIdentifier, label)
}

let (success, successResults) = launch("/usr/bin/true", timeout: 0.15)
check(success, successResults, .success, "success")
let (failure, failureResults) = launch("/usr/bin/false")
check(failure, failureResults, .failed, "nonzero exit")
let (missing, missingResults) = launch("/no-such-display-sleep-test-\(UUID().uuidString)")
check(missing, missingResults, .failed, "startup failure")

let start = Date()
let (timed, timedResults) = launch("/bin/sleep", arguments: ["30"], timeout: 0.2)
expect(Date().timeIntervalSince(start) < 0.5, "run returns without waiting for the child")
var mainQueueProgressed = false
DispatchQueue.main.async { mainQueueProgressed = true }
expect(wait(0.15) { mainQueueProgressed }, "main run loop progresses while the command runs")
check(timed, timedResults, .timedOut, "timeout")

let (cancelled, cancelResults) = launch("/bin/sleep", arguments: ["30"])
expect(wait { cancelled.processIdentifier != nil }, "cancel: child started")
cancelled.cancel()
cancelled.cancel()
check(cancelled, cancelResults, .cancelled, "repeat cancellation")

for index in 0..<12 {
    let (early, earlyResults) = launch("/bin/sleep", arguments: ["30"])
    early.cancel()
    check(early, earlyResults, .cancelled, "immediate cancellation \(index)")
}

let marker = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("display-sleep-ready-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: marker) }
let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.path
let (ignoresTerm, ignoredResults) = launch(executable, arguments: ["--ignore-term-child", marker.path], timeout: 5)
expect(wait { FileManager.default.fileExists(atPath: marker.path) }, "ignore TERM: child installed handler")
if let pid = ignoresTerm.processIdentifier {
    observedPIDs.append(pid)
    Darwin.kill(pid, SIGTERM)
    pump(0.1)
    expect(Darwin.kill(pid, 0) == 0, "ignore TERM: controlled child survives SIGTERM")
} else {
    failures.append("ignore TERM: missing PID")
}
ignoresTerm.cancel()
check(ignoresTerm, ignoredResults, .cancelled, "ignore TERM cancellation")

// Use only a pipe created by this test. A high descriptor avoids incidental reuse by
// the child runtime, and clearing CLOEXEC proves the spawn default closes it.
var pipeDescriptors: [Int32] = [-1, -1]
let pipeResult = pipeDescriptors.withUnsafeMutableBufferPointer { Darwin.pipe($0.baseAddress!) }
expect(pipeResult == 0, "FD inheritance: controlled pipe created")
defer { pipeDescriptors.filter { $0 >= 0 }.forEach { Darwin.close($0) } }
if pipeResult == 0 {
    let probeDescriptor = fcntl(pipeDescriptors[0], F_DUPFD, 200)
    expect(probeDescriptor >= 200, "FD inheritance: high controlled descriptor created")
    if probeDescriptor >= 200 {
        defer { Darwin.close(probeDescriptor) }
        expect(fcntl(probeDescriptor, F_SETFD, 0) == 0, "FD inheritance: deliberately clear CLOEXEC")
        let parentFlags = fcntl(probeDescriptor, F_GETFD)
        expect(parentFlags >= 0 && parentFlags & FD_CLOEXEC == 0,
               "FD inheritance: probe is open and inheritable in parent")
        let (probe, probeResults) = launch(executable, arguments: ["--probe-fd-child", String(probeDescriptor)])
        check(probe, probeResults, .success, "non-CLOEXEC descriptor absent in child")
        expect(fcntl(probeDescriptor, F_GETFD) >= 0, "FD inheritance: parent descriptor remains open")
    }
}

let releasedResults = Results()
var released: DisplaySleepCommand? = DisplaySleepCommand.run(
    timeout: 5, executableURL: URL(fileURLWithPath: "/bin/sleep"), arguments: ["30"]
) { releasedResults.append($0) }
expect(wait { released?.processIdentifier != nil }, "deinit: child started")
let releasedPID = released?.processIdentifier
if let releasedPID { observedPIDs.append(releasedPID) }
released = nil
expect(wait { !releasedResults.outcomes.isEmpty }, "deinit: completes cancellation")
expect(releasedResults.outcomes == [.cancelled], "deinit: reports cancellation once")
assertReaped(releasedPID, "deinit")

// Wait beyond short deadlines and repeat cancel after exit: no late duplicate callback.
success.cancel()
timed.cancel()
pump(0.3)
expect(successResults.outcomes == [.success], "late timeout/cancel cannot repeat success")
expect(timedResults.outcomes == [.timedOut], "late termination/cancel cannot repeat timeout")
expect(cancelResults.outcomes == [.cancelled], "repeated cancel completes once")
expect(ignoredResults.outcomes == [.cancelled], "ignore TERM completion remains single")
expect(releasedResults.outcomes == [.cancelled], "deinit completion remains single")
expect(success.terminationSignalCount == 0, "late cancel/timeout cannot signal a successful child's recycled PID")
expect(failure.terminationSignalCount == 0, "normal failure never sends a termination signal")
expect(missing.terminationSignalCount == 0, "startup failure never sends a termination signal")

// Keep another registered child alive while rapid exits race cancellation. The completed
// command must lose signal permission at reap, and must never signal this other command.
let (sentinel, sentinelResults) = launch("/bin/sleep", arguments: ["30"], timeout: 5)
expect(wait { sentinel.processIdentifier != nil }, "race sentinel: started")
for index in 0..<40 {
    let (quick, quickResults) = launch("/usr/bin/true", timeout: 0.15)
    DispatchQueue.global().asyncAfter(deadline: .now() + Double(index % 4) * 0.001) { quick.cancel() }
    expect(wait { !quickResults.outcomes.isEmpty }, "quick exit/cancel \(index): completes")
    expect(quickResults.outcomes.count == 1, "quick exit/cancel \(index): single callback")
    expect(quickResults.outcomes.first == .success || quickResults.outcomes.first == .cancelled,
           "quick exit/cancel \(index): valid outcome")
    if let pid = quick.processIdentifier { observedPIDs.append(pid) }
    assertReaped(quick.processIdentifier, "quick exit/cancel \(index)")
    let signalsAfterReap = quick.terminationSignalCount
    quick.cancel()
    expect(quick.terminationSignalCount == signalsAfterReap, "quick exit/cancel \(index): no signal after reap")
    if let pid = sentinel.processIdentifier {
        expect(Darwin.kill(pid, 0) == 0 && sentinelResults.outcomes.isEmpty,
               "quick exit/cancel \(index): other registered child remains alive")
    }
    expect(sentinel.terminationSignalCount == 0, "quick exit/cancel \(index): other command received no signal")
}
sentinel.cancel()
check(sentinel, sentinelResults, .cancelled, "race sentinel cleanup")

if failures.isEmpty {
    print("PASS: display sleep asynchronous command, timeout/cancel/deinit cleanup and main run loop")
} else {
    failures.forEach { print("FAIL: \($0)") }
}
return failures.isEmpty
}

if !runTests() { exit(1) }
