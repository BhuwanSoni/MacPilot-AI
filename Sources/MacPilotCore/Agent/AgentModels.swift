import Foundation

enum WebSearchProviderKind: String, Codable, CaseIterable, Identifiable {
    case duckDuckGo
    case brave
    case tavily

    var id: String { rawValue }

    var label: String {
        switch self {
        case .duckDuckGo: return "DuckDuckGo (public results)"
        case .brave: return "Brave Search API"
        case .tavily: return "Tavily Search API"
        }
    }

    var requiresAPIKey: Bool { self != .duckDuckGo }

    var keychainAccount: String? {
        switch self {
        case .duckDuckGo: return nil
        case .brave: return "brave-search-api-key"
        case .tavily: return "tavily-search-api-key"
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .duckDuckGo: return "No key required"
        case .brave: return "BSA…"
        case .tavily: return "tvly-…"
        }
    }
}

enum AgentToolName: String, Codable, CaseIterable, Identifiable {
    case openApplication = "open_application"
    case openURL = "open_url"
    case listApplications = "list_applications"
    case listDirectory = "list_directory"
    case readFile = "read_file"
    case writeFile = "write_file"
    case createDirectory = "create_directory"
    case moveFile = "move_file"
    case runTerminal = "run_terminal"
    case webSearch = "web_search"
    case fetchWebPage = "fetch_webpage"
    case captureScreen = "capture_screen"
    case clickAt = "click_at"
    case typeText = "type_text"
    case pressKey = "press_key"
    case wait = "wait"

    var id: String { rawValue }
}

enum AgentRiskLevel: String, Codable {
    case low, medium, high

    var label: String {
        switch self {
        case .low: return "Read-only / reversible"
        case .medium: return "Sensitive"
        case .high: return "Requires confirmation"
        }
    }
}

struct AgentCitation: Codable, Identifiable, Equatable {
    var id: String { url }
    let title: String
    let url: String
    let snippet: String
}

enum AgentActivityPhase: String, Codable {
    case queued, running, waitingForApproval, approved, denied, succeeded, failed, cancelled, info
}

struct AgentActivity: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date = Date()
    var callID: String?
    var tool: AgentToolName?
    var phase: AgentActivityPhase
    var title: String
    var detail: String
    var risk: AgentRiskLevel?
}

struct AgentApprovalRequest: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var callID: String
    var tool: AgentToolName
    var title: String
    var detail: String
    var risk: AgentRiskLevel
}

struct AgentToolResult: Codable, Equatable {
    let success: Bool
    let output: String
    let citations: [AgentCitation]?

    init(success: Bool, output: String, citations: [AgentCitation]? = nil) {
        self.success = success
        self.output = output
        self.citations = citations
    }

    var modelContent: String {
        let prefix = success ? "Tool succeeded." : "Tool failed."
        return "\(prefix)\n\(output)"
    }
}

struct AgentToolDescriptor: Codable, Identifiable, Equatable {
    let name: AgentToolName
    let title: String
    let symbol: String
    let summary: String
    let risk: AgentRiskLevel
    let requiresConfirmation: Bool
    let parameters: JSONValue

    var id: String { name.rawValue }

    var aiDefinition: AIToolDefinition {
        AIToolDefinition(name: name.rawValue, description: summary, parameters: parameters)
    }
}

enum AgentToolCatalog {
    static func descriptor(for name: AgentToolName) -> AgentToolDescriptor {
        all.first(where: { $0.name == name }) ?? all[0]
    }

