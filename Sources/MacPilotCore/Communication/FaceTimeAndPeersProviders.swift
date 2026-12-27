import AppKit
import Foundation

@MainActor
final class FaceTimeProvider: CommunicationProvider {
    let kind: CommunicationAppKind = .faceTime
    let capabilities: CallCapability = CommunicationAppKind.faceTime.declaredCapabilities

    func pollCall(
        runningApp: NSRunningApplication,
        micActive: Bool,
        accessibilityTrusted: Bool
    ) -> CallActivity? {
        let bundleID = runningApp.bundleIdentifier ?? "com.apple.FaceTime"

        if accessibilityTrusted {
            let appSnap = AXCallInspector.inspectApp(pid: runningApp.processIdentifier)
            let bannerSnap = AXCallInspector.inspectNotificationBanner(matching: "FaceTime")
            let texts = (appSnap?.texts ?? []) + (bannerSnap?.texts ?? [])
            let buttons = (appSnap?.buttonTitles ?? []) + (bannerSnap?.buttonTitles ?? [])
            let lowerButtons = buttons.map { $0.lowercased() }
            let lowerTexts = texts.map { $0.lowercased() }

            let hasAccept = lowerButtons.contains(where: { $0.contains("accept") || $0.contains("join") || $0.contains("answer") })
            let hasDecline = lowerButtons.contains(where: { $0.contains("decline") || $0.contains("dismiss") })
            let hasEnd = lowerButtons.contains(where: { $0.contains("end") || $0.contains("leave") })
            let isVideo = lowerTexts.contains(where: { $0.contains("video") }) || lowerButtons.contains(where: { $0.contains("camera") })
            let isMuted = lowerButtons.contains(where: { $0.contains("unmute") })

            if hasAccept && (hasDecline || lowerTexts.contains(where: { $0.contains("facetime") })) {
                let caller = texts.first(where: { !$0.localizedCaseInsensitiveContains("facetime") && $0.count > 1 }) ?? "FaceTime Caller"
                return CallActivity(
                    id: "facetime:\(runningApp.processIdentifier)",
                    provider: .faceTime,
                    appName: "FaceTime",
                    bundleIdentifier: bundleID,
                    callerName: caller,
                    callerDetail: isVideo ? "FaceTime Video" : "FaceTime Audio",
                    phase: .incoming,
                    mediaKind: isVideo ? .video : .voice,
                    isMuted: isMuted,
                    startedAt: Date(),
                    endedAt: nil,
                    capabilities: capabilities,
                    statusMessage: nil,
                    requiresAccessibilityForControls: false
                )
            } else if micActive || hasEnd {
                let caller = appSnap?.windowTitle ?? "FaceTime Call"
                return CallActivity(
                    id: "facetime:\(runningApp.processIdentifier)",
                    provider: .faceTime,
                    appName: "FaceTime",
                    bundleIdentifier: bundleID,
                    callerName: caller,
                    callerDetail: isVideo ? "FaceTime Video" : "FaceTime Audio",
                    phase: .active,
                    mediaKind: isVideo ? .video : .voice,
                    isMuted: isMuted,
                    startedAt: Date(),
                    endedAt: nil,
                    capabilities: capabilities,
                    statusMessage: nil,
                    requiresAccessibilityForControls: false
                )
            }
        }

        if micActive {
            return CallActivity(
                id: "facetime:\(runningApp.processIdentifier)",
                provider: .faceTime,
                appName: "FaceTime",
                bundleIdentifier: bundleID,
                callerName: "FaceTime Call",
                callerDetail: accessibilityTrusted ? "Active call" : "Grant Accessibility for direct controls",
                phase: .active,
                mediaKind: .unknown,
                isMuted: false,
                startedAt: Date(),
                endedAt: nil,
                capabilities: capabilities,
                statusMessage: nil,
                requiresAccessibilityForControls: !accessibilityTrusted
            )
        }
        return nil
    }

    func answer(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        guard let pid = runningApp?.processIdentifier else {
            return CallControlOutcome(succeeded: false, usedFallbackFocus: false, message: "FaceTime is not running.")
        }
        if AXCallInspector.pressMatchingButton(pid: pid, keywords: ["accept", "answer", "join"], alsoCheckNotificationCenterFor: "FaceTime") {
            return CallControlOutcome(succeeded: true, usedFallbackFocus: false, message: "Accepted FaceTime call.")
        }
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(succeeded: false, usedFallbackFocus: true, message: "Opened FaceTime to answer.")
    }

