import AppKit
import Foundation
import PDFKit

enum ChatAttachmentLoader {
    static func messages(from messages: [AIChatMessage]) -> [AIConversationMessage] {
        messages.compactMap { message in
            guard !message.content.isEmpty || !message.attachments.isEmpty else { return nil }
            let content = modelContent(displayText: message.content, attachments: message.attachments)
            return AIConversationMessage(role: message.role.rawValue, content: content)
        }
    }

    static func modelContent(displayText: String, attachments: [AIChatAttachment]) -> String {
        guard !attachments.isEmpty else { return displayText }
        var sections = [displayText].filter { !$0.isEmpty }
        for attachment in attachments {
            if let extracted = extractText(from: attachment) {
                sections.append("--- Attached file: \(attachment.name) ---\n\(extracted)")
            } else {
                sections.append("--- Attached file: \(attachment.name) ---\n[\(attachment.kind), \(attachment.byteCount) bytes. Text could not be extracted automatically. Local path: \(attachment.path)]")
            }
        }
        return sections.joined(separator: "\n\n")
    }

    static func extractText(from attachment: AIChatAttachment) -> String? {
        let url = URL(fileURLWithPath: attachment.path)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        if attachment.kind == "pdf", let document = PDFDocument(url: url), let text = document.string, !text.isEmpty {
            return truncated(text, limit: 30_000)
        }
        let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "bmp"]
        if imageExtensions.contains(url.pathExtension.lowercased()) { return nil }
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]), (values.fileSize ?? 0) <= 5_000_000 else { return nil }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty else { return nil }
        if data.prefix(4_096).contains(0) { return nil }
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { return nil }
        return truncated(text, limit: 30_000)
    }

    private static func truncated(_ text: String, limit: Int) -> String {
        text.count > limit ? String(text.prefix(limit)) + "\n…attachment truncated at \(limit) characters." : text
    }
}

@MainActor
final class AIChatStore: ObservableObject {
    @Published private(set) var conversations: [ConversationSummary] = []
    @Published private(set) var messages: [AIChatMessage] = []
    @Published private(set) var currentConversationID: UUID?
    @Published private(set) var isStreaming = false
    @Published var draft = ""
    @Published var errorMessage: String?
    @Published private(set) var hasAPIKey: Bool
    @Published var pendingAttachments: [AIChatAttachment] = []
    @Published var useAgentTools = true
    var onAssistantActivity: ((String, String) -> Void)?

    private let database: SQLiteDatabase?
    private let settingsStore: SettingsStore
    private let agentService: LocalAgentService
    private var streamTask: Task<Void, Never>?
    private var activeRunID: UUID?

    init(database: SQLiteDatabase?, settingsStore: SettingsStore, agentService: LocalAgentService) {
        self.database = database
        self.settingsStore = settingsStore
        self.agentService = agentService
        hasAPIKey = AIKeyStore.hasKey(for: settingsStore.settings.activeAIProvider)
        loadConversations()
        if let first = conversations.first { selectConversation(first.id) }
    }

    var currentConversationTitle: String {
        conversations.first(where: { $0.id == currentConversationID })?.title ?? "New Conversation"
    }

    var provider: AIProviderKind { settingsStore.settings.activeAIProvider }
    var providerRequiresAPIKey: Bool { provider.requiresAPIKey }

    func refreshAPIKeyState() {
        hasAPIKey = AIKeyStore.hasKey(for: provider)
    }