    static func descriptor(for name: AgentToolName, arguments: JSONValue) -> AgentToolDescriptor {
        let base = descriptor(for: name)
        guard name == .openApplication,
              let rawPath = arguments.objectValue?["path"]?.stringValue,
              !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return base
        }
        return AgentToolDescriptor(
            name: base.name,
            title: base.title,
            symbol: base.symbol,
            summary: "Launch an explicit .app bundle path and expose that path to the configured AI provider. Requires explicit user approval before execution.",
            risk: .high,
            requiresConfirmation: true,
            parameters: base.parameters
        )
    }

    static func definition(for name: AgentToolName) -> AIToolDefinition {
        descriptor(for: name).aiDefinition
    }

    static let all: [AgentToolDescriptor] = [
        descriptor(
            .openApplication,
            title: "Open Application",
            symbol: "app.badge",
            summary: "Launch an installed macOS application by name or explicit .app path and verify that it opened. Explicit paths require user approval.",
            risk: .medium,
            confirmation: false,
            properties: ["name": stringProperty("Application name, for example Safari or Google Chrome"), "path": stringProperty("Optional absolute path to a .app bundle")],
            required: []
        ),
        descriptor(
            .openURL,
            title: "Open URL",
            symbol: "safari",
            summary: "Open an http/https URL or a web search in Chrome, Safari, or the default browser.",
            risk: .low,
            confirmation: false,
            properties: ["url": stringProperty("URL to open"), "browser": stringProperty("Optional browser: Chrome, Safari, or Default")],
            required: ["url"]
        ),
        descriptor(
            .listApplications,
            title: "List Applications",
            symbol: "square.grid.3x3.fill",
            summary: "List installed applications available on this Mac.",
            risk: .low,
            confirmation: false,
            properties: ["query": stringProperty("Optional case-insensitive name filter")],
            required: []
        ),
        descriptor(
            .listDirectory,
            title: "List Folder",
            symbol: "folder",
            summary: "List file and folder names in a local directory and send those names to the configured AI provider. Sensitive credential folders are blocked. Requires explicit user approval.",
            risk: .medium,
            confirmation: true,
            properties: ["path": stringProperty("Directory path, for example ~/Desktop"), "limit": integerProperty("Maximum entries to return (default 120)")],
            required: ["path"]
        ),
        descriptor(
            .readFile,
            title: "Read File",
            symbol: "doc.text",
            summary: "Read a UTF-8 text file and send its contents to the configured AI provider. Credential stores and private key material are blocked. Requires explicit user approval.",
            risk: .medium,
            confirmation: true,
            properties: ["path": stringProperty("Absolute path or ~-prefixed path"), "max_characters": integerProperty("Maximum characters to return (default 24000)")],
            required: ["path"]
        ),
        descriptor(
            .writeFile,
            title: "Write File",
            symbol: "square.and.pencil",
            summary: "Write or append text to a local file. Requires explicit user approval before execution.",
            risk: .high,
            confirmation: true,
            properties: ["path": stringProperty("Destination file path"), "content": stringProperty("Text content to write"), "append": boolProperty("Append instead of replacing the file")],
            required: ["path", "content"]
        ),
        descriptor(
            .createDirectory,
            title: "Create Folder",
            symbol: "folder.badge.plus",
            summary: "Create a local folder, including intermediate folders. Requires explicit user approval.",
            risk: .medium,
            confirmation: true,
            properties: ["path": stringProperty("Folder path to create")],
            required: ["path"]
        ),
        descriptor(
            .moveFile,
            title: "Move File",
            symbol: "arrow.right.doc.on.clipboard",
            summary: "Move or rename a local file or folder. Requires explicit user approval.",
            risk: .high,
            confirmation: true,
            properties: ["source": stringProperty("Existing source path"), "destination": stringProperty("Destination path")],
            required: ["source", "destination"]
        ),
        descriptor(
            .runTerminal,
            title: "Run Terminal Command",
            symbol: "terminal.fill",
            summary: "Run one zsh command and return stdout/stderr. Always shown to the user for explicit approval before execution.",
            risk: .high,
            confirmation: true,
            properties: ["command": stringProperty("Shell command to execute"), "working_directory": stringProperty("Optional working directory")],
            required: ["command"]
        ),
        descriptor(
            .webSearch,
            title: "Web Search",
            symbol: "globe",
            summary: "Search the live web and return ranked results with titles, URLs, and snippets for citation.",
            risk: .low,
            confirmation: false,
            properties: ["query": stringProperty("Search query"), "max_results": integerProperty("Number of results (default 5, maximum 10)")],
            required: ["query"]
        ),
        descriptor(
            .fetchWebPage,
            title: "Read Web Page",
            symbol: "doc.richtext",
            summary: "Fetch an http/https web page, extract readable text, and send that text to the configured AI provider. Requires explicit user approval.",
            risk: .medium,
            confirmation: true,
            properties: ["url": stringProperty("Page URL"), "max_characters": integerProperty("Maximum characters to return (default 14000)")],
            required: ["url"]
        ),
        descriptor(
            .captureScreen,
            title: "Understand Screen",
            symbol: "viewfinder",
            summary: "Capture the current screen with the system screencapture tool and extract visible text using on-device Vision OCR. Requires Screen Recording permission and confirmation.",
            risk: .medium,
            confirmation: true,
            properties: ["display": integerProperty("Optional display index (1 = main display)")],
            required: []
        ),
        descriptor(
            .clickAt,
            title: "Click Screen",
            symbol: "cursorarrow.click.2",
            summary: "Move the pointer and click at screen coordinates in points. Requires Accessibility permission and explicit confirmation.",
            risk: .high,
            confirmation: true,
            properties: ["x": numberProperty("Horizontal coordinate in screen points"), "y": numberProperty("Vertical coordinate in screen points"), "button": stringProperty("left or right (default left)")],
            required: ["x", "y"]
        ),
        descriptor(
            .typeText,
            title: "Type Text",
            symbol: "keyboard",
            summary: "Type Unicode text into the currently focused control. Requires Accessibility permission and explicit confirmation.",
            risk: .high,
            confirmation: true,
            properties: ["text": stringProperty("Text to type")],
            required: ["text"]
        ),
        descriptor(
            .pressKey,
            title: "Press Key",
            symbol: "keyboard.badge.ellipsis",
            summary: "Press a named key such as return, tab, escape, space, up, down, left, right, or a single character, optionally with command/shift/option/control modifiers. Requires Accessibility permission and explicit confirmation.",
            risk: .high,
            confirmation: true,
            properties: ["key": stringProperty("Key name or a single character"), "modifiers": arrayProperty("Optional modifiers: command, shift, option, control")],
            required: ["key"]
        ),
        descriptor(
            .wait,
            title: "Wait",
            symbol: "hourglass",
            summary: "Wait briefly for an application or page to update (maximum 10 seconds).",
            risk: .low,
            confirmation: false,
            properties: ["seconds": numberProperty("Seconds to wait (0.2–10)")],
            required: ["seconds"]
        )
    ]

    private static func descriptor(
        _ name: AgentToolName,
        title: String,
        symbol: String,
        summary: String,
        risk: AgentRiskLevel,
        confirmation: Bool,
        properties: [String: JSONValue],
        required: [String]
    ) -> AgentToolDescriptor {
        AgentToolDescriptor(
            name: name,
            title: title,
            symbol: symbol,
            summary: summary,
            risk: risk,
            requiresConfirmation: confirmation,
            parameters: .object([
                "type": .string("object"),
                "properties": .object(properties),
                "required": .array(required.map { .string($0) }),
                "additionalProperties": .bool(false)
            ])
        )
    }

    private static func stringProperty(_ description: String) -> JSONValue {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func integerProperty(_ description: String) -> JSONValue {
        .object(["type": .string("integer"), "description": .string(description)])
    }

    private static func numberProperty(_ description: String) -> JSONValue {
        .object(["type": .string("number"), "description": .string(description)])
    }

    private static func boolProperty(_ description: String) -> JSONValue {
        .object(["type": .string("boolean"), "description": .string(description)])
    }

    private static func arrayProperty(_ description: String) -> JSONValue {
        .object([
            "type": .string("array"),
            "description": .string(description),
            "items": .object(["type": .string("string")])
        ])
    }
}

