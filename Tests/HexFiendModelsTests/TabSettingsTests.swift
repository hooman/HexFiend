import HexFiendModels
import TestSupport
import Testing

@Suite struct TabSettingsTests {
    private struct Look: Equatable {
        struct Style: Equatable {
            var bits = false
            var size = 12
        }
        var style = Style()
        var map = true
        var panel = false
    }

    private func tabs(_ count: Int) -> [TabSettings<Look>] {
        let window = WindowSettings(Look())
        return (0..<count).map { _ in TabSettings(following: window) }
    }

    @Test func `follows the tab that is changed first`() {
        let tabs = tabs(3)
        tabs[0].set(\.style.bits, to: true)
        tabs[0].set(\.map, to: false)
        #expect(tabs.map(\.values) == Array(repeating: Look(style: .init(bits: true), map: false), count: 3))
        #expect(tabs.map(\.hasOwn) == [false, false, false])
    }

    @Test func `keeps what is changed in a second tab`() {
        let tabs = tabs(3)
        tabs[0].set(\.style.bits, to: true)
        tabs[1].set(\.style.bits, to: false)
        #expect(tabs.map(\.values.style.bits) == [true, false, true])
        // Only that setting sticks, and the first tab still leads.
        tabs[0].set(\.style.size, to: 15)
        #expect(tabs.map(\.values.style.size) == [15, 15, 15])
        tabs[0].set(\.style.bits, to: false)
        tabs[0].set(\.style.bits, to: true)
        #expect(tabs.map(\.values.style.bits) == [true, false, true])
        // It need not be the same setting that was changed first.
        tabs[2].set(\.map, to: false)
        #expect(tabs.map(\.values.map) == [true, true, false])
    }

    @Test func `follows again when a change is taken back`() {
        let tabs = tabs(2)
        tabs[0].set(\.map, to: false)
        tabs[1].set(\.panel, to: true)
        tabs[1].set(\.panel, to: false)
        #expect(!tabs[1].hasOwn)
        tabs[0].set(\.panel, to: true)
        #expect(tabs.map(\.values.panel) == [true, true])
    }

    @Test func `counts only real changes`() {
        let tabs = tabs(2)
        tabs[0].set(\.map, to: true)
        tabs[1].set(\.map, to: false)
        #expect(tabs.map(\.values.map) == [false, false])
    }

    @Test func `takes over the look of another window`() {
        let (one, other) = (tabs(2), tabs(2))
        one[0].set(\.map, to: false)
        other[0].set(\.style.size, to: 20)
        other[1].set(\.panel, to: true)
        for tab in other { tab.join(one[0].window) }
        #expect(other.map(\.values) == one.map(\.values) && other.map(\.hasOwn) == [false, false])
        // The one that led there is nobody special here.
        other[0].set(\.map, to: true)
        #expect((one + other).map(\.values.map) == [false, false, true, false])
    }

    @Test func `looks the same after leaving`() {
        let tabs = tabs(3)
        tabs[0].set(\.map, to: false)
        tabs[1].set(\.panel, to: true)
        let before = tabs.map(\.values)
        tabs[1].leave()
        #expect(tabs.map(\.values) == before && !tabs[1].hasOwn)
        tabs[0].set(\.style.size, to: 9)
        #expect(tabs.map(\.values.style.size) == [9, 12, 9])
        // It was changed before, so a tab that joins it is the second one.
        let guest = TabSettings(following: tabs[1].window)
        guest.set(\.map, to: true)
        #expect(!tabs[1].values.map && guest.values.map)
    }

    @Test func `gets another leader when the first is gone`() {
        let window = WindowSettings(Look())
        let rest = [TabSettings(following: window), TabSettings(following: window)]
        do {
            let first = TabSettings(following: window)
            first.set(\.map, to: false)
        }
        rest[1].set(\.panel, to: true)
        #expect(rest.map(\.values.panel) == [true, true] && rest.map(\.values.map) == [false, false])
    }

    @Test func `obeys what is set for the whole app`() {
        let tabs = tabs(2)
        tabs[0].set(\.map, to: false)
        tabs[1].set(\.style.bits, to: true)
        tabs[1].set(\.style.size, to: 20)
        tabs[1].set(\.panel, to: true)
        for tab in tabs { tab.setForWindow(\.style.size, to: 11) }
        #expect(tabs.map(\.values.style) == [.init(bits: false, size: 11), .init(bits: true, size: 11)])
        for tab in tabs { tab.setForWindow(\.style, to: .init()) }
        #expect(tabs.map(\.values.style) == [.init(), .init()] && tabs[1].values.panel)
    }

    /// The same rules again, as somebody would write them down who does not care about speed.
    @Test func `does what the rules say, whatever somebody does`() {
        var random = SeededGenerator(seed: 41)
        for _ in 0..<200 {
            let tabs = tabs(3)
            var (leader, window, own) = (Int?.none, [false, false, false], [[Int: Bool]](repeating: [:], count: 3))
            let paths = [\Look.style.bits, \Look.map, \Look.panel]
            window[1] = true
            for _ in 0..<30 {
                let (tab, setting) = (Int.random(in: 0..<3, using: &random), Int.random(in: 0..<3, using: &random))
                let value = Bool.random(using: &random)
                if own[tab][setting] ?? window[setting] != value {
                    leader = leader ?? tab
                    if leader == tab { window[setting] = value }
                    own[tab][setting] = leader == tab || window[setting] == value ? nil : value
                }
                tabs[tab].set(paths[setting], to: value)
                for index in 0..<3 {
                    let shown = paths.map { tabs[index].values[keyPath: $0] }
                    #expect(shown == (0..<3).map { own[index][$0] ?? window[$0] })
                }
            }
        }
    }
}
