import Foundation

struct AgentOrchestrator: Sendable {
    typealias EventEmitter = @Sendable (AgentStreamEnvelope) async -> Void
    typealias ApprovalHandler = @Sendable (AgentApprovalRequest) async -> Bool

    let executor: AgentToolExecutor
    let approvalHandler: ApprovalHandler

    func run(
        request: AgentChatRequest,
        emit: @escaping EventEmitter
    ) async throws {
        let provider = try makeProvider(for: request)
        let apiKey = AIKeyStore.load(for: request.provider) ?? ""
        if request.provider.requiresAPIKey, apiKey.isEmpty {
            throw AIError.missingAPIKey
        }

        let dateText = ISO8601DateFormatter().string(from: Date())
        let agentPrompt = """

        You are the reasoning layer for a local macOS computer agent. Current timestamp: \(dateText).
        You can call the provided tools to inspect the computer, open applications and URLs, read or organize files, run approved terminal commands, search the web, read web pages, and understand or control the screen.
        Rules:
        - Use tools when the user asks for current information, local files, app actions, or anything that cannot be answered reliably from memory.
        - For current-events or research questions, call web_search first, then fetch_webpage for the most relevant results when detail is needed.
        - Never invent file contents, web results, prices, URLs, or completed actions. Report tool failures honestly.
        - Sensitive actions (writes, moves, terminal commands, screen capture, click/type/key) pause for explicit user approval. Do not claim they happened if the user denies them.
        - When using web sources, cite source URLs in the final answer.
        - Verify tool output before claiming success, and keep the final answer clear and well structured in Markdown.
        """
        let system = request.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines) + "\n" + agentPrompt
        var messages = [AIConversationMessage(role: "system", content: system)] + request.messages
        let tools = request.allowTools ? AgentToolCatalog.all.map(\.aiDefinition) : []
        let maxToolRounds = 7

        for _ in 0..<maxToolRounds {
            try Task.checkCancellation()
            var streamedText = ""
            var toolCalls: [AIToolCall] = []
            for try await event in provider.streamTurn(
                messages: messages,
                tools: tools,
                model: request.model,
                apiKey: apiKey
            ) {
                try Task.checkCancellation()
                switch event {
                case .textDelta(let delta):
                    streamedText += delta
                    await emit(.delta(delta))
                case .toolCalls(let calls):
                    toolCalls.append(contentsOf: calls)
                }
            }
            guard !toolCalls.isEmpty else { return }

            messages.append(AIConversationMessage(
                role: "assistant",
                content: streamedText.isEmpty ? nil : streamedText,
                toolCalls: toolCalls
            ))

            for call in toolCalls {
                try Task.checkCancellation()
                let result = try await execute(
                    call: call,
                    searchProvider: request.searchProvider,
                    emit: emit
                )
                messages.append(AIConversationMessage(
                    role: "tool",
                    content: result.modelContent,
                    toolCallID: call.id,
                    toolName: call.name
                ))
            }
        }

        let stopMessage = "\n\n*Stopped after \(maxToolRounds) tool rounds to prevent an unbounded loop.*"
        await emit(.delta(stopMessage))
    }

    private func execute(
        call: AIToolCall,
        searchProvider: WebSearchProviderKind,
        emit: @escaping EventEmitter
    ) async throws -> AgentToolResult {
        guard let tool = AgentToolName(rawValue: call.name) else {
            let failure = AgentToolResult(success: false, output: "Unknown tool: \(call.name).")
            await emit(.activity(AgentActivity(
                callID: call.id,
                phase: .failed,
                title: "Unknown Tool",
                detail: call.name
            )))
            return failure
        }
        let arguments = AgentToolExecutor.arguments(from: call.arguments)
        let descriptor = AgentToolCatalog.descriptor(for: tool, arguments: .object(arguments))
        let description = detailText(for: tool, arguments: arguments, executor: executor)

        if descriptor.requiresConfirmation {
            let request = AgentApprovalRequest(
                callID: call.id,
                tool: tool,
                title: descriptor.title,
                detail: description,
                risk: descriptor.risk
            )
            await emit(.activity(AgentActivity(
                callID: call.id,
                tool: tool,
                phase: .waitingForApproval,
                title: descriptor.title,
                detail: description,
                risk: descriptor.risk
            )))
            let approved = await approvalHandler(request)
            try Task.checkCancellation()
            guard approved else {
                await emit(.activity(AgentActivity(
                    callID: call.id,
                    tool: tool,
                    phase: .denied,
                    title: descriptor.title,
                    detail: "Denied by user. \(description)",
                    risk: descriptor.risk
                )))
                return AgentToolResult(success: false, output: "The user denied permission for \(descriptor.title). The action was not executed.")
            }
        }

        await emit(.activity(AgentActivity(
            callID: call.id,
            tool: tool,
            phase: .running,
            title: descriptor.title,
            detail: description,
            risk: descriptor.risk
        )))
        let result = await executor.execute(
            tool: tool,
            arguments: .object(arguments),
            searchProvider: searchProvider
        )
        try Task.checkCancellation()
        if let citations = result.citations, !citations.isEmpty {
            await emit(.citations(citations))
        }
        let summarized = result.output
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        await emit(.activity(AgentActivity(
            callID: call.id,
            tool: tool,
            phase: result.success ? .succeeded : .failed,
            title: descriptor.title,
            detail: String(summarized.prefix(320)),
            risk: descriptor.risk
        )))
        return result
    }

    private func detailText(
        for tool: AgentToolName,
        arguments: [String: JSONValue],
        executor: AgentToolExecutor
    ) -> String {
        switch tool {
        case .webSearch:
            return "Search: \(arguments["query"]?.stringValue ?? "")"
        case .fetchWebPage:
            return "Fetch \(arguments["url"]?.stringValue ?? "URL") and send the extracted page text to the configured AI provider."
        case .openApplication:
            if let path = arguments["path"]?.stringValue, !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "Open explicit application bundle \(path). Its path is exposed to the configured AI provider."
            }
            return "Open: \(arguments["name"]?.stringValue ?? "application")"
        case .openURL:
            return "Open: \(arguments["url"]?.stringValue ?? "")"
        case .listDirectory:
            return "List file names in \(arguments["path"]?.stringValue ?? "the selected folder") and send them to the configured AI provider."
        case .readFile:
            let limit = Int(arguments["max_characters"]?.doubleValue ?? 24_000)
            return "Read up to \(limit) characters from \(arguments["path"]?.stringValue ?? "the selected file") and send the contents to the configured AI provider."
        case .writeFile, .createDirectory:
            return "\(arguments["path"]?.stringValue ?? "path")"
        case .listApplications:
            return arguments["query"]?.stringValue.map { "Filter: \($0)" } ?? "All installed applications"
        case .moveFile:
            return "Move: \(arguments["source"]?.stringValue ?? "") → \(arguments["destination"]?.stringValue ?? "")"
        case .wait:
            return "Wait \(arguments["seconds"]?.doubleValue ?? 1) seconds"
        case .runTerminal, .captureScreen, .clickAt, .typeText, .pressKey:
            let raw = JSONValue.object(arguments).jsonString()
            return executor.approvalDescription(for: AIToolCall(id: "preview", name: tool.rawValue, arguments: raw)).detail
        }
    }

    private func makeProvider(for request: AgentChatRequest) throws -> AIProviding {
        switch request.provider {
        case .openAI, .deepSeek:
            return try OpenAIProvider(baseURL: request.baseURL)
        case .ollama:
            return try OllamaProvider(baseURL: request.baseURL)
        }
    }
}
