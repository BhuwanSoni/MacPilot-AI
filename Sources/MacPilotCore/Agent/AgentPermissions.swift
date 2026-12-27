import AppKit
import ApplicationServices
import CoreGraphics

struct AgentPermissionSnapshot: Equatable {
    let accessibility: Bool
    let screenRecording: Bool

    var allGranted: Bool { accessibility && screenRecording }
}

enum AgentPermissions {
    static func accessibilityGranted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func screenRecordingGranted() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestScreenRecording() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    static func snapshot() -> AgentPermissionSnapshot {
        AgentPermissionSnapshot(
            accessibility: accessibilityGranted(prompt: false),
            screenRecording: screenRecordingGranted()
        )
    }

    @MainActor
    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
