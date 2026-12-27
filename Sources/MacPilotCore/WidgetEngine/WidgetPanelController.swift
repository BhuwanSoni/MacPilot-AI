import AppKit
import SwiftUI

final class WidgetPanelController: NSWindowController, NSWindowDelegate {
    let instanceID: UUID
    private let onFrameChange: (CGRect) -> Void
    private var mode: WidgetPlacementMode
    private var isLocked: Bool = false
    private var isPinnedOnTop: Bool = false
    private var snapToGrid: Bool = false
    private var gridSize: CGFloat = 16
    private var magneticAlignment: Bool = true
    private var siblingFramesProvider: (() -> [CGRect])?
    private var debounceTask: Task<Void, Never>?
    private var isProgrammaticFrameUpdate = false

    init(
        instance: WidgetInstance,
        mode: WidgetPlacementMode,
        content: NSViewController,
        snapToGrid: Bool = false,
        gridSize: CGFloat = 16,
        magneticAlignment: Bool = true,
        siblingFramesProvider: (() -> [CGRect])? = nil,
        onFrameChange: @escaping (CGRect) -> Void
    ) {
        self.instanceID = instance.id
        self.mode = mode
        self.isLocked = instance.resolvedLocked
        self.isPinnedOnTop = instance.resolvedPinnedOnTop
        self.snapToGrid = snapToGrid
        self.gridSize = max(8, gridSize)
        self.magneticAlignment = magneticAlignment
        self.siblingFramesProvider = siblingFramesProvider
        self.onFrameChange = onFrameChange

        let panel = WidgetPanel(
            contentRect: Self.visibleFrame(instance.frame),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = !instance.resolvedLocked
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = instance.kind.minimumSize
        panel.contentViewController = content

        super.init(window: panel)
        panel.delegate = self
        applyWindowBehavior(mode: mode, isLocked: instance.resolvedLocked, isPinnedOnTop: instance.resolvedPinnedOnTop)
    }

    required init?(coder: NSCoder) { nil }

    var panel: NSPanel? { window as? NSPanel }

    func applyMode(_ mode: WidgetPlacementMode) {
        self.mode = mode
        applyWindowBehavior(mode: mode, isLocked: isLocked, isPinnedOnTop: isPinnedOnTop)
    }

    func applyCustomization(
        isLocked: Bool,
        isPinnedOnTop: Bool,
        snapToGrid: Bool,
        gridSize: CGFloat,
        magneticAlignment: Bool
    ) {
        self.isLocked = isLocked
        self.isPinnedOnTop = isPinnedOnTop
        self.snapToGrid = snapToGrid
        self.gridSize = max(8, gridSize)
        self.magneticAlignment = magneticAlignment
        applyWindowBehavior(mode: mode, isLocked: isLocked, isPinnedOnTop: isPinnedOnTop)
    }

    func setFrame(_ requested: CGRect) {
        guard let panel else { return }
        let safe = Self.containedFrame(requested)
        isProgrammaticFrameUpdate = true
        panel.setFrame(safe, display: true, animate: true)
        isProgrammaticFrameUpdate = false
    }

    private func applyWindowBehavior(mode: WidgetPlacementMode, isLocked: Bool, isPinnedOnTop: Bool) {
        guard let panel else { return }
        panel.isMovableByWindowBackground = !isLocked
        panel.styleMask = isLocked ? [.borderless, .nonactivatingPanel] : [.borderless, .nonactivatingPanel, .resizable]

        if isPinnedOnTop {
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            return
        }

        switch mode {
        case .desktop:
            let desktopLevel = CGWindowLevelForKey(.desktopIconWindow)
            panel.level = NSWindow.Level(rawValue: Int(desktopLevel) + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        case .floating:
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        }
    }

    func show() {
        guard let panel else { return }
        let contained = Self.containedFrame(panel.frame)
        if contained != panel.frame {
            panel.setFrame(contained, display: true)
        }
        panel.orderFrontRegardless()
    }

    func hide() {
        window?.orderOut(nil)
    }

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticFrameUpdate else { return }
        scheduleFrameSave(snapOrigin: true)
    }

    func windowDidResize(_ notification: Notification) {
        guard !isProgrammaticFrameUpdate else { return }
        scheduleFrameSave(snapOrigin: false)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard !isProgrammaticFrameUpdate else { return }
        scheduleFrameSave(snapOrigin: true)
    }

    func windowDidChangeScreen(_ notification: Notification) {
        guard let panel else { return }
        let contained = Self.containedFrame(panel.frame)
        if contained != panel.frame {
            panel.setFrame(contained, display: true)
        }
        scheduleFrameSave(snapOrigin: false)
    }

    private func scheduleFrameSave(snapOrigin: Bool) {
        guard let panel else { return }
        var frame = panel.frame
        if snapOrigin && (snapToGrid || magneticAlignment) {
            let siblings = magneticAlignment ? (siblingFramesProvider?() ?? []) : []
            let snapped = Self.snappedFrame(
                frame,
                gridSize: snapToGrid ? gridSize : 1,
                magneticTargets: siblings,
                snapThreshold: magneticAlignment ? 10 : 0
            )
            let contained = Self.containedFrame(snapped)
            if abs(contained.origin.x - frame.origin.x) > 0.5 || abs(contained.origin.y - frame.origin.y) > 0.5 {
                frame = contained
            }
        }
        let targetFrame = frame
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let self else { return }
            if let currentPanel = self.panel, currentPanel.frame != targetFrame && (self.snapToGrid || self.magneticAlignment) {
                self.isProgrammaticFrameUpdate = true
                currentPanel.setFrame(targetFrame, display: true, animate: true)
                self.isProgrammaticFrameUpdate = false
            }
            self.onFrameChange(targetFrame)
        }
    }

