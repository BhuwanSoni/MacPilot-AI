import CryptoKit
import Foundation
import Network

struct AgentHTTPRequest {
    let method: String
    let target: String
    let path: String
    let headers: [String: String]
    let query: [String: String]
    let body: Data
}

final class LocalAgentServer: @unchecked Sendable {
    typealias ApprovalHandler = @Sendable (AgentApprovalRequest) async -> Bool
    typealias ActivityHandler = @Sendable (AgentActivity) async -> Void
    typealias ActivityProvider = @Sendable () async -> [AgentActivity]
    typealias SearchProvider = @Sendable () -> WebSearchProviderKind
    typealias BrowserMediaHandler = @Sendable ([BrowserExtensionMediaSession]) async -> Void
    typealias ReadyHandler = @Sendable (UInt16) -> Void
    typealias ErrorHandler = @Sendable (String) -> Void

    private struct BrowserMediaStatePayload: Decodable {
        let sessions: [BrowserExtensionMediaSession]
    }

    private struct BrowserMediaStateResponse: Encodable {
        let ok: Bool
        let accepted: Int
        let commands: [BrowserMediaCommand]
    }

    private let queue = DispatchQueue(label: "com.macpilot.agent.server")
    private let token: String
    private let initialPort: UInt16
    private let executor = AgentToolExecutor()
    private let approvalHandler: ApprovalHandler
    private let activityHandler: ActivityHandler
    private let activityProvider: ActivityProvider
    private let searchProvider: SearchProvider
    private let browserMediaHandler: BrowserMediaHandler?
    private let readyHandler: ReadyHandler
    private let errorHandler: ErrorHandler
    private let commandLock = NSLock()
    private var pendingBrowserCommands: [BrowserMediaCommand] = []

    private var listener: NWListener?
    private var sessions: [UUID: AgentClientSession] = [:]
    private var webSockets: [UUID: AgentClientSession] = [:]
    private var activeTasks: [UUID: Task<Void, Never>] = [:]
    private var stopped = false

    init(
        token: String,
        requestedPort: UInt16,
        approvalHandler: @escaping ApprovalHandler,
        activityHandler: @escaping ActivityHandler,
        activityProvider: @escaping ActivityProvider,
        searchProvider: @escaping SearchProvider,
        browserMediaHandler: BrowserMediaHandler? = nil,
        readyHandler: @escaping ReadyHandler,
        errorHandler: @escaping ErrorHandler
    ) {
        self.token = token
        self.initialPort = requestedPort
        self.approvalHandler = approvalHandler
        self.activityHandler = activityHandler
        self.activityProvider = activityProvider
        self.searchProvider = searchProvider
        self.browserMediaHandler = browserMediaHandler
        self.readyHandler = readyHandler
        self.errorHandler = errorHandler
    }

    func enqueueBrowserCommand(_ command: BrowserMediaCommand) {
        commandLock.lock()
        pendingBrowserCommands.append(command)
        if pendingBrowserCommands.count > 20 {
            pendingBrowserCommands.removeFirst(pendingBrowserCommands.count - 20)
        }
        commandLock.unlock()
    }

    private func drainBrowserCommands() -> [BrowserMediaCommand] {
        commandLock.lock()
        let out = pendingBrowserCommands
        pendingBrowserCommands.removeAll()
        commandLock.unlock()
        return out
    }

    func start() {
        queue.async { [weak self] in
            self?.startListener(port: self?.initialPort ?? 42877, allowFallback: true)
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopped = true
            self.activeTasks.values.forEach { $0.cancel() }
            self.activeTasks.removeAll()
            self.sessions.values.forEach { $0.close() }
            self.sessions.removeAll()
            self.webSockets.values.forEach { $0.close() }
            self.webSockets.removeAll()
            self.listener?.cancel()
            self.listener = nil
        }
    }

