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

    public static func scan(roots: [String] = defaultRoots, includeExtras: Bool = true) -> [AppEntry] {
        var found: [String] = []
        for root in roots { collect(root, depth: 0, into: &found) }
        if includeExtras { found += extras.filter { FileManager.default.fileExists(atPath: $0) } }

        var seen: Set<String> = []
        return found
            .filter { seen.insert(URL(fileURLWithPath: $0).resolvingSymlinksInPath().path).inserted }
            .compactMap { path in autoreleasepool { entry(path) } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func collect(_ folder: String, depth: Int, into found: inout [String]) {
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return }
        for item in items where !item.hasPrefix(".") {
            let path = folder + "/" + item
            // fileExists follows symlinks: /Applications/Safari.app is one.
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue
            else { continue }
            if item.hasSuffix(".app") {
                found.append(path)
            } else if depth < 2 {
                collect(path, depth: depth + 1, into: &found)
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
