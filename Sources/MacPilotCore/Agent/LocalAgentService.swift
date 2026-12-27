import AppKit
import Combine
import Foundation
import Security

enum LocalAgentTokenStore {
    private static let account = "local-agent-token"

    static func loadOrCreate() -> String {
        if let existing = KeychainStore.value(account: account), existing.count >= 32 {
            return existing
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let token: String
        if status == errSecSuccess {
            token = bytes.map { String(format: "%02x", $0) }.joined()
        } else {
            arc4random_buf(&bytes, bytes.count)
            token = bytes.map { String(format: "%02x", $0) }.joined()
        }
        try? KeychainStore.set(token, account: account)
        return token
    }
}

private final class SearchProviderBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: WebSearchProviderKind

    init(_ value: WebSearchProviderKind) {
        self.value = value
    }

    func get() -> WebSearchProviderKind {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func set(_ newValue: WebSearchProviderKind) {
        lock.lock(); value = newValue; lock.unlock()
    }
}

@MainActor
final class LocalAgentService: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var port: UInt16 = 0
    @Published private(set) var serverError: String?
    @Published private(set) var websocketConnected = false
    @Published private(set) var activities: [AgentActivity] = []
    @Published private(set) var pendingApproval: AgentApprovalRequest?
    @Published private(set) var permissions = AgentPermissions.snapshot()
    let token: String
    var onBrowserMediaSessions: (([BrowserExtensionMediaSession]) -> Void)?

    private let database: SQLiteDatabase?
    private let settingsStore: SettingsStore
    private let searchProviderBox: SearchProviderBox
    private var server: LocalAgentServer?
    private var client: AgentClient?
    private var activeServerID: UUID?
    private var approvalContinuation: CheckedContinuation<Bool, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var lastServerEnabled: Bool
    private var lastServerPort: Int

    init(database: SQLiteDatabase?, settingsStore: SettingsStore) {
        self.database = database
        self.settingsStore = settingsStore
        token = LocalAgentTokenStore.loadOrCreate()
        searchProviderBox = SearchProviderBox(settingsStore.settings.activeAgentSearchProvider)
        lastServerEnabled = settingsStore.settings.isAgentServerEnabled
        lastServerPort = settingsStore.settings.activeAgentServerPort
        activities = Self.loadActivities(database: database)

        settingsStore.$settings
            .receive(on: RunLoop.main)
            .sink { [weak self] settings in
                Task { @MainActor in
                    self?.apply(settings: settings)
                }
            }
            .store(in: &cancellables)

        if settingsStore.settings.isAgentServerEnabled {
            startServer()
        }
    }

    var serverURLText: String {
        isRunning ? "http://127.0.0.1:\(port)" : "Starting…"
    }

    var websocketURLText: String {
        isRunning ? "ws://127.0.0.1:\(port)/ws" : "—"
    }

    var pendingApprovalCount: Int { pendingApproval == nil ? 0 : 1 }

    func apply(settings: AppSettings) {
        searchProviderBox.set(settings.activeAgentSearchProvider)
        let enabledChanged = settings.isAgentServerEnabled != lastServerEnabled
        let portChanged = settings.activeAgentServerPort != lastServerPort
        lastServerEnabled = settings.isAgentServerEnabled
        lastServerPort = settings.activeAgentServerPort
        guard enabledChanged || portChanged else { return }
        if settings.isAgentServerEnabled { startServer() } else { stopServer() }
    }

