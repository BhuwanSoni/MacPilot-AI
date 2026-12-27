import AppKit
import Foundation

@MainActor
final class WhatsAppProvider: CommunicationProvider {
    let kind: CommunicationAppKind = .whatsapp
    let capabilities: CallCapability = CommunicationAppKind.whatsapp.declaredCapabilities

    struct ClassifiedCall: Equatable {
        let phase: CallPhase
        let mediaKind: CallMediaKind
        let callerName: String
        let isMuted: Bool
    }

    func pollCall(
        runningApp: NSRunningApplication,
        micActive: Bool,
        accessibilityTrusted: Bool
    ) -> CallActivity? {
        let bundleID = runningApp.bundleIdentifier ?? "net.whatsapp.WhatsApp"

        if accessibilityTrusted {
            let appSnap = AXCallInspector.inspectApp(pid: runningApp.processIdentifier)
            let bannerSnap = AXCallInspector.inspectNotificationBanner(matching: "WhatsApp")

            let combinedTexts = (appSnap?.texts ?? []) + (bannerSnap?.texts ?? [])
            let combinedButtons = (appSnap?.buttonTitles ?? []) + (bannerSnap?.buttonTitles ?? [])

            if let classified = Self.classifyCallSnapshot(
                texts: combinedTexts,
                buttons: combinedButtons,
                windowTitle: appSnap?.windowTitle,
                hasActiveMic: micActive
            ) {
                return CallActivity(
                    id: "whatsapp:\(runningApp.processIdentifier)",
                    provider: .whatsapp,
                    appName: "WhatsApp",
                    bundleIdentifier: bundleID,
                    callerName: classified.callerName,
                    callerDetail: classified.mediaKind == .video ? "WhatsApp Video" : "WhatsApp Audio",
                    phase: classified.phase,
                    mediaKind: classified.mediaKind,
                    isMuted: classified.isMuted,
                    startedAt: Date(),
                    endedAt: nil,
                    capabilities: capabilities,
                    statusMessage: nil,
                    requiresAccessibilityForControls: false
                )
            }
        }

        // Honest fallback when Accessibility is denied or UI text isn't exposed,
        // but CoreAudio confirms WhatsApp is actively using the microphone.
        if micActive {
            return CallActivity(
                id: "whatsapp:\(runningApp.processIdentifier)",
                provider: .whatsapp,
                appName: "WhatsApp",
                bundleIdentifier: bundleID,
                callerName: "WhatsApp Call",
                callerDetail: accessibilityTrusted ? "Audio session active" : "Grant Accessibility for caller name & controls",
                phase: .active,
                mediaKind: .unknown,
                isMuted: false,
                startedAt: Date(),
                endedAt: nil,
                capabilities: capabilities,
                statusMessage: accessibilityTrusted ? nil : "Accessibility permission required for direct Answer/Decline/Mute.",
                requiresAccessibilityForControls: !accessibilityTrusted
            )
        }
        return nil
    }

    func answer(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        guard let pid = runningApp?.processIdentifier else {
            return CallControlOutcome(succeeded: false, usedFallbackFocus: false, message: "WhatsApp is not running.")
        }
        if AXCallInspector.pressMatchingButton(
            pid: pid,
            keywords: ["answer", "accept"],
            alsoCheckNotificationCenterFor: "WhatsApp"
        ) {
            return CallControlOutcome(succeeded: true, usedFallbackFocus: false, message: "Answered via WhatsApp Accessibility control.")
        }
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(
            succeeded: false,
            usedFallbackFocus: true,
            message: AXCallInspector.isTrusted
                ? "Opened WhatsApp so you can answer directly."
                : "Accessibility permission needed — opened WhatsApp to answer."
        )
    }

    func decline(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        guard let pid = runningApp?.processIdentifier else {
            return CallControlOutcome(succeeded: false, usedFallbackFocus: false, message: "WhatsApp is not running.")
        }
        if AXCallInspector.pressMatchingButton(
            pid: pid,
            keywords: ["decline", "reject", "ignore", "dismiss"],
            alsoCheckNotificationCenterFor: "WhatsApp"
        ) {
            return CallControlOutcome(succeeded: true, usedFallbackFocus: false, message: "Declined call.")
        }
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(succeeded: false, usedFallbackFocus: true, message: "Opened WhatsApp to decline.")
    }

    func end(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        guard let pid = runningApp?.processIdentifier else {
            return CallControlOutcome(succeeded: false, usedFallbackFocus: false, message: "WhatsApp is not running.")
        }
        if AXCallInspector.pressMatchingButton(pid: pid, keywords: ["end call", "hang up", "leave call", "end"]) {
            return CallControlOutcome(succeeded: true, usedFallbackFocus: false, message: "Ended call.")
        }
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(succeeded: false, usedFallbackFocus: true, message: "Opened WhatsApp to end the call.")
    }

