import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem?
    private var consoleWindow: NSWindow?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Must be registered before launch finishes to catch the link that launched us.
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleGetURL(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = ConfigStore.shared
        AppCatalog.shared.refresh()
        buildMainMenu()
        buildStatusItem()
        log("Browser Picker started")
    }

    /// Double-clicking the app while it's running opens the console.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openConsole()
        return true
    }

    // MARK: Incoming links and files

    @objc func handleGetURL(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: string) else { return }
        Router.handleLink(url, from: detectSource(of: event))
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let source = detectSource(of: NSAppleEventManager.shared().currentAppleEvent)
        for url in urls {
            if url.isFileURL {
                Router.handleFile(url, from: source)
            } else {
                Router.handleLink(url, from: source)
            }
        }
    }

    // MARK: Console window

    @objc func openConsole() {
        if consoleWindow == nil {
            let root = ConsoleView()
                .environmentObject(ConfigStore.shared)
                .environmentObject(AppCatalog.shared)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1000, height: 660),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false)
            window.title = "Browser Picker"
            window.contentViewController = NSHostingController(rootView: root)
            window.setContentSize(NSSize(width: 1000, height: 660))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            consoleWindow = window
        }
        AppCatalog.shared.refresh()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        consoleWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: Menus

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "arrow.triangle.branch",
                                     accessibilityDescription: "Browser Picker")
        let menu = NSMenu()
        let title = NSMenuItem(title: "Browser Picker", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Open Console…", action: #selector(openConsole), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Set as Default Browser…", action: #selector(setDefault), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Grant Accessibility Access…", action: #selector(grantAccessibility), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Open Link Log", action: #selector(openLog), keyEquivalent: "l"))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Browser Picker", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        for menuItem in menu.items where menuItem.action != #selector(NSApplication.terminate(_:)) {
            menuItem.target = self
        }
        item.menu = menu
        statusItem = item
    }

    /// Gives the console a real menu bar so ⌘C / ⌘V / ⌘W work in text fields.
    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "Quit Browser Picker", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        NSApp.mainMenu = main
    }

    @objc func setDefault() { makeDefaultBrowser() }

    @objc func grantAccessibility() { requestAccessibilityAccess() }

    @objc func openLog() {
        if !FileManager.default.fileExists(atPath: logURL.path) { log("Log created") }
        NSWorkspace.shared.open(logURL)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
