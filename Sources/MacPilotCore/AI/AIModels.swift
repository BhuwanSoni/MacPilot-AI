import Foundation

enum JSONValue: Codable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    var stringValue: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }

    var doubleValue: Double? {
        switch self {
        case .number(let value): return value
        case .string(let value): return Double(value)
        default: return nil
        }
    }

    var boolValue: Bool? {
        guard case .bool(let value) = self else { return nil }
        return value
    }

    var objectValue: [String: JSONValue]? {
        guard case .object(let value) = self else { return nil }
        return value
    }

    static func decodeArguments(_ raw: String) -> JSONValue {
        guard let data = raw.data(using: .utf8),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return .object([:])
        }
        return value
    }

    func jsonString() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self),
              let string = String(data: data, encoding: .utf8) else { return "{}" }
        return string
    }
}

struct AIChatAttachment: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var path: String
    var byteCount: Int
    var kind: String
}

enum ChatRole: String, Codable {
    case system, user, assistant
}

struct AIChatMessage: Identifiable, Equatable {
    var id: UUID
    var role: ChatRole
    var content: String
    var createdAt: Date
    var attachments: [AIChatAttachment] = []
}

struct ConversationSummary: Identifiable, Equatable {
    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
}

struct AIToolCall: Codable, Equatable {
    let id: String
    let name: String
    let arguments: String
}

struct AIConversationMessage: Codable, Equatable {
    let role: String
    let content: String?
    let toolCallID: String?
    let toolName: String?
    let toolCalls: [AIToolCall]?

    init(
        role: String,
        content: String? = nil,
        toolCallID: String? = nil,
        toolName: String? = nil,
        toolCalls: [AIToolCall]? = nil
    ) {
        self.role = role
        self.content = content
        self.toolCallID = toolCallID
        self.toolName = toolName
        self.toolCalls = toolCalls
    }
}

struct AIToolDefinition: Codable, Equatable {
    struct FunctionDefinition: Codable, Equatable {
        let name: String
        let description: String
        let parameters: JSONValue
    }

    let type: String
    let function: FunctionDefinition

    init(name: String, description: String, parameters: JSONValue) {
        type = "function"
        function = FunctionDefinition(name: name, description: description, parameters: parameters)
    }
}

enum AIStreamEvent {
    case textDelta(String)
    case toolCalls([AIToolCall])
}

enum AIError: LocalizedError {
    case missingAPIKey
    case invalidBaseURL
    case invalidResponse
    case http(Int, String)
    case protocolError(String)
    case noConversation

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Add an API key for the selected cloud provider in Settings. A ChatGPT subscription does not automatically provide API credits."
        case .invalidBaseURL:
            return "The API base URL is invalid."
        case .invalidResponse:
            return "The AI provider returned an invalid response."
        case .http(let status, let detail):
            if status == 401 { return "The API key was rejected (401). Check your key and billing status." }
            if status == 429 { return "The provider rate limit was reached (429). Wait and try again." }
            return "AI request failed with HTTP \(status). \(detail.prefix(300))"
        case .protocolError(let detail):
            return "AI stream error: \(detail)"
        case .noConversation:
            return "No conversation is selected."
        }
    }
}
