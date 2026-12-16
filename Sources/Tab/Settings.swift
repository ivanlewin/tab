import AppKit
import Carbon.HIToolbox
import Combine

/// A keyboard shortcut that opens the switcher, with filters for which windows it shows.
struct Shortcut: Codable, Identifiable, Equatable {
    enum Modifier: String, Codable, CaseIterable {
        case command, option, control
        var flag: CGEventFlags {
            switch self {
            case .command: .maskCommand
            case .option: .maskAlternate
            case .control: .maskControl
            }
        }
        /// Modifier bits as used by system symbolic hotkeys.
        var systemMask: UInt32 {
            switch self {
            case .command: 0x100000
            case .option: 0x80000
            case .control: 0x40000
            }
        }
        var symbol: String {
            switch self {
            case .command: "⌘"
            case .option: "⌥"
            case .control: "⌃"
            }
        }
    }

    enum Key: String, Codable, CaseIterable {
        case tab, grave, space
        var keyCode: Int {
            switch self {
            case .tab: kVK_Tab
            case .grave: kVK_ANSI_Grave
            case .space: kVK_Space
            }
        }
        var symbol: String {
            switch self {
            case .tab: "Tab"
            case .grave: "`"
            case .space: "Space"
            }
        }
    }

    enum AppFilter: String, Codable, CaseIterable { case all, activeApp }
    enum SpaceFilter: String, Codable, CaseIterable { case all, current }
    enum ScreenFilter: String, Codable, CaseIterable { case all, current }

    var id = UUID()
    var isEnabled = true
    var modifier: Modifier = .command
    var key: Key = .tab
    var apps: AppFilter = .all
    var spaces: SpaceFilter = .all
    var screens: ScreenFilter = .all

    var label: String { "\(modifier.symbol)\(key.symbol)" }

    static let defaults: [Shortcut] = [
        Shortcut(modifier: .command, key: .tab),
        Shortcut(isEnabled: false, modifier: .command, key: .grave, apps: .activeApp),
    ]
}

enum Style: String, Codable, CaseIterable {
    case thumbnails, icons, titles
    var label: String {
        switch self {
        case .thumbnails: "Previews"
        case .icons: "App icons"
        case .titles: "Title list"
        }
    }
}

/// All user settings. Saved in UserDefaults; every change is saved at once.
final class Settings: ObservableObject {
    static let shared = Settings()
    static let maxShortcuts = 9

    private let defaults = UserDefaults.standard

    // Shortcuts
    @Published var shortcuts: [Shortcut] { didSet { save(shortcuts, "shortcuts") } }

    // Appearance
    @Published var style: Style { didSet { save(style, "style") } }
    @Published var tileScale: Double { didSet { defaults.set(tileScale, forKey: "tileScale") } }
    @Published var spaceBadges: Bool { didSet { defaults.set(spaceBadges, forKey: "spaceBadges") } }
    @Published var appBadges: Bool { didSet { defaults.set(appBadges, forKey: "appBadges") } }
    @Published var hoverButtons: Bool { didSet { defaults.set(hoverButtons, forKey: "hoverButtons") } }
    @Published var fullPreview: Bool { didSet { defaults.set(fullPreview, forKey: "fullPreview") } }

    // Behaviour
    @Published var search: Bool { didSet { defaults.set(search, forKey: "search") } }
    @Published var keepOpen: Bool { didSet { defaults.set(keepOpen, forKey: "keepOpen") } }
    @Published var showDelay: Double { didSet { defaults.set(showDelay, forKey: "showDelay") } }

    // Windows
    @Published var showMinimized: Bool { didSet { defaults.set(showMinimized, forKey: "showMinimized") } }
    @Published var showHidden: Bool { didSet { defaults.set(showHidden, forKey: "showHidden") } }
    @Published var handoff: Bool { didSet { defaults.set(handoff, forKey: "handoff") } }
    @Published var excludedApps: [String] { didSet { defaults.set(excludedApps, forKey: "excludedApps") } }

    // Extras
    @Published var trackpadSwipe: Bool { didSet { defaults.set(trackpadSwipe, forKey: "trackpadSwipe") } }
    @Published var trackpadFingers: Int { didSet { defaults.set(trackpadFingers, forKey: "trackpadFingers") } }
    @Published var commandLine: Bool { didSet { defaults.set(commandLine, forKey: "commandLine") } }

    private init() {
        defaults.register(defaults: [
            "tileScale": 1.0,
            "spaceBadges": true,
            "appBadges": true,
            "hoverButtons": true,
            "fullPreview": false,
            "search": true,
            "keepOpen": false,
            "showDelay": 0.1,
            "showMinimized": true,
            "showHidden": true,
            "excludedApps": [String](),
            "handoff": true,
            "trackpadSwipe": false,
            "trackpadFingers": 3,
            "commandLine": true,
        ])
        shortcuts = Self.load("shortcuts", from: defaults) ?? Shortcut.defaults
        style = Self.load("style", from: defaults) ?? .thumbnails
        tileScale = defaults.double(forKey: "tileScale")
        spaceBadges = defaults.bool(forKey: "spaceBadges")
        appBadges = defaults.bool(forKey: "appBadges")
        hoverButtons = defaults.bool(forKey: "hoverButtons")
        fullPreview = defaults.bool(forKey: "fullPreview")
        search = defaults.bool(forKey: "search")
        keepOpen = defaults.bool(forKey: "keepOpen")
        showDelay = defaults.double(forKey: "showDelay")
        showMinimized = defaults.bool(forKey: "showMinimized")
        showHidden = defaults.bool(forKey: "showHidden")
        excludedApps = defaults.stringArray(forKey: "excludedApps") ?? []
        handoff = defaults.bool(forKey: "handoff")
        trackpadSwipe = defaults.bool(forKey: "trackpadSwipe")
        trackpadFingers = defaults.integer(forKey: "trackpadFingers")
        commandLine = defaults.bool(forKey: "commandLine")
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ key: String, from defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    var enabledShortcuts: [Shortcut] { shortcuts.filter(\.isEnabled) }
}
