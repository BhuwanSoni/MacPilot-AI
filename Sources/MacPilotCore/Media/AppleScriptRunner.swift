import Darwin
import Foundation

private final class AppleScriptCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false
    private let continuation: CheckedContinuation<String, Error>

    init(_ continuation: CheckedContinuation<String, Error>) {
        self.continuation = continuation
    }

    func resume(_ result: Result<String, Error>) {
        lock.lock()
        guard !resumed else {
            lock.unlock()
            return
        }
        resumed = true
        lock.unlock()
        continuation.resume(with: result)
    }
}

private final class AppleScriptOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var stdoutData = Data()
    private var stderrData = Data()

    var stdout: Data {
        lock.lock()
        defer { lock.unlock() }
        return stdoutData
    }

    var stderr: Data {
        lock.lock()
        defer { lock.unlock() }
        return stderrData
    }

    func setStdout(_ data: Data) {
        lock.lock()
        stdoutData = data
        lock.unlock()
    }

    func setStderr(_ data: Data) {
        lock.lock()
        stderrData = data
        lock.unlock()
    }
}

enum AppleScriptRunner {
    static func run(_ source: String, timeout: TimeInterval = 8) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", source]

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let completion = AppleScriptCompletion(continuation)
                let capturedOutput = AppleScriptOutput()
                let readers = DispatchGroup()

                readers.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    capturedOutput.setStdout(BoundedPipeReader.read(from: stdoutPipe.fileHandleForReading))
                    readers.leave()
                }
                readers.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    capturedOutput.setStderr(BoundedPipeReader.read(from: stderrPipe.fileHandleForReading))
                    readers.leave()
                }

                let timeoutItem = DispatchWorkItem {
                    guard process.isRunning else { return }
                    process.terminate()
                    DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) {
                        if process.isRunning {
                            kill(process.processIdentifier, SIGKILL)
                        }
                    }
                }

                process.terminationHandler = { finishedProcess in
                    timeoutItem.cancel()
                    readers.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                        let output = capturedOutput.stdout
                        let errorOutput = capturedOutput.stderr
                        if finishedProcess.terminationStatus == 0 {
                            let text = String(data: output, encoding: .utf8)?
                                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            completion.resume(.success(text))
                        } else {
                            let message = String(data: errorOutput, encoding: .utf8)?
                                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            completion.resume(.failure(MediaError.scriptFailed(
                                message.isEmpty ? "AppleScript failed with exit code \(finishedProcess.terminationStatus)." : message
                            )))
                        }
                    }
                }

                do {
                    try process.run()
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                } catch {
                    timeoutItem.cancel()
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    completion.resume(.failure(error))
                    return
                }

                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timeoutItem)
            }
        }
    }
}
