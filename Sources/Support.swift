import AppKit
import Darwin
import UniformTypeIdentifiers

let selfBundleID = Bundle.main.bundleIdentifier ?? "com.codyhouillon.BrowserPicker"
private let probeWebURL = URL(string: "https://example.com")!

// MARK: - Logging (link history for debugging rules)

let logURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/BrowserPicker.log")

func log(_ message: String) {
    let line = "\(ISO8601DateFormatter().string(from: Date()))  \(message)\n"
    guard let data = line.data(using: .utf8) else { return }
    if let handle = try? FileHandle(forWritingTo: logURL) {
        handle.seekToEndOfFile()
        handle.write(data)
        try? handle.close()
    } else {
        try? data.write(to: logURL)
    }
}

// MARK: - App lookups

func bundleIdentifier(ofAppAt url: URL) -> String? {
    Bundle(url: url)?.bundleIdentifier
}

func isSelf(_ bundleID: String?) -> Bool {
    bundleID?.caseInsensitiveCompare(selfBundleID) == .orderedSame
}

func appName(for bundleID: String) -> String {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?
        .deletingPathExtension().lastPathComponent ?? bundleID
}

func currentWebHandler() -> String? {
    NSWorkspace.shared.urlForApplication(toOpen: probeWebURL).flatMap(bundleIdentifier(ofAppAt:))
}

func isBrowser(_ bundleID: String) -> Bool {
    NSWorkspace.shared.urlsForApplications(toOpen: probeWebURL)
        .compactMap(bundleIdentifier(ofAppAt:))
        .contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
}

func makeDefaultBrowser() {
    let me = Bundle.main.bundleURL
    for scheme in ["http", "https"] {
        NSWorkspace.shared.setDefaultApplication(at: me, toOpenURLsWithScheme: scheme) { error in
            log(error.map { "ERROR setting default for \(scheme): \($0.localizedDescription)" }
                ?? "Set as default for \(scheme)")
        }
    }
}

// MARK: - Source app detection

struct SourceApp {
    let bundleID: String?
    let name: String
    let method: String
    /// Title of the source app's front window when the link was clicked (needs Accessibility access).
    var windowTitle: String? = nil

    var label: String {
        var text = "\(name) [\(bundleID ?? "?")] via \(method)"
        if let windowTitle { text += "  window=\"\(windowTitle)\"" }
        return text
    }
}

// MARK: - Accessibility (reading the source app's window)

func hasAccessibilityAccess() -> Bool {
    AXIsProcessTrusted()
}

/// Shows the macOS prompt that sends the user to Privacy & Security → Accessibility.
func requestAccessibilityAccess() {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(options)
}

/// Focused (or main) window title of the app with this bundle ID, if Accessibility access is granted.
func frontWindowTitle(ofApp bundleID: String?) -> String? {
    guard let bundleID, hasAccessibilityAccess(),
          let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return nil }
    let appElement = AXUIElementCreateApplication(running.processIdentifier)
    for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
        var windowValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, attribute as CFString, &windowValue) == .success,
              let windowValue, CFGetTypeID(windowValue) == AXUIElementGetTypeID() else { continue }
        let window = windowValue as! AXUIElement
        var titleValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleValue) == .success,
           let title = titleValue as? String, !title.isEmpty {
            return title
        }
    }
    return nil
}

private func executablePath(for pid: pid_t) -> String? {
    var buffer = [CChar](repeating: 0, count: 4096)
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    return length > 0 ? String(cString: buffer) : nil
}

/// Helper processes live inside their parent app (e.g. Teams.app/Contents/Helpers/...).
/// Resolve any path to the OUTERMOST .app so helpers count as their parent app.
private func outermostAppBundle(containing path: String) -> Bundle? {
    let parts = (path as NSString).pathComponents
    guard let i = parts.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
    return Bundle(path: NSString.path(withComponents: Array(parts[0...i])))
}

func detectSource(of event: NSAppleEventDescriptor?) -> SourceApp {
    if let pidDesc = event?.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr)) {
        let pid = pid_t(pidDesc.int32Value)
        if pid > 0 {
            let path = NSRunningApplication(processIdentifier: pid)?.bundleURL?.path
                ?? executablePath(for: pid)
            if let path, let bundle = outermostAppBundle(containing: path) {
                let name = bundle.bundleURL.deletingPathExtension().lastPathComponent
                return SourceApp(bundleID: bundle.bundleIdentifier, name: name, method: "sender-pid",
                                 windowTitle: frontWindowTitle(ofApp: bundle.bundleIdentifier))
            }
        }
    }
    if let front = NSWorkspace.shared.frontmostApplication, !isSelf(front.bundleIdentifier) {
        return SourceApp(bundleID: front.bundleIdentifier,
                         name: front.localizedName ?? "unknown", method: "frontmost",
                         windowTitle: frontWindowTitle(ofApp: front.bundleIdentifier))
    }
    return SourceApp(bundleID: nil, name: "unknown", method: "none")
}

// MARK: - Opening

/// Opens links or files in the app with `bundleID`; tries `fallback` if that app is missing.
func openItems(_ items: [URL], with bundleID: String, fallback: String? = nil) {
    guard !isSelf(bundleID),
          let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
        log("ERROR app not installed: \(bundleID)")
        if let fallback, fallback.caseInsensitiveCompare(bundleID) != .orderedSame {
            openItems(items, with: fallback)
        }
        return
    }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    NSWorkspace.shared.open(items, withApplicationAt: appURL, configuration: config) { _, error in
        if let error { log("ERROR opening in \(bundleID): \(error.localizedDescription)") }
    }
}

// MARK: - Taking over local file types

enum FileHandling {
    static func currentHandler(_ ext: String) -> String? {
        guard let type = UTType(filenameExtension: ext),
              let url = NSWorkspace.shared.urlForApplication(toOpen: type) else { return nil }
        return bundleIdentifier(ofAppAt: url)
    }

    /// Makes Browser Picker the default app for `.ext`, remembering the previous app.
    static func takeOver(_ ext: String, store: ConfigStore, done: @escaping () -> Void) {
        guard let type = UTType(filenameExtension: ext) else {
            log("ERROR unknown file type .\(ext)")
            return
        }
        if let current = currentHandler(ext), !isSelf(current) {
            store.config.originalFileHandlers[ext] = current
        }
        NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type) { error in
            log(error.map { "ERROR taking over .\(ext): \($0.localizedDescription)" } ?? "Now handling .\(ext) files")
            DispatchQueue.main.async(execute: done)
        }
    }

    /// Gives `.ext` back to the app that handled it before.
    static func restore(_ ext: String, store: ConfigStore, done: @escaping () -> Void) {
        guard let type = UTType(filenameExtension: ext),
              let original = store.config.originalFileHandlers[ext],
              let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: original) else { return }
        NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: type) { error in
            log(error.map { "ERROR restoring .\(ext): \($0.localizedDescription)" } ?? "Restored .\(ext) to \(original)")
            DispatchQueue.main.async(execute: done)
        }
    }
}
