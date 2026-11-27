import AppKit

/// Decides where each incoming link or file goes.
enum Router {
    /// Extensions that are web pages, never "files".
    private static let pageExtensions: Set<String> = [
        "html", "htm", "xhtml", "shtml", "php", "asp", "aspx", "jsp", "cfm",
    ]

    // MARK: Links (http/https)

    static func handleLink(_ url: URL, from source: SourceApp) {
        let config = ConfigStore.shared.config
        let ext = url.pathExtension.lowercased()

        // 1. File rule: a link to e.g. a .pdf
        if !pageExtensions.contains(ext), let match = config.fileRule(for: ext, source: source.bundleID) {
            if isBrowser(match.target) {
                log("LINK  source=\(source.label)  rule=\(match.scope) .\(ext)  → \(match.target)  host=\(url.host ?? "-")")
                openItems([url], with: match.target, fallback: config.defaultBrowser)
            } else {
                log("LINK  source=\(source.label)  rule=\(match.scope) .\(ext)  → download → \(match.target)  host=\(url.host ?? "-")")
                download(url, thenOpenWith: match.target, fallbackBrowser: config.defaultBrowser)
            }
            return
        }

        // 2. App link rule, else 3. default browser
        let appTarget = config.rules(for: source.bundleID)?.linkTarget
        let target = appTarget ?? config.defaultBrowser
        log("LINK  source=\(source.label)  rule=\(appTarget == nil ? "default browser" : "app link rule")  → \(target)  host=\(url.host ?? "-")")
        openItems([url], with: target, fallback: config.defaultBrowser)
    }

    // MARK: Local files

    static func handleFile(_ file: URL, from source: SourceApp) {
        let config = ConfigStore.shared.config
        let ext = file.pathExtension.lowercased()

        if let match = config.fileRule(for: ext, source: source.bundleID), !isSelf(match.target) {
            log("FILE  source=\(source.label)  rule=\(match.scope) .\(ext)  → \(match.target)  file=\(file.lastPathComponent)")
            openItems([file], with: match.target, fallback: config.originalFileHandlers[ext])
            return
        }

        // No rule: give it to the app that handled this type before Browser Picker took over.
        if let original = config.originalFileHandlers[ext], !isSelf(original),
           NSWorkspace.shared.urlForApplication(withBundleIdentifier: original) != nil {
            log("FILE  source=\(source.label)  rule=original handler .\(ext)  → \(original)  file=\(file.lastPathComponent)")
            openItems([file], with: original)
            return
        }

        if let alt = NSWorkspace.shared.urlsForApplications(toOpen: file)
            .compactMap(bundleIdentifier(ofAppAt:))
            .first(where: { !isSelf($0) }) {
            log("FILE  source=\(source.label)  rule=system alternative .\(ext)  → \(alt)  file=\(file.lastPathComponent)")
            openItems([file], with: alt)
            return
        }

        log("FILE  source=\(source.label)  ERROR no app can open .\(ext)  file=\(file.lastPathComponent)")
    }

    // MARK: Download links to files

    private static func download(_ url: URL, thenOpenWith target: String, fallbackBrowser: String) {
        let task = URLSession.shared.downloadTask(with: url) { tempURL, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            let mime = response?.mimeType ?? ""

            // Login pages (SharePoint, etc.) come back as HTML — let the browser handle those.
            guard let tempURL, error == nil, status < 400, !mime.contains("html") else {
                log("DOWNLOAD failed (\(error?.localizedDescription ?? "status \(status), \(mime)")) — opening in browser")
                DispatchQueue.main.async { openItems([url], with: fallbackBrowser) }
                return
            }

            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            let name = response?.suggestedFilename ?? url.lastPathComponent
            let destination = uniqueURL(in: downloads, name: name)
            do {
                try FileManager.default.moveItem(at: tempURL, to: destination)
                log("DOWNLOAD saved \(destination.lastPathComponent)")
                DispatchQueue.main.async { openItems([destination], with: target) }
            } catch {
                log("DOWNLOAD move failed: \(error.localizedDescription) — opening in browser")
                DispatchQueue.main.async { openItems([url], with: fallbackBrowser) }
            }
        }
        task.resume()
    }

    private static func uniqueURL(in dir: URL, name: String) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var candidate = dir.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return candidate
    }
}