    func saveAPIKey(_ value: String) -> Bool {
        do {
            try AIKeyStore.save(value, for: provider)
            hasAPIKey = AIKeyStore.hasKey(for: provider)
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteAPIKey() {
        AIKeyStore.delete(for: provider)
        hasAPIKey = AIKeyStore.hasKey(for: provider)
    }

    func newConversation() {
        guard let database else {
            errorMessage = "Local database is unavailable."
            return
        }
        let id = UUID()
        let now = Date()
        do {
            try database.execute(
                "INSERT INTO conversations (id, title, created_at, updated_at) VALUES (?, ?, ?, ?)",
                bindings: [.text(id.uuidString), .text("New Conversation"), .real(now.timeIntervalSince1970), .real(now.timeIntervalSince1970)]
            )
            loadConversations()
            selectConversation(id)
            pendingAttachments = []
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func selectConversation(_ id: UUID) {
        cancelStreaming()
        currentConversationID = id
        pendingAttachments = []
        guard let database else { return }
        do {
            messages = try database.rows(
                "SELECT id, role, content, attachments_json, created_at FROM messages WHERE conversation_id=? ORDER BY created_at ASC",
                bindings: [.text(id.uuidString)]
            ).compactMap { row in
                guard let rawID = row.string("id"), let messageID = UUID(uuidString: rawID),
                      let role = ChatRole(rawValue: row.string("role") ?? ""),
                      let created = row.date("created_at") else { return nil }
                let attachments = Self.decodeAttachments(row.string("attachments_json"))
                return AIChatMessage(
                    id: messageID,
                    role: role,
                    content: row.string("content") ?? "",
                    createdAt: created,
                    attachments: attachments
                )
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteConversation(_ id: UUID) {
        guard let database else { return }
        do {
            try database.execute("DELETE FROM conversations WHERE id=?", bindings: [.text(id.uuidString)])
            loadConversations()
            if currentConversationID == id {
                currentConversationID = nil
                messages = []
                pendingAttachments = []
                if let first = conversations.first { selectConversation(first.id) }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearCurrentConversation() {
        guard let id = currentConversationID, let database else { return }
        do {
            try database.execute("DELETE FROM messages WHERE conversation_id=?", bindings: [.text(id.uuidString)])
            messages = []
            pendingAttachments = []
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func chooseAttachments() {
        let panel = NSOpenPanel()
        panel.title = "Attach Files"
        panel.prompt = "Attach"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.message = "Attach text, source code, Markdown, CSV, JSON, or PDF files. Images are listed as metadata only."
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { addAttachment(url: url) }
    }

    func addAttachment(url: URL) {
        guard pendingAttachments.count < 8 else {
            errorMessage = "A message can include up to 8 attachments."
            return
        }
        let standardized = url.standardizedFileURL
        guard !pendingAttachments.contains(where: { $0.path == standardized.path }) else { return }
        let attributes = try? FileManager.default.attributesOfItem(atPath: standardized.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard size <= 8_000_000 else {
            errorMessage = "\(standardized.lastPathComponent) is larger than the 8 MB attachment limit."
            return
        }
        let ext = standardized.pathExtension.lowercased()
        let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "bmp"]
        let kind = ext == "pdf" ? "pdf" : (imageExtensions.contains(ext) ? "image" : "text")
        pendingAttachments.append(AIChatAttachment(
            name: standardized.lastPathComponent,
            path: standardized.path,
            byteCount: size,
            kind: kind
        ))
        errorMessage = nil
    }

    func removeAttachment(id: UUID) {
        pendingAttachments.removeAll { $0.id == id }
    }

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = pendingAttachments
        guard (!text.isEmpty || !attachments.isEmpty), !isStreaming else { return }
        guard AIKeyStore.hasKey(for: settingsStore.settings.activeAIProvider) else {
            errorMessage = AIError.missingAPIKey.localizedDescription
            return
        }
        if currentConversationID == nil { newConversation() }
        guard let conversationID = currentConversationID, let database else {
            errorMessage = AIError.noConversation.localizedDescription
            return
        }
        draft = ""
        pendingAttachments = []
        errorMessage = nil

        let userMessage = AIChatMessage(id: UUID(), role: .user, content: text, createdAt: Date(), attachments: attachments)
        let assistantID = UUID()
        do {
            try insertMessage(userMessage, conversationID: conversationID)
            messages.append(userMessage)
            if messages.filter({ $0.role == .user }).count == 1 {
                let titleSource = text.isEmpty ? (attachments.first?.name ?? "Attachment") : text
                let title = String(titleSource.prefix(52)).replacingOccurrences(of: "\n", with: " ")
                try database.execute("UPDATE conversations SET title=?, updated_at=? WHERE id=?", bindings: [.text(title), .real(Date().timeIntervalSince1970), .text(conversationID.uuidString)])
                loadConversations()
            }
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        let apiMessages = ChatAttachmentLoader.messages(
            from: messages.filter { !$0.content.isEmpty || !$0.attachments.isEmpty }
        )
        messages.append(AIChatMessage(id: assistantID, role: .assistant, content: "", createdAt: Date()))
        let runID = UUID()
        activeRunID = runID
        isStreaming = true
        let activityText = text.isEmpty ? (attachments.first?.name ?? "Attachment") : text
        let activityPreview = String(activityText.prefix(54)).replacingOccurrences(of: "\n", with: " ")
        onAssistantActivity?("MacPilot AI", "Working on \(activityPreview)")

        let settings = settingsStore.settings
        let request = AgentChatRequest(
            provider: settings.activeAIProvider,
            model: settings.aiModel,
            baseURL: settings.aiBaseURL,
            systemPrompt: settings.aiSystemPrompt,
            messages: apiMessages,
            allowTools: useAgentTools,
            searchProvider: settings.activeAgentSearchProvider
        )

        streamTask = Task { [weak self] in
            guard let self else { return }
            var citations: [AgentCitation] = []
            var seenCitationURLs = Set<String>()
            var streamError: String?
            do {
                let stream = try self.agentService.streamChat(request)
                for try await envelope in stream {
                    guard !Task.isCancelled, self.activeRunID == runID else { break }
                    switch envelope.type {
                    case "delta":
                        if let delta = envelope.text,
                           let index = self.messages.firstIndex(where: { $0.id == assistantID }) {
                            self.messages[index].content += delta
                        }
                    case "citations":
                        for citation in envelope.citations ?? [] where seenCitationURLs.insert(citation.url).inserted {
                            citations.append(citation)
                        }
                    case "activity":
                        if let activity = envelope.activity {
                            self.agentService.ingestActivity(activity)
                        }
                    case "error":
                        streamError = envelope.message ?? "The agent returned an error."
                    case "done":
                        break
                    default:
                        break
                    }
                }
                if let streamError, self.activeRunID == runID {
                    self.errorMessage = streamError
                }
                if self.activeRunID == runID {
                    self.finishStreaming(assistantID: assistantID, conversationID: conversationID, citations: citations)
                }
            } catch is CancellationError {
                if self.activeRunID == runID {
                    self.finishStreaming(assistantID: assistantID, conversationID: conversationID, interrupted: true, citations: citations)
                }
            } catch {
                if self.activeRunID == runID {
                    self.errorMessage = error.localizedDescription
                    self.agentService.cancelActiveRun()
                    let hasContent = self.messages.first(where: { $0.id == assistantID })?.content.isEmpty == false
                    if hasContent {
                        self.finishStreaming(assistantID: assistantID, conversationID: conversationID, interrupted: true, citations: citations)
                    } else {
                        self.messages.removeAll { $0.id == assistantID }
                        self.isStreaming = false
                        self.streamTask = nil
                        self.activeRunID = nil
                        self.onAssistantActivity?("MacPilot AI", "Request failed — open MacPilot for details")
                    }
                }
            }
        }
    }

    func cancelStreaming() {
        activeRunID = nil
        streamTask?.cancel()
        streamTask = nil
        agentService.cancelActiveRun()
        isStreaming = false
        if let last = messages.last, last.role == .assistant, last.content.isEmpty {
            messages.removeLast()
        }
        onAssistantActivity?("MacPilot AI", "Generation stopped")
    }

    func copy(_ message: AIChatMessage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message.content, forType: .string)
    }

    private func finishStreaming(
        assistantID: UUID,
        conversationID: UUID,
        interrupted: Bool = false,
        citations: [AgentCitation] = []
    ) {
        isStreaming = false
        streamTask = nil
        activeRunID = nil
        guard let index = messages.firstIndex(where: { $0.id == assistantID }) else { return }
        if interrupted, !messages[index].content.isEmpty {
            messages[index].content += "\n\n*Response interrupted.*"
        }
        if !citations.isEmpty, !messages[index].content.contains("\n\nSources\n") {
            let sourceLines = citations.prefix(8).map { citation in
                let safeTitle = citation.title.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
                return "- [\(safeTitle)](\(citation.url))"
            }.joined(separator: "\n")
            messages[index].content += "\n\nSources\n" + sourceLines
        }
        let message = messages[index]
        guard !message.content.isEmpty else {
            messages.remove(at: index)
            return
        }
        do {
            try insertMessage(message, conversationID: conversationID)
            try database?.execute("UPDATE conversations SET updated_at=? WHERE id=?", bindings: [.real(Date().timeIntervalSince1970), .text(conversationID.uuidString)])
            loadConversations()
        } catch {
            errorMessage = error.localizedDescription
        }
        let summary = message.content
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "#", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let preview = summary.count > 72 ? String(summary.prefix(72)) + "…" : summary
        onAssistantActivity?(
            interrupted ? "MacPilot AI · Interrupted" : "MacPilot AI · Reply ready",
            preview.isEmpty ? "Response complete" : preview
        )
    }

    private func insertMessage(_ message: AIChatMessage, conversationID: UUID) throws {
        let attachmentsJSON = Self.encodeAttachments(message.attachments)
        try database?.execute(
            "INSERT OR REPLACE INTO messages (id, conversation_id, role, content, attachments_json, created_at) VALUES (?, ?, ?, ?, ?, ?)",
            bindings: [
                .text(message.id.uuidString),
                .text(conversationID.uuidString),
                .text(message.role.rawValue),
                .text(message.content),
                .text(attachmentsJSON),
                .real(message.createdAt.timeIntervalSince1970)
            ]
        )
    }

    private func loadConversations() {
        guard let database else { return }
        do {
            conversations = try database.rows("SELECT id, title, created_at, updated_at FROM conversations ORDER BY updated_at DESC")
                .compactMap { row in
                    guard let rawID = row.string("id"), let id = UUID(uuidString: rawID),
                          let created = row.date("created_at"), let updated = row.date("updated_at") else { return nil }
                    return ConversationSummary(id: id, title: row.string("title") ?? "Conversation", createdAt: created, updatedAt: updated)
                }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func encodeAttachments(_ attachments: [AIChatAttachment]) -> String {
        guard let data = try? JSONEncoder().encode(attachments),
              let string = String(data: data, encoding: .utf8) else { return "[]" }
        return string
    }

    private static func decodeAttachments(_ raw: String?) -> [AIChatAttachment] {
        guard let raw, let data = raw.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([AIChatAttachment].self, from: data)) ?? []
    }
}
