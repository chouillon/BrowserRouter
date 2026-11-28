import AppKit
import SwiftUI

// MARK: - Root

struct ConsoleView: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var catalog: AppCatalog

    @State private var selection: String? = Config.anyApp
    @State private var search = ""
    @State private var configuredOnly = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 290)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 940, minHeight: 600)
    }

    private var filteredApps: [AppInfo] {
        catalog.apps.filter { app in
            (!configuredOnly || store.config.rules(for: app.bundleID) != nil)
                && (search.isEmpty
                    || app.name.localizedCaseInsensitiveContains(search)
                    || app.bundleID.localizedCaseInsensitiveContains(search))
        }
    }

    private var sidebar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search apps", text: $search)
                    .textFieldStyle(.plain)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
            .padding([.horizontal, .top], 10)

            Picker("Show", selection: $configuredOnly) {
                Text("All Apps").tag(false)
                Text("With Rules").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)

            List(selection: $selection) {
                Section("Defaults") {
                    Label("All Apps (defaults)", systemImage: "globe")
                        .tag(Config.anyApp)
                }
                Section("Apps (\(filteredApps.count))") {
                    ForEach(filteredApps) { app in
                        SourceRow(app: app)
                            .tag(app.bundleID)
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let selected = selection {
            if selected == Config.anyApp {
                DefaultsDetail()
            } else {
                SourceDetail(bundleID: selected)
                    .id(selected)
            }
        } else {
            Text("Select an app").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Sidebar row

struct SourceRow: View {
    let app: AppInfo
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var catalog: AppCatalog

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: catalog.icon(for: app.bundleID, size: 20))
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).lineLimit(1)
                if let summary {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private var summary: String? {
        guard let rules = store.config.rules(for: app.bundleID) else { return nil }
        var parts: [String] = []
        if let target = rules.linkTarget { parts.append("Links → \(catalog.name(for: target))") }
        let count = rules.fileRules.count
        if count > 0 { parts.append("\(count) file rule\(count == 1 ? "" : "s")") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Shared pieces

struct AppHeader: View {
    let name: String
    let subtitle: String
    let icon: Image

    var body: some View {
        HStack(spacing: 12) {
            icon
                .resizable()
                .scaledToFit()
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.title2.bold())
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Menu of apps: preferred apps first (browsers, or apps that open a file type), then everything else.
struct AppPicker: View {
    let title: String
    @Binding var selection: String?
    var noneLabel: String? = nil
    let preferred: [AppInfo]
    let preferredTitle: String

    @EnvironmentObject var catalog: AppCatalog

    var body: some View {
        Picker(title, selection: $selection) {
            if let noneLabel {
                Text(noneLabel).tag(String?.none)
            }
            if let selected = selection, !isListed(selected) {
                Text("Missing app (\(selected))").tag(String?.some(selected))
            }
            Section(preferredTitle) {
                ForEach(preferred) { app in row(app) }
            }
            Section("All apps") {
                ForEach(others) { app in row(app) }
            }
        }
    }

    private var others: [AppInfo] {
        let preferredIDs = Set(preferred.map { $0.bundleID.lowercased() })
        return catalog.apps.filter { !preferredIDs.contains($0.bundleID.lowercased()) }
    }

    private func isListed(_ bundleID: String) -> Bool {
        (preferred + catalog.apps).contains { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    private func row(_ app: AppInfo) -> some View {
        Label {
            Text(app.name)
        } icon: {
            Image(nsImage: catalog.icon(for: app.bundleID, size: 16))
        }
        .tag(String?.some(app.bundleID))
    }
}

// MARK: - Per-app page

struct SourceDetail: View {
    let bundleID: String
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var catalog: AppCatalog

    private var name: String { catalog.name(for: bundleID) }

    private var linkTarget: Binding<String?> {
        Binding(
            get: { store.config.rules(for: bundleID)?.linkTarget },
            set: { value in store.update(bundleID) { $0.linkTarget = value } }
        )
    }

    var body: some View {
        Form {
            Section {
                AppHeader(name: name, subtitle: bundleID,
                          icon: Image(nsImage: catalog.icon(for: bundleID, size: 64)))
            }

            Section {
                AppPicker(title: "Open links in",
                          selection: linkTarget,
                          noneLabel: "Default browser (\(catalog.name(for: store.config.defaultBrowser)))",
                          preferred: catalog.browserList,
                          preferredTitle: "Browsers")
            } header: {
                Text("Links clicked in \(name)")
            }

            Section {
                FileRulesEditor(source: bundleID)
            } header: {
                Text("File types from \(name)")
            } footer: {
                Text("Applies to links to these file types and to files \(name) opens. File rules win over the link rule. For local files, Browser Picker must handle the type — see All Apps (defaults) → Local files.")
                    .foregroundStyle(.secondary)
            }

            if store.config.rules(for: bundleID) != nil {
                Section {
                    Button("Remove All Rules for \(name)", role: .destructive) {
                        store.removeAll(bundleID)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Defaults page

struct DefaultsDetail: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var catalog: AppCatalog
    @State private var isDefaultBrowser = false
    @State private var hasAccessibility = false

    private var defaultBrowser: Binding<String?> {
        Binding(
            get: { store.config.defaultBrowser },
            set: { value in if let value { store.config.defaultBrowser = value } }
        )
    }

    var body: some View {
        Form {
            Section {
                AppHeader(name: "All Apps",
                          subtitle: "Defaults for links and files that no app rule covers",
                          icon: Image(systemName: "globe"))
            }

            Section("Status") {
                HStack {
                    if isDefaultBrowser {
                        Label("Browser Picker is your default browser", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("Browser Picker is not your default browser", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Set as Default…") {
                            makeDefaultBrowser()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { refreshStatus() }
                        }
                    }
                }
                HStack {
                    if hasAccessibility {
                        Label("Accessibility access granted — window titles are logged", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("No Accessibility access — can't read which window a link came from", systemImage: "eye.slash")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Grant Access…") {
                            requestAccessibilityAccess()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { refreshStatus() }
                        }
                    }
                }
            }

            Section("Links") {
                AppPicker(title: "Default browser",
                          selection: defaultBrowser,
                          preferred: catalog.browserList,
                          preferredTitle: "Browsers")
            }

            Section {
                FileRulesEditor(source: Config.anyApp)
            } header: {
                Text("File types from any app")
            } footer: {
                Text("Used when the source app has no rule for that file type.")
                    .foregroundStyle(.secondary)
            }

            FileHandlingSection()

            Section("Recent activity") {
                ActivityView()
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refreshStatus)
    }

    private func refreshStatus() {
        isDefaultBrowser = isSelf(currentWebHandler())
        hasAccessibility = hasAccessibilityAccess()
    }
}

// MARK: - File rules

struct FileRulesEditor: View {
    let source: String
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        ForEach(store.config.sources[source]?.fileRules ?? []) { rule in
            FileRuleRow(source: source, rule: rule)
        }
        Button {
            store.addFileRule(source)
        } label: {
            Label("Add File Type", systemImage: "plus")
        }
    }
}

struct FileRuleRow: View {
    let source: String
    let rule: FileRule
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var catalog: AppCatalog
    @State private var text: String

    init(source: String, rule: FileRule) {
        self.source = source
        self.rule = rule
        _text = State(initialValue: rule.extensions.joined(separator: ", "))
    }

    private var target: Binding<String?> {
        Binding(
            get: { rule.target },
            set: { value in
                guard let value else { return }
                store.updateFileRule(source, rule.id) { $0.target = value }
            }
        )
    }

    private var preferred: [AppInfo] {
        let typed = catalog.apps(forExtension: rule.extensions.first ?? "")
        let ids = Set(typed.map { $0.bundleID.lowercased() })
        return typed + catalog.browserList.filter { !ids.contains($0.bundleID.lowercased()) }
    }

    var body: some View {
        HStack(spacing: 10) {
            TextField("Extensions", text: $text, prompt: Text("pdf, docx"))
                .frame(width: 150)
                .onChange(of: text) { newValue in
                    store.updateFileRule(source, rule.id) { $0.extensions = FileRule.parse(newValue) }
                }
            Image(systemName: "arrow.right").foregroundStyle(.secondary)
            AppPicker(title: "Open in", selection: target,
                      preferred: preferred, preferredTitle: "Can open this type")
                .labelsHidden()
            Button(role: .destructive) {
                store.removeFileRule(source, rule.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Remove this rule")
        }
    }
}

// MARK: - Local file handling

struct FileHandlingSection: View {
    @EnvironmentObject var store: ConfigStore

    private var extensions: [String] {
        Array(Set(store.config.sources.values.flatMap { $0.fileRules.flatMap { $0.extensions } })).sorted()
    }

    var body: some View {
        Section {
            if extensions.isEmpty {
                Text("Add a file type rule to choose which local files Browser Picker receives.")
                    .foregroundStyle(.secondary)
            }
            ForEach(extensions, id: \.self) { ext in
                FileHandlingRow(ext: ext)
            }
        } header: {
            Text("Local files")
        } footer: {
            Text("Browser Picker only sees a local file type when it is that type's default app. Files with no matching rule go back to the original app. Links to files work without this.")
                .foregroundStyle(.secondary)
        }
    }
}

struct FileHandlingRow: View {
    let ext: String
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var catalog: AppCatalog
    @State private var handler: String?

    var body: some View {
        HStack {
            Text(".\(ext)").font(.body.monospaced())
            Spacer()
            if isSelf(handler) {
                Label("Handled by Browser Picker", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button("Restore") {
                    FileHandling.restore(ext, store: store) { reload() }
                }
                .disabled(store.config.originalFileHandlers[ext] == nil)
            } else {
                Text(handler.map { "Opens in \(catalog.name(for: $0))" } ?? "No default app")
                    .foregroundStyle(.secondary)
                Button("Take Over") {
                    FileHandling.takeOver(ext, store: store) { reload() }
                }
            }
        }
        .onAppear(perform: reload)
    }

    private func reload() {
        handler = FileHandling.currentHandler(ext)
    }
}

// MARK: - Activity

struct ActivityView: View {
    @State private var lines: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Spacer()
                Button("Refresh", action: load)
                Button("Open Log") { NSWorkspace.shared.open(logURL) }
            }
            if lines.isEmpty {
                Text("Nothing routed yet.").foregroundStyle(.secondary)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(2)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        let text = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
        lines = text.split(separator: "\n").suffix(15).reversed().map(String.init)
    }
}
