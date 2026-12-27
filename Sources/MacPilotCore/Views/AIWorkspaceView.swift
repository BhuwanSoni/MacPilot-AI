import AppKit
import SwiftUI

struct AIWorkspaceView: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var chat: AIChatStore
    @EnvironmentObject private var speech: SpeechRecognizer
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var agent: LocalAgentService
    private var _lastSpokenTranscript = State(initialValue: "")
    private var lastSpokenTranscript: String {
        get { _lastSpokenTranscript.wrappedValue }
        nonmutating set { _lastSpokenTranscript.wrappedValue = newValue }
    }
    private var _conversationQuery = State(initialValue: "")
    private var conversationQuery: String {
        get { _conversationQuery.wrappedValue }
        nonmutating set { _conversationQuery.wrappedValue = newValue }
    }
    private var conversationQueryBinding: Binding<String> { _conversationQuery.projectedValue }
    private var _showActivityLog = State(initialValue: false)
    private var showActivityLog: Bool {
        get { _showActivityLog.wrappedValue }
        nonmutating set { _showActivityLog.wrappedValue = newValue }
    }
    private var showActivityLogBinding: Binding<Bool> { _showActivityLog.projectedValue }

    var body: some View {
        HStack(spacing: 0) {
            conversationSidebar
                .frame(width: 205)
            Divider().opacity(0.28)
            chatArea
        }
        .padding(.top, 28)
        .onAppear { agent.refreshPermissions() }
        .onChange(of: speech.transcript) { _, transcript in
            guard speech.isRecording, transcript != lastSpokenTranscript else { return }
            lastSpokenTranscript = transcript
            chat.draft = transcript
        }
    }

    private var conversationSidebar: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button { chat.newConversation() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.pencil")
                    Text("New chat")
                    Spacer()
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .bold))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(prominent: true))
            .padding(.horizontal, 10)
            .padding(.top, 12)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                TextField("Search chats", text: conversationQueryBinding)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10, design: .rounded))
            }
            .padding(.horizontal, 9).frame(height: 29)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 10)

            HStack {
                Text("RECENT")
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .tracking(1.1).foregroundStyle(.secondary)
                Spacer()
                Text("\(filteredConversations.count) saved")
                    .font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 13)
            .padding(.top, 3)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(filteredConversations) { conversation in
                        ConversationRow(
                            conversation: conversation,
                            selected: conversation.id == chat.currentConversationID,
                            select: { chat.selectConversation(conversation.id) },
                            delete: { chat.deleteConversation(conversation.id) }
                        )
                    }
                    if filteredConversations.isEmpty {
                        Text(conversationQuery.isEmpty ? "No conversations yet." : "No matching chats.")
                            .font(.system(size: 9, design: .rounded)).foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 9).padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 7)
            }
            Spacer(minLength: 0)
            agentStatusCard
            providerStatusCard
        }
        .padding(.bottom, 10)
    }

    private var filteredConversations: [ConversationSummary] {
        let query = conversationQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return chat.conversations }
        return chat.conversations.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    private var agentStatusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(agentDotColor)
                    .frame(width: 7, height: 7)
                Text(agentCardTitle)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                Spacer()
                Button { showActivityLog = true } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Show agent activity log")
            }
            Text(agentCardSubtitle)
                .font(.system(size: 8, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if agent.pendingApproval != nil {
                Label("Approval required", systemImage: "exclamationmark.shield.fill")
                    .font(.system(size: 8, weight: .semibold, design: .rounded))
                    .foregroundStyle(.orange)
            }
        }
        .padding(10)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(0.06), lineWidth: 0.6))
        .padding(.horizontal, 9)
        .popover(isPresented: showActivityLogBinding, arrowEdge: .trailing) {
            AgentActivityPopover(activities: agent.activities) {
                agent.clearActivities()
            }
        }
    }

    private var agentDotColor: Color {
        guard settingsStore.settings.isAgentServerEnabled else { return .secondary.opacity(0.5) }
        if agent.isRunning { return agent.websocketConnected ? .green : .orange }
        return agent.serverError == nil ? .orange : .red
    }

    private var agentCardTitle: String {
        guard settingsStore.settings.isAgentServerEnabled else { return "Agent disabled" }
        if agent.isRunning { return agent.websocketConnected ? "Agent online" : "Agent connecting" }
        return agent.serverError == nil ? "Agent starting" : "Agent offline"
    }

    private var agentCardSubtitle: String {
        guard settingsStore.settings.isAgentServerEnabled else { return "Chat-only mode; local tools are off." }
        if let error = agent.serverError { return error }
        if agent.isRunning { return "127.0.0.1:\(agent.port) · \(agent.activities.count) events" }
        return "Waiting for localhost server…"
    }

    private var providerStatusCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle().fill(chat.hasAPIKey ? Color.green : Color.orange).frame(width: 6, height: 6)
                Text(chat.providerRequiresAPIKey ? (chat.hasAPIKey ? "API key saved locally" : "API key required") : "Local Ollama endpoint")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                Spacer()
            }
            Text(chat.providerRequiresAPIKey ? "ChatGPT plans do not include API billing." : "Inference runs on your configured local server.")
                .font(.system(size: 8, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 9)
    }

    private var chatArea: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.25)
            if chat.providerRequiresAPIKey && !chat.hasAPIKey {
                missingKeyBanner
            }
            if chat.useAgentTools && !agent.isRunning {
                agentOfflineBanner
            }
            if let approval = agent.pendingApproval {
                AgentApprovalBanner(
                    request: approval,
                    approve: { agent.approvePending() },
                    deny: { agent.denyPending() }
                )
                .padding(.horizontal, 18)
                .padding(.top, 10)
            }
            if let error = chat.errorMessage ?? speech.errorMessage {
                ErrorBanner(message: error) {
                    chat.errorMessage = nil
                    speech.errorMessage = nil
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
            }
            messageList
            composer
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(appModel.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(chat.currentConversationTitle)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text("\(chat.provider.rawValue) · \(settingsStore.settings.aiModel) · \(chat.useAgentTools ? "local tools" : "chat only")")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button { showActivityLog.toggle() } label: {
                HStack(spacing: 5) {
                    Circle().fill(agentDotColor).frame(width: 6, height: 6)
                    Text(agentCardTitle)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                }
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(.primary.opacity(0.055), in: Capsule())
            }
            .buttonStyle(.plain)
            .help("Open agent activity log")
            if chat.isStreaming {
                Button("Stop") { chat.cancelStreaming() }
                    .buttonStyle(PillButtonStyle(prominent: true))
            }
            Button { chat.clearCurrentConversation() } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(PillButtonStyle())
            .help("Clear this conversation")
            Button { appModel.selectedSection = .settings } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(PillButtonStyle())
            .help("AI settings")
        }
        .padding(.horizontal, 18)
        .frame(height: 60)
    }

    private var missingKeyBanner: some View {
        HStack(spacing: 9) {
            Image(systemName: "key.fill").foregroundStyle(.orange)
            Text("Add an API key for \(chat.provider.rawValue) to start streaming. MacPilot never fabricates AI output.")
                .font(.system(size: 10, design: .rounded))
            Spacer()
            Button("Open Settings") { appModel.selectedSection = .settings }
                .buttonStyle(PillButtonStyle(prominent: true))
        }
        .padding(11)
        .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
        .padding(.horizontal, 18)
        .padding(.top, 10)
    }

    private var agentOfflineBanner: some View {
        HStack(spacing: 9) {
            Image(systemName: settingsStore.settings.isAgentServerEnabled ? "cpu" : "cpu.slash")
                .foregroundStyle(.orange)
            Text(settingsStore.settings.isAgentServerEnabled
                 ? "The localhost agent is still starting. Local tools and web search become available when it comes online."
                 : "The localhost agent is disabled. Enable it in Settings to let MacPilot use apps, files, terminal, screen, and web search.")
                .font(.system(size: 10, design: .rounded))
            Spacer()
            Button("Agent Settings") { appModel.selectedSection = .settings }
                .buttonStyle(PillButtonStyle(prominent: true))
        }
        .padding(11)
        .background(.orange.opacity(0.07), in: RoundedRectangle(cornerRadius: 11))
        .padding(.horizontal, 18)
        .padding(.top, 10)
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if chat.messages.isEmpty {
                        welcome
                    } else {
                        ForEach(chat.messages) { message in
                            AIMessageRow(message: message, streaming: chat.isStreaming && message.id == chat.messages.last?.id)
                                .id(message.id)
                        }
                    }
                    if chat.isStreaming && !agent.activities.isEmpty {
                        AgentActivityStrip(activities: Array(agent.activities.prefix(4)))
                            .frame(maxWidth: 640, alignment: .leading)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: 850)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: chat.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: chat.messages.last?.content) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
            .onChange(of: agent.activities.count) { _, _ in
                if chat.isStreaming { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    private var welcome: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(appModel.accentColor.opacity(0.10)).frame(width: 74, height: 74)
                Circle().strokeBorder(appModel.accentColor.opacity(0.18), lineWidth: 1).frame(width: 74, height: 74)
                Image(systemName: "sparkles").font(.system(size: 30, weight: .light)).foregroundStyle(appModel.accentColor)
            }
            Text("Ask. Search. Act.")
                .font(.system(size: 26, weight: .bold, design: .rounded))
            Text("Chat with your chosen AI model, search the web with citations, or let the local MacPilot agent work on your Mac with explicit approval for sensitive actions.")
                .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 470)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(quickPrompts) { prompt in
                    Button {
                        chat.draft = prompt.prompt
                        chat.errorMessage = nil
                    } label: {
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: prompt.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(appModel.accentColor)
                                .frame(width: 25, height: 25)
                                .background(appModel.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(prompt.title).font(.system(size: 11, weight: .semibold, design: .rounded))
                                Text(prompt.detail)
                                    .font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading).lineLimit(2)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.07), lineWidth: 0.7))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 600)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 46)
    }

    private var quickPrompts: [QuickPrompt] {
        [
            QuickPrompt(symbol: "globe", title: "Research with sources", detail: "Search the web and summarize with citations", prompt: "Find the latest research on Alzheimer's disease and summarize the key findings with sources."),
            QuickPrompt(symbol: "macwindow.on.rectangle", title: "Use my Mac", detail: "Open apps, browse, and verify results", prompt: "Open Safari, search for the latest NVIDIA GPU announcements, summarize them, and save the report on my Desktop."),
            QuickPrompt(symbol: "folder", title: "Work with files", detail: "Read and organize local files", prompt: "List the files on my Desktop and suggest how to organize them."),
            QuickPrompt(symbol: "chevron.left.forwardslash.chevron.right", title: "Explain or build", detail: "Code, architecture, and next steps", prompt: "Explain the architecture of this project and suggest the next improvement.")
        ]
    }

    private var canSend: Bool {
        !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !chat.pendingAttachments.isEmpty
    }

    private var composer: some View {
        VStack(spacing: 7) {
            if !chat.pendingAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(chat.pendingAttachments) { attachment in
                            HStack(spacing: 5) {
                                Image(systemName: attachment.symbol)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(appModel.accentColor)
                                Text(attachment.name)
                                    .font(.system(size: 9, weight: .medium, design: .rounded)).lineLimit(1)
                                Button { chat.removeAttachment(id: attachment.id) } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 9)).foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(.primary.opacity(0.06), in: Capsule())
                        }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 9) {
                VStack(spacing: 6) {
                    ZStack(alignment: .topLeading) {
                        if chat.draft.isEmpty {
                            Text(chat.pendingAttachments.isEmpty ? "Message MacPilot…" : "Add a message about these files…")
                                .font(.system(size: 12, design: .rounded))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 10).padding(.vertical, 9)
                        }
                        TextEditor(text: $chat.draft)
                            .font(.system(size: 12, design: .rounded))
                            .scrollContentBackground(.hidden)
                            .padding(4)
                            .frame(minHeight: 46, maxHeight: 130)
                    }
                    .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.08), lineWidth: 0.7))

                    HStack(spacing: 7) {
                        Button { chat.chooseAttachments() } label: {
                            Label("Attach", systemImage: "paperclip")
                        }
                        .buttonStyle(ComposerChipButtonStyle(active: !chat.pendingAttachments.isEmpty, accent: appModel.accentColor))
                        .help("Attach text, source, Markdown, JSON, CSV, or PDF files")

                        Button { chat.useAgentTools.toggle() } label: {
                            Label(chat.useAgentTools ? "Agent tools" : "Tools off", systemImage: chat.useAgentTools ? "cpu.fill" : "cpu")
                        }
                        .buttonStyle(ComposerChipButtonStyle(active: chat.useAgentTools, accent: appModel.accentColor))
                        .help("When enabled, the localhost agent can search the web and use macOS tools with approval for sensitive actions")

                        if speech.isRecording {
                            Label("Listening…", systemImage: "waveform")
                                .font(.system(size: 9, weight: .semibold, design: .rounded))
                                .foregroundStyle(.red)
                        }
                        Spacer()
                        Text("Markdown · code · sources")
                            .font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 2)
                }

                Button {
                    Task { await speech.toggle() }
                } label: {
                    Image(systemName: speech.isRecording ? "waveform.circle.fill" : "mic.fill")
                        .foregroundStyle(speech.isRecording ? .red : .secondary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .help(speech.isRecording ? "Stop dictation" : "Start voice input")

                Button {
                    if chat.isStreaming { chat.cancelStreaming() } else { chat.send() }
                } label: {
                    Image(systemName: chat.isStreaming ? "stop.fill" : "arrow.up")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 33, height: 33)
                        .background(chat.isStreaming ? Color.red.opacity(0.85) : (canSend ? appModel.accentColor : Color.secondary.opacity(0.35)), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!chat.isStreaming && !canSend)
                .keyboardShortcut(.return, modifiers: .command)
                .help(chat.isStreaming ? "Stop generating" : "Send message")
            }
            HStack {
                Text("⌘↵ send · Voice uses macOS Speech and microphone permissions")
                Spacer()
                if chat.useAgentTools {
                    Text(agent.isRunning ? "Local agent ready" : "Local agent offline")
                        .foregroundStyle(agent.isRunning ? Color.secondary : Color.orange)
                }
            }
            .font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

private struct QuickPrompt: Identifiable {
    let symbol: String
    let title: String
    let detail: String
    let prompt: String
    var id: String { title }
}

private extension AIChatAttachment {
    var symbol: String {
        switch kind {
        case "pdf": return "doc.richtext"
        case "image": return "photo"
        default: return "doc.text"
        }
    }
}

private struct ComposerChipButtonStyle: ButtonStyle {
    let active: Bool
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 9, weight: .semibold, design: .rounded))
            .foregroundStyle(active ? accent : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(active ? accent.opacity(0.12) : Color.primary.opacity(configuration.isPressed ? 0.09 : 0.04), in: Capsule())
            .overlay(Capsule().strokeBorder(active ? accent.opacity(0.22) : Color.white.opacity(0.06), lineWidth: 0.6))
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}