    private func startListener(port: UInt16, allowFallback: Bool) {
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            let endpointPort = NWEndpoint.Port(rawValue: port) ?? .any
            parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: endpointPort)
            let listener = try NWListener(using: parameters)
            self.listener = listener
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self else { return }
                switch state {
                case .ready:
                    let actual = listener?.port?.rawValue ?? port
                    self.readyHandler(actual)
                case .failed(let error):
                    listener?.cancel()
                    self.listener = nil
                    if allowFallback, port != 0 {
                        self.startListener(port: 0, allowFallback: false)
                    } else {
                        self.errorHandler(error.localizedDescription)
                    }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        } catch {
            if allowFallback, port != 0 {
                startListener(port: 0, allowFallback: false)
            } else {
                errorHandler(error.localizedDescription)
            }
        }
    }

    private func accept(_ connection: NWConnection) {
        let id = UUID()
        let session = AgentClientSession(id: id, connection: connection, queue: queue)
        sessions[id] = session
        session.onClose = { [weak self] in
            self?.queue.async {
                guard let self else { return }
                self.sessions.removeValue(forKey: id)
                self.webSockets.removeValue(forKey: id)
                self.activeTasks[id]?.cancel()
                self.activeTasks.removeValue(forKey: id)
            }
        }
        session.start()
        session.readRequest { [weak self, weak session] result in
            guard let self, let session else { return }
            switch result {
            case .failure(let error):
                AppLog.shared.warning("Agent HTTP request failed before routing: \(error.localizedDescription)")
                let status: Int
                if case AgentError.requestTooLarge = error { status = 413 }
                else { status = 400 }
                session.sendJSON(status: status, body: ["error": error.localizedDescription])
            case .success(let request):
                self.route(request, session: session)
            }
        }
    }

    private func route(_ request: AgentHTTPRequest, session: AgentClientSession) {
        AppLog.shared.info("Agent HTTP \(request.method) \(request.path)")
        guard Self.isAllowedHostAndOrigin(headers: request.headers, path: request.path, method: request.method) else {
            session.sendJSON(status: 403, body: ["error": "Forbidden host or cross-origin request."])
            return
        }
        if request.method == "OPTIONS", request.path == "/v1/media/browser-state" {
            let origin = request.headers["origin"] ?? ""
            var extraHeaders: [String: String] = [:]
            if Self.isAllowedBrowserExtensionOrigin(origin) {
                extraHeaders["Access-Control-Allow-Origin"] = origin
                extraHeaders["Access-Control-Allow-Methods"] = "POST, OPTIONS"
                extraHeaders["Access-Control-Allow-Headers"] = "Authorization, Content-Type"
            }
            session.sendJSON(status: 204, body: ["ok": true], extraHeaders: extraHeaders)
            return
        }
        if request.method == "GET", request.path == "/health" {
            let health = AgentHealthResponse(
                status: "ok",
                service: "MacPilot Local Agent",
                version: "1.0",
                tools: AgentToolCatalog.all.count,
                websocket: true
            )
            session.sendJSON(status: 200, body: health)
            return
        }

        if request.path == "/ws" {
            guard request.method == "GET",
                  isAuthorized(request, allowQueryToken: false) else {
                session.sendJSON(status: 401, body: ["error": AgentError.unauthorized.localizedDescription])
                return
            }
            guard let key = request.headers["sec-websocket-key"], !key.isEmpty else {
                session.sendJSON(status: 400, body: ["error": "Missing Sec-WebSocket-Key header."])
                return
            }
            session.upgradeToWebSocket(clientKey: key)
            webSockets[session.id] = session
            if let data = try? JSONEncoder().encode(AgentStreamEnvelope.connected()),
               let text = String(data: data, encoding: .utf8) {
                session.sendWebSocketText(text)
            }
            session.readWebSocketLoop { [weak self, weak session] in
                guard let self, let session else { return }
                self.webSockets.removeValue(forKey: session.id)
            }
            return
        }

        guard isAuthorized(request, allowQueryToken: false) else {
            session.sendJSON(status: 401, body: ["error": AgentError.unauthorized.localizedDescription])
            return
        }

        let taskID = session.id
        let task = Task { [weak self, weak session] in
            guard let self, let session else { return }
            await self.process(request, session: session)
            self.queue.async {
                self.activeTasks.removeValue(forKey: taskID)
                if !session.hasCompletedResponse { session.close() }
            }
        }
        activeTasks[taskID] = task
    }

    private func process(_ request: AgentHTTPRequest, session: AgentClientSession) async {
        do {
            switch (request.method, request.path) {
            case ("GET", "/v1/tools"):
                session.sendJSON(status: 200, body: AgentToolCatalog.all)
            case ("GET", "/v1/activity"):
                let activities = await activityProvider()
                session.sendJSON(status: 200, body: activities)
            case ("POST", "/v1/tools/execute"):
                try await executeToolRequest(request, session: session)
            case ("POST", "/v1/media/browser-state"):
                let payload = try JSONDecoder().decode(BrowserMediaStatePayload.self, from: request.body)
                let bounded = Array(payload.sessions.prefix(20))
                if let browserMediaHandler {
                    await browserMediaHandler(bounded)
                }
                let commands = drainBrowserCommands()
                let origin = request.headers["origin"] ?? ""
                let corsHeaders: [String: String] = Self.isAllowedBrowserExtensionOrigin(origin)
                    ? ["Access-Control-Allow-Origin": origin]
                    : [:]
                session.sendJSON(
                    status: 200,
                    body: BrowserMediaStateResponse(ok: true, accepted: bounded.count, commands: commands),
                    extraHeaders: corsHeaders
                )
            case ("POST", "/v1/chat/stream"):
                try await streamChat(request, session: session)
            case ("POST", "/v1/cancel"):
                queue.async { [weak self] in
                    guard let self else { return }
                    for (id, task) in self.activeTasks where id != session.id {
                        task.cancel()
                    }
                }
                session.sendJSON(status: 200, body: ["cancelled": true])
            default:
                session.sendJSON(status: 404, body: ["error": "Route not found."])
            }
        } catch let decoding as DecodingError {
            session.sendJSON(status: 400, body: ["error": "Invalid JSON: \(decoding.localizedDescription)"])
        } catch is CancellationError {
            session.sendJSON(status: 499, body: ["error": "Request cancelled."])
        } catch {
            session.sendJSON(status: 500, body: ["error": error.localizedDescription])
        }
    }

    private func executeToolRequest(_ request: AgentHTTPRequest, session: AgentClientSession) async throws {
        let decoded = try JSONDecoder().decode(AgentExecutionRequest.self, from: request.body)
        let descriptor = AgentToolCatalog.descriptor(for: decoded.tool, arguments: decoded.arguments)
        let callID = decoded.callID ?? UUID().uuidString
        let call = AIToolCall(id: callID, name: decoded.tool.rawValue, arguments: decoded.arguments.jsonString())
        let description = executor.approvalDescription(for: call)
        if descriptor.requiresConfirmation {
            await publish(AgentActivity(
                callID: callID,
                tool: decoded.tool,
                phase: .waitingForApproval,
                title: descriptor.title,
                detail: description.detail,
                risk: descriptor.risk
            ))
            let approval = AgentApprovalRequest(
                callID: callID,
                tool: decoded.tool,
                title: displayTitle(descriptor: descriptor, fallback: description.title),
                detail: description.detail,
                risk: descriptor.risk
            )
            let approved = await approvalHandler(approval)
            guard approved else {
                await publish(AgentActivity(
                    callID: callID,
                    tool: decoded.tool,
                    phase: .denied,
                    title: descriptor.title,
                    detail: "Denied by user.",
                    risk: descriptor.risk
                ))
                session.sendJSON(status: 200, body: AgentExecutionResponse(success: false, output: "Permission denied by user.", citations: nil))
                return
            }
        }
        await publish(AgentActivity(
            callID: callID,
            tool: decoded.tool,
            phase: .running,
            title: descriptor.title,
            detail: description.detail,
            risk: descriptor.risk
        ))
        let result = await executor.execute(
            tool: decoded.tool,
            arguments: decoded.arguments,
            searchProvider: searchProvider()
        )
        await publish(AgentActivity(
            callID: callID,
            tool: decoded.tool,
            phase: result.success ? .succeeded : .failed,
            title: descriptor.title,
            detail: String(result.output.replacingOccurrences(of: "\n", with: " ").prefix(320)),
            risk: descriptor.risk
        ))
        session.sendJSON(status: 200, body: AgentExecutionResponse(success: result.success, output: result.output, citations: result.citations))
    }

    private func streamChat(_ request: AgentHTTPRequest, session: AgentClientSession) async throws {
        let decoded = try JSONDecoder().decode(AgentChatRequest.self, from: request.body)
        session.beginSSE()
        let orchestrator = AgentOrchestrator(executor: executor, approvalHandler: approvalHandler)
        do {
            try await orchestrator.run(request: decoded) { [weak self] event in
                guard let self else { return }
                if event.type == "activity", let activity = event.activity {
                    await self.publish(activity)
                }
                await session.sendSSE(event)
            }
            await session.sendSSE(.done())
            await session.finishSSE()
        } catch is CancellationError {
            await session.sendSSE(.error("Execution stopped by user."))
            await session.sendSSE(.done())
            await session.finishSSE()
        } catch {
            await session.sendSSE(.error(error.localizedDescription))
            await session.sendSSE(.done())
            await session.finishSSE()
        }
    }

    private func publish(_ activity: AgentActivity) async {
        await activityHandler(activity)
        let envelope = AgentStreamEnvelope.activity(activity)
        guard let data = try? JSONEncoder().encode(envelope),
              let text = String(data: data, encoding: .utf8) else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { [weak self] in
                self?.webSockets.values.forEach { $0.sendWebSocketText(text) }
                continuation.resume()
            }
        }
    }

    private func displayTitle(descriptor: AgentToolDescriptor, fallback: String) -> String {
        fallback.isEmpty ? descriptor.title : fallback
    }

    static func isAllowedBrowserExtensionOrigin(_ origin: String) -> Bool {
        let lower = origin.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.hasPrefix("chrome-extension://") || lower.hasPrefix("moz-extension://")
    }

    static func isAllowedHostAndOrigin(headers: [String: String], path: String, method: String) -> Bool {
        if let rawHost = headers["host"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !rawHost.isEmpty {
            let hostOnly: String
            if rawHost.hasPrefix("["), let close = rawHost.firstIndex(of: "]") {
                hostOnly = String(rawHost[rawHost.startIndex...close])
            } else {
                hostOnly = rawHost.split(separator: ":", maxSplits: 1).first.map(String.init) ?? rawHost
            }
            guard hostOnly == "127.0.0.1" || hostOnly == "localhost" || hostOnly == "[::1]" || hostOnly == "::1" else {
                return false
            }
        }
        if let origin = headers["origin"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !origin.isEmpty {
            let isExtensionRoute = path == "/v1/media/browser-state" && (method == "POST" || method == "OPTIONS")
            if isExtensionRoute && isAllowedBrowserExtensionOrigin(origin) {
                return true
            }
            guard let url = URL(string: origin),
                  let host = url.host?.lowercased(),
                  host == "127.0.0.1" || host == "localhost" || host == "::1" else {
                return false
            }
        }
        return true
    }

    private func isAuthorized(_ request: AgentHTTPRequest, allowQueryToken: Bool) -> Bool {
        var supplied: String?
        if let header = request.headers["authorization"] {
            if header.lowercased().hasPrefix("bearer ") {
                supplied = String(header.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if supplied == nil, allowQueryToken {
            supplied = request.query["token"]
        }
        guard let supplied else { return false }
        return constantTimeEqual(supplied, token)
    }

    private func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8)
        let right = Array(rhs.utf8)
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for index in left.indices { difference |= left[index] ^ right[index] }
        return difference == 0
    }
}

private final class AgentClientSession: @unchecked Sendable {
    let id: UUID
    var onClose: (() -> Void)?
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let sendQueue = DispatchQueue(label: "com.macpilot.agent.session.send")
    private let lock = NSLock()
    private var closed = false
    private var webSocket = false
    private var completedResponse = false
    private var websocketBuffer = Data()
    private var onWebSocketClose: (() -> Void)?

    var hasCompletedResponse: Bool {
        lock.lock(); defer { lock.unlock() }
        return completedResponse || webSocket
    }

    init(id: UUID, connection: NWConnection, queue: DispatchQueue) {
        self.id = id
        self.connection = connection
        self.queue = queue
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.handleClosed()
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    func readRequest(completion: @escaping (Result<AgentHTTPRequest, Error>) -> Void) {
        var buffer = Data()
        let delimiter = Data("\r\n\r\n".utf8)

        func receiveMore() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
                if let error {
                    completion(.failure(error))
                    return
                }
                if let data { buffer.append(data) }
                if buffer.count > 2_200_000 {
                    completion(.failure(AgentError.requestTooLarge))
                    return
                }
                if let range = buffer.range(of: delimiter) {
                    let headerData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
                    guard let parsed = Self.parseRequestHead(headerData) else {
                        completion(.failure(AgentError.toolFailed("Malformed HTTP request.")))
                        return
                    }
                    let contentLength = Int(parsed.headers["content-length"] ?? "0") ?? 0
                    if contentLength < 0 || contentLength > 2_000_000 {
                        completion(.failure(AgentError.requestTooLarge))
                        return
                    }
                    let bodyStart = range.upperBound
                    if buffer.count - bodyStart >= contentLength {
                        let body = contentLength == 0
                            ? Data()
                            : buffer.subdata(in: bodyStart..<(bodyStart + contentLength))
                        completion(.success(AgentHTTPRequest(
                            method: parsed.method,
                            target: parsed.target,
                            path: parsed.path,
                            headers: parsed.headers,
                            query: parsed.query,
                            body: body
                        )))
                        return
                    }
                }
                if isComplete {
                    completion(.failure(AgentError.toolFailed("Incomplete HTTP request.")))
                    return
                }
                receiveMore()
            }
        }
        receiveMore()
    }

    private static func parseRequestHead(_ data: Data) -> (method: String, target: String, path: String, headers: [String: String], query: [String: String])? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let lines = text.components(separatedBy: "\r\n")
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ", maxSplits: 2).map(String.init)
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let separator = line.firstIndex(of: ":") else { continue }
            let key = line[..<separator].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = line[line.index(after: separator)...].trimmingCharacters(in: .whitespacesAndNewlines)
            headers[key] = value
        }
        let components = URLComponents(string: "http://127.0.0.1\(parts[1])")
        let path = components?.path ?? "/"
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            if let value = item.value { query[item.name] = value }
        }
        return (parts[0].uppercased(), parts[1], path, headers, query)
    }

    func upgradeToWebSocket(clientKey: String) {
        lock.lock()
        webSocket = true
        lock.unlock()
        let guid = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = Insecure.SHA1.hash(data: Data((clientKey + guid).utf8))
        let accept = Data(digest).base64EncodedString()
        let response = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
        sendRaw(Data(response.utf8))
    }

    func readWebSocketLoop(onDisconnected: @escaping () -> Void) {
        onWebSocketClose = onDisconnected
        func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
                guard let self else { return }
                if let data { self.websocketBuffer.append(data) }
                let frames = Self.extractWebSocketFrames(from: &self.websocketBuffer)
                for frame in frames {
                    switch frame.opcode {
                    case 0x8:
                        self.sendWebSocketFrame(opcode: 0x8, payload: Data())
                        self.close()
                        return
                    case 0x9:
                        self.sendWebSocketFrame(opcode: 0xA, payload: frame.payload)
                    default:
                        break
                    }
                }
                if error != nil || isComplete {
                    self.close()
                    return
                }
                receive()
            }
        }
        receive()
    }

    private static func extractWebSocketFrames(from buffer: inout Data) -> [(opcode: UInt8, payload: Data)] {
        var frames: [(UInt8, Data)] = []
        while buffer.count >= 2 {
            let bytes = Array(buffer)
            let opcode = bytes[0] & 0x0F
            let masked = (bytes[1] & 0x80) != 0
            var length = Int(bytes[1] & 0x7F)
            var offset = 2
            if length == 126 {
                guard bytes.count >= 4 else { break }
                length = (Int(bytes[2]) << 8) | Int(bytes[3])
                offset = 4
            } else if length == 127 {
                guard bytes.count >= 10 else { break }
                var value: UInt64 = 0
                for index in 2..<10 { value = (value << 8) | UInt64(bytes[index]) }
                guard value <= 1_000_000 else { buffer.removeAll(); break }
                length = Int(value)
                offset = 10
            }
            let maskLength = masked ? 4 : 0
            let total = offset + maskLength + length
            guard bytes.count >= total else { break }
            var payload = Data(bytes[(offset + maskLength)..<total])
            if masked {
                let mask = Array(bytes[offset..<(offset + 4)])
                for index in payload.indices {
                    let maskByte = mask[(index - payload.startIndex) % 4]
                    payload[index] ^= maskByte
                }
            }
            frames.append((opcode, payload))
            buffer.removeFirst(total)
        }
        return frames
    }

    func sendJSON<T: Encodable>(status: Int, body: T, extraHeaders: [String: String] = [:]) {
        guard let data = try? JSONEncoder().encode(body) else {
            sendJSON(status: 500, body: ["error": "Response encoding failed."])
            return
        }
        sendResponse(status: status, contentType: "application/json; charset=utf-8", body: data, extraHeaders: extraHeaders)
    }

    private func sendResponse(status: Int, contentType: String, body: Data, extraHeaders: [String: String] = [:]) {
        markCompletedResponse()
        let reason = Self.reasonPhrase(status)
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "X-Content-Type-Options: nosniff\r\n"
        head += "X-Frame-Options: DENY\r\n"
        head += "Content-Security-Policy: default-src 'none'\r\n"
        for (key, value) in extraHeaders {
            head += "\(key): \(value)\r\n"
        }
        head += "Connection: close\r\n\r\n"
        var response = Data(head.utf8)
        response.append(body)
        sendQueue.async { [weak self] in
            guard let self, !self.isClosed else { return }
            self.connection.send(content: response, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                self.close()
            })
        }
    }

    func beginSSE() {
        markCompletedResponse()
        let head = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nCache-Control: no-cache, no-transform\r\nX-Accel-Buffering: no\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n"
        sendRaw(Data(head.utf8))
    }

    func sendSSE(_ envelope: AgentStreamEnvelope) async {
        guard let json = try? JSONEncoder().encode(envelope) else { return }
        var payload = Data("data: ".utf8)
        payload.append(json)
        payload.append(Data("\n\n".utf8))
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sendChunk(payload) { continuation.resume() }
        }
    }

    func finishSSE() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sendQueue.async { [weak self] in
                guard let self, !self.isClosed else { continuation.resume(); return }
                self.connection.send(content: Data("0\r\n\r\n".utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                    self.close()
                    continuation.resume()
                })
            }
        }
    }

    private func sendChunk(_ payload: Data, completion: @escaping () -> Void) {
        sendQueue.async { [weak self] in
            guard let self, !self.isClosed else { completion(); return }
            var frame = Data("\(String(payload.count, radix: 16))\r\n".utf8)
            frame.append(payload)
            frame.append(Data("\r\n".utf8))
            self.connection.send(content: frame, completion: .contentProcessed { error in
                if error != nil { self.handleClosed() }
                completion()
            })
        }
    }

    func sendWebSocketText(_ text: String) {
        sendWebSocketFrame(opcode: 0x1, payload: Data(text.utf8))
    }

    private func sendWebSocketFrame(opcode: UInt8, payload: Data) {
        var frame = Data([0x80 | opcode])
        if payload.count < 126 {
            frame.append(UInt8(payload.count))
        } else if payload.count <= 65_535 {
            frame.append(126)
            frame.append(UInt8((payload.count >> 8) & 0xFF))
            frame.append(UInt8(payload.count & 0xFF))
        } else {
            frame.append(127)
            let length = UInt64(payload.count)
            for shift in stride(from: 56, through: 0, by: -8) {
                frame.append(UInt8((length >> UInt64(shift)) & 0xFF))
            }
        }
        frame.append(payload)
        sendQueue.async { [weak self] in
            guard let self, !self.isClosed else { return }
            self.connection.send(content: frame, completion: .contentProcessed { error in
                if error != nil { self.handleClosed() }
            })
        }
    }

    private func sendRaw(_ data: Data) {
        sendQueue.async { [weak self] in
            guard let self, !self.isClosed else { return }
            self.connection.send(content: data, completion: .contentProcessed { error in
                if error != nil { self.handleClosed() }
            })
        }
    }

    private var isClosed: Bool {
        lock.lock(); defer { lock.unlock() }
        return closed
    }

    private func markCompletedResponse() {
        lock.lock(); completedResponse = true; lock.unlock()
    }

    private func handleClosed() {
        lock.lock()
        if closed { lock.unlock(); return }
        closed = true
        let closeCallback = onWebSocketClose
        let genericCallback = onClose
        lock.unlock()
        closeCallback?()
        genericCallback?()
    }

    func close() {
        handleClosed()
        connection.cancel()
    }

    private static func reasonPhrase(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 204: return "No Content"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 413: return "Payload Too Large"
        case 499: return "Client Closed Request"
        default: return "Internal Server Error"
        }
    }
}
