import AppKit
import Foundation

@MainActor
final class WidgetEngine: ObservableObject {
    @Published private(set) var instances: [WidgetInstance] = []
    @Published private(set) var layouts: [SavedWidgetLayout] = []
    @Published private(set) var mode: WidgetPlacementMode = .floating
    @Published private(set) var isVisible = false
    @Published private(set) var favoriteKinds: [WidgetKind] = []
    @Published private(set) var recentKinds: [WidgetKind] = []
    @Published private(set) var activePresetKind: DesktopLayoutPresetKind = .custom
    @Published var snapToGrid: Bool = true
    @Published var gridSize: Double = 16
    @Published var magneticAlignment: Bool = true
    @Published var foregroundFadeAlpha: Double = 1.0

    var contentFactory: ((WidgetInstance) -> NSViewController)?
    private var controllers: [UUID: WidgetPanelController] = [:]
    private let store = JSONFileStore<WidgetLayoutDocument>(url: AppPaths.widgetLayoutsURL)
    private var saveTask: Task<Void, Never>?
    private var didLoadExistingDocument = false
    private var wallpaperSeeded = false
    private var screenObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    init() {
        if let document = store.loadOptional() {
            didLoadExistingDocument = true
            wallpaperSeeded = document.wallpaperSeeded ?? false
            var loaded = document.instances.map(Self.validated)
            if !wallpaperSeeded && !loaded.isEmpty && !loaded.contains(where: { $0.kind == .wallpaper }) {
                loaded.append(Self.seededWallpaperInstance())
            }
            wallpaperSeeded = true
            instances = loaded
            layouts = document.layouts
            mode = document.mode
            isVisible = document.lastVisible
            favoriteKinds = document.favoriteKinds ?? [.clock, .weather, .system]
            recentKinds = document.recentKinds ?? []
            activePresetKind = document.activePresetKind ?? .custom
        } else {
            didLoadExistingDocument = false
            wallpaperSeeded = true
            instances = Self.seedInstances() + [Self.seededWallpaperInstance()]
            layouts = []
            mode = .floating
            isVisible = false
            favoriteKinds = [.clock, .weather, .system]
            recentKinds = [.clock, .weather, .system]
            activePresetKind = .custom
        }
        observeSystemDisplayAndPowerEvents()
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    var enabledInstances: [WidgetInstance] { instances.filter(\.isEnabled) }
    var presentKinds: Set<WidgetKind> { Set(instances.map(\.kind)) }

    var groupNames: [String] {
        let names = Set(instances.compactMap(\.resolvedGroupName))
        return names.sorted()
    }

    func instance(id: UUID) -> WidgetInstance? { instances.first(where: { $0.id == id }) }

    func isFavorite(_ kind: WidgetKind) -> Bool {
        favoriteKinds.contains(kind)
    }

    func toggleFavorite(_ kind: WidgetKind) {
        if let idx = favoriteKinds.firstIndex(of: kind) {
            favoriteKinds.remove(at: idx)
        } else {
            favoriteKinds.insert(kind, at: 0)
        }
        scheduleSave()
    }

    func recordRecent(_ kind: WidgetKind) {
        recentKinds.removeAll { $0 == kind }
        recentKinds.insert(kind, at: 0)
        if recentKinds.count > 10 {
            recentKinds = Array(recentKinds.prefix(10))
        }
        scheduleSave()
    }

    @discardableResult
    func add(kind: WidgetKind) -> WidgetInstance {
        addConfigured(kind: kind, sizePreset: .medium)
    }

    @discardableResult
    func addConfigured(
        kind: WidgetKind,
        sizePreset: WidgetSizePreset = .medium,
        customName: String? = nil,
        accentHex: String? = nil,
        backgroundStyle: WidgetBackgroundStyle? = nil,
        opacity: Double? = nil,
        isLocked: Bool? = nil,
        isPinnedOnTop: Bool? = nil,
        groupName: String? = nil,
        configPayload: [String: String]? = nil
    ) -> WidgetInstance {
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = sizePreset.size(for: kind)
        let offset = Double(instances.count % 8) * 26
        let originX = Double(screen.minX) + 44 + offset
        let originY = Double(screen.maxY) - Double(size.height) - 70 - offset

        let instance = Self.validated(
            WidgetInstance(
                id: UUID(),
                kind: kind,
                x: originX,
                y: originY,
                width: Double(size.width),
                height: Double(size.height),
                isEnabled: true,
                customName: customName?.trimmingCharacters(in: .whitespacesAndNewlines),
                accentHex: accentHex,
                sizePreset: sizePreset,
                opacity: opacity,
                backgroundStyle: backgroundStyle,
                isLocked: isLocked,
                isPinnedOnTop: isPinnedOnTop,
                groupName: groupName,
                configPayload: configPayload
            )
        )
        instances.append(instance)
        recordRecent(kind)
        activePresetKind = .custom
        if isVisible {
            open(instanceID: instance.id)
        }
        scheduleSave()
        return instance
    }

    @discardableResult
    func ensureVisibleWidget(kind: WidgetKind, config: [String: String]? = nil) -> WidgetInstance {
        if let existingIdx = instances.firstIndex(where: { $0.kind == kind }) {
            instances[existingIdx].isEnabled = true
            if let config {
                var merged = instances[existingIdx].resolvedConfig
                for (k, v) in config { merged[k] = v }
                instances[existingIdx].configPayload = merged
            }
            if !isVisible { showAll() } else { open(instanceID: instances[existingIdx].id) }
            scheduleSave()
            return instances[existingIdx]
        }
        let created = addConfigured(kind: kind, sizePreset: .medium, configPayload: config)
        if !isVisible { showAll() }
        return created
    }

    func remove(id: UUID) {
        close(instanceID: id)
        instances.removeAll { $0.id == id }
        activePresetKind = .custom
        scheduleSave()
    }

    func setEnabled(id: UUID, enabled: Bool) {
        guard let index = instances.firstIndex(where: { $0.id == id }) else { return }
        instances[index].isEnabled = enabled
        if enabled && isVisible { open(instanceID: id) } else { close(instanceID: id) }
        scheduleSave()
    }

    func setGroupEnabled(_ groupName: String, enabled: Bool) {
        for index in instances.indices where instances[index].resolvedGroupName == groupName {
            instances[index].isEnabled = enabled
            if enabled && isVisible {
                open(instanceID: instances[index].id)
            } else {
                close(instanceID: instances[index].id)
            }
        }
        scheduleSave()
    }

    func move(id: UUID, by offset: Int) {
        guard let index = instances.firstIndex(where: { $0.id == id }) else { return }
        let destination = max(0, min(instances.count - 1, index + offset))
        guard destination != index else { return }
        let instance = instances.remove(at: index)
        instances.insert(instance, at: destination)
        scheduleSave()
    }

    func updateAppearance(id: UUID, name: String?, accentHex: String?) {
        guard let index = instances.firstIndex(where: { $0.id == id }) else { return }
        instances[index].customName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        instances[index].accentHex = accentHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        reopen(id: id)
        scheduleSave()
    }

    func updateCustomization(
        id: UUID,
        name: String? = nil,
        accentHex: String? = nil,
        sizePreset: WidgetSizePreset? = nil,
        opacity: Double? = nil,
        backgroundStyle: WidgetBackgroundStyle? = nil,
        borderOpacity: Double? = nil,
        shadowIntensity: Double? = nil,
        isLocked: Bool? = nil,
        isPinnedOnTop: Bool? = nil,
        groupName: String? = nil,
        configPayload: [String: String]? = nil
    ) {
        guard let index = instances.firstIndex(where: { $0.id == id }) else { return }
        instances[index].customName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        instances[index].accentHex = accentHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let sizePreset {
            instances[index].sizePreset = sizePreset
            let targetSize = sizePreset.size(for: instances[index].kind)
            let oldFrame = instances[index].frame
            let updatedFrame = CGRect(
                x: oldFrame.origin.x,
                y: oldFrame.maxY - targetSize.height,
                width: targetSize.width,
                height: targetSize.height
            )
            instances[index].frame = WidgetPanelController.containedFrame(updatedFrame)
            controllers[id]?.setFrame(instances[index].frame)
        }
        if let opacity { instances[index].opacity = min(1.0, max(0.25, opacity)) }
        if let backgroundStyle { instances[index].backgroundStyle = backgroundStyle }
        if let borderOpacity { instances[index].borderOpacity = min(2.0, max(0.0, borderOpacity)) }
        if let shadowIntensity { instances[index].shadowIntensity = min(1.5, max(0.0, shadowIntensity)) }
        if let isLocked { instances[index].isLocked = isLocked }
        if let isPinnedOnTop { instances[index].isPinnedOnTop = isPinnedOnTop }
        instances[index].groupName = groupName?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let configPayload { instances[index].configPayload = configPayload }

        syncControllerSettings(id: id)
        scheduleSave()
    }

    func applySizePreset(_ preset: WidgetSizePreset, to id: UUID) {
        guard let instance = instance(id: id) else { return }
        updateCustomization(
            id: id,
            name: instance.customName,
            accentHex: instance.accentHex,
            sizePreset: preset,
            groupName: instance.groupName
        )
    }

    func toggleLock(id: UUID) {
        guard let index = instances.firstIndex(where: { $0.id == id }) else { return }
        instances[index].isLocked = !(instances[index].resolvedLocked)
        syncControllerSettings(id: id)
        scheduleSave()
    }

    func togglePinOnTop(id: UUID) {
        guard let index = instances.firstIndex(where: { $0.id == id }) else { return }
        instances[index].isPinnedOnTop = !(instances[index].resolvedPinnedOnTop)
        syncControllerSettings(id: id)
        scheduleSave()
    }

    func applySnapAndMagneticSettings(snapToGrid: Bool, gridSize: Double, magneticAlignment: Bool) {
        self.snapToGrid = snapToGrid
        self.gridSize = max(8, gridSize)
        self.magneticAlignment = magneticAlignment
        for id in controllers.keys {
            syncControllerSettings(id: id)
        }
    }

    func setMode(_ newMode: WidgetPlacementMode) {
        mode = newMode
        for controller in controllers.values {
            controller.applyMode(newMode)
        }
        scheduleSave()
    }

    func showAll() {
        isVisible = true
        for instance in enabledInstances {
            open(instanceID: instance.id)
        }
        scheduleSave()
    }

    func hideAll() {
        isVisible = false
        for controller in controllers.values { controller.hide() }
        scheduleSave()
    }

    func toggleVisibility() {
        if isVisible { hideAll() } else { showAll() }
    }

    func open(instanceID: UUID) {
        guard let instance = instances.first(where: { $0.id == instanceID && $0.isEnabled }) else { return }
        if let existing = controllers[instanceID] {
            existing.applyCustomization(
                isLocked: instance.resolvedLocked,
                isPinnedOnTop: instance.resolvedPinnedOnTop,
                snapToGrid: snapToGrid,
                gridSize: CGFloat(gridSize),
                magneticAlignment: magneticAlignment
            )
            existing.show()
            return
        }
        guard let contentFactory else {
            AppLog.shared.warning("WidgetEngine contentFactory missing when opening \(instance.kind.rawValue)")
            return
        }
        let controller = WidgetPanelController(
            instance: instance,
            mode: mode,
            content: contentFactory(instance),
            snapToGrid: snapToGrid,
            gridSize: CGFloat(gridSize),
            magneticAlignment: magneticAlignment,
            siblingFramesProvider: { [weak self] in
                guard let self else { return [] }
                return self.enabledInstances
                    .filter { $0.id != instanceID }
                    .map(\.frame)
            },
            onFrameChange: { [weak self] frame in
                Task { @MainActor in
                    self?.updateFrame(id: instanceID, frame: frame)
                }
            }
        )
        controllers[instanceID] = controller
        controller.show()
    }

    func close(instanceID: UUID) {
        controllers[instanceID]?.hide()
        controllers[instanceID]?.close()
        controllers.removeValue(forKey: instanceID)
    }

    func resetPositions() {
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        var cursorX = screen.minX + 36
        var cursorY = screen.maxY - 64
        var rowMaxHeight: CGFloat = 0

        for index in instances.indices {
            let size = instances[index].resolvedSizePreset.size(for: instances[index].kind)
            if cursorX + size.width > screen.maxX - 36 {
                cursorX = screen.minX + 36
                cursorY -= (rowMaxHeight + 18)
                rowMaxHeight = 0
            }
            if cursorY - size.height < screen.minY + 36 {
                cursorY = screen.maxY - 64
            }
            let frame = WidgetPanelController.containedFrame(
                CGRect(x: cursorX, y: cursorY - size.height, width: size.width, height: size.height)
            )
            instances[index].frame = frame
            controllers[instances[index].id]?.setFrame(frame)
            cursorX += size.width + 18
            rowMaxHeight = max(rowMaxHeight, size.height)
        }
        scheduleSave()
    }

    func resetAll() {
        let ids = instances.map(\.id)
        ids.forEach(close(instanceID:))
        instances = Self.seedInstances() + [Self.seededWallpaperInstance()]
        wallpaperSeeded = true
        activePresetKind = .custom
        if isVisible { enabledInstances.forEach { open(instanceID: $0.id) } }
        scheduleSave()
    }

    func saveLayout(name: String, presetKind: DesktopLayoutPresetKind = .custom) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let layout = SavedWidgetLayout(
            id: UUID(),
            name: cleaned,
            instances: instances,
            savedAt: Date(),
            presetKind: presetKind
        )
        layouts.insert(layout, at: 0)
        scheduleSave()
    }

