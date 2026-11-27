import AppKit
import UniformTypeIdentifiers

struct AppInfo: Identifiable, Hashable {
    let bundleID: String
    let name: String
    let url: URL
    var id: String { bundleID }
}

/// Installed apps, browsers, and icons for the console.
final class AppCatalog: ObservableObject {
    static let shared = AppCatalog()

    @Published private(set) var apps: [AppInfo] = []
    @Published private(set) var browserList: [AppInfo] = []

    private var byID: [String: AppInfo] = [:]
    private var iconCache: [String: NSImage] = [:]

    func refresh() {
        browserList = Self.infos(for: NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!))

        DispatchQueue.global(qos: .userInitiated).async {
            let scanned = Self.scanInstalled()
            DispatchQueue.main.async {
                var all = scanned
                var seen = Set(all.map { $0.bundleID.lowercased() })
                for running in NSWorkspace.shared.runningApplications where running.activationPolicy == .regular {
                    if let url = running.bundleURL, let info = Self.makeInfo(url),
                       seen.insert(info.bundleID.lowercased()).inserted {
                        all.append(info)
                    }
                }
                all.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                self.apps = all
                self.byID = Dictionary(all.map { ($0.bundleID.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
            }
        }
    }

    // MARK: Lookups

    func info(for bundleID: String) -> AppInfo? {
        byID[bundleID.lowercased()]
            ?? browserList.first { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    func name(for bundleID: String) -> String {
        info(for: bundleID)?.name ?? appName(for: bundleID)
    }

    func icon(for bundleID: String, size: CGFloat) -> NSImage {
        let key = "\(bundleID.lowercased())@\(Int(size))"
        if let cached = iconCache[key] { return cached }

        let url = info(for: bundleID)?.url ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let base = url.map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil)
            ?? NSImage()
        let sized = (base.copy() as? NSImage) ?? base
        sized.size = NSSize(width: size, height: size)
        iconCache[key] = sized
        return sized
    }

    /// Apps macOS says can open files with this extension.
    func apps(forExtension ext: String) -> [AppInfo] {
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return [] }
        return Self.infos(for: NSWorkspace.shared.urlsForApplications(toOpen: type))
    }

    // MARK: Scanning

    static func makeInfo(_ url: URL) -> AppInfo? {
        guard let id = bundleIdentifier(ofAppAt: url), !isSelf(id) else { return nil }
        return AppInfo(bundleID: id, name: url.deletingPathExtension().lastPathComponent, url: url)
    }

    static func infos(for urls: [URL]) -> [AppInfo] {
        var seen = Set<String>()
        return urls.compactMap(makeInfo)
            .filter { seen.insert($0.bundleID.lowercased()).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func scanInstalled() -> [AppInfo] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let roots = ["/Applications", "/System/Applications", "\(home)/Applications"]
        var urls = [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]

        for root in roots {
            guard let items = try? fm.contentsOfDirectory(
                at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]) else { continue }
            for item in items {
                if item.pathExtension == "app" {
                    urls.append(item)
                } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                          let sub = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil,
                                                                options: [.skipsHiddenFiles]) {
                    urls.append(contentsOf: sub.filter { $0.pathExtension == "app" })   // e.g. /Applications/Utilities
                }
            }
        }
        return infos(for: urls)
    }
}
