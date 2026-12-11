import AppKit
import Combine
import LunchrCore

/// Settings, memory, themes and the app list. One instance for the whole app.
@MainActor
final class AppState: ObservableObject {
    @Published var config: Config { didSet { if config != oldValue { configChanged(from: oldValue) } } }
    @Published private(set) var memory: LaunchMemory
    @Published private(set) var apps: [AppEntry] = []
    @Published private(set) var themes: [Theme]
    @Published private(set) var themeProblems: [String]
    /// Theme open in the editor; the launcher shows it instead of the chosen one.
    @Published var editingThemeID: String?
    @Published private(set) var hotKeyFailed = false
    @Published private(set) var systemIsDark = AppState.readSystemIsDark()

    let home: URL
    var themesFolder: URL { home.appendingPathComponent("Themes") }
    private var configURL: URL { home.appendingPathComponent("config.json") }
    private var memoryURL: URL { home.appendingPathComponent("memory.json") }

    private var icons: [String: (image: NSImage, stamp: [Data])] = [:]
    private var appWatcher: FolderWatcher?
    private var themeWatcher: FolderWatcher?
    private var pendingScan: DispatchWorkItem?
    private var pendingSave: DispatchWorkItem?
    private var unsavedThemes: [String: Theme] = [:]
    private var appearanceObserver: NSKeyValueObservation?
    private let scanQueue = DispatchQueue(label: "lunchr.scan", qos: .userInitiated)

    init() {
        // LUNCHR_HOME keeps development runs away from the real settings.
        if let custom = ProcessInfo.processInfo.environment["LUNCHR_HOME"] {
            home = URL(fileURLWithPath: custom)
        } else {
            home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Lunchr")
        }
        config = JSONFile.load(Config.self, from: home.appendingPathComponent("config.json")) ?? Config()
        memory = JSONFile.load(LaunchMemory.self, from: home.appendingPathComponent("memory.json")) ?? LaunchMemory()
        let loaded = ThemeLoader.load(folder: home.appendingPathComponent("Themes"))
        themes = loaded.themes
        themeProblems = loaded.problems
    }