    func toggleMute(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        guard let pid = runningApp?.processIdentifier else {
            return CallControlOutcome(succeeded: false, usedFallbackFocus: false, message: "WhatsApp is not running.")
        }
        let targetKeywords = call.isMuted ? ["unmute", "turn on microphone"] : ["mute", "turn off microphone"]
        if AXCallInspector.pressMatchingButton(pid: pid, keywords: targetKeywords) {
            return CallControlOutcome(succeeded: true, usedFallbackFocus: false, message: call.isMuted ? "Unmuted microphone." : "Muted microphone.")
        }
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(succeeded: false, usedFallbackFocus: true, message: "Opened WhatsApp to toggle mute.")
    }

    /// Pure deterministic classifier tested by `MacPilotSelfTests`.
    nonisolated static func classifyCallSnapshot(
        texts: [String],
        buttons: [String],
        windowTitle: String? = nil,
        hasActiveMic: Bool
    ) -> ClassifiedCall? {
        let lowerTexts = texts.map { $0.lowercased() }
        let lowerButtons = buttons.map { $0.lowercased() }

        let hasAnswerButton = lowerButtons.contains(where: { $0.contains("answer") || $0.contains("accept") })
        let hasDeclineButton = lowerButtons.contains(where: { $0.contains("decline") || $0.contains("reject") })
        let hasEndButton = lowerButtons.contains(where: { $0.contains("end call") || $0.contains("hang up") || $0.contains("leave") })
        let hasIncomingText = lowerTexts.contains(where: {
            $0.contains("incoming voice call") || $0.contains("incoming video call") || $0.contains("incoming call") || $0.contains("is calling")
        })
        let hasMissedText = lowerTexts.contains(where: { $0.contains("missed voice call") || $0.contains("missed video call") || $0.contains("missed call") })
        let hasConnectingText = lowerTexts.contains(where: { $0.contains("calling") || $0.contains("ringing") || $0.contains("connecting") })
        let hasDurationText = texts.contains(where: { $0.range(of: #"^\d{1,2}:\d{2}(:\d{2})?$"#, options: .regularExpression) != nil })

        let isVideo = lowerTexts.contains(where: { $0.contains("video call") })
            || lowerButtons.contains(where: { $0.contains("turn off camera") || $0.contains("stop video") || $0.contains("switch camera") })
        let isVoice = lowerTexts.contains(where: { $0.contains("voice call") || $0.contains("audio call") })
        let mediaKind: CallMediaKind = isVideo ? .video : (isVoice ? .voice : .unknown)

        let isMuted = lowerButtons.contains(where: { $0 == "unmute" || $0.contains("unmute mic") })

        let phase: CallPhase
        if hasAnswerButton && (hasDeclineButton || hasIncomingText) {
            phase = .incoming
        } else if hasIncomingText {
            phase = .incoming
        } else if hasActiveMic || (hasEndButton && hasDurationText) || hasEndButton {
            phase = .active
        } else if hasConnectingText {
            phase = .connecting
        } else if hasMissedText {
            phase = .missed
        } else {
            return nil
        }

        let caller = extractCallerName(texts: texts, windowTitle: windowTitle)
        return ClassifiedCall(phase: phase, mediaKind: mediaKind, callerName: caller, isMuted: isMuted)
    }

    private nonisolated static func extractCallerName(texts: [String], windowTitle: String?) -> String {
        let ignored: Set<String> = [
            "whatsapp", "whatsapp call", "incoming call", "incoming voice call", "incoming video call",
            "voice call", "video call", "connecting", "connecting...", "calling", "ringing",
            "end-to-end encrypted", "answer", "decline", "mute", "unmute", "missed call",
            "missed voice call", "missed video call"
        ]
        for text in texts {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2, trimmed.count <= 48 else { continue }
            let lower = trimmed.lowercased()
            if ignored.contains(lower) { continue }
            if lower.contains("end-to-end") || lower.contains("incoming ") || lower.contains("missed ") { continue }
            if trimmed.range(of: #"^\d{1,2}:\d{2}(:\d{2})?$"#, options: .regularExpression) != nil { continue }
            return trimmed
        }
        if let title = windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !title.isEmpty,
           title.caseInsensitiveCompare("WhatsApp") != .orderedSame {
            return title.replacingOccurrences(of: " - WhatsApp", with: "")
        }
        return "WhatsApp Caller"
    }
}