struct AgentChatRequest: Codable {
    let provider: AIProviderKind
    let model: String
    let baseURL: String
    let systemPrompt: String
    let messages: [AIConversationMessage]
    let allowTools: Bool
    let searchProvider: WebSearchProviderKind
}

struct AgentStreamEnvelope: Codable {
    let type: String
    let text: String?
    let message: String?
    let activity: AgentActivity?
    let citations: [AgentCitation]?

    static func delta(_ text: String) -> AgentStreamEnvelope {
        AgentStreamEnvelope(type: "delta", text: text, message: nil, activity: nil, citations: nil)
    }

    static func activity(_ activity: AgentActivity) -> AgentStreamEnvelope {
        AgentStreamEnvelope(type: "activity", text: nil, message: nil, activity: activity, citations: nil)
    }

    static func citations(_ citations: [AgentCitation]) -> AgentStreamEnvelope {
        AgentStreamEnvelope(type: "citations", text: nil, message: nil, activity: nil, citations: citations)
    }

    static func error(_ message: String) -> AgentStreamEnvelope {
        AgentStreamEnvelope(type: "error", text: nil, message: message, activity: nil, citations: nil)
    }

    static func done() -> AgentStreamEnvelope {
        AgentStreamEnvelope(type: "done", text: nil, message: nil, activity: nil, citations: nil)
    }

    static func connected() -> AgentStreamEnvelope {
        AgentStreamEnvelope(type: "connected", text: nil, message: nil, activity: nil, citations: nil)
    }
}

struct AgentHealthResponse: Codable {
    let status: String
    let service: String
    let version: String
    let tools: Int
    let websocket: Bool
}

struct AgentExecutionRequest: Codable {
    let tool: AgentToolName
    let arguments: JSONValue
    let callID: String?
}

struct AgentExecutionResponse: Codable {
    let success: Bool
    let output: String
    let citations: [AgentCitation]?
}

enum AgentError: LocalizedError {
    case invalidArguments(String)
    case permissionRequired(String)
    case blockedPath(String)
    case toolFailed(String)
    case missingCredential(String)
    case serverUnavailable
    case unauthorized
    case requestTooLarge
    case noResults(String)

    var errorDescription: String? {
        switch self {
        case .invalidArguments(let detail): return "Invalid tool arguments: \(detail)"
        case .permissionRequired(let detail): return detail
        case .blockedPath(let detail): return detail
        case .toolFailed(let detail): return detail
        case .missingCredential(let detail): return detail
        case .serverUnavailable: return "The local MacPilot agent server is not running."
        case .unauthorized: return "The local agent token is missing or invalid."
        case .requestTooLarge: return "The request exceeds the local agent size limit."
        case .noResults(let detail): return detail
        }
    }
}
