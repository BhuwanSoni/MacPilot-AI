import SwiftUI

struct AIWidget: View {
    @EnvironmentObject private var chat: AIChatStore
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var speech: SpeechRecognizer
    @EnvironmentObject private var smartDesktop: SmartDesktopService
    @Environment(\.auroraPalette) private var palette

    private var _localCommandResult = State<String?>(initialValue: nil)
    private var localCommandResult: String? {
        get { _localCommandResult.wrappedValue }
        nonmutating set { _localCommandResult.wrappedValue = newValue }
    }

    private let quickCommands: [String] = [
        "Show my calendar and tasks",
        "Create a Pomodoro timer for 50 minutes",
        "Show my CPU and memory usage",
        "Change my desktop to productivity layout",
        "Show the weather for Jaipur"
    ]

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                AuroraBadgePill(
                    text: chat.hasAPIKey ? chat.provider.rawValue.uppercased() : "LOCAL COMMANDS",
                    symbol: "sparkles",
                    tint: palette.accentSecondary
                )
                if smartDesktop.isFocusModeActive {
                    AuroraBadgePill(text: "FOCUS MODE", tint: palette.warmAccent)
                }
                Spacer()
                Button { chat.newConversation() } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                }
                .buttonStyle(.plain)
                .help("New Conversation")

                Button { appModel.selectedSection = .ai } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                }
                .buttonStyle(.plain)
                .help("Expand Full AI Workspace")
            }

            if let localCommandResult {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(palette.cyanHighlight)
                    Text(localCommandResult)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(3)
                    Spacer(minLength: 4)
                    Button { self.localCommandResult = nil } label: {
                        Image(systemName: "xmark").font(.system(size: 8.5))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.textTertiary)
                }
                .padding(9)
                .background(palette.cyanHighlight.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(palette.cyanHighlight.opacity(0.32), lineWidth: 0.7) }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickCommands, id: \.self) { cmd in
                        Button(cmd) {
                            submitPrompt(cmd)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(palette.surfaceElevated.opacity(0.82), in: Capsule())
                        .overlay { Capsule().strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
                    }
                }
            }

            ScrollView(showsIndicators: false) {
                if chat.messages.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        AuroraStatusEmptyView(
                            symbol: "sparkles",
                            title: "MacPilot Command Centre",
                            message: chat.hasAPIKey
                                ? "Ask anything or run desktop actions: switch layouts, launch timers, show weather, open widgets."
                                : "Control widgets, timers, themes, and apps instantly with natural language. Add an API key in Settings for full LLM chat."
                        )
                        if !chat.hasAPIKey {
                            Button("Configure LLM API Key") { appModel.selectedSection = .settings }
                                .buttonStyle(PillButtonStyle())
                                .frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(chat.messages.suffix(8)) { msg in
                            let isUser = msg.role == .user
                            HStack {
                                if isUser { Spacer(minLength: 24) }
                                Text(msg.content)
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundStyle(isUser ? .white : palette.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(
                                        isUser ? palette.accentPrimary.opacity(0.85) : palette.surfaceElevated.opacity(0.85),
                                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    )
                                if !isUser { Spacer(minLength: 24) }
                            }
                        }
                    }
                }
            }

            HStack(spacing: 7) {
                TextField("Command or ask MacPilot…", text: $chat.draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, design: .rounded))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderSubtle, lineWidth: 0.7) }
                    .onSubmit {
                        let prompt = chat.draft
                        submitPrompt(prompt)
                    }

                Button {
                    Task { await speech.toggle() }
                } label: {
                    Image(systemName: speech.isRecording ? "mic.fill" : "mic")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(speech.isRecording ? .red : palette.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(palette.surfaceElevated, in: Circle())
                }
                .buttonStyle(.plain)

                Button {
                    let prompt = chat.draft
                    submitPrompt(prompt)
                } label: {
                    Image(systemName: chat.isStreaming ? "stop.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(palette.cyanHighlight)
                }
                .buttonStyle(.plain)
                .disabled(!chat.isStreaming && chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .onChange(of: speech.transcript) { _, newValue in
            if !newValue.isEmpty { chat.draft = newValue }
        }
    }

    private func submitPrompt(_ raw: String) {
        let prompt = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        chat.draft = ""
        Task {
            if let result = await appModel.executeNaturalCommand(prompt), result.handled {
                localCommandResult = result.summary
                appModel.globalMessage = result.summary
                return
            }
            if chat.hasAPIKey || !chat.providerRequiresAPIKey {
                chat.draft = prompt
                chat.send()
            } else {
                localCommandResult = "No local desktop command matched \"\(prompt)\". Configure an AI provider key in Settings for conversational answers."
            }
        }
    }
}