    func applyLayout(id: UUID) {
        guard let layout = layouts.first(where: { $0.id == id }) else { return }
        closeAllControllers()
        instances = layout.instances.map(Self.validated)
        activePresetKind = layout.presetKind ?? .custom
        if isVisible { enabledInstances.forEach { open(instanceID: $0.id) } }
        scheduleSave()
    }

    func renameLayout(id: UUID, to newName: String) {
        let cleaned = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let idx = layouts.firstIndex(where: { $0.id == id }) else { return }
        layouts[idx].name = cleaned
        scheduleSave()
    }

    func duplicateLayout(id: UUID) {
        guard let existing = layouts.first(where: { $0.id == id }) else { return }
        let copy = SavedWidgetLayout(
            id: UUID(),
            name: "\(existing.name) Copy",
            instances: existing.instances,
            savedAt: Date(),
            presetKind: existing.presetKind,
            themeKind: existing.themeKind
        )
        layouts.insert(copy, at: 0)
        scheduleSave()
    }

    func deleteLayout(id: UUID) {
        layouts.removeAll { $0.id == id }
        scheduleSave()
    }

    @discardableResult
    func applyPreset(_ preset: DesktopLayoutPresetKind) -> [WidgetInstance] {
        guard preset != .custom else {
            activePresetKind = .custom
            scheduleSave()
            return instances
        }
        closeAllControllers()
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let arranged = Self.arrangedPresetInstances(for: preset, in: screen).map { item -> WidgetInstance in
            var copy = item
            copy.frame = WidgetPanelController.containedFrame(item.frame)
            return copy
        }
        instances = arranged
        activePresetKind = preset
        arranged.forEach { recordRecent($0.kind) }
        if isVisible {
            enabledInstances.forEach { open(instanceID: $0.id) }
        }
        scheduleSave()
        return arranged
    }

