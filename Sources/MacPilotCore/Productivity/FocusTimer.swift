import AppKit
import Foundation

enum FocusPhase: String {
    case focus, shortBreak
    var label: String { self == .focus ? "Focus" : "Break" }
}

@MainActor
final class FocusTimer: ObservableObject {
    @Published private(set) var phase: FocusPhase = .focus
    @Published private(set) var remainingSeconds: Int = 25 * 60
    @Published private(set) var totalSeconds: Int = 25 * 60
    @Published private(set) var isRunning = false
    @Published private(set) var todayFocusSeconds: Int = 0
    @Published private(set) var todaySessions: Int = 0
    @Published private(set) var errorMessage: String?

    private let database: SQLiteDatabase?
    private let notifications: NotificationService
    private var tickTask: Task<Void, Never>?
    private var sessionStartedAt: Date?
    private let notificationID = "macpilot.focus.timer"

    init(database: SQLiteDatabase?, notifications: NotificationService) {
        self.database = database
        self.notifications = notifications
        loadStats()
    }

    var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return 1 - Double(remainingSeconds) / Double(totalSeconds)
    }

    var formattedTime: String {
        String(format: "%02d:%02d", remainingSeconds / 60, remainingSeconds % 60)
    }

    func start(workMinutes: Int, breakMinutes: Int) {
        if !isRunning, remainingSeconds == totalSeconds {
            totalSeconds = max(1, (phase == .focus ? workMinutes : breakMinutes) * 60)
            remainingSeconds = totalSeconds
        }
        guard remainingSeconds > 0 else { return }
        isRunning = true
        if phase == .focus, sessionStartedAt == nil { sessionStartedAt = Date() }
        Task {
            _ = await notifications.requestAuthorization()
        }
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.isRunning else { return }
                self.tick()
            }
        }
    }

    func pause() {
        isRunning = false
        tickTask?.cancel()
        tickTask = nil
    }

    func reset(workMinutes: Int) {
        pause()
        notifications.cancel(identifier: notificationID)
        phase = .focus
        totalSeconds = max(1, workMinutes) * 60
        remainingSeconds = totalSeconds
        sessionStartedAt = nil
    }

    func skip(workMinutes: Int, breakMinutes: Int) {
        pause()
        notifications.cancel(identifier: notificationID)
        if phase == .focus {
            phase = .shortBreak
            totalSeconds = max(1, breakMinutes) * 60
        } else {
            phase = .focus
            totalSeconds = max(1, workMinutes) * 60
        }
        remainingSeconds = totalSeconds
        sessionStartedAt = nil
    }

    private func tick() {
        guard remainingSeconds > 0 else { return }
        remainingSeconds -= 1
        if remainingSeconds == 0 { complete() }
    }

    private func complete() {
        isRunning = false
        tickTask?.cancel()
        tickTask = nil
        NSSound(named: "Glass")?.play()

        if phase == .focus {
            let started = sessionStartedAt ?? Date().addingTimeInterval(-Double(totalSeconds))
            saveSession(startedAt: started, duration: totalSeconds, completed: true)
            Task {
                await notifications.schedule(
                    title: "Focus session complete",
                    body: "Take a short break. Your next focus block is ready.",
                    after: 1,
                    identifier: notificationID
                )
            }
            loadStats()
        } else {
            Task {
                await notifications.schedule(
                    title: "Break complete",
                    body: "Ready for the next focus session?",
                    after: 1,
                    identifier: notificationID
                )
            }
        }
        phase = phase == .focus ? .shortBreak : .focus
        sessionStartedAt = nil
    }

    private func saveSession(startedAt: Date, duration: Int, completed: Bool) {
        do {
            try database?.execute(
                "INSERT INTO focus_sessions (id, started_at, duration_seconds, completed) VALUES (?, ?, ?, ?)",
                bindings: [.text(UUID().uuidString), .real(startedAt.timeIntervalSince1970), .integer(Int64(duration)), .integer(completed ? 1 : 0)]
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadStats() {
        let start = Calendar.current.startOfDay(for: Date())
        do {
            let rows = try database?.rows(
                "SELECT duration_seconds FROM focus_sessions WHERE started_at >= ? AND completed = 1",
                bindings: [.real(start.timeIntervalSince1970)]
            ) ?? []
            todayFocusSeconds = rows.reduce(0) { $0 + ($1.int("duration_seconds") ?? 0) }
            todaySessions = rows.count
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
