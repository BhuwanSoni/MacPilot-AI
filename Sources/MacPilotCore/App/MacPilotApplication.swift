import AppKit
import SwiftUI

public enum MacPilotBootstrap {
    @MainActor
    public static func run() {
        MacPilotApplication.run()
    }
}

@MainActor
final class MacPilotApplication: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static var retainedDelegate: MacPilotApplication?
    private var window: NSWindow?
    private let model = AppModel.shared

    static func run() {
        let application = NSApplication.shared
        let delegate = MacPilotApplication()
        retainedDelegate = delegate
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        application.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenu()
        createMainWindow()
        model.startDesktopServices()
        NSApp.activate(ignoringOtherApps: true)
        if let window { window.makeKeyAndOrderFront(nil) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppLog.shared.info("Application reopen requested; visible windows: \(flag)")
        showMainWindow()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow,
              closingWindow === window else { return }
        AppLog.shared.info("Main window closed")
        window = nil
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stopDesktopServices()
        AppLog.shared.info("MacPilot Desktop terminating")
    }

    private func createMainWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "MacPilot"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 980, height: 660)
        window.center()
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentViewController = NSHostingController(
            rootView: MainWindowView().macPilotEnvironment(model)
        )
        window.setFrameAutosaveName("MacPilot.MainWindow")
        self.window = window
        AppLog.shared.info("Main window created")
    }

    private func showMainWindow() {
        if window == nil { createMainWindow() }
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func configureMenu() {
        let mainMenu = NSMenu()

        let appMenu = NSMenu()
        let appName = "MacPilot"
        appMenu.addItem(withTitle: "About \(appName)", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New Conversation", action: #selector(newConversation), keyEquivalent: "n")
        let showWidgetsItem = fileMenu.addItem(withTitle: "Show Widgets", action: #selector(showWidgets), keyEquivalent: "w")
        showWidgetsItem.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let fileItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Toggle Widgets", action: #selector(toggleWidgets), keyEquivalent: "d")
        viewMenu.items.last?.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(withTitle: "Desktop Widget Mode", action: #selector(useDesktopMode), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Floating Widget Mode", action: #selector(useFloatingMode), keyEquivalent: "")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Show Dynamic Island", action: #selector(showDynamicIsland), keyEquivalent: "i")
        viewMenu.items.last?.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(withTitle: "Toggle Immersive Island", action: #selector(toggleImmersiveIsland), keyEquivalent: "m")
        viewMenu.items.last?.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(withTitle: "Toggle Dynamic Island", action: #selector(toggleDynamicIsland), keyEquivalent: "")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        viewMenu.items.last?.keyEquivalentModifierMask = [.command, .control]
        let viewItem = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.zoom(_:)), keyEquivalent: "")
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        let windowItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "MacPilot Desktop",
            .applicationVersion: "0.1.0",
            .credits: NSAttributedString(string: "A native macOS command deck for focus, information, and everyday workflows.")
        ])
    }

    @objc private func openSettings() {
        model.selectedSection = .settings
        showMainWindow()
    }

    @objc private func newConversation() {
        model.chat.newConversation()
        model.selectedSection = .ai
        showMainWindow()
    }

    @objc private func showWidgets() { model.showWidgets() }
    @objc private func toggleWidgets() { model.toggleWidgets() }
    @objc private func useDesktopMode() { model.setWidgetMode(.desktop) }
    @objc private func useFloatingMode() { model.setWidgetMode(.floating) }
    @objc private func showDynamicIsland() { model.dynamicIsland.present() }
    @objc private func toggleImmersiveIsland() { model.dynamicIsland.toggleImmersiveMode() }
    @objc private func toggleDynamicIsland() { model.dynamicIsland.toggleEnabled() }
}
