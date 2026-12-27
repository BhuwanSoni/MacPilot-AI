import AppKit
import ApplicationServices
import Foundation

@MainActor
final class CommunicationManager: ObservableObject {
    @Published private(set) var currentCall: CallActivity?
    @Published private(set) var recentCallNotice: CallActivity?
    @Published private(set) var accessibilityGranted: Bool = AXCallInspector.isTrusted
    @Published private(set) var lastActionMessage: String?
    @Published private(set) var hadMediaPlayingBeforeCall: Bool = false

    let providers: [CommunicationProvider]
    var isMediaCurrentlyPlayingProvider: (() -> Bool)?

    private weak var environment: IslandLiveEnvironment?
    private var pollTask: Task<Void, Never>?
    private var noticeDismissTask: Task<Void, Never>?
    private var activeCallStartMap: [String: Date] = [:]

    init(environment: IslandLiveEnvironment? = nil) {
        self.environment = environment
        self.providers = [
            WhatsAppProvider(),
            FaceTimeProvider(),
            GenericCommunicationProvider(kind: .teams),
            GenericCommunicationProvider(kind: .zoom),
            GenericCommunicationProvider(kind: .discord),
            GenericCommunicationProvider(kind: .telegram)
        ]
    }

    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.pollNow()
                let sleepMs = self.currentCall?.phase.isLive == true ? 1000 : 2000
                try? await Task.sleep(for: .milliseconds(sleepMs))
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
    }

    func requestAccessibilityPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        accessibilityGranted = AXCallInspector.isTrusted
    }

    func openAccessibilitySettings() {
        AgentPermissions.openAccessibilitySettings()
    }

    func pollNow() {
        accessibilityGranted = AXCallInspector.isTrusted
        let running = NSWorkspace.shared.runningApplications
        let micActive = environment?.callState.isMicActive ?? false
        let micAppLabel = environment?.callState.appName?.lowercased()

        var detected: CallActivity?
        for provider in providers {
            guard let app = provider.runningApplication(in: running) else { continue }
            let appMatchesMic = micActive && (
                micAppLabel == nil ||
                micAppLabel!.contains(provider.kind.displayName.lowercased()) ||
                (provider.kind == .teams && micAppLabel!.contains("teams"))
            )
            if let call = provider.pollCall(
                runningApp: app,
                micActive: appMatchesMic,
                accessibilityTrusted: accessibilityGranted
            ) {
                detected = call
                break
            }
        }

        applyPolledCall(detected)
    }

    func applyPolledCall(_ incoming: CallActivity?) {
        let previous = currentCall
        if var next = incoming {
            if let existingStart = activeCallStartMap[next.id], next.phase == .active {
                next.startedAt = existingStart
            } else if next.phase == .active {
                activeCallStartMap[next.id] = next.startedAt
            }
            if previous == nil && next.phase.isLive {
                hadMediaPlayingBeforeCall = isMediaCurrentlyPlayingProvider?() ?? false
            }
            if next != previous {
                currentCall = next
                if next.phase == .missed {
                    postNotice(next)
                }
            }
        } else if let prev = previous {
            activeCallStartMap.removeValue(forKey: prev.id)
            currentCall = nil
            if prev.phase == .incoming {
                var missed = prev
                missed.phase = .missed
                missed.endedAt = Date()
                postNotice(missed)
            } else if prev.phase == .active || prev.phase == .connecting {
                var ended = prev
                ended.phase = .ended
                ended.endedAt = Date()
                postNotice(ended)
            }
            hadMediaPlayingBeforeCall = false
        }
    }

    func answerCurrentCall() {
        guard let call = currentCall, let provider = provider(for: call.provider) else { return }
        let app = provider.runningApplication(in: NSWorkspace.shared.runningApplications)
        let outcome = provider.answer(call: call, runningApp: app)
        lastActionMessage = outcome.message
        if outcome.succeeded {
            var updated = call
            updated.phase = .connecting
            updated.statusMessage = outcome.message
            currentCall = updated
        } else {
            var updated = call
            updated.statusMessage = outcome.message
            currentCall = updated
        }
    }

    func declineCurrentCall() {
        guard let call = currentCall, let provider = provider(for: call.provider) else { return }
        let app = provider.runningApplication(in: NSWorkspace.shared.runningApplications)
        let outcome = provider.decline(call: call, runningApp: app)
        lastActionMessage = outcome.message
        if outcome.succeeded {
            activeCallStartMap.removeValue(forKey: call.id)
            currentCall = nil
            var ended = call
            ended.phase = .ended
            ended.endedAt = Date()
            ended.statusMessage = "Call declined"
            postNotice(ended)
        }
    }

    func endCurrentCall() {
        guard let call = currentCall, let provider = provider(for: call.provider) else { return }
        let app = provider.runningApplication(in: NSWorkspace.shared.runningApplications)
        let outcome = provider.end(call: call, runningApp: app)
        lastActionMessage = outcome.message
        if outcome.succeeded {
            activeCallStartMap.removeValue(forKey: call.id)
            currentCall = nil
            var ended = call
            ended.phase = .ended
            ended.endedAt = Date()
            ended.statusMessage = "Call ended"
            postNotice(ended)
        }
    }

    func toggleMuteCurrentCall() {
        guard let call = currentCall, let provider = provider(for: call.provider) else { return }
        let app = provider.runningApplication(in: NSWorkspace.shared.runningApplications)
        let outcome = provider.toggleMute(call: call, runningApp: app)
        lastActionMessage = outcome.message
        if outcome.succeeded {
            var updated = call
            updated.isMuted.toggle()
            updated.statusMessage = outcome.message
            currentCall = updated
        }
    }

    func focusCurrentCallApp() {
        guard let call = currentCall, let provider = provider(for: call.provider) else { return }
        let app = provider.runningApplication(in: NSWorkspace.shared.runningApplications)
        _ = provider.focusApp(runningApp: app)
    }

    func dismissNotice() {
        noticeDismissTask?.cancel()
        recentCallNotice = nil
    }

    private func provider(for kind: CommunicationAppKind) -> CommunicationProvider? {
        providers.first(where: { $0.kind == kind })
    }

    private func postNotice(_ call: CallActivity) {
        recentCallNotice = call
        noticeDismissTask?.cancel()
        noticeDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            if self?.recentCallNotice?.id == call.id {
                self?.recentCallNotice = nil
            }
        }
    }
}
