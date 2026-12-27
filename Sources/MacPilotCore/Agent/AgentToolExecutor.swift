import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import Vision

final class AgentToolExecutor: @unchecked Sendable {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let blockedReadFragments = [
        "/.ssh", "/.gnupg", "/.aws", "/.codex", "/.config/gcloud",
        "/library/keychains", "/library/cookies", "/keychains/",
        "/.docker/config.json", "/.netrc", "/.npmrc", "/.pypirc",
        "/.zshrc", "/.bashrc", "/.bash_profile", "/.zprofile",
        "/.env", "/.credentials.json", "/.agent-token", "/.git-credentials",
        "/.git/config", "/id_rsa", "/id_ed25519"
    ]
    static let blockedWritePrefixes = [
        "/system", "/usr", "/bin", "/sbin", "/private/etc", "/etc", "/var/db"
    ]

    static func arguments(from raw: String) -> [String: JSONValue] {
        var value = JSONValue.decodeArguments(raw)
        if let string = value.stringValue,
           let data = string.data(using: .utf8),
           let nested = try? JSONDecoder().decode(JSONValue.self, from: data) {
            value = nested
        }
        return value.objectValue ?? [:]
    }

    func approvalDescription(for call: AIToolCall) -> (title: String, detail: String) {
        guard let tool = AgentToolName(rawValue: call.name) else {
            return ("Run Tool", call.name)
        }
        let args = Self.arguments(from: call.arguments)
        let title = AgentToolCatalog.descriptor(for: tool).title
        let detail: String
        switch tool {
        case .openApplication:
            if let path = args["path"]?.stringValue, !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                detail = "Open explicit application bundle \(path). Its path is exposed to the configured AI provider."
            } else {
                detail = "Open installed application \(args["name"]?.stringValue ?? "")."
            }
        case .listDirectory:
            detail = "List file names in \(args["path"]?.stringValue ?? "the selected folder") and send them to the configured AI provider."
        case .readFile:
            let limit = Int(args["max_characters"]?.doubleValue ?? 24_000)
            detail = "Read up to \(limit) characters from \(args["path"]?.stringValue ?? "the selected file") and send the contents to the configured AI provider."
        case .fetchWebPage:
            detail = "Fetch \(args["url"]?.stringValue ?? "URL") and send the extracted page text to the configured AI provider."
        case .runTerminal:
            let command = args["command"]?.stringValue ?? ""
            let working = args["working_directory"]?.stringValue
            detail = working.map { "cd \($0) && \(command)" } ?? command
        case .writeFile:
            let path = args["path"]?.stringValue ?? ""
            let content = args["content"]?.stringValue ?? ""
            let operation = (args["append"]?.boolValue ?? false) ? "Append" : "Write"
            detail = "\(operation) \(content.count) characters to \(path)" + contentPreview(content)
        case .createDirectory:
            detail = "Create folder at \(args["path"]?.stringValue ?? "")"
        case .moveFile:
            detail = "Move \(args["source"]?.stringValue ?? "") → \(args["destination"]?.stringValue ?? "")"
        case .captureScreen:
            detail = "Capture the main display and extract visible text with on-device OCR."
        case .clickAt:
            let x = args["x"]?.doubleValue ?? 0
            let y = args["y"]?.doubleValue ?? 0
            let button = args["button"]?.stringValue ?? "left"
            detail = "\(button.capitalized)-click at screen point (\(Int(x)), \(Int(y)))."
        case .typeText:
            let text = args["text"]?.stringValue ?? ""
            detail = "Type \(text.count) characters" + contentPreview(text)
        case .pressKey:
            let key = args["key"]?.stringValue ?? ""
            let modifiers = args["modifiers"]?.arrayValue?.compactMap(\.stringValue) ?? []
            detail = "Press \(modifiers.isEmpty ? "" : modifiers.joined(separator: "+") + "+")\(key)"
        default:
            detail = AgentToolCatalog.descriptor(for: tool).summary
        }
        return (title, detail)
    }

    func execute(
        tool: AgentToolName,
        arguments: JSONValue,
        searchProvider: WebSearchProviderKind,
        session: URLSession = .shared
    ) async -> AgentToolResult {
        let args = arguments.objectValue ?? [:]
        do {
            switch tool {
            case .openApplication:
                return try await openApplication(args)
            case .openURL:
                return try await openURL(args)
            case .listApplications:
                return listApplications(args)
            case .listDirectory:
                return try listDirectory(args)
            case .readFile:
                return try readFile(args)
            case .writeFile:
                return try writeFile(args)
            case .createDirectory:
                return try createDirectory(args)
            case .moveFile:
                return try moveFile(args)
            case .runTerminal:
                return try await runTerminal(args)
            case .webSearch:
                let query = try requiredString("query", args)
                let limit = min(10, max(1, intValue("max_results", args) ?? 5))
                let citations = try await WebSearchService(provider: searchProvider, session: session).search(query: query, limit: limit)
                let output = citations.map { "\($0.title)\n\($0.url)\n\($0.snippet)" }.joined(separator: "\n\n")
                return AgentToolResult(success: true, output: output, citations: citations)
            case .fetchWebPage:
                let url = try requiredString("url", args)
                let maxCharacters = min(40_000, max(500, intValue("max_characters", args) ?? 14_000))
                let text = try await WebPageService(session: session).read(urlString: url, maxCharacters: maxCharacters)
                return AgentToolResult(success: true, output: text, citations: [AgentCitation(title: url, url: url, snippet: String(text.prefix(240)))])
            case .captureScreen:
                return try await captureScreen(args)
            case .clickAt:
                return try clickAt(args)
            case .typeText:
                return try typeText(args)
            case .pressKey:
                return try pressKey(args)
            case .wait:
                let seconds = min(10, max(0.2, doubleValue("seconds", args) ?? 1))
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return AgentToolResult(success: true, output: "Waited \(seconds) seconds.")
            }
        } catch let error as AgentError {
            return AgentToolResult(success: false, output: error.localizedDescription)
        } catch {
            return AgentToolResult(success: false, output: error.localizedDescription)
        }
    }

    private func openApplication(_ args: [String: JSONValue]) async throws -> AgentToolResult {
        let requestedPath = args["path"]?.stringValue
        let requestedName = args["name"]?.stringValue
        var target: URL?
        var displayName = ""
        if let requestedPath, !requestedPath.isEmpty {
            let url = try resolvePath(requestedPath)
            guard url.pathExtension.lowercased() == "app", FileManager.default.fileExists(atPath: url.path) else {
                throw AgentError.toolFailed("Application bundle not found at \(url.path).")
            }
            target = url
            displayName = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        } else if let requestedName, !requestedName.isEmpty {
            let needle = requestedName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let applications = LauncherStore.scanApplications()
            let match = applications.first { $0.name.lowercased() == needle }
                ?? applications.first { $0.name.lowercased().hasPrefix(needle) }
                ?? applications.first { $0.name.lowercased().contains(needle) }
            guard let match else {
                throw AgentError.toolFailed("No installed application matched “\(requestedName)”.")
            }
            target = URL(fileURLWithPath: match.path)
            displayName = match.name
        } else {
            throw AgentError.invalidArguments("Provide an application name or path.")
        }
        guard let target else { throw AgentError.toolFailed("No application selected.") }
        try await openApplication(at: target)
        try await Task.sleep(nanoseconds: 450_000_000)
        let isRunning = await MainActor.run {
            NSWorkspace.shared.runningApplications.contains { app in
                app.bundleURL?.standardizedFileURL.path == target.standardizedFileURL.path
            }
        }
        return AgentToolResult(
            success: true,
            output: "\(isRunning ? "Opened" : "Requested launch of") \(displayName) (\(target.path)). Verification: running=\(isRunning)."
        )
    }

    private func openURL(_ args: [String: JSONValue]) async throws -> AgentToolResult {
        let rawURL = try requiredString("url", args)
        guard let url = URL(string: rawURL), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw AgentError.invalidArguments("Provide a complete http:// or https:// URL.")
        }
        let browser = (args["browser"]?.stringValue ?? "Default").trimmingCharacters(in: .whitespacesAndNewlines)
        var browserURL: URL?
        if browser.caseInsensitiveCompare("Default") != .orderedSame {
            let query = browser.lowercased() == "chrome" ? "Google Chrome" : browser
            let apps = LauncherStore.scanApplications()
            browserURL = apps.first(where: { $0.name.caseInsensitiveCompare(query) == .orderedSame }).map { URL(fileURLWithPath: $0.path) }
            if browserURL == nil {
                throw AgentError.toolFailed("Browser “\(browser)” was not found. Choose Chrome, Safari, or Default.")
            }
        }
        if let browserURL {
            try await openURLs([url], withApplicationAt: browserURL)
        } else {
            let opened = await MainActor.run { NSWorkspace.shared.open(url) }
            guard opened else { throw AgentError.toolFailed("macOS did not accept the URL for opening.") }
        }
        return AgentToolResult(success: true, output: "Opened \(url.absoluteString) in \(browser).")
    }

    private func listApplications(_ args: [String: JSONValue]) -> AgentToolResult {
        let query = (args["query"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let apps = LauncherStore.scanApplications().filter { query.isEmpty || $0.name.lowercased().contains(query) }
        guard !apps.isEmpty else { return AgentToolResult(success: true, output: "No installed applications matched the filter.") }
        let lines = apps.prefix(250).map { "\($0.name) — \($0.path)" }
        let suffix = apps.count > 250 ? "\n…and \(apps.count - 250) more." : ""
        return AgentToolResult(success: true, output: lines.joined(separator: "\n") + suffix)
    }

    private func listDirectory(_ args: [String: JSONValue]) throws -> AgentToolResult {
        let url = try resolveReadablePath(try requiredString("path", args))
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw AgentError.toolFailed("Folder not found: \(url.path).")
        }
        let limit = min(500, max(1, intValue("limit", args) ?? 120))
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .isHiddenKey]
        let items = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let lines = items.prefix(limit).map { item -> String in
            let values = try? item.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true { return "[dir]  \(item.lastPathComponent)/" }
            let size = values?.fileSize ?? 0
            return "[file] \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))  \(item.lastPathComponent)"
        }
        let suffix = items.count > limit ? "\n…and \(items.count - limit) more entries." : ""
        return AgentToolResult(success: true, output: "\(url.path)\n" + lines.joined(separator: "\n") + suffix)
    }

    private func readFile(_ args: [String: JSONValue]) throws -> AgentToolResult {
        let url = try resolveReadablePath(try requiredString("path", args))
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard (attributes[.type] as? FileAttributeType) == .typeRegular else {
            throw AgentError.toolFailed("Not a regular file: \(url.path).")
        }
        let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
        guard size <= 1_500_000 else { throw AgentError.toolFailed("File is too large to read safely (over 1.5 MB).") }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw AgentError.toolFailed("File is not UTF-8 text: \(url.path).")
        }
        let limit = min(80_000, max(500, intValue("max_characters", args) ?? 24_000))
        let output = String(text.prefix(limit))
        let suffix = text.count > limit ? "\n…truncated at \(limit) characters." : ""
        return AgentToolResult(success: true, output: output + suffix)
    }

    private func writeFile(_ args: [String: JSONValue]) throws -> AgentToolResult {
        let url = try resolveWritablePath(try requiredString("path", args))
        let content = try requiredString("content", args)
        guard content.utf8.count <= 500_000 else { throw AgentError.toolFailed("Content exceeds the 500 KB write limit.") }
        let append = args["append"]?.boolValue ?? false
        let parent = url.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: parent.path) else {
            throw AgentError.toolFailed("Parent folder does not exist: \(parent.path).")
        }
        if append, FileManager.default.fileExists(atPath: url.path) {
            let handle = try FileHandle(forWritingTo: url)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(content.utf8))
            try handle.close()
        } else {
            try Data(content.utf8).write(to: url, options: .atomic)
        }
        let size = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
        return AgentToolResult(success: true, output: "\(append ? "Appended to" : "Wrote") \(url.path) (\(size) bytes). Verified on disk.")
    }

    private func createDirectory(_ args: [String: JSONValue]) throws -> AgentToolResult {
        let url = try resolveWritablePath(try requiredString("path", args))
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return AgentToolResult(success: exists && isDirectory.boolValue, output: "Created folder \(url.path).")
    }

    private func moveFile(_ args: [String: JSONValue]) throws -> AgentToolResult {
        let source = try resolveWritablePath(try requiredString("source", args))
        let destination = try resolveWritablePath(try requiredString("destination", args))
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw AgentError.toolFailed("Source does not exist: \(source.path).")
        }
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw AgentError.toolFailed("Destination already exists; refusing to overwrite: \(destination.path).")
        }
        guard FileManager.default.fileExists(atPath: destination.deletingLastPathComponent().path) else {
            throw AgentError.toolFailed("Destination folder does not exist: \(destination.deletingLastPathComponent().path).")
        }
        try FileManager.default.moveItem(at: source, to: destination)
        let verified = FileManager.default.fileExists(atPath: destination.path) && !FileManager.default.fileExists(atPath: source.path)
        return AgentToolResult(success: verified, output: "Moved \(source.path) → \(destination.path). Verified=\(verified).")
    }

    private func runTerminal(_ args: [String: JSONValue]) async throws -> AgentToolResult {
        let command = try requiredString("command", args)
        guard !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AgentError.invalidArguments("Command cannot be empty.")
        }
        var workingDirectory = Self.home
        if let raw = args["working_directory"]?.stringValue, !raw.isEmpty {
            workingDirectory = try resolvePath(raw)
            guard FileManager.default.fileExists(atPath: workingDirectory.path) else {
                throw AgentError.toolFailed("Working directory not found: \(workingDirectory.path).")
            }
        }
        let result = try await Self.runProcess(
            executable: "/bin/zsh",
            arguments: ["-lc", command],
            workingDirectory: workingDirectory,
            timeout: 30
        )
        var output = ""
        if !result.stdout.isEmpty { output += result.stdout }
        if !result.stderr.isEmpty { output += (output.isEmpty ? "" : "\n") + "stderr:\n" + result.stderr }
        if output.isEmpty { output = "(no output)" }
        let tail = result.timedOut ? "\nProcess timed out after 30 seconds and was terminated." : ""
        return AgentToolResult(success: result.exitCode == 0 && !result.timedOut, output: "exit=\(result.exitCode)\n" + output + tail)
    }

    private func captureScreen(_ args: [String: JSONValue]) async throws -> AgentToolResult {
        guard AgentPermissions.screenRecordingGranted() else {
            return AgentToolResult(success: false, output: "Screen Recording permission is required. Enable MacPilot Desktop in System Settings → Privacy & Security → Screen & System Audio Recording, then try again.")
        }
        let display = min(16, max(1, intValue("display", args) ?? 1))
        let screenshotURL = AppPaths.cacheDirectory.appendingPathComponent("agent-screen-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: screenshotURL) }
        let processResult = try await Self.runProcess(
            executable: "/usr/sbin/screencapture",
            arguments: ["-x", "-t", "png", "-D", String(display), screenshotURL.path],
            workingDirectory: Self.home,
            timeout: 12
        )
        guard processResult.exitCode == 0, FileManager.default.fileExists(atPath: screenshotURL.path) else {
            throw AgentError.toolFailed("Screen capture failed: \(processResult.stderr.isEmpty ? "no image was produced" : processResult.stderr)")
        }
        let screenSize = await MainActor.run { NSScreen.screens.first?.frame.size ?? CGSize(width: 1440, height: 900) }
        let lines = try await Self.recognizeScreenText(in: screenshotURL, displayPointSize: screenSize)
        let output = lines.isEmpty ? "Screen captured, but no readable text was recognized." : lines.joined(separator: "\n")
        return AgentToolResult(success: true, output: String(output.prefix(18_000)))
    }

    private func clickAt(_ args: [String: JSONValue]) throws -> AgentToolResult {
        guard AgentPermissions.accessibilityGranted() else {
            return AgentToolResult(success: false, output: "Accessibility permission is required. Enable MacPilot Desktop in System Settings → Privacy & Security → Accessibility, then try again.")
        }
        guard let x = doubleValue("x", args), let y = doubleValue("y", args) else {
            throw AgentError.invalidArguments("x and y coordinates are required.")
        }
        let buttonName = (args["button"]?.stringValue ?? "left").lowercased()
        let isRight = buttonName == "right"
        let mouseButton: CGMouseButton = isRight ? .right : .left
        let downType: CGEventType = isRight ? .rightMouseDown : .leftMouseDown
        let upType: CGEventType = isRight ? .rightMouseUp : .leftMouseUp
        let point = CGPoint(x: x, y: y)
        postMouse(.mouseMoved, point: point, button: .left)
        usleep(60_000)
        postMouse(downType, point: point, button: mouseButton)
        usleep(70_000)
        postMouse(upType, point: point, button: mouseButton)
        return AgentToolResult(success: true, output: "Sent \(isRight ? "right" : "left") click at (\(Int(x)), \(Int(y))).")
    }

    private func typeText(_ args: [String: JSONValue]) throws -> AgentToolResult {
        guard AgentPermissions.accessibilityGranted() else {
            return AgentToolResult(success: false, output: "Accessibility permission is required. Enable MacPilot Desktop in System Settings → Privacy & Security → Accessibility, then try again.")
        }
        let text = try requiredString("text", args)
        guard !text.isEmpty else { throw AgentError.invalidArguments("Text cannot be empty.") }
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            var chunk = ""
            var count = 0
            while index < characters.count, count < 18 {
                chunk.append(characters[index])
                index += 1
                count += 1
            }
            let units = Array(chunk.utf16)
            units.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                if let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) {
                    down.keyboardSetUnicodeString(stringLength: units.count, unicodeString: base)
                    down.post(tap: .cghidEventTap)
                }
                if let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) {
                    up.keyboardSetUnicodeString(stringLength: units.count, unicodeString: base)
                    up.post(tap: .cghidEventTap)
                }
            }
            usleep(8_000)
        }
        return AgentToolResult(success: true, output: "Typed \(text.count) characters into the focused control.")
    }

    private func pressKey(_ args: [String: JSONValue]) throws -> AgentToolResult {
        guard AgentPermissions.accessibilityGranted() else {
            return AgentToolResult(success: false, output: "Accessibility permission is required. Enable MacPilot Desktop in System Settings → Privacy & Security → Accessibility, then try again.")
        }
        let key = try requiredString("key", args)
        guard let keyCode = Self.keyCode(for: key) else {
            throw AgentError.invalidArguments("Unsupported key “\(key)”. Use a named key or a single US-layout character.")
        }
        var flags: CGEventFlags = []
        for modifier in args["modifiers"]?.arrayValue?.compactMap(\.stringValue) ?? [] {
            switch modifier.lowercased() {
            case "command", "cmd": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "option", "alt": flags.insert(.maskAlternate)
            case "control", "ctrl": flags.insert(.maskControl)
            default: break
            }
        }
        let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true)
        down?.flags = flags
        down?.post(tap: .cghidEventTap)
        usleep(30_000)
        let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false)
        up?.flags = flags
        up?.post(tap: .cghidEventTap)
        return AgentToolResult(success: true, output: "Pressed \(key).")
    }

    private func resolvePath(_ raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AgentError.invalidArguments("Path cannot be empty.") }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let standardized = URL(fileURLWithPath: expanded).standardizedFileURL
        // Resolve symlinks on the target or its deepest existing ancestor so symlinks cannot bypass path blocks.
        if FileManager.default.fileExists(atPath: standardized.path) {
            return standardized.resolvingSymlinksInPath().standardizedFileURL
        }
        var current = standardized
        var trailing: [String] = []
        while !FileManager.default.fileExists(atPath: current.path) && current.path != "/" {
            trailing.insert(current.lastPathComponent, at: 0)
            current = current.deletingLastPathComponent()
        }
        var resolved = current.resolvingSymlinksInPath()
        for component in trailing {
            resolved.appendPathComponent(component)
        }
        return resolved.standardizedFileURL
    }

    private func resolveReadablePath(_ raw: String) throws -> URL {
        let url = try resolvePath(raw)
        let lowered = url.path.lowercased()
        if Self.blockedReadFragments.contains(where: { lowered.contains($0) }) {
            throw AgentError.blockedPath("That path is a credential or private key store and is blocked from agent access.")
        }
        return url
    }

    private func resolveWritablePath(_ raw: String) throws -> URL {
        let url = try resolvePath(raw)
        let lowered = url.path.lowercased()
        if Self.blockedReadFragments.contains(where: { lowered.contains($0) }) {
            throw AgentError.blockedPath("That path is a credential or private key store and is blocked from agent writes.")
        }
        if Self.blockedWritePrefixes.contains(where: { lowered == $0 || lowered.hasPrefix($0 + "/") }) {
            throw AgentError.blockedPath("System directories are protected from agent writes.")
        }
        return url
    }

    private func requiredString(_ key: String, _ args: [String: JSONValue]) throws -> String {
        guard let value = args[key]?.stringValue, !value.isEmpty else {
            throw AgentError.invalidArguments("Missing required string argument “\(key)”.")
        }
        return value
    }

    private func intValue(_ key: String, _ args: [String: JSONValue]) -> Int? {
        if let value = args[key]?.doubleValue { return Int(value) }
        return nil
    }

    private func doubleValue(_ key: String, _ args: [String: JSONValue]) -> Double? {
        args[key]?.doubleValue
    }

    private func postMouse(_ type: CGEventType, point: CGPoint, button: CGMouseButton) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)?.post(tap: .cghidEventTap)
    }

    private func openApplication(at url: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.main.async {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume() }
                }
            }
        }
    }

    private func openURLs(_ urls: [URL], withApplicationAt appURL: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.main.async {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: configuration) { _, error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume() }
                }
            }
        }
    }

    private static func runProcess(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        timeout: TimeInterval
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                process.currentDirectoryURL = workingDirectory
                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe
                process.standardInput = FileHandle.nullDevice
                let box = OutputBox()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    box.setStdout(BoundedPipeReader.read(from: stdoutPipe.fileHandleForReading))
                    group.leave()
                }
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    box.setStderr(BoundedPipeReader.read(from: stderrPipe.fileHandleForReading))
                    group.leave()
                }
                do {
                    try process.run()
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                } catch {
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    continuation.resume(throwing: error)
                    return
                }
                let timer = DispatchWorkItem {
                    if process.isRunning {
                        box.markTimedOut()
                        process.terminate()
                        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) {
                            if process.isRunning {
                                kill(process.processIdentifier, SIGKILL)
                            }
                        }
                    }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
                process.waitUntilExit()
                timer.cancel()
                group.wait()
                let stdout = String(data: box.stdout, encoding: .utf8) ?? ""
                let stderr = String(data: box.stderr, encoding: .utf8) ?? ""
                continuation.resume(returning: ProcessResult(
                    exitCode: process.terminationStatus,
                    stdout: String(stdout.prefix(30_000)),
                    stderr: String(stderr.prefix(20_000)),
                    timedOut: box.timedOut
                ))
            }
        }
    }

    private static func recognizeScreenText(in imageURL: URL, displayPointSize: CGSize) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
                          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                        throw AgentError.toolFailed("Could not load the screen image for OCR.")
                    }
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    request.usesLanguageCorrection = true
                    let handler = VNImageRequestHandler(cgImage: image, options: [:])
                    try handler.perform([request])
                    let observations = (request.results ?? []).sorted { lhs, rhs in
                        let verticalDifference = lhs.boundingBox.midY - rhs.boundingBox.midY
                        if abs(verticalDifference) > 0.012 { return verticalDifference > 0 }
                        return lhs.boundingBox.minX < rhs.boundingBox.minX
                    }
                    let lines = observations.compactMap { observation -> String? in
                        guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else { return nil }
                        let box = observation.boundingBox
                        let x = Int(box.midX * displayPointSize.width)
                        let y = Int((1 - box.midY) * displayPointSize.height)
                        return "[x=\(x), y=\(y)] \(text)"
                    }
                    continuation.resume(returning: lines)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func keyCode(for key: String) -> CGKeyCode? {
        let named: [String: CGKeyCode] = [
            "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51,
            "backspace": 51, "forwarddelete": 117, "escape": 53, "esc": 53,
            "up": 126, "down": 125, "left": 123, "right": 124,
            "home": 115, "end": 119, "pageup": 116, "pagedown": 121
        ]
        let normalized = key.lowercased()
        if let code = named[normalized] { return code }
        guard key.count == 1 else { return nil }
        let characters: [Character: CGKeyCode] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
            "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
            "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28,
            "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
            "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
            "`": 50
        ]
        return characters[Character(key.lowercased())]
    }

    private func contentPreview(_ content: String) -> String {
        guard !content.isEmpty else { return "" }
        let preview = content.prefix(240).replacingOccurrences(of: "\n", with: " ⏎ ")
        return "\n“\(preview)\(content.count > 240 ? "…" : "")”"
    }
}

private struct ProcessResult: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String
    let timedOut: Bool
}

private final class OutputBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stdoutData = Data()
    private var stderrData = Data()
    private var timedOutValue = false

    var stdout: Data {
        lock.lock(); defer { lock.unlock() }
        return stdoutData
    }

    var stderr: Data {
        lock.lock(); defer { lock.unlock() }
        return stderrData
    }

    var timedOut: Bool {
        lock.lock(); defer { lock.unlock() }
        return timedOutValue
    }

    func setStdout(_ data: Data) {
        lock.lock(); stdoutData = data; lock.unlock()
    }

    func setStderr(_ data: Data) {
        lock.lock(); stderrData = data; lock.unlock()
    }

    func markTimedOut() {
        lock.lock(); timedOutValue = true; lock.unlock()
    }
}

private extension JSONValue {
    var arrayValue: [JSONValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }
}