    func decline(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        guard let pid = runningApp?.processIdentifier else {
            return CallControlOutcome(succeeded: false, usedFallbackFocus: false, message: "FaceTime is not running.")
        }
        if AXCallInspector.pressMatchingButton(pid: pid, keywords: ["decline", "reject"], alsoCheckNotificationCenterFor: "FaceTime") {
            return CallControlOutcome(succeeded: true, usedFallbackFocus: false, message: "Declined FaceTime call.")
        }
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(succeeded: false, usedFallbackFocus: true, message: "Opened FaceTime to decline.")
    }

    func end(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        guard let pid = runningApp?.processIdentifier else {
            return CallControlOutcome(succeeded: false, usedFallbackFocus: false, message: "FaceTime is not running.")
        }
        if AXCallInspector.pressMatchingButton(pid: pid, keywords: ["leave", "end"]) {
            return CallControlOutcome(succeeded: true, usedFallbackFocus: false, message: "Ended FaceTime call.")
        }
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(succeeded: false, usedFallbackFocus: true, message: "Opened FaceTime to end call.")
    }

    func toggleMute(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        guard let pid = runningApp?.processIdentifier else {
            return CallControlOutcome(succeeded: false, usedFallbackFocus: false, message: "FaceTime is not running.")
        }
        let target = call.isMuted ? ["unmute"] : ["mute"]
        if AXCallInspector.pressMatchingButton(pid: pid, keywords: target) {
            return CallControlOutcome(succeeded: true, usedFallbackFocus: false, message: call.isMuted ? "Unmuted FaceTime." : "Muted FaceTime.")
        }
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(succeeded: false, usedFallbackFocus: true, message: "Opened FaceTime to toggle mute.")
    }
}

@MainActor
final class GenericCommunicationProvider: CommunicationProvider {
    let kind: CommunicationAppKind
    let capabilities: CallCapability

    init(kind: CommunicationAppKind) {
        self.kind = kind
        self.capabilities = kind.declaredCapabilities
    }

    func pollCall(
        runningApp: NSRunningApplication,
        micActive: Bool,
        accessibilityTrusted: Bool
    ) -> CallActivity? {
        guard micActive else { return nil }
        let bundleID = runningApp.bundleIdentifier ?? kind.bundleIdentifiers.first ?? ""
        var title = "\(kind.displayName) Call"
        var isMuted = false
        var isVideo = false

        if accessibilityTrusted, let snap = AXCallInspector.inspectApp(pid: runningApp.processIdentifier, maxNodes: 90, maxDepth: 5) {
            if let win = snap.windowTitle, !win.isEmpty { title = win }
            let lowerBtns = snap.buttonTitles.map { $0.lowercased() }
            isMuted = lowerBtns.contains(where: { $0.contains("unmute") })
            isVideo = lowerBtns.contains(where: { $0.contains("stop video") || $0.contains("turn camera off") })
        }

        return CallActivity(
            id: "\(kind.rawValue.lowercased()):\(runningApp.processIdentifier)",
            provider: kind,
            appName: kind.displayName,
            bundleIdentifier: bundleID,
            callerName: title,
            callerDetail: isVideo ? "Video Meeting" : "Active Audio Session",
            phase: .active,
            mediaKind: isVideo ? .video : .voice,
            isMuted: isMuted,
            startedAt: Date(),
            endedAt: nil,
            capabilities: capabilities,
            statusMessage: nil,
            requiresAccessibilityForControls: !accessibilityTrusted
        )
    }

    func answer(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(succeeded: false, usedFallbackFocus: true, message: "Opened \(kind.displayName) — direct answering is not supported for this app.")
    }

    func decline(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(succeeded: false, usedFallbackFocus: true, message: "Opened \(kind.displayName).")
    }

    func end(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        if capabilities.contains(.canEnd), let pid = runningApp?.processIdentifier,
           AXCallInspector.pressMatchingButton(pid: pid, keywords: ["leave", "end call", "hang up", "disconnect"]) {
            return CallControlOutcome(succeeded: true, usedFallbackFocus: false, message: "Left \(kind.displayName) call.")
        }
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(succeeded: false, usedFallbackFocus: true, message: "Opened \(kind.displayName) to leave the call.")
    }

    func toggleMute(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome {
        if capabilities.contains(.canToggleMute), let pid = runningApp?.processIdentifier {
            let keywords = call.isMuted ? ["unmute"] : ["mute"]
            if AXCallInspector.pressMatchingButton(pid: pid, keywords: keywords) {
                return CallControlOutcome(succeeded: true, usedFallbackFocus: false, message: call.isMuted ? "Unmuted." : "Muted.")
            }
        }
        _ = focusApp(runningApp: runningApp)
        return CallControlOutcome(succeeded: false, usedFallbackFocus: true, message: "Opened \(kind.displayName) to change mute state.")
    }
}
