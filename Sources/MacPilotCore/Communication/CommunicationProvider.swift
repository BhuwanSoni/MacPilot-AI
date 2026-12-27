import AppKit
import ApplicationServices
import Foundation

@MainActor
protocol CommunicationProvider: AnyObject {
    var kind: CommunicationAppKind { get }
    var capabilities: CallCapability { get }

    func runningApplication(in apps: [NSRunningApplication]) -> NSRunningApplication?
    func pollCall(
        runningApp: NSRunningApplication,
        micActive: Bool,
        accessibilityTrusted: Bool
    ) -> CallActivity?
    func answer(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome
    func decline(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome
    func end(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome
    func toggleMute(call: CallActivity, runningApp: NSRunningApplication?) -> CallControlOutcome
    func focusApp(runningApp: NSRunningApplication?) -> Bool
}

extension CommunicationProvider {
    func runningApplication(in apps: [NSRunningApplication]) -> NSRunningApplication? {
        apps.first { app in
            guard let bundle = app.bundleIdentifier else { return false }
            return kind.bundleIdentifiers.contains(bundle)
        }
    }

    func focusApp(runningApp: NSRunningApplication?) -> Bool {
        guard let app = runningApp else { return false }
        return app.activate()
    }
}

struct AXUIElementSnapshot {
    let texts: [String]
    let buttonTitles: [String]
    let windowTitle: String?
}

enum AXCallInspector {
    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func inspectApp(pid: pid_t, maxNodes: Int = 220, maxDepth: Int = 7) -> AXUIElementSnapshot? {
        guard isTrusted else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        guard let windows = attributeArray(appElement, kAXWindowsAttribute as String), !windows.isEmpty else {
            return nil
        }
        var texts: [String] = []
        var buttonTitles: [String] = []
        var bestTitle: String?
        var visited = 0

        for window in windows.prefix(4) {
            if let title = attributeString(window, kAXTitleAttribute as String), !title.isEmpty, bestTitle == nil {
                bestTitle = title
            }
            collect(
                element: window,
                depth: 0,
                maxDepth: maxDepth,
                visited: &visited,
                maxNodes: maxNodes,
                texts: &texts,
                buttons: &buttonTitles
            )
            if visited >= maxNodes { break }
        }
        return AXUIElementSnapshot(texts: texts, buttonTitles: buttonTitles, windowTitle: bestTitle)
    }

    /// Reads macOS Notification Center banners only when Accessibility is granted,
    /// matching banners containing `appNameKeyword`.
    static func inspectNotificationBanner(matching appNameKeyword: String) -> AXUIElementSnapshot? {
        guard isTrusted else { return nil }
        guard let ncApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else {
            return nil
        }
        let appElement = AXUIElementCreateApplication(ncApp.processIdentifier)
        guard let windows = attributeArray(appElement, kAXWindowsAttribute as String) else { return nil }
        var texts: [String] = []
        var buttons: [String] = []
        var visited = 0
        for window in windows.prefix(3) {
            var localTexts: [String] = []
            var localButtons: [String] = []
            collect(element: window, depth: 0, maxDepth: 7, visited: &visited, maxNodes: 140, texts: &localTexts, buttons: &localButtons)
            let matchesKeyword = localTexts.contains { $0.localizedCaseInsensitiveContains(appNameKeyword) }
            if matchesKeyword {
                texts.append(contentsOf: localTexts)
                buttons.append(contentsOf: localButtons)
            }
        }
        guard !texts.isEmpty else { return nil }
        return AXUIElementSnapshot(texts: texts, buttonTitles: buttons, windowTitle: appNameKeyword)
    }

    @discardableResult
    static func pressMatchingButton(
        pid: pid_t,
        keywords: [String],
        alsoCheckNotificationCenterFor appKeyword: String? = nil
    ) -> Bool {
        guard isTrusted else { return false }
        let appElement = AXUIElementCreateApplication(pid)
        if let windows = attributeArray(appElement, kAXWindowsAttribute as String) {
            for window in windows.prefix(4) {
                if let match = findButton(in: window, keywords: keywords, depth: 0, maxDepth: 8) {
                    if AXUIElementPerformAction(match, kAXPressAction as CFString) == .success {
                        return true
                    }
                }
            }
        }
        if let appKeyword,
           let ncApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first {
            let ncElement = AXUIElementCreateApplication(ncApp.processIdentifier)
            if let windows = attributeArray(ncElement, kAXWindowsAttribute as String) {
                for window in windows.prefix(3) {
                    var texts: [String] = []
                    var buttons: [String] = []
                    var visited = 0
                    collect(element: window, depth: 0, maxDepth: 7, visited: &visited, maxNodes: 120, texts: &texts, buttons: &buttons)
                    guard texts.contains(where: { $0.localizedCaseInsensitiveContains(appKeyword) }) else { continue }
                    if let match = findButton(in: window, keywords: keywords, depth: 0, maxDepth: 8) {
                        if AXUIElementPerformAction(match, kAXPressAction as CFString) == .success {
                            return true
                        }
                    }
                }
            }
        }
        return false
    }

    private static func findButton(
        in element: AXUIElement,
        keywords: [String],
        depth: Int,
        maxDepth: Int
    ) -> AXUIElement? {
        guard depth <= maxDepth else { return nil }
        let role = attributeString(element, kAXRoleAttribute as String) ?? ""
        if role == (kAXButtonRole as String) {
            let candidates = [
                attributeString(element, kAXTitleAttribute as String),
                attributeString(element, kAXDescriptionAttribute as String),
                attributeString(element, kAXHelpAttribute as String)
            ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

            if candidates.contains(where: { label in
                keywords.contains(where: { label == $0 || label.contains($0) })
            }) {
                return element
            }
        }
        guard let children = attributeArray(element, kAXChildrenAttribute as String) else { return nil }
        for child in children.prefix(40) {
            if let hit = findButton(in: child, keywords: keywords, depth: depth + 1, maxDepth: maxDepth) {
                return hit
            }
        }
        return nil
    }

    private static func collect(
        element: AXUIElement,
        depth: Int,
        maxDepth: Int,
        visited: inout Int,
        maxNodes: Int,
        texts: inout [String],
        buttons: inout [String]
    ) {
        guard depth <= maxDepth, visited < maxNodes else { return }
        visited += 1
        let role = attributeString(element, kAXRoleAttribute as String) ?? ""
        let title = attributeString(element, kAXTitleAttribute as String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = attributeString(element, kAXValueAttribute as String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let desc = attributeString(element, kAXDescriptionAttribute as String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        if role == (kAXButtonRole as String) {
            if let label = (title?.isEmpty == false ? title : (desc?.isEmpty == false ? desc : nil)) {
                buttons.append(label)
            }
        } else if role == (kAXStaticTextRole as String) {
            if let str = (value?.isEmpty == false ? value : (title?.isEmpty == false ? title : desc)), !str.isEmpty {
                texts.append(str)
            }
        } else if let desc, !desc.isEmpty, role.contains("Group") || role.contains("Window") {
            texts.append(desc)
        }

        guard let children = attributeArray(element, kAXChildrenAttribute as String) else { return }
        for child in children.prefix(40) {
            collect(element: child, depth: depth + 1, maxDepth: maxDepth, visited: &visited, maxNodes: maxNodes, texts: &texts, buttons: &buttons)
            if visited >= maxNodes { break }
        }
    }

    private static func attributeString(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let string = value as? String else {
            return nil
        }
        return string
    }

    private static func attributeArray(_ element: AXUIElement, _ attribute: String) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let array = value as? [AXUIElement] else {
            return nil
        }
        return array
    }
}
