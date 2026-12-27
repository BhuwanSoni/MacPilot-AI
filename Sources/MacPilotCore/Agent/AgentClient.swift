import Foundation

final class AgentClient: @unchecked Sendable {
    let baseURL: URL
    let token: String
    private let session: URLSession
    private let lock = NSLock()
    private var webSocketTask: URLSessionWebSocketTask?
    private var webSocketGeneration = UUID()
    private var shouldReconnect = false
    private var eventHandler: (@Sendable (AgentStreamEnvelope) -> Void)?
    private var stateHandler: (@Sendable (Bool) -> Void)?

    init(baseURL: URL, token: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    func checkHealth() async throws -> AgentHealthResponse {
        var request = URLRequest(url: baseURL.appendingPathComponent("health"))
        request.timeoutInterval = 10
        return try await self.request(request, decoding: AgentHealthResponse.self)
    }

    func executeTool(_ tool: AgentToolName, arguments: JSONValue, callID: String? = nil) async throws -> AgentExecutionResponse {
        let payload = AgentExecutionRequest(tool: tool, arguments: arguments, callID: callID)
        let request = try authorizedRequest(path: "v1/tools/execute", method: "POST", body: payload)
        return try await self.request(request, decoding: AgentExecutionResponse.self)
    }

    func recentActivity() async throws -> [AgentActivity] {
        let request = try authorizedRequest(path: "v1/activity", method: "GET")
        return try await self.request(request, decoding: [AgentActivity].self)
    }

    func cancelAll() {
        guard let request = try? authorizedRequest(path: "v1/cancel", method: "POST", body: ["cancel": true]) else { return }
        session.dataTask(with: request) { _, _, _ in }.resume()
    }

    func streamChat(_ chatRequest: AgentChatRequest) -> AsyncThrowingStream<AgentStreamEnvelope, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish(throwing: AgentError.serverUnavailable)
                    return
                }
                do {
                    let request = try self.authorizedRequest(path: "v1/chat/stream", method: "POST", body: chatRequest, timeout: 300)
                    let (bytes, response) = try await self.session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
                    guard (200..<300).contains(http.statusCode) else {
                        var detail = ""
                        for try await line in bytes.lines {
                            detail += line
                            if detail.count > 1_200 { break }
                        }
                        throw AgentError.toolFailed("Local agent returned HTTP \(http.statusCode). \(detail)")
                    }
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        guard let data = payload.data(using: .utf8),
                              let envelope = try? JSONDecoder().decode(AgentStreamEnvelope.self, from: data) else { continue }
                        continuation.yield(envelope)
                        if envelope.type == "done" { break }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func connectWebSocket(
        onEvent: @escaping @Sendable (AgentStreamEnvelope) -> Void,
        onState: @escaping @Sendable (Bool) -> Void
    ) {
        lock.lock()
        shouldReconnect = true
        eventHandler = onEvent
        stateHandler = onState
        let generation = UUID()
        webSocketGeneration = generation
        lock.unlock()
        openWebSocket(generation: generation)
    }

    func disconnectWebSocket() {
        lock.lock()
        shouldReconnect = false
        webSocketGeneration = UUID()
        let task = webSocketTask
        webSocketTask = nil
        eventHandler = nil
        let state = stateHandler
        stateHandler = nil
        lock.unlock()
        task?.cancel(with: .goingAway, reason: nil)
        state?(false)
    }

    private func openWebSocket(generation: UUID) {
        guard isCurrentGeneration(generation) else { return }
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return }
        components.scheme = baseURL.scheme == "https" ? "wss" : "ws"
        components.path = "/ws"
        components.queryItems = nil
        guard let url = components.url else { return }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let task = session.webSocketTask(with: request)
        lock.lock()
        if generation == webSocketGeneration {
            webSocketTask = task
        } else {
            lock.unlock()
            task.cancel(with: .goingAway, reason: nil)
            return
        }
        lock.unlock()
        task.resume()
        receiveWebSocket(task: task, generation: generation)
    }

    private func receiveWebSocket(task: URLSessionWebSocketTask, generation: UUID) {
        task.receive { [weak self, weak task] result in
            guard let self, self.isCurrentGeneration(generation) else { return }
            switch result {
            case .success(let message):
                let data: Data?
                switch message {
                case .string(let text): data = text.data(using: .utf8)
                case .data(let bytes): data = bytes
                @unknown default: data = nil
                }
                if let data, let envelope = try? JSONDecoder().decode(AgentStreamEnvelope.self, from: data) {
                    if envelope.type == "connected" {
                        self.currentStateHandler()?(true)
                    } else {
                        self.currentEventHandler()?(envelope)
                    }
                }
                if let task { self.receiveWebSocket(task: task, generation: generation) }
            case .failure:
                self.currentStateHandler()?(false)
                self.lock.lock()
                let reconnect = self.shouldReconnect && generation == self.webSocketGeneration
                if generation == self.webSocketGeneration { self.webSocketTask = nil }
                self.lock.unlock()
                if reconnect {
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) { [weak self] in
                        self?.openWebSocket(generation: generation)
                    }
                }
            }
        }
    }

    private func isCurrentGeneration(_ generation: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return shouldReconnect && generation == webSocketGeneration
    }

    private func currentEventHandler() -> (@Sendable (AgentStreamEnvelope) -> Void)? {
        lock.lock(); defer { lock.unlock() }
        return eventHandler
    }

    private func currentStateHandler() -> (@Sendable (Bool) -> Void)? {
        lock.lock(); defer { lock.unlock() }
        return stateHandler
    }

    private func authorizedRequest<T: Encodable>(path: String, method: String, body: T, timeout: TimeInterval = 20) throws -> URLRequest {
        let url = baseURL.appendingPathComponent(path)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    private func authorizedRequest(path: String, method: String, timeout: TimeInterval = 20) throws -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func request<T: Decodable>(_ request: URLRequest, decoding type: T.Type) async throws -> T {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw NetworkError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
                ?? String(data: data.prefix(400), encoding: .utf8)
                ?? "Unknown error"
            throw AgentError.toolFailed("Local agent returned HTTP \(http.statusCode). \(detail)")
        }
        do { return try JSONDecoder().decode(type, from: data) }
        catch { throw AgentError.toolFailed("Could not decode local agent response: \(error.localizedDescription)") }
    }
}
