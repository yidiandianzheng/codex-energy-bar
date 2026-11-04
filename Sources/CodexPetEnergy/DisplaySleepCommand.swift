import Foundation
import Darwin

enum DisplaySleepOutcome: Equatable {
    case success, failed, timedOut, cancelled
}

protocol DisplaySleepCancellation: AnyObject {
    func cancel()
}

/// A cancellable handle; dropping it cancels the independently retained execution.
final class DisplaySleepCommand: DisplaySleepCancellation {
    private let execution: Execution

    private init(execution: Execution) {
        self.execution = execution
    }

    @discardableResult
    static func run(
        timeout: TimeInterval = 5,
        executableURL: URL = URL(fileURLWithPath: "/usr/bin/pmset"),
        arguments: [String] = ["displaysleepnow"],
        completion: @escaping (DisplaySleepOutcome) -> Void
    ) -> DisplaySleepCommand {
        let execution = Execution(completion: completion)
        let command = DisplaySleepCommand(execution: execution)
        execution.schedule(timeout: timeout, executableURL: executableURL, arguments: arguments)
        return command
    }

    func cancel() { execution.requestStop(.cancelled) }

    // Internal observation for tests. A PID does not imply that the child is still alive.
    var processIdentifier: Int32? { execution.processIdentifier }
    var terminationSignalCount: Int { execution.terminationSignalCount }

    deinit { execution.requestStop(.cancelled) }
}

private extension DisplaySleepCommand {
    final class Execution {
        private let queue = DispatchQueue(label: "CodexPetEnergy.DisplaySleepCommand", qos: .utility)
        private let lock = NSLock()
        // Spawn never holds this lock. Nonblocking waitpid and kill share it so that a PID
        // cannot be reaped/reused between checking ownership and sending a signal.
        private var stopOutcome: DisplaySleepOutcome?
        private var finished = false
        private var identifier: Int32?
        private var runningIdentifier: Int32?
        private var signalCount = 0
        // The remaining fields are confined to queue.
        private var exitPoll: DispatchSourceTimer?
        private var timeoutTask: DispatchWorkItem?
        private var completion: ((DisplaySleepOutcome) -> Void)?

        init(completion: @escaping (DisplaySleepOutcome) -> Void) {
            self.completion = completion
        }

        var processIdentifier: Int32? {
            lock.lock()
            defer { lock.unlock() }
            return identifier
        }

        var terminationSignalCount: Int {
            lock.lock()
            defer { lock.unlock() }
            return signalCount
        }

        func schedule(timeout: TimeInterval, executableURL: URL, arguments: [String]) {
            queue.async { self.start(timeout: timeout, executableURL: executableURL, arguments: arguments) }
        }

        func requestStop(_ outcome: DisplaySleepOutcome) {
            lock.lock()
            let shouldStop = !finished && stopOutcome == nil
            if shouldStop { stopOutcome = outcome }
            // App termination must not depend on a queued block getting another turn.
            if shouldStop { signalOwnedChildLocked() }
            lock.unlock()
        }

        private func start(timeout: TimeInterval, executableURL: URL, arguments: [String]) {
            lock.lock()
            let cancelledBeforeStart = stopOutcome != nil
            lock.unlock()
            if cancelledBeforeStart {
                finish(.cancelled)
                return
            }

            let task = DispatchWorkItem { [weak self] in self?.requestStop(.timedOut) }
            timeoutTask = task
            let duration = timeout.isFinite ? max(0, timeout) : 5
            // A separate queue can mark timeout even while the OS is starting the child.
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + duration, execute: task)

            var actions: posix_spawn_file_actions_t?
            guard posix_spawn_file_actions_init(&actions) == 0 else { finish(.failed); return }
            defer { posix_spawn_file_actions_destroy(&actions) }
            var attributes: posix_spawnattr_t?
            guard posix_spawnattr_init(&attributes) == 0 else { finish(.failed); return }
            defer { posix_spawnattr_destroy(&attributes) }
            // Do not inherit app sockets or other descriptors that lack FD_CLOEXEC.
            // File actions below explicitly provide only the child's standard descriptors.
            guard posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)) == 0 else {
                finish(.failed)
                return
            }
            // Direct /dev/null descriptors avoid stdout/stderr pipe backpressure.
            guard posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) == 0,
                  posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0) == 0,
                  posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0) == 0 else {
                finish(.failed)
                return
            }
            let argumentStrings = [executableURL.path] + arguments
            let environmentStrings = ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" }
            let argumentPointers = argumentStrings.map { strdup($0) }
            let environmentPointers = environmentStrings.map { strdup($0) }
            defer {
                argumentPointers.forEach { free($0) }
                environmentPointers.forEach { free($0) }
            }
            guard argumentPointers.allSatisfy({ $0 != nil }), environmentPointers.allSatisfy({ $0 != nil }) else {
                finish(.failed)
                return
            }
            var argv = argumentPointers + [nil]
            var envp = environmentPointers + [nil]

            // Cancellation racing the following spawn is honored immediately on its return.
            // No lock is held over the OS startup operation.
            lock.lock()
            let stoppedBeforeLaunch = stopOutcome != nil
            lock.unlock()
            if stoppedBeforeLaunch {
                finish(.cancelled)
                return
            }
            var pid: pid_t = 0
            let result = argv.withUnsafeMutableBufferPointer { arguments in
                envp.withUnsafeMutableBufferPointer { environment in
                    posix_spawn(&pid, executableURL.path, &actions, &attributes,
                                arguments.baseAddress!, environment.baseAddress!)
                }
            }
            guard result == 0 else { finish(.failed); return }

            lock.lock()
            identifier = pid
            runningIdentifier = pid
            if stopOutcome != nil { signalOwnedChildLocked() }
            lock.unlock()

            let poll = DispatchSource.makeTimerSource(queue: queue)
            exitPoll = poll
            poll.setEventHandler { [self] in reapIfExited() }
            poll.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(2))
            poll.resume()
        }

        // Caller holds lock. Until this runner reaps it, even an exited child reserves its PID.
        private func signalOwnedChildLocked() {
            guard let pid = runningIdentifier else { return }
            signalCount += 1
            Darwin.kill(pid, SIGKILL)
        }

        private func reapIfExited() {
            lock.lock()
            guard let pid = runningIdentifier else { lock.unlock(); return }
            var status: Int32 = 0
            let result = waitpid(pid, &status, WNOHANG)
            let error = errno
            if result == pid || (result == -1 && error == ECHILD) {
                // Invalidate signal permission before releasing the lock that protects reap.
                runningIdentifier = nil
            }
            lock.unlock()
            if result == pid {
                let exitedSuccessfully = (status & 0x7f) == 0 && ((status >> 8) & 0xff) == 0
                finish(exitedSuccessfully ? .success : .failed)
            } else if result == -1 && error == ECHILD {
                finish(.failed)
            }
            // A live child or EINTR is retried by the next nonblocking timer event.
        }

        private func finish(_ result: DisplaySleepOutcome) {
            lock.lock()
            guard !finished else { lock.unlock(); return }
            finished = true
            runningIdentifier = nil
            let outcome = stopOutcome ?? result
            lock.unlock()

            timeoutTask?.cancel()
            timeoutTask = nil
            exitPoll?.setEventHandler {}
            exitPoll?.cancel()
            exitPoll = nil
            let callback = completion
            completion = nil
            callback?(outcome)
        }
    }
}
