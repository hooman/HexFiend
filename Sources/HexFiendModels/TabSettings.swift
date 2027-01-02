public import Observation

/// The settings that the tabs of a window share.
///
/// The model knows no single setting. `Values` is a structure with all of them, and a key path says which one is meant.
@Observable
public final class WindowSettings<Values> {
    /// What each tab shows that has nothing of its own.
    public fileprivate(set) var values: Values
    /// The tab that was changed first. It goes on changing the whole window.
    @ObservationIgnored fileprivate weak var leader: TabSettings<Values>?

    /// Creates the settings of a window that nobody has changed yet.
    public init(_ values: Values) { self.values = values }
}

/// The settings of one tab: those of its window, except for what somebody has changed in this tab alone.
///
/// Who changes a setting means what is on screen. The other tabs are behind it and have to follow, or else they would look different
/// for no reason that anybody remembers. But a second tab that somebody changes as well is meant to be different. So:
///
/// 1. The tab that is changed first leads. What is changed there counts for the window.
/// 2. What is changed in another tab sticks to that tab, and only that one setting. In everything else it goes on following.
/// 3. Going back to what the window has ends that. Otherwise nobody could take a change back completely.
@Observable
public final class TabSettings<Values> {
    /// The settings that this tab shares with the others.
    public private(set) var window: WindowSettings<Values>
    /// What differs from the window, as the change that leads there.
    private var own: [PartialKeyPath<Values>: (inout Values) -> Void] = [:]

    /// Creates the settings of a tab that follows a window.
    public init(following window: WindowSettings<Values>) { self.window = window }

    /// What this tab shows.
    public var values: Values { own.values.reduce(into: window.values) { values, change in change(&values) } }

    /// Whether this tab differs from its window by choice.
    public var hasOwn: Bool { !own.isEmpty }

    /// Changes a setting, for the window or only for this tab.
    ///
    /// - Parameter setting: Always the same key path for the same setting, and never one for a part of another.
    public func set<Value: Equatable>(_ setting: WritableKeyPath<Values, Value>, to value: Value) {
        guard values[keyPath: setting] != value else { return }
        if window.leader == nil { window.leader = self }
        if window.leader === self {
            own[setting] = nil
            window.values[keyPath: setting] = value
        } else if window.values[keyPath: setting] == value {
            own[setting] = nil
        } else {
            own[setting] = { $0[keyPath: setting] = value }
        }
    }

    /// Changes a setting for the window, whoever leads, and for this tab as well. For what people set for the whole app.
    ///
    /// Here the key path may also lead to several settings at once.
    public func setForWindow<Value: Equatable>(_ setting: WritableKeyPath<Values, Value>, to value: Value) {
        window.values[keyPath: setting] = value
        for (key, change) in own {
            var values = window.values
            change(&values)
            if values[keyPath: setting] != value { own[key] = nil }
        }
    }

    /// Follows another window from now on, in everything.
    public func join(_ other: WindowSettings<Values>) {
        guard other !== window else { return }
        if window.leader === self { window.leader = nil }
        window = other
        own = [:]
    }

    /// Goes into a window of its own and looks the same there.
    public func leave() {
        let alone = WindowSettings(values)
        // Somebody has made it look like this, and other tabs that join later are changed second.
        if hasOwn || window.leader === self { alone.leader = self }
        join(alone)
    }
}
