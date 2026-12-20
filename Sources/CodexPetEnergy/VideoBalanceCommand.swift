import Darwin
import Foundation

/// 两个官方 CLI 共用非阻塞管道与超时控制，只由调用方传固定的余额查询参数。
enum VideoBalanceCommand {
    enum CLIOutcome {
        case output(stdout: Data, stderr: Data, status: Int32)
        case launchFailed
        case missing
        case timeout
    }

    static func run(executableURL: URL, arguments: [String], timeout: TimeInterval) -> CLIOutcome {
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else { return .missing }
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        let outputFD = stdout.fileHandleForReading.fileDescriptor
        let errorFD = stderr.fileHandleForReading.fileDescriptor
        guard fcntl(outputFD, F_SETFL, O_NONBLOCK) != -1,
              fcntl(errorFD, F_SETFL, O_NONBLOCK) != -1 else { return .launchFailed }
        do {
            try process.run()
        } catch {
            return .launchFailed
        }

        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var output = Data()
        var errors = Data()
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while ProcessInfo.processInfo.systemUptime < deadline {
            let running = process.isRunning
            let hasOutput = Self.drain(outputFD, into: &output, buffer: &chunk)
            let hasErrors = Self.drain(errorFD, into: &errors, buffer: &chunk)
            if hasOutput || hasErrors { continue }
            if !running {
                return .output(stdout: output, stderr: errors, status: process.terminationStatus)
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        if process.isRunning {
            process.terminate()
            Thread.sleep(forTimeInterval: 0.3)
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        return .timeout
    }

    /// 运行中交替排空两个管道，避免子进程写满任意一侧后堵住。只保留有限的 JSON 响应。
    private static func drain(_ fd: Int32, into data: inout Data, buffer: inout [UInt8]) -> Bool {
        let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
        guard count > 0 else { return false }
        let remaining = max(0, 256 * 1024 - data.count)
        data.append(contentsOf: buffer.prefix(min(count, remaining)))
        return true
    }
}
