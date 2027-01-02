import AppKit
import HexFiend
import HexFiendModels

/// What people have set, kept from one start to the next.
///
/// The keys and the raw values of the enumerations are in people's preferences files. They do not change; a value that
/// cannot be read any more becomes the default.
@Observable
final class Settings {
    static let shared = Settings()

    /// How the next window shows its bytes.
    private var style: HexStyle { didSet { save(style, "style") } }
    /// What typing does in a file that was just opened.
    var openingMode: HexEditor.Mode { didSet { defaults.set(openingMode.rawValue, forKey: "openingMode") } }
    /// Whether to look for a template that suits a file when the template panel is open.
    var choosesTemplates: Bool { didSet { defaults.set(choosesTemplates, forKey: "choosesTemplates") } }
    /// Whether to guess the encoding of text files.
    var guessesEncoding: Bool { didSet { defaults.set(guessesEncoding, forKey: "guessesEncoding") } }
    /// Whether to keep bookmarks when a file is closed.
    var keepsBookmarks: Bool { didSet { defaults.set(keepsBookmarks, forKey: "keepsBookmarks") } }
    private var showsMap: Bool { didSet { defaults.set(showsMap, forKey: "showsMap") } }
    private var showsStatus: Bool { didSet { defaults.set(showsStatus, forKey: "showsStatus") } }
    /// Whether the inspector reads numbers with the most significant byte first.
    var isBigEndian: Bool { didSet { defaults.set(isBigEndian, forKey: "isBigEndian") } }
    /// The rows of the data inspector.
    var inspections: [Inspection] { didSet { save(inspections, "inspections") } }
    /// What the list of bookmarks is sorted by.
    var bookmarkOrder: BookmarkOrder { didSet { defaults.set(bookmarkOrder.rawValue, forKey: "bookmarkOrder") } }

    /// What the next window begins with: for each setting, what somebody chose last, in whichever window.
    var latest: ViewSettings {
        get { ViewSettings(style: style, showsMap: showsMap, showsStatus: showsStatus) }
        set {
            if newValue.style != style { style = newValue.style }
            if newValue.showsMap != showsMap { showsMap = newValue.showsMap }
            if newValue.showsStatus != showsStatus { showsStatus = newValue.showsStatus }
        }
    }

    /// Changes how all windows look, and those to come. For the settings window; the View menu is about the tab in front.
    func setEverywhere<Value: Equatable>(_ setting: WritableKeyPath<ViewSettings, Value>, to value: Value) {
        latest[keyPath: setting] = value
        DocumentWindowController.setEverywhere(setting, to: value)
        ComparisonWindow.setEverywhere(setting, to: value)
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            "choosesTemplates": true, "guessesEncoding": true, "keepsBookmarks": true, "showsMap": true,
            "showsStatus": true,
        ])
        style = Self.load("style", from: defaults) ?? HexStyle()
        openingMode = defaults.string(forKey: "openingMode").flatMap(HexEditor.Mode.init) ?? .insert
        choosesTemplates = defaults.bool(forKey: "choosesTemplates")
        guessesEncoding = defaults.bool(forKey: "guessesEncoding")
        keepsBookmarks = defaults.bool(forKey: "keepsBookmarks")
        showsMap = defaults.bool(forKey: "showsMap")
        showsStatus = defaults.bool(forKey: "showsStatus")
        isBigEndian = defaults.bool(forKey: "isBigEndian")
        inspections = Self.load("inspections", from: defaults) ?? Self.usualInspections
        bookmarkOrder = defaults.string(forKey: "bookmarkOrder").flatMap(BookmarkOrder.init) ?? .offset
    }

    static let usualInspections: [Inspection] = [
        .int8, .uint8, .int16, .uint16, .int32, .uint32, .int64, .uint64, .float32, .float64, .binary, .unixTime32,
    ]

    private func save(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<Value: Decodable>(_ key: String, from defaults: UserDefaults) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }
}
