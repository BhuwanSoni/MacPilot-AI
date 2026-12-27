import Foundation

protocol AIProviding {
    func streamTurn(
        messages: [AIConversationMessage],
        tools: [AIToolDefinition],
        model: String,
        apiKey: String
    ) -> AsyncThrowingStream<AIStreamEvent, Error>
}

struct OpenAIWireMessage: Encodable {
    let role: String
    let content: String?
    let toolCallID: String?
    let toolCalls: [OpenAIWireToolCall]?

    init(_ message: AIConversationMessage) {
        role = message.role
        content = message.content
        toolCallID = message.toolCallID
        toolCalls = message.toolCalls?.map { call in
            OpenAIWireToolCall(
                id: call.id,
                function: .init(name: call.name, arguments: call.arguments)
            )
        }
    }

    enum CodingKeys: String, CodingKey {
        case role, content
        case toolCallID = "tool_call_id"
        case toolCalls = "tool_calls"
    }
}

struct OpenAIWireToolCall: Encodable {
    struct Function: Encodable {
        let name: String
        let arguments: String
    }

    let id: String
    let type = "function"
    let function: Function
}

private struct OpenAIRequest: Encodable {
    let model: String
    let messages: [OpenAIWireMessage]
    let stream: Bool
    let tools: [AIToolDefinition]?
}

struct OpenAIStreamEnvelope: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable {
            struct ToolCallDelta: Decodable {
                struct FunctionDelta: Decodable {
                    let name: String?
                    let arguments: String?
                }

                let index: Int?
                let id: String?
                let function: FunctionDelta?
            }

            let content: String?
            let toolCalls: [ToolCallDelta]?

            enum CodingKeys: String, CodingKey {
                case content
                case toolCalls = "tool_calls"
            }
        }

        let delta: Delta?
    }

    let choices: [Choice]?
    let error: JSONValue?
}

struct OpenAIStreamParser {
    private struct PendingToolCall {
        var id: String
        var name: String
        var arguments: String
    }

    private var pending: [Int: PendingToolCall] = [:]
    private var completed = false

    mutating func consume(line: String) throws -> [AIStreamEvent] {
        guard !completed, line.hasPrefix("data:") else { return [] }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" {
            completed = true
            return finish()
        }
        guard let data = payload.data(using: .utf8) else { return [] }
        let envelope: OpenAIStreamEnvelope
        do {
            envelope = try JSONDecoder().decode(OpenAIStreamEnvelope.self, from: data)
        } catch {
            return []
        }
        if let error = envelope.error {
            if case .object(let object) = error, let message = object["message"]?.stringValue {
                throw AIError.protocolError(message)
            }
            if let message = error.stringValue {
                throw AIError.protocolError(message)
            }
        }
        var events: [AIStreamEvent] = []
        for choice in envelope.choices ?? [] {
            guard let delta = choice.delta else { continue }
            if let content = delta.content, !content.isEmpty {
                events.append(.textDelta(content))
            }
            for toolDelta in delta.toolCalls ?? [] {
                let index = toolDelta.index ?? 0
                var call = pending[index] ?? PendingToolCall(
                    id: toolDelta.id ?? "call_\(UUID().uuidString)",
                    name: "",
                    arguments: ""
                )
                if let id = toolDelta.id, !id.isEmpty { call.id = id }
                if let name = toolDelta.function?.name, !name.isEmpty {
                    if call.name.isEmpty { call.name = name }
                    else if !call.name.hasSuffix(name) { call.name += name }
                }
                if let arguments = toolDelta.function?.arguments {
                    call.arguments += arguments
                }
                pending[index] = call
            }
        }
        return events
    }

    mutating func finish() -> [AIStreamEvent] {
        let calls = pending.keys.sorted().compactMap { index -> AIToolCall? in
            guard let call = pending[index], !call.name.isEmpty else { return nil }
            return AIToolCall(id: call.id, name: call.name, arguments: call.arguments)
        }
        pending.removeAll()
        return calls.isEmpty ? [] : [.toolCalls(calls)]
    }
}

struct OpenAIProvider: AIProviding {
    let baseURL: URL
    let session: URLSession

    init(baseURL: String, session: URLSession = .shared) throws {
        guard let url = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              scheme == "https" || (scheme == "http" && URLSafetyValidator.isLoopbackHost(host)) else {
            throw AIError.invalidBaseURL
        }
        self.baseURL = url
        self.session = session
    }

    func streamTurn(
        messages: [AIConversationMessage],
        tools: [AIToolDefinition],
        model: String,
        apiKey: String
    ) -> AsyncThrowingStream<AIStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let endpoint = baseURL.appendingPathComponent("chat/completions")
                    var request = URLRequest(url: endpoint)
                    request.httpMethod = "POST"
                    request.timeoutInterval = 120
                    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.httpBody = try JSONEncoder().encode(OpenAIRequest(
                        model: model,
                        messages: messages.map(OpenAIWireMessage.init),
                        stream: true,
                        tools: tools.isEmpty ? nil : tools
                    ))

                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
                    guard (200..<300).contains(http.statusCode) else {
                        var detail = ""
                        for try await line in bytes.lines {
                            detail += line + "\n"
                            if detail.count > 1_500 { break }
                        }
                        throw AIError.http(http.statusCode, detail)
                    }

                    var parser = OpenAIStreamParser()
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        for event in try parser.consume(line: line) {
                            continuation.yield(event)
                        }
                    }
                    for event in parser.finish() { continuation.yield(event) }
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
}

private struct OllamaWireMessage: Encodable {
    struct ToolCall: Encodable {
        struct Function: Encodable {
            let name: String
            let arguments: JSONValue
        }

