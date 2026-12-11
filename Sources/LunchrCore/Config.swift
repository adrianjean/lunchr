import Foundation

/// Key code and Carbon modifier flags, as RegisterEventHotKey wants them.
public struct HotKey: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public static let command: UInt32 = 0x100
    public static let shift: UInt32 = 0x200
    public static let option: UInt32 = 0x800
    public static let control: UInt32 = 0x1000

    public static let optionSpace = HotKey(keyCode: 49, modifiers: option)
    public static let commandSpace = HotKey(keyCode: 49, modifiers: command)
}

/// How the launcher appears. It takes keys from the first frame in all of them.
/// Whether it also glows is up to the theme.
public enum RevealStyle: String, Codable, CaseIterable, Sendable {
    case off, pop

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        // "glow" was a reveal style before the theme took it over.
        self = text == "off" ? .off : .pop
    }
}

/// The file formats Lunchr writes. When one changes, bump it and upgrade older files in that
/// type's `init(from:)`. Files without a version are version 1.
public enum FormatVersion {
    public static let config = 1
    public static let memory = 1
    public static let theme = 1
}

public struct Config: Codable, Equatable, Sendable {
    public private(set) var version = FormatVersion.config
    /// The welcome window has been shown.
    public var welcomed = false
    public var hotKey = HotKey.optionSpace
    public var lightTheme = "paper"
    public var darkTheme = "graphite"
    public var reveal = RevealStyle.pop
    public var maxResults = 7
    /// Levels of subfolders searched for apps below each folder.
    public var scanDepth = AppScanner.defaultDepth
    public var showRecents = true
    public var hidden: [String] = []
    public var extraFolders: [String] = []
    /// Folder path → permission to read it, from when the user chose it (the sandbox needs this).
    public var folderAccess: [String: Data] = [:]

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        // A settings file from before the welcome window: that user already knows Lunchr.
        welcomed = try c.decodeIfPresent(Bool.self, forKey: .welcomed) ?? true
        hotKey = try c.decodeIfPresent(HotKey.self, forKey: .hotKey) ?? d.hotKey
        lightTheme = try c.decodeIfPresent(String.self, forKey: .lightTheme) ?? d.lightTheme
        darkTheme = try c.decodeIfPresent(String.self, forKey: .darkTheme) ?? d.darkTheme
        reveal = try c.decodeIfPresent(RevealStyle.self, forKey: .reveal) ?? d.reveal
        maxResults = min(max(try c.decodeIfPresent(Int.self, forKey: .maxResults) ?? d.maxResults, 0), 10)
        showRecents = try c.decodeIfPresent(Bool.self, forKey: .showRecents) ?? d.showRecents
        scanDepth = min(max(try c.decodeIfPresent(Int.self, forKey: .scanDepth) ?? d.scanDepth,
                            AppScanner.depths.lowerBound), AppScanner.depths.upperBound)
        hidden = try c.decodeIfPresent([String].self, forKey: .hidden) ?? d.hidden
        extraFolders = try c.decodeIfPresent([String].self, forKey: .extraFolders) ?? d.extraFolders
        folderAccess = try c.decodeIfPresent([String: Data].self, forKey: .folderAccess) ?? d.folderAccess
    }
}

public enum JSONFile {
    /// A file that can't be read is moved aside as *.bad.json rather than overwritten.
    public static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        let aside = url.deletingPathExtension().appendingPathExtension("bad.json")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: url, to: aside)
        return nil
    }

    public static func save<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