    func start() {
        try? FileManager.default.createDirectory(at: themesFolder, withIntermediateDirectories: true)
        registerHotKey()
        openFolderAccess()
        rescan()
        watchApps()
        themeWatcher = FolderWatcher(paths: [themesFolder.path]) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadThemes() }
        }
        appearanceObserver = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.systemIsDark = AppState.readSystemIsDark()
                    self?.redrawIconsIfStyleChanged()
                }
            }
        }
    }

    // MARK: Apps

    private var roots: [String] {
        #if DEBUG
        // LUNCHR_ROOTS=/a:/b: only these folders.
        if let only = ProcessInfo.processInfo.environment["LUNCHR_ROOTS"] {
            return only.split(separator: ":").map(String.init)
        }
        #endif
        // In the sandbox ~/Applications is only scanned while it's allowed: removing it stops the
        // scan straight away, though macOS lets this run keep reading it.
        let skipHome = Self.sandboxed && !homeAppsAllowed
        return AppScanner.defaultRoots.filter { !(skipHome && $0 == AppScanner.homeApplications) }
            + config.extraFolders
    }

    static let sandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    func rescan(redrawIcons: Bool = false) {
        let roots = self.roots, depth = config.scanDepth
        scanQueue.async {
            let apps = AppScanner.scan(roots: roots, depth: depth)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.apps = apps
                    self.loadIcons(apps, all: redrawIcons)
                }
            }
        }
    }

    // MARK: Folders outside the sandbox

    private var openFolders: [URL] = []

    /// Uses the permission saved when the user chose each folder.
    private func openFolderAccess() {
        openFolders.forEach { $0.stopAccessingSecurityScopedResource() }
        openFolders = config.folderAccess.values.compactMap { data in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                                     relativeTo: nil, bookmarkDataIsStale: &stale),
                  url.startAccessingSecurityScopedResource() else { return nil }
            return url
        }
    }

    /// Asks the user to choose a folder and keeps permission to read it. Nil if they cancel.
    func chooseFolder(startingAt start: String? = nil, message: String) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = message
        panel.prompt = "Allow"
        if let start { panel.directoryURL = URL(fileURLWithPath: start) }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        if let data = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                            includingResourceValuesForKeys: nil, relativeTo: nil) {
            config.folderAccess[url.path] = data
        }
        return url.path
    }

    /// The user chose ~/Applications, so Lunchr keeps permission to read it.
    var homeAppsAllowed: Bool { config.folderAccess[AppScanner.homeApplications] != nil }

    /// ~/Applications exists but Lunchr may not read it yet.
    var homeAppsBlocked: Bool {
        let path = AppScanner.homeApplications
        guard FileManager.default.fileExists(atPath: path) else { return false }
        if Self.sandboxed, !homeAppsAllowed { return true }
        return (try? FileManager.default.contentsOfDirectory(atPath: path)) == nil
    }

    func allowHomeApps() {
        guard let path = chooseFolder(
            startingAt: AppScanner.homeApplications,
            message: "Choose your Applications folder so Lunchr can include the apps in it.")
        else { return }
        if path != AppScanner.homeApplications, !config.extraFolders.contains(path) {
            config.extraFolders.append(path)
        }
    }

    func removeFolder(_ path: String) {
        config.extraFolders.removeAll { $0 == path }
        config.folderAccess[path] = nil
    }

    private func watchApps() {
        appWatcher = FolderWatcher(paths: roots) { [weak self] paths in
            // Ignore apps writing inside their own bundle.
            let relevant = paths.contains { path in
                guard let r = path.range(of: ".app/") else { return true }
                let inside = path[r.upperBound...]
                return inside.isEmpty || inside == "Contents" || inside == "Contents/"
            }
            if relevant { MainActor.assumeIsolated { self?.scheduleScan() } }
        }
    }

    private func scheduleScan() {
        pendingScan?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.rescan() } }
        pendingScan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func icon(_ path: String) -> NSImage {
        if let cached = icons[path] { return cached.image }
        let stamp = AppScanner.stamp(path)
        let icon = Self.fileIcon(path)
        icons[path] = (icon, stamp)
        return icon
    }

    /// The real file's icon: a symlink's (Safari) has an alias arrow on it.
    nonisolated private static func fileIcon(_ path: String) -> NSImage {
        NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: path).resolvingSymlinksInPath().path)
    }

    /// Draws new and changed icons in the background so the first search doesn't wait for them.
    /// `all` redraws every icon, for a new icon style.
    private func loadIcons(_ apps: [AppEntry], all: Bool = false) {
        let paths = apps.map(\.path)
        let current = Set(paths)
        icons = icons.filter { current.contains($0.key) }
        let known = all ? [:] : icons.mapValues(\.stamp)
        // Dark and tinted icons follow the appearance they're drawn in.
        nonisolated(unsafe) let appearance = NSApp.effectiveAppearance
        scanQueue.async {
            for path in paths {
                autoreleasepool {
                    let stamp = AppScanner.stamp(path)
                    guard known[path] != stamp else { return }
                    var flat: NSImage?
                    appearance.performAsCurrentDrawingAppearance {
                        var rect = NSRect(x: 0, y: 0, width: 64, height: 64)
                        if let image = Self.fileIcon(path).cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                            flat = NSImage(cgImage: image, size: NSSize(width: 64, height: 64))
                        }
                    }
                    guard let flat else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.icons[path] = (flat, stamp) } }
                }
            }
        }
    }

    private var iconStyle = AppState.drawProbeIcon()

    /// Light, dark, tinted or clear icons. Checked when the appearance changes and each time the
    /// launcher opens, since changing only the icon style doesn't change the appearance.
    func redrawIconsIfStyleChanged() {
        let style = Self.drawProbeIcon()
        guard style != iconStyle else { return }
        iconStyle = style
        loadIcons(apps, all: true)
    }

    /// Finder's icon, small, as the system draws it right now. It changes with the icon style,
    /// which is read this way because the setting itself belongs to the system.
    private static func drawProbeIcon() -> Data {
        var data = Data()
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            let icon = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")
            var rect = NSRect(x: 0, y: 0, width: 16, height: 16)
            if let image = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil),
               let pixels = image.dataProvider?.data {
                data = pixels as Data
            }
        }
        return data
    }

    func name(_ path: String) -> String {
        apps.first { $0.path == path }?.name
            ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    // MARK: Search and memory

    func search(_ text: String) -> [RankedApp] {
        let query = Query(text)
        let hidden = Set(config.hidden)
        if query.isEmpty {
            guard config.showRecents, text.allSatisfy(\.isWhitespace) else { return [] }
            return Ranker.recents(apps: apps, memory: memory, hidden: hidden, limit: config.maxResults)
        }
        return Ranker.rank(query, apps: apps, memory: memory, hidden: hidden, limit: config.maxResults)
    }

    func updateMemory(_ change: (inout LaunchMemory) -> Void) {
        change(&memory)
        save(memory, to: memoryURL)
    }

    func setHidden(_ path: String, _ hide: Bool) {
        config.hidden.removeAll { $0 == path }
        if hide { config.hidden.append(path) }
    }

    // MARK: Themes

    var activeThemeID: String { systemIsDark ? config.darkTheme : config.lightTheme }

    var theme: Theme {
        // While a theme is being edited, show exactly that theme.
        if let id = editingThemeID, let theme = themes.first(where: { $0.id == id }) { return theme }
        return themes.first { $0.id == activeThemeID } ?? themes[0]
    }

    /// How much to darken the screen, 0...1, and with what.
    var dim: (amount: Double, color: RGBA) { (theme.dim, theme.dimColor) }

    private func reloadThemes() {
        // Unsaved edits are newer than the files; saving them brings us back here.
        guard unsavedThemes.isEmpty else { return }
        let loaded = ThemeLoader.load(folder: themesFolder)
        if themes != loaded.themes { themes = loaded.themes }
        if themeProblems != loaded.problems { themeProblems = loaded.problems }
    }

    func useTheme(_ id: String, dark: Bool) {
        if dark { config.darkTheme = id } else { config.lightTheme = id }
    }

    /// True when the theme has a file: the user's own, or an edited built-in.
    func hasFile(_ id: String) -> Bool {
        unsavedThemes[id] != nil
            || FileManager.default.fileExists(atPath: ThemeLoader.file(id, in: themesFolder).path)
    }

    /// Shows the edit at once and saves shortly after the last one.
    func updateTheme(_ theme: Theme) {
        guard let i = themes.firstIndex(where: { $0.id == theme.id }), themes[i] != theme else { return }
        unsavedThemes[theme.id] = theme
        themes[i] = theme
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.saveThemes() } }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func saveThemes() {
        pendingSave?.cancel()
        pendingSave = nil
        let edited = unsavedThemes.values
        unsavedThemes = [:]
        var failures: [String] = []
        for theme in edited {
            do {
                try ThemeLoader.save(theme, in: themesFolder)
            } catch {
                failures.append("\(theme.name) wasn't saved: \(error.localizedDescription)")
            }
        }
        if !failures.isEmpty { themeProblems = failures }
    }

    /// Returns the id of the copy.
    func duplicateTheme(_ id: String) -> String? {
        guard let source = themes.first(where: { $0.id == id }) else { return nil }
        saveThemes()
        let copy = ThemeLoader.duplicate(source, among: themes, in: themesFolder)
        guard save(copy, to: ThemeLoader.file(copy.id, in: themesFolder)) else { return nil }
        reloadThemes()
        return copy.id
    }

    /// Moves the theme's file to the Trash: deletes the user's own, restores a built-in.
    func removeThemeFile(_ id: String) {
        saveThemes()
        do {
            try FileManager.default.trashItem(
                at: ThemeLoader.file(id, in: themesFolder), resultingItemURL: nil)
        } catch {
            themeProblems = ["Couldn't move the theme to the Trash: \(error.localizedDescription)"]
            return
        }
        if !ThemeLoader.isBuiltIn(id) {
            if config.lightTheme == id { config.lightTheme = Config().lightTheme }
            if config.darkTheme == id { config.darkTheme = Config().darkTheme }
        }
        reloadThemes()
    }

    private static func readSystemIsDark() -> Bool {
        NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    // MARK: Settings

    private func configChanged(from old: Config) {
        save(config, to: configURL)
        if config.hotKey != old.hotKey { registerHotKey() }
        if config.folderAccess != old.folderAccess { openFolderAccess() }
        if config.extraFolders != old.extraFolders || config.folderAccess != old.folderAccess
            || config.scanDepth != old.scanDepth {
            watchApps()
            rescan()
        }
    }

    func registerHotKey() {
        hotKeyFailed = !HotKeyCenter.shared.register(config.hotKey)
    }

    @discardableResult
    private func save<T: Encodable>(_ value: T, to url: URL) -> Bool {
        do {
            try JSONFile.save(value, to: url)
            return true
        } catch {
            NSLog("Lunchr: couldn't save %@: %@", url.path, error.localizedDescription)
            return false
        }
    }
}