    func syncAllScreensAndRestore() {
        for idx in instances.indices {
            instances[idx].frame = WidgetPanelController.containedFrame(instances[idx].frame)
            if let controller = controllers[instances[idx].id] {
                controller.setFrame(instances[idx].frame)
            }
        }
        scheduleSave()
    }

    func exportData() -> Data? {
        let document = WidgetLayoutDocument(
            instances: instances,
            layouts: layouts,
            mode: mode,
            lastVisible: isVisible,
            wallpaperSeeded: wallpaperSeeded,
            favoriteKinds: favoriteKinds,
            recentKinds: recentKinds,
            activePresetKind: activePresetKind
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(document)
    }

    func importData(_ data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let document = try decoder.decode(WidgetLayoutDocument.self, from: data)
        closeAllControllers()
        instances = document.instances.map(Self.validated)
        layouts = document.layouts
        mode = document.mode
        isVisible = document.lastVisible
        favoriteKinds = document.favoriteKinds ?? favoriteKinds
        recentKinds = document.recentKinds ?? recentKinds
        activePresetKind = document.activePresetKind ?? .custom
        if isVisible { enabledInstances.forEach { open(instanceID: $0.id) } }
        scheduleSave()
    }

    private func syncControllerSettings(id: UUID) {
        guard let instance = instance(id: id) else { return }
        controllers[id]?.applyCustomization(
            isLocked: instance.resolvedLocked,
            isPinnedOnTop: instance.resolvedPinnedOnTop,
            snapToGrid: snapToGrid,
            gridSize: CGFloat(gridSize),
            magneticAlignment: magneticAlignment
        )
        reopen(id: id)
    }

    private func updateFrame(id: UUID, frame: CGRect) {
        guard let index = instances.firstIndex(where: { $0.id == id }) else { return }
        guard !instances[index].resolvedLocked else { return }
        instances[index].frame = frame
        scheduleSave()
    }

    private func reopen(id: UUID) {
        guard let controller = controllers[id], let instance = instance(id: id), let contentFactory else { return }
        controller.panel?.contentViewController = contentFactory(instance)
    }

    private func closeAllControllers() {
        for controller in controllers.values {
            controller.hide()
            controller.close()
        }
        controllers.removeAll()
    }

    private func observeSystemDisplayAndPowerEvents() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncAllScreensAndRestore()
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncAllScreensAndRestore()
            }
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let document = WidgetLayoutDocument(
            instances: instances,
            layouts: layouts,
            mode: mode,
            lastVisible: isVisible,
            wallpaperSeeded: wallpaperSeeded,
            favoriteKinds: favoriteKinds,
            recentKinds: recentKinds,
            activePresetKind: activePresetKind
        )
        saveTask = Task { [store] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            store.save(document)
        }
    }

    private static func validated(_ instance: WidgetInstance) -> WidgetInstance {
        var result = instance
        result.width = max(Double(instance.kind.minimumSize.width), instance.width)
        result.height = max(Double(instance.kind.minimumSize.height), instance.height)
        result.frame = WidgetPanelController.containedFrame(result.frame)
        return result
    }

    nonisolated static func arrangedPresetInstances(
        for preset: DesktopLayoutPresetKind,
        in screen: CGRect = CGRect(x: 0, y: 0, width: 1440, height: 900)
    ) -> [WidgetInstance] {
        let kinds = preset.widgetKinds
        var cursorX = screen.minX + 36
        var cursorY = screen.maxY - 64
        var rowHeight: CGFloat = 0
        var built: [WidgetInstance] = []

        for kind in kinds {
            let size = kind.defaultSize
            if cursorX + size.width > screen.maxX - 36 {
                cursorX = screen.minX + 36
                cursorY -= (rowHeight + 18)
                rowHeight = 0
            }
            if cursorY - size.height < screen.minY + 36 {
                cursorY = screen.maxY - 64
            }
            let frame = WidgetPanelController.clampedFrame(
                CGRect(x: cursorX, y: cursorY - size.height, width: size.width, height: size.height),
                to: screen
            )
            built.append(
                WidgetInstance(
                    id: UUID(),
                    kind: kind,
                    x: Double(frame.origin.x),
                    y: Double(frame.origin.y),
                    width: Double(frame.size.width),
                    height: Double(frame.size.height),
                    isEnabled: true,
                    sizePreset: .medium,
                    groupName: preset.title
                )
            )
            cursorX += size.width + 18
            rowHeight = max(rowHeight, size.height)
        }
        return built
    }

    private static func seedInstances() -> [WidgetInstance] {
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let kinds: [WidgetKind] = [.clock, .weather, .system, .media]
        return kinds.enumerated().map { index, kind in
            let size = kind.defaultSize
            let offset = Double(index) * 26
            return WidgetInstance(
                id: UUID(),
                kind: kind,
                x: Double(screen.maxX - size.width - 42) - offset,
                y: Double(screen.maxY - size.height - 72) - offset,
                width: Double(size.width),
                height: Double(size.height),
                isEnabled: true
            )
        }
    }

    private static func seededWallpaperInstance() -> WidgetInstance {
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = WidgetKind.wallpaper.defaultSize
        let x = screen.minX + 36
        let y = screen.maxY - size.height - 72
        return validated(
            WidgetInstance(
                id: UUID(),
                kind: .wallpaper,
                x: Double(x),
                y: Double(y),
                width: Double(size.width),
                height: Double(size.height),
                isEnabled: true
            )
        )
    }
}