    func startServer() {
        stopServer()
        guard settingsStore.settings.isAgentServerEnabled else { return }
        serverError = nil
        let requestedPort = UInt16(clamping: settingsStore.settings.activeAgentServerPort)
        let serverID = UUID()
        activeServerID = serverID
        let server = LocalAgentServer(
            token: token,
            requestedPort: requestedPort,
            approvalHandler: { [weak self] request in
                guard let self else { return false }
                return await self.requestApproval(request)
            },
            activityHandler: { [weak self] activity in
                await self?.recordActivity(activity)
            },
            activityProvider: { [weak self] in
                await self?.activitySnapshot() ?? []
            },
            searchProvider: { [box = searchProviderBox] in box.get() },
            browserMediaHandler: { [weak self] sessions in
                await MainActor.run { [weak self] in
                    self?.onBrowserMediaSessions?(sessions)
                }
            },
            readyHandler: { [weak self] port in
                Task { @MainActor [weak self] in
                    guard let self, self.activeServerID == serverID else { return }
                    self.serverReady(port: port)
                }
            },
            errorHandler: { [weak self] message in
                Task { @MainActor [weak self] in
                    guard let self, self.activeServerID == serverID else { return }
                    AppLog.shared.error("Local agent server failed: \(message)")
                    self.serverError = message
                    self.isRunning = false
                    self.websocketConnected = false
                }
            }
        )
        self.server = server
        server.start()
        AppLog.shared.info("Starting local agent server on 127.0.0.1:\(requestedPort)")
    }

    func stopServer() {
        let wasRunning = server != nil
        activeServerID = nil
        server?.stop()
        server = nil
        client?.disconnectWebSocket()
        client = nil
        isRunning = false
        websocketConnected = false
        port = 0
        if wasRunning { AppLog.shared.info("Local agent server stopped") }
        if let pending = pendingApproval {
            resolveApproval(id: pending.id, approved: false)
        }
    }

    func refreshPermissions() {
        permissions = AgentPermissions.snapshot()
    }

    func requestAccessibilityPermission() {
        _ = AgentPermissions.accessibilityGranted(prompt: true)
        refreshPermissions()
    }

    func requestScreenRecordingPermission() {
        _ = AgentPermissions.requestScreenRecording()
        refreshPermissions()
    }

    func openAccessibilitySettings() {
        AgentPermissions.openAccessibilitySettings()
    }

    func openScreenRecordingSettings() {
        AgentPermissions.openScreenRecordingSettings()
    }

    func streamChat(_ request: AgentChatRequest) throws -> AsyncThrowingStream<AgentStreamEnvelope, Error> {
        guard let client else { throw AgentError.serverUnavailable }
        return client.streamChat(request)
    }

    func executeTool(_ tool: AgentToolName, arguments: JSONValue) async throws -> AgentExecutionResponse {
        guard let client else { throw AgentError.serverUnavailable }
        return try await client.executeTool(tool, arguments: arguments)
    }

    func cancelActiveRun() {
        client?.cancelAll()
        if let pending = pendingApproval {
            resolveApproval(id: pending.id, approved: false)
        }
    }

    func resolveApproval(id: UUID, approved: Bool) {
        guard pendingApproval?.id == id else { return }
        pendingApproval = nil
        let continuation = approvalContinuation
        approvalContinuation = nil
        continuation?.resume(returning: approved)
    }

    func approvePending() {
        guard let pending = pendingApproval else { return }
        resolveApproval(id: pending.id, approved: true)
    }

    func denyPending() {
        guard let pending = pendingApproval else { return }
        resolveApproval(id: pending.id, approved: false)
    }

    func clearActivities() {
        activities = []
        try? database?.execute("DELETE FROM agent_activity")
    }

    func ingestActivity(_ activity: AgentActivity) {
        recordActivity(activity)
    }

    func runConnectionTest() async -> String {
        guard let client, isRunning else {
            return "Agent is not running. Enable the localhost server and try again."
        }
        do {
            AppLog.shared.info("Agent diagnostic: checking /health")
            let health = try await client.checkHealth()
            AppLog.shared.info("Agent diagnostic: /health OK with \(health.tools) tools; testing authorized tool call")
            let result = try await client.executeTool(
                .listApplications,
                arguments: .object(["query": .string("Safari")]),
                callID: "settings-diagnostic"
            )
            AppLog.shared.info("Agent diagnostic: tool call completed success=\(result.success)")
            guard result.success else {
                return "Health OK (\(health.tools) tools), but the authorized tool call failed: \(result.output)"
            }
            return "Connection test passed: health OK, \(health.tools) tools, bearer auth accepted, and an authorized list_applications call succeeded."
        } catch {
            return "Connection test failed: \(error.localizedDescription)"
        }
    }