        let function: Function
    }

    let role: String
    let content: String
    let toolName: String?
    let toolCalls: [ToolCall]?

    init(_ message: AIConversationMessage) {
        role = message.role
        content = message.content ?? ""
        toolName = message.toolName
        toolCalls = message.toolCalls?.map { call in
            ToolCall(function: .init(name: call.name, arguments: JSONValue.decodeArguments(call.arguments)))
        }
    }

    enum CodingKeys: String, CodingKey {
        case role, content
        case toolName = "tool_name"
        case toolCalls = "tool_calls"
    }
}

private struct OllamaChatRequest: Encodable {
    let model: String
    let messages: [OllamaWireMessage]
    let stream: Bool
    let tools: [AIToolDefinition]?
}

struct OllamaChatEnvelope: Decodable {
    struct Message: Decodable {
        struct ToolCall: Decodable {
            struct Function: Decodable {
                let name: String
                let arguments: JSONValue?
            }

            let function: Function
        }

        let content: String?
        let toolCalls: [ToolCall]?

        enum CodingKeys: String, CodingKey {
            case content
            case toolCalls = "tool_calls"
        }
    }

    let message: Message?
    let done: Bool?
    let error: String?
}

struct OllamaStreamParser {
    mutating func consume(line: String) throws -> [AIStreamEvent] {
        guard !line.isEmpty, let data = line.data(using: .utf8) else { return [] }
        let envelope = try JSONDecoder().decode(OllamaChatEnvelope.self, from: data)
        if let error = envelope.error { throw AIError.protocolError(error) }
        guard let message = envelope.message else { return [] }
        var events: [AIStreamEvent] = []
        if let content = message.content, !content.isEmpty {
            events.append(.textDelta(content))
        }
        if let calls = message.toolCalls, !calls.isEmpty {
            let mapped = calls.map { call in
                let arguments: String
                if let value = call.function.arguments {
                    arguments = value.stringValue ?? value.jsonString()
                } else {
                    arguments = "{}"
                }
                return AIToolCall(
                    id: "ollama_\(UUID().uuidString)",
                    name: call.function.name,
                    arguments: arguments
                )
            }
            events.append(.toolCalls(mapped))
        }
        return events
    }
}

struct OllamaProvider: AIProviding {
    let baseURL: URL
    let session: URLSession

    init(baseURL: String, session: URLSession = .shared) throws {
        guard let url = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              scheme == "https" || (scheme == "http" && URLSafetyValidator.isLoopbackHost(host)) else {
            throw AIError.invalidBaseURL
        }
        self.baseURL = url
        self.session = session
    }

    func streamTurn(
        messages: [AIConversationMessage],
        tools: [AIToolDefinition],
        model: String,
        apiKey: String
    ) -> AsyncThrowingStream<AIStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let endpoint = baseURL.appendingPathComponent("api/chat")
                    var request = URLRequest(url: endpoint)
                    request.httpMethod = "POST"
                    request.timeoutInterval = 180
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
                    request.httpBody = try JSONEncoder().encode(OllamaChatRequest(
                        model: model,
                        messages: messages.map(OllamaWireMessage.init),
                        stream: true,
                        tools: tools.isEmpty ? nil : tools
                    ))
                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
                    guard (200..<300).contains(http.statusCode) else {
                        var detail = ""
                        for try await line in bytes.lines {
                            detail += line + "\n"
                            if detail.count > 1_500 { break }
                        }
                        throw AIError.http(http.statusCode, detail)
                    }
                    var parser = OllamaStreamParser()
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        for event in try parser.consume(line: line) {
                            continuation.yield(event)
                        }
                        if let data = line.data(using: .utf8),
                           let envelope = try? JSONDecoder().decode(OllamaChatEnvelope.self, from: data),
                           envelope.done == true { break }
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
}

enum AIKeyStore {
    static let account = "openai-api-key"
    static let deepSeekAccount = "deepseek-api-key"

    static func account(for provider: AIProviderKind) -> String {
        switch provider {
        case .openAI: return account
        case .deepSeek: return deepSeekAccount
        case .ollama: return "ollama-local"
        }
    }

    static var hasKey: Bool { !(KeychainStore.value(account: account) ?? "").isEmpty }
    static func hasKey(for provider: AIProviderKind) -> Bool {
        !provider.requiresAPIKey || !(KeychainStore.value(account: account(for: provider)) ?? "").isEmpty
    }
    static func load() -> String? { KeychainStore.value(account: account) }
    static func load(for provider: AIProviderKind) -> String? {
        KeychainStore.value(account: account(for: provider))
    }
    static func save(_ key: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { KeychainStore.delete(account: account) }
        else { try KeychainStore.set(trimmed, account: account) }
    }
    static func save(_ key: String, for provider: AIProviderKind) throws {
        guard provider.requiresAPIKey else { return }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { KeychainStore.delete(account: account(for: provider)) }
        else { try KeychainStore.set(trimmed, account: account(for: provider)) }
    }
    static func delete() { KeychainStore.delete(account: account) }
    static func delete(for provider: AIProviderKind) {
        guard provider.requiresAPIKey else { return }
        KeychainStore.delete(account: account(for: provider))
    }
}

enum AIProviderFactory {
    static func make(settings: AppSettings) throws -> AIProviding {
        switch settings.activeAIProvider {
        case .openAI, .deepSeek:
            return try OpenAIProvider(baseURL: settings.aiBaseURL)
        case .ollama:
            return try OllamaProvider(baseURL: settings.aiBaseURL)
        }
    }
}
