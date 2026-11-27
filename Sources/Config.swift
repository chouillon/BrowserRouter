import Foundation

/// "Links to / files with these extensions → open in this app."
struct FileRule: Codable, Identifiable, Hashable {
    var id = UUID()
    var extensions: [String]   // lowercase, no leading dot
    var target: String         // bundle ID of the app to open in

    /// "PDF, .docx  xlsx" → ["pdf", "docx", "xlsx"]
    static func parse(_ text: String) -> [String] {
        var seen = Set<String>()
        return text
            .split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .map { $0.hasPrefix(".") ? String($0.dropFirst()) : $0 }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

/// Rules for links/files coming from one source app.
struct AppRules: Codable, Hashable {
    var linkTarget: String? = nil      // nil = use the default browser
    var fileRules: [FileRule] = []

    var isEmpty: Bool { linkTarget == nil && fileRules.isEmpty }
}

struct Config: Codable {
    /// Key used in `sources` for rules that apply to every app.
    static let anyApp = "*"

    var defaultBrowser: String = "com.apple.Safari"
    var sources: [String: AppRules] = [:]               // source bundle ID (or "*") → rules
    var originalFileHandlers: [String: String] = [:]    // extension → app that opened it before Browser Picker

    enum CodingKeys: String, CodingKey { case defaultBrowser, sources, originalFileHandlers }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultBrowser = try c.decodeIfPresent(String.self, forKey: .defaultBrowser) ?? "com.apple.Safari"
        sources = try c.decodeIfPresent([String: AppRules].self, forKey: .sources) ?? [:]
        originalFileHandlers = try c.decodeIfPresent([String: String].self, forKey: .originalFileHandlers) ?? [:]
    }

    /// First-run rules.
    static var seed: Config {
        var config = Config()
        config.sources["com.microsoft.teams2"] = AppRules(linkTarget: "com.microsoft.edgemac")
        return config
    }

    func rules(for source: String?) -> AppRules? {
        guard let source else { return nil }
        if let exact = sources[source] { return exact }
        return sources.first { $0.key.caseInsensitiveCompare(source) == .orderedSame }?.value
    }

    /// The app's own file rules win over "any app" file rules.
    func fileRule(for ext: String, source: String?) -> (target: String, scope: String)? {
        guard !ext.isEmpty else { return nil }
        if let rule = rules(for: source)?.fileRules.first(where: { $0.extensions.contains(ext) }) {
            return (rule.target, "app file rule")
        }
        if let rule = sources[Config.anyApp]?.fileRules.first(where: { $0.extensions.contains(ext) }) {
            return (rule.target, "any-app file rule")
        }
        return nil
    }
}

/// Loads/saves ~/Library/Application Support/BrowserPicker/rules.json.
final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()

    let fileURL: URL
    @Published var config: Config {
        didSet { save() }
    }

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BrowserPicker", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("rules.json")

        if let data = try? Data(contentsOf: fileURL),
           let loaded = try? JSONDecoder().decode(Config.self, from: data) {
            config = loaded
        } else {
            config = .seed
        }
        save()
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: Editing helpers

    func update(_ source: String, _ change: (inout AppRules) -> Void) {
        var rules = config.sources[source] ?? AppRules()
        change(&rules)
        config.sources[source] = rules.isEmpty ? nil : rules
    }

    func addFileRule(_ source: String) {
        update(source) { rules in
            rules.fileRules.append(FileRule(extensions: [], target: "com.apple.Preview"))
        }
    }

    func updateFileRule(_ source: String, _ id: UUID, _ change: (inout FileRule) -> Void) {
        update(source) { rules in
            if let i = rules.fileRules.firstIndex(where: { $0.id == id }) {
                change(&rules.fileRules[i])
            }
        }
    }

    func removeFileRule(_ source: String, _ id: UUID) {
        update(source) { rules in
            rules.fileRules.removeAll { $0.id == id }
        }
    }

    func removeAll(_ source: String) {
        config.sources[source] = nil
    }
}