    func copyToken() {
        SensitivePasteboard.write(token)
    }

    func queueBrowserMediaCommand(_ command: BrowserMediaCommand) {
        server?.enqueueBrowserCommand(command)
    }

    private func serverReady(port: UInt16) {
        self.port = port
        isRunning = true
        websocketConnected = false
        serverError = nil
        AppLog.shared.info("Local agent server ready on 127.0.0.1:\(port)")
        guard let url = URL(string: "http://127.0.0.1:\(port)") else { return }
        let newClient = AgentClient(baseURL: url, token: token)
        client = newClient
        newClient.connectWebSocket(onEvent: { [weak self] envelope in
            Task { @MainActor [weak self] in
                self?.handleWebSocketEvent(envelope)
            }
        }, onState: { [weak self] connected in
            Task { @MainActor [weak self] in
                guard let self, self.client === newClient else { return }
                self.websocketConnected = connected
                AppLog.shared.info("Local agent WebSocket \(connected ? "connected" : "disconnected")")
            }
        })
    }

    private func handleWebSocketEvent(_ envelope: AgentStreamEnvelope) {
        if let activity = envelope.activity {
            recordActivity(activity)
        }
    }

    private func recordActivity(_ activity: AgentActivity) {
        guard !activities.contains(where: { $0.id == activity.id }) else { return }
        activities.insert(activity, at: 0)
        if activities.count > 200 { activities.removeLast(activities.count - 200) }
        try? database?.execute(
            "INSERT OR REPLACE INTO agent_activity (id, timestamp, call_id, tool, phase, title, detail, risk) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            bindings: [
                .text(activity.id.uuidString),
                .real(activity.timestamp.timeIntervalSince1970),
                activity.callID.map { .text($0) } ?? .null,
                activity.tool.map { .text($0.rawValue) } ?? .null,
                .text(activity.phase.rawValue),
                .text(activity.title),
                .text(activity.detail),
                activity.risk.map { .text($0.rawValue) } ?? .null
            ]
        )
        try? database?.execute("DELETE FROM agent_activity WHERE id NOT IN (SELECT id FROM agent_activity ORDER BY timestamp DESC LIMIT 500)")
    }

    private func requestApproval(_ request: AgentApprovalRequest) async -> Bool {
        if let existing = pendingApproval {
            resolveApproval(id: existing.id, approved: false)
        }
        pendingApproval = request
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if pendingApproval?.id != request.id {
                    continuation.resume(returning: false)
                } else {
                    approvalContinuation = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.resolveApproval(id: request.id, approved: false)
            }
        }
    }

    private func activitySnapshot() -> [AgentActivity] {
        Array(activities.prefix(100))
    }

    private static func loadActivities(database: SQLiteDatabase?) -> [AgentActivity] {
        guard let database,
              let rows = try? database.rows("SELECT id, timestamp, call_id, tool, phase, title, detail, risk FROM agent_activity ORDER BY timestamp DESC LIMIT 100") else {
            return []
        }
        return rows.compactMap { row in
            guard let rawID = row.string("id"), let id = UUID(uuidString: rawID),
                  let timestamp = row.date("timestamp"),
                  let phase = AgentActivityPhase(rawValue: row.string("phase") ?? ""),
                  let title = row.string("title"),
                  let detail = row.string("detail") else { return nil }
            return AgentActivity(
                id: id,
                timestamp: timestamp,
                callID: row.string("call_id"),
                tool: row.string("tool").flatMap(AgentToolName.init(rawValue:)),
                phase: phase,
                title: title,
                detail: detail,
                risk: row.string("risk").flatMap(AgentRiskLevel.init(rawValue:))
            )
        }
    }
}
