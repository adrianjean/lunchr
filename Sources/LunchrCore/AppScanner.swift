import Foundation

public enum AppScanner {
    public static var defaultRoots: [String] {
        [
            "/Applications",
            "/System/Applications",
            "/System/Library/CoreServices/Applications",
            homeApplications,
        ]
    }

    /// ~/Applications in the real home folder. In the sandbox NSHomeDirectory() is the app's
    /// container, and this folder can only be read once the user has chosen it.
    public static var homeApplications: String {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return home + "/Applications"
    }

    /// Apps that live outside the scanned folders.
    private static let extras = ["/System/Library/CoreServices/Finder.app"]

    /// How many levels of subfolders are searched below each root.
    public static let depths = 0...10
    public static let defaultDepth = 4

    public static func scan(
        roots: [String] = defaultRoots, depth: Int = defaultDepth, includeExtras: Bool = true
    ) -> [AppEntry] {
        var found: [String] = []
        var visited: [String: Int] = [:]
        for root in roots { collect(root, levelsLeft: depth, into: &found, visited: &visited) }
        if includeExtras { found += extras.filter { FileManager.default.fileExists(atPath: $0) } }

        var seen: Set<String> = []
        return found
            .filter { seen.insert(URL(fileURLWithPath: $0).resolvingSymlinksInPath().path).inserted }
            .compactMap { path in autoreleasepool { entry(path) } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Packages are never searched: apps inside them are helpers, not something to launch.
    private static let packages: Set<String> = ["app", "bundle", "framework", "plugin", "kext", "appex", "xpc"]

    private static func collect(
        _ folder: String, levelsLeft: Int, into found: inout [String], visited: inout [String: Int]
    ) {
        // Through symlinks, or a root inside another, a folder can be reached twice or contain
        // itself. Search it again only if this time goes deeper.
        let real = URL(fileURLWithPath: folder).resolvingSymlinksInPath().path
        guard levelsLeft > visited[real, default: -1],
              let items = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return }
        visited[real] = levelsLeft
        // Sorted, so the same copy wins every time when two paths lead to one app.
        for item in items.sorted() where !item.hasPrefix(".") {
            let path = folder + "/" + item
            // fileExists follows symlinks: /Applications/Safari.app is one.
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue
            else { continue }
            // A symlink to an app counts even without .app in its name (Adobe's are like that).
            let target = URL(fileURLWithPath: path).resolvingSymlinksInPath().pathExtension
            if item.hasSuffix(".app") || target == "app" {
                found.append(path)
            } else if levelsLeft > 0, !packages.contains(target) {
                collect(path, levelsLeft: levelsLeft - 1, into: &found, visited: &visited)
            }
        }
    }

    static func entry(_ path: String) -> AppEntry? {
        // Read the file directly: Bundle caches Info.plist for the life of the process.
        let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist") as? [String: Any] ?? [:]
        if (info["LSBackgroundOnly"] as? NSNumber)?.boolValue == true { return nil }

        let name = stripSuffix(FileManager.default.displayName(atPath: path))
        guard !name.isEmpty else { return nil }
        return AppEntry(path: path, name: name, alternateNames: [
            stripSuffix((path as NSString).lastPathComponent),
            info["CFBundleDisplayName"] as? String ?? "",
            info["CFBundleName"] as? String ?? "",
        ])
    }

    /// Differs when the app was replaced, updated or given another icon. Built from file identities
    /// and sizes, not timestamps: an update or a new icon writes a new file, and timestamps are an
    /// API Apple wants a declared reason for.
    public static func stamp(_ path: String) -> [Data] {
        let bundle = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let info = NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist"))
        var icon = info?["CFBundleIconFile"] as? String ?? "AppIcon"
        if !icon.hasSuffix(".icns") { icon += ".icns" }
        return ["", "Contents", "Contents/Info.plist", "Contents/Resources/" + icon, "Contents/Resources/Assets.car"]
            .map { part in
                let url = part.isEmpty ? bundle : bundle.appendingPathComponent(part)
                guard let values = try? url.resourceValues(forKeys: [.fileResourceIdentifierKey, .fileSizeKey]),
                      let id = values.fileResourceIdentifier.flatMap({ try? NSKeyedArchiver.archivedData(
                          withRootObject: $0, requiringSecureCoding: true) })
                else { return Data() }
                return id + withUnsafeBytes(of: values.fileSize ?? 0) { Data($0) }
            }
    }

    private static func stripSuffix(_ name: String) -> String {
        name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