private enum AgentActivityStyle {
    static func symbol(for phase: AgentActivityPhase) -> String {
        switch phase {
        case .queued: return "clock"
        case .running: return "bolt.fill"
        case .waitingForApproval: return "hand.raised.fill"
        case .approved: return "checkmark.shield.fill"
        case .denied: return "xmark.shield.fill"
        case .succeeded: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .cancelled: return "stop.circle.fill"
        case .info: return "info.circle.fill"
        }
    }

    static func color(for phase: AgentActivityPhase) -> Color {
        switch phase {
        case .queued: return .secondary
        case .running: return .blue
        case .waitingForApproval: return .orange
        case .approved, .succeeded: return .green
        case .denied, .failed: return .red
        case .cancelled: return .secondary
        case .info: return .accentColor
        }
    }
}

private struct AgentActivityStrip: View {
    let activities: [AgentActivity]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("AGENT ACTIVITY")
                    .font(.system(size: 8, weight: .heavy, design: .rounded)).tracking(1)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(activities.count) recent")
                    .font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
            }
            ForEach(activities) { activity in
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: AgentActivityStyle.symbol(for: activity.phase))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(AgentActivityStyle.color(for: activity.phase))
                        .frame(width: 14)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(activity.title)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                        Text(activity.detail)
                            .font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Text(activity.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 7, design: .monospaced)).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(11)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.06), lineWidth: 0.7))
    }
}