    private static func visibleFrame(_ requested: CGRect) -> CGRect {
        isVisibleOnAnyScreen(requested) ? requested : centralFrame(size: requested.size)
    }

    static func isVisibleOnAnyScreen(_ frame: CGRect) -> Bool {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return true }
        return screens.contains { $0.visibleFrame.intersects(frame.insetBy(dx: -40, dy: -40)) }
    }

    private static func centralFrame(size: CGSize) -> CGRect {
        let visible = NSScreen.main?.visibleFrame ?? CGRect(x: 40, y: 40, width: 1000, height: 700)
        let width = min(size.width, visible.width - 80)
        let height = min(size.height, visible.height - 80)
        return CGRect(
            x: visible.midX - width / 2,
            y: visible.midY - height / 2,
            width: width,
            height: height
        )
    }

    static func containedFrame(_ requested: CGRect) -> CGRect {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return requested }
        if screens.contains(where: { $0.visibleFrame.contains(requested) }) { return requested }
        let targetScreen = screens.max { lhs, rhs in
            lhs.visibleFrame.intersection(requested).area < rhs.visibleFrame.intersection(requested).area
        } ?? NSScreen.main ?? screens.first
        guard let visible = targetScreen?.visibleFrame else { return requested }
        return clampedFrame(requested, to: visible)
    }

    nonisolated static func clampedFrame(_ requested: CGRect, to visible: CGRect) -> CGRect {
        let margin: CGFloat = 12
        let maxWidth = max(120, visible.width - (margin * 2))
        let maxHeight = max(90, visible.height - (margin * 2))
        let width = min(max(requested.width, 120), maxWidth)
        let height = min(max(requested.height, 90), maxHeight)

        let x = min(max(requested.minX, visible.minX + margin), visible.maxX - width - margin)
        let y = min(max(requested.minY, visible.minY + margin), visible.maxY - height - margin)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Snaps frame origin to grid spacing and/or aligns to nearby sibling widget edges when within `snapThreshold`.
    nonisolated static func snappedFrame(
        _ frame: CGRect,
        gridSize: CGFloat,
        magneticTargets: [CGRect],
        snapThreshold: CGFloat = 10
    ) -> CGRect {
        var result = frame
        let step = max(1, gridSize)
        if step > 1 {
            result.origin.x = (result.origin.x / step).rounded() * step
            result.origin.y = (result.origin.y / step).rounded() * step
        }
        guard snapThreshold > 0, !magneticTargets.isEmpty else { return result }

        let gap: CGFloat = 14
        var bestDX: CGFloat?
        var bestDY: CGFloat?

        for target in magneticTargets {
            let xCandidates: [(CGFloat, CGFloat)] = [
                (frame.minX, target.minX),                 // Align left edges
                (frame.maxX, target.maxX),                 // Align right edges
                (frame.minX, target.maxX + gap),           // Dock to right of sibling
                (frame.maxX, target.minX - gap)            // Dock to left of sibling
            ]
            for (edge, dest) in xCandidates {
                let delta = dest - edge
                if abs(delta) <= snapThreshold && (bestDX == nil || abs(delta) < abs(bestDX!)) {
                    bestDX = delta
                }
            }

            let yCandidates: [(CGFloat, CGFloat)] = [
                (frame.minY, target.minY),                 // Align bottoms
                (frame.maxY, target.maxY),                 // Align tops
                (frame.minY, target.maxY + gap),           // Stack above sibling
                (frame.maxY, target.minY - gap)            // Stack below sibling
            ]
            for (edge, dest) in yCandidates {
                let delta = dest - edge
                if abs(delta) <= snapThreshold && (bestDY == nil || abs(delta) < abs(bestDY!)) {
                    bestDY = delta
                }
            }
        }

        if let dx = bestDX { result.origin.x = frame.origin.x + dx }
        if let dy = bestDY { result.origin.y = frame.origin.y + dy }
        return result
    }
}

private final class WidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private extension CGRect {
    var area: CGFloat {
        guard !isNull, !isEmpty else { return 0 }
        return width * height
    }
}
