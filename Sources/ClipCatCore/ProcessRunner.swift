// SPDX-License-Identifier: MIT
import Darwin
import Foundation

public struct ProcessRunResult: Sendable {
    public let launched: Bool
    public let timedOut: Bool
    public let status: Int32
    public let stdout: Data
    public let stderr: Data

    public var stdoutString: String { String(data: stdout, encoding: .utf8) ?? "" }
    public var stderrString: String { String(data: stderr, encoding: .utf8) ?? "" }
}

private final class DataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Data()

    func set(_ data: Data) {
        lock.lock()
        value = data
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class FlagBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set(_ newValue: Bool) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

/// Runs a short-lived helper process with concurrent pipe draining, stdin handling,
/// SIGPIPE protection, and a timeout that escalates from SIGTERM to SIGKILL.
public enum ProcessRunner {
    private static let activeLock = NSLock()
    private static var activeProcesses: [Int32: Process] = [:]

    private static func register(_ process: Process) {
        activeLock.lock()
        activeProcesses[process.processIdentifier] = process
        activeLock.unlock()
    }

    private static func unregister(_ process: Process) {
        activeLock.lock()
        activeProcesses.removeValue(forKey: process.processIdentifier)
        activeLock.unlock()
    }

    /// Ends any helper still running when the app quits so no orphan helper survives.
    public static func terminateAll(grace: TimeInterval = 0.15) {
        activeLock.lock()
        let processes = Array(activeProcesses.values)
        activeLock.unlock()
        guard !processes.isEmpty else { return }
        for process in processes where process.isRunning {
            process.terminate()
        }
        Thread.sleep(forTimeInterval: grace)
        for process in processes {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    public static func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) -> ProcessRunResult {
        signal(SIGPIPE, SIG_IGN)
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        let inPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = inPipe

        do {
            try process.run()
        } catch {
            try? inPipe.fileHandleForWriting.close()
            return ProcessRunResult(launched: false, timedOut: false, status: -1, stdout: Data(), stderr: Data())
        }
        register(process)
        defer { unregister(process) }

        let outBox = DataBox()
        let errBox = DataBox()
        let timedOutBox = FlagBox()
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outBox.set(outPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBox.set(errPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        if let stdin {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try inPipe.fileHandleForWriting.write(contentsOf: stdin)
                } catch {
                    // Helper exited early / broken pipe; nothing to write.
                }
                try? inPipe.fileHandleForWriting.close()
                group.leave()
            }
        } else {
            try? inPipe.fileHandleForWriting.close()
        }

        let watchdog = DispatchWorkItem {
            if process.isRunning {
                timedOutBox.set(true)
                process.terminate()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.0) {
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                }
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)

        // Bounded wait: a helper that spawns a child inheriting our pipes can keep the
        // read ends open after exiting, so never block the caller indefinitely.
        let waitResult = group.wait(timeout: .now() + timeout + 2.0)
        if waitResult == .timedOut {
            timedOutBox.set(true)
            if process.isRunning {
                process.terminate()
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        process.waitUntilExit()
        watchdog.cancel()

        return ProcessRunResult(launched: true,
                                timedOut: timedOutBox.get(),
                                status: process.terminationStatus,
                                stdout: outBox.get(),
                                stderr: errBox.get())
    }
}