private struct AgentApprovalBanner: View {
    let request: AgentApprovalRequest
    let approve: () -> Void
    let deny: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "exclamationmark.shield.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Approval required · \(request.title)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                    Text("\(request.tool.rawValue) · \(request.risk.label)")
                        .font(.system(size: 8, design: .monospaced)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Text(request.detail)
                .font(.system(size: 10, design: .rounded))
                .foregroundStyle(.primary.opacity(0.85))
                .textSelection(.enabled)
                .lineLimit(6)
            HStack {
                Text("The action stays paused until you decide.")
                    .font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
                Spacer()
                Button("Deny") { deny() }.buttonStyle(PillButtonStyle())
                Button("Approve Once") { approve() }.buttonStyle(PillButtonStyle(prominent: true))
            }
        }
        .padding(13)
        .background(.orange.opacity(0.085), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.orange.opacity(0.25), lineWidth: 0.8))
    }
}

private struct AgentActivityPopover: View {
    let activities: [AgentActivity]
    let clear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Agent Activity")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    Text("Visible local log of agent and tool events")
                        .font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Clear", action: clear)
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(activities.isEmpty ? Color.secondary.opacity(0.4) : Color.secondary)
                    .disabled(activities.isEmpty)
            }
            .padding(.bottom, 10)
            Divider().opacity(0.3)
            if activities.isEmpty {
                EmptyStateView(
                    symbol: "clock.arrow.circlepath",
                    title: "No agent activity yet",
                    message: "Tool calls, web searches, approvals, and results will appear here."
                )
                .frame(height: 340)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        ForEach(activities) { activity in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: AgentActivityStyle.symbol(for: activity.phase))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(AgentActivityStyle.color(for: activity.phase))
                                    .frame(width: 16)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(activity.title)
                                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                                        Spacer()
                                        Text(activity.timestamp.formatted(date: .omitted, time: .standard))
                                            .font(.system(size: 7, design: .monospaced)).foregroundStyle(.tertiary)
                                    }
                                    Text(activity.detail)
                                        .font(.system(size: 9, design: .rounded)).foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                        .lineLimit(4)
                                    if let tool = activity.tool {
                                        Text(tool.rawValue)
                                            .font(.system(size: 7, design: .monospaced)).foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            .padding(9)
                            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
                .padding(.top, 10)
            }
        }
        .padding(14)
        .frame(width: 380, height: 450)
    }
}

private struct ConversationRow: View {
    let conversation: ConversationSummary
    let selected: Bool
    let select: () -> Void
    let delete: () -> Void
    private var _hovered = State(initialValue: false)
    private var hovered: Bool {
        get { _hovered.wrappedValue }
        nonmutating set { _hovered.wrappedValue = newValue }
    }

    var body: some View {
        Button(action: select) {
            HStack(spacing: 7) {
                Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 9)).foregroundStyle(selected ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(conversation.title).font(.system(size: 10, weight: selected ? .semibold : .regular, design: .rounded)).lineLimit(1)
                    Text(conversation.updatedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 7, design: .rounded)).foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                if hovered {
                    Button(action: delete) { Image(systemName: "xmark") }
                        .buttonStyle(.plain).font(.system(size: 7)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8).frame(height: 37)
            .background(selected ? Color.primary.opacity(0.085) : Color.primary.opacity(hovered ? 0.04 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct AIMessageRow: View {
    @EnvironmentObject private var chat: AIChatStore
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var agent: LocalAgentService
    let message: AIChatMessage
    let streaming: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if message.role == .assistant {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(appModel.accentColor)
                    .frame(width: 27, height: 27)
                    .background(appModel.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            } else { Spacer(minLength: 38) }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(message.role == .user ? "YOU" : "MACPILOT")
                        .font(.system(size: 8, weight: .heavy, design: .rounded)).tracking(0.9).foregroundStyle(.secondary)
                    Text(message.createdAt.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 8, design: .rounded)).foregroundStyle(.tertiary)
                    Spacer()
                    if !message.content.isEmpty {
                        Button { chat.copy(message) } label: { Image(systemName: "doc.on.doc") }
                            .buttonStyle(.plain).font(.system(size: 9)).foregroundStyle(.secondary).help("Copy response")
                    }
                }
                if message.role == .user {
                    if !message.attachments.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(message.attachments) { attachment in
                                    Label(attachment.name, systemImage: attachment.symbol)
                                        .font(.system(size: 8, weight: .medium, design: .rounded))
                                        .lineLimit(1)
                                        .padding(.horizontal, 7).padding(.vertical, 4)
                                        .background(.primary.opacity(0.065), in: Capsule())
                                }
                            }
                        }
                    }
                    Text(message.content)
                        .font(.system(size: 12, design: .rounded))
                        .textSelection(.enabled)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(appModel.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 13))
                } else {
                    if message.content.isEmpty && streaming {
                        HStack(spacing: 7) {
                            ProgressView().controlSize(.small)
                            Text(agentThinkingText)
                                .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        MarkdownContentView(text: message.content)
                    }
                    if streaming {
                        HStack(spacing: 4) {
                            ForEach(0..<3, id: \.self) { index in
                                Circle().fill(appModel.accentColor.opacity(0.65)).frame(width: 4, height: 4)
                                    .opacity(0.35 + Double(index) * 0.2)
                            }
                        }
                    }
                }
            }
            if message.role == .assistant { Spacer(minLength: 25) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var agentThinkingText: String {
        if let activity = agent.activities.first, activity.phase == .running || activity.phase == .waitingForApproval {
            return activity.title + "…"
        }
        return "Thinking…"
    }
}

struct MarkdownContentView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(Self.parse(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .prose(let content):
                    if let attributed = try? AttributedString(markdown: content, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .full)) {
                        Text(attributed).font(.system(size: 12, design: .rounded)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(content).font(.system(size: 12, design: .rounded)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                case .code(let language, let content):
                    CodeBlockView(language: language, code: content)
                }
            }
        }
    }

    private enum Block { case prose(String), code(String, String) }

    private static func parse(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var prose = ""
        var inCode = false
        var language = ""
        var code = ""
        for line in text.components(separatedBy: .newlines) {
            if line.hasPrefix("```") {
                if inCode {
                    blocks.append(.code(language.isEmpty ? "code" : language, code.trimmingCharacters(in: .newlines)))
                    code = ""; language = ""; inCode = false
                } else {
                    if !prose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { blocks.append(.prose(prose)) }
                    prose = ""
                    language = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    inCode = true
                }
            } else if inCode {
                code += line + "\n"
            } else {
                prose += line + "\n"
            }
        }
        if inCode { blocks.append(.code(language.isEmpty ? "code" : language, code.trimmingCharacters(in: .newlines))) }
        else if !prose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { blocks.append(.prose(prose)) }
        return blocks
    }
}

private struct CodeBlockView: View {
    let language: String
    let code: String
    private var _copied = State(initialValue: false)
    private var copied: Bool {
        get { _copied.wrappedValue }
        nonmutating set { _copied.wrappedValue = newValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.lowercased()).font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
                Spacer()
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                }
                .buttonStyle(.plain).font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 11).frame(height: 27)
            .background(Color.black.opacity(0.18))
            ScrollView(.horizontal) {
                Text(code)
                    .font(.system(size: 10.5, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.black.opacity(0.10))
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.08), lineWidth: 0.7))
    }
}
