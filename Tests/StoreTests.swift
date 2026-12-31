// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for what is said about displays themselves, and for remembering
// which layout each monitor uses while it is unplugged.

import CoreGraphics
import Foundation

func runDisplayTests() {
    // MARK: What a monitor says about itself

    expect(!DisplayIdentity.unknown.isKnown, "a display that says nothing is not known")
    expect(!DisplayIdentity(vendor: 0, model: 5, serial: 7).isKnown, "nor is one that names no maker")
    expect(!DisplayIdentity(vendor: DisplayIdentity.unknownVendor, model: 5, serial: 7).isKnown,
           "or whose maker macOS gives as unknown")
    expect(DisplayIdentity(vendor: 0x10AC, model: 5, serial: 0).isKnown, "one that names its maker is, serial number or not")
    expect(display(1, "plain", x: 0, y: 0, w: 10, h: 10).identity == .unknown, "a display is unknown until said otherwise")

    // MARK: Monitors of the same name

    do {
        let dell = DisplayIdentity(vendor: 0x10AC, model: 0xA0C4, serial: 9)
        let builtIn = display(1, "Built-in", x: 0, y: 0, w: 1512, h: 982)
        let rightDell = Display(id: 2, uuid: "uuid-2", name: "Dell", bounds: CGRect(x: 3432, y: 0, width: 1920, height: 1080),
                                isMain: false, identity: dell)
        let leftDell = display(3, "Dell", x: 1512, y: 0, w: 1920, h: 1080)
        let named = Display.disambiguated([builtIn, rightDell, leftDell])
        expect(named.map(\.name) == ["Built-in", "Dell (2)", "Dell (1)"], "twins are numbered from the left: \(named.map(\.name))")
        expect(named.map(\.id) == [1, 2, 3] && named.map(\.uuid) == ["uuid-1", "uuid-2", "uuid-3"], "and stay in their order")
        expect(named[1].identity == dell && named[1].bounds == rightDell.bounds && named[0].isMain, "with everything else as it was")

        let upper = display(4, "LG", x: 0, y: -1080, w: 1920, h: 1080)
        let lower = display(5, "LG", x: 0, y: 0, w: 1920, h: 1080)
        expect(Display.disambiguated([lower, upper]).map(\.name) == ["LG (2)", "LG (1)"], "and from the top where they are level")
        expect(Display.disambiguated([builtIn, leftDell]) == [builtIn, leftDell], "displays with names of their own keep them")
        expect(Display.disambiguated([]).isEmpty, "no displays, no names")
    }

    // MARK: The two ways of measuring the desktop

    do {
        let window = CGRect(x: 100, y: 200, width: 300, height: 400)
        expect(window.flipped(primaryHeight: 1080) == CGRect(x: 100, y: 480, width: 300, height: 400),
               "a rectangle measured from the top is 480 up from the bottom")
        expect(window.flipped(primaryHeight: 1080).flipped(primaryHeight: 1080) == window, "and turning it twice gives it back")
        let above = CGRect(x: 0, y: -1440, width: 2560, height: 1440)
        expect(above.flipped(primaryHeight: 1080).minY == 1080, "a display above the main one starts at the main one's top")
    }
}

func runStoreTests() {
    let wide = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
    let dell = DisplayIdentity(vendor: 0x10AC, model: 0xA0C4, serial: 77)

    /// A 2560 by 1440 monitor, which gets halves until a layout is chosen.
    func monitor(_ id: UInt32, _ identity: DisplayIdentity = dell, name: String = "Dell") -> Display {
        Display(id: id, uuid: "uuid-\(id)", name: name, bounds: wide, isMain: false, identity: identity)
    }
    func layout(_ store: ZoneLayoutStore, _ display: Display) -> ZoneLayout {
        store.layout(forDisplay: display.uuid, bounds: display.bounds)
    }
    /// Runs `body` with defaults that are thrown away afterwards.
    func withDefaults(_ body: (UserDefaults) -> Void) {
        body(scratchDefaults())
    }
    let apple = DisplayIdentity(vendor: 0x610, model: 0xA050, serial: 1)
    let laptop = monitor(1, apple, name: "Built-in")

    expect(ZoneLayoutStore.memory == 64 && ZoneLayoutStore.mostMonitors == 128, "how many monitors are remembered, and read back")
    expect(ZoneLayoutStore.mostLayouts == 100 && ZoneLayoutStore.mostZones == 400 && ZoneLayoutStore.longestName == 100,
           "how many layouts can be made, of how many zones, with how long a name")
    expect(ZoneLayoutStore.longestSaved == 8_388_608, "and how much is read of what was saved")

    // MARK: A monitor that is unplugged and plugged in again

    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        let docked = monitor(2)
        expect(store.known.isEmpty, "to begin with no monitor has been seen")
        store.noteConnected([laptop, docked])
        expect(store.known == [KnownDisplay(uuid: "uuid-1", identity: apple), KnownDisplay(uuid: "uuid-2", identity: dell)],
               "a monitor is remembered once seen, by its UUID and what it says about itself: \(store.known)")
        store.choose("grid", forDisplay: laptop.uuid)
        store.choose("thirds", forDisplay: docked.uuid)
        expect(layout(store, laptop) == .quarters && layout(store, docked) == .thirds, "each monitor has a layout of its own")

        // Off the docking station, and back on it.
        store.noteConnected([laptop])
        expect(layout(store, laptop) == .quarters, "the laptop keeps its layout on its own")
        expect(store.known.map(\.uuid) == ["uuid-1", "uuid-2"], "the monitor left behind is still remembered")
        store.noteConnected([laptop, docked])
        expect(layout(store, docked) == .thirds && layout(store, laptop) == .quarters, "back on the dock each has its layout again")
        expect(store.known.map(\.uuid) == ["uuid-1", "uuid-2"], "the monitor was seen again, and the laptop never left")
        // The laptop's lid is shut and opened: now it is the one seen last.
        store.noteConnected([docked])
        store.noteConnected([laptop, docked])
        expect(store.known.map(\.uuid) == ["uuid-2", "uuid-1"], "whichever was plugged in last is last: \(store.known.map(\.uuid))")
        store.noteConnected([docked, laptop])
        expect(store.known.map(\.uuid) == ["uuid-2", "uuid-1"], "being told again of the same displays changes nothing")
        let written = defaults.data(forKey: "knownDisplays")
        defaults.removeObject(forKey: "knownDisplays")
        store.noteConnected([laptop, docked])
        expect(defaults.data(forKey: "knownDisplays") == nil, "and writes nothing")
        defaults.set(written, forKey: "knownDisplays")

        // What is kept says nothing of what a monitor is called, or when it
        // was used.
        let saved = String(decoding: written ?? Data(), as: UTF8.self)
        expect(saved.hasPrefix("[") && saved.contains("uuid-2"), "monitors are saved in a list, by UUID: \(saved)")
        expect(!saved.contains("Dell") && !saved.contains("Built-in") && !saved.lowercased().contains("seen")
            && !saved.lowercased().contains("date") && !saved.lowercased().contains("name"),
               "with no name and no time among what is saved: \(saved)")

        // After Doc Lock has quit and started again.
        let later = ZoneLayoutStore(defaults: defaults)
        expect(later.known == store.known, "what is remembered is kept between launches")
        later.noteConnected([laptop])
        later.noteConnected([laptop, docked])
        expect(layout(later, docked) == .thirds && layout(later, laptop) == .quarters, "and so are the layouts")
    }

    // MARK: A monitor that comes back under another UUID

    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        store.noteConnected([laptop, monitor(2)])
        store.choose("thirds", forDisplay: "uuid-2")
        store.noteConnected([laptop])

        // The same monitor on another port.
        let moved = monitor(3)
        expect(layout(store, moved) == .halves, "a UUID never seen has no layout yet")
        store.noteConnected([laptop, moved])
        expect(layout(store, moved) == .thirds, "the same monitor under a new UUID starts with the layout it had")
        expect(layout(store, monitor(2)) == .thirds, "which stays with the old UUID too")

        // From then on each UUID keeps its own choice.
        store.choose("rows", forDisplay: "uuid-3")
        store.noteConnected([laptop])
        store.noteConnected([laptop, monitor(2)])
        expect(layout(store, monitor(2)) == .thirds, "a UUID with a layout chosen for it keeps that layout")

        // Of several it could be, the one plugged in last counts.
        store.noteConnected([laptop])
        store.noteConnected([laptop, monitor(4)])
        expect(layout(store, monitor(4)) == .thirds, "of two it could be, the one plugged in last is taken")
        store.noteConnected([laptop])
        store.noteConnected([laptop, monitor(3)])
        store.noteConnected([laptop])
        store.noteConnected([laptop, monitor(5)])
        expect(layout(store, monitor(5)) == .rows, "whichever that is")
    }

    // Plugged in at the same moment, the choice is still the same every time.
    for pair in [[monitor(7), monitor(8)], [monitor(8), monitor(7)]] {
        withDefaults { defaults in
            let store = ZoneLayoutStore(defaults: defaults)
            store.noteConnected(pair)
            expect(store.known.map(\.uuid) == ["uuid-7", "uuid-8"], "two plugged in at once are put in the order of their UUIDs")
            store.choose("thirds", forDisplay: "uuid-7")
            store.choose("rows", forDisplay: "uuid-8")
            store.noteConnected([])
            store.noteConnected([monitor(9)])
            expect(layout(store, monitor(9)) == .rows, "so they are told apart the same way every time, however they are listed")
        }
    }
    // A display listed twice is one display.
    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        store.noteConnected([monitor(7), monitor(7), monitor(8)])
        expect(store.known.map(\.uuid) == ["uuid-7", "uuid-8"], "a display listed twice is remembered once: \(store.known.map(\.uuid))")
    }

    // MARK: Monitors that are not taken for one another

    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        store.noteConnected([laptop, monitor(2)])
        store.choose("thirds", forDisplay: "uuid-2")

        // Its twin, plugged in beside it.
        expect(!store.wereTogether("uuid-2", "uuid-3"), "two monitors never connected at once may be one and the same")
        store.noteConnected([laptop, monitor(2), monitor(3)])
        expect(layout(store, monitor(3)) == .halves, "a twin plugged in beside a monitor is not that monitor")
        expect(store.wereTogether("uuid-2", "uuid-3") && store.wereTogether("uuid-3", "uuid-2"),
               "two alike that are connected at once are two monitors, whichever is asked after")
        expect(!store.wereTogether("uuid-1", "uuid-2") && !store.wereTogether("uuid-2", "uuid-1") && !store.wereTogether("uuid-2", "uuid-2"),
               "which says nothing of a monitor of another kind, or of a monitor and itself")
        expect(store.known == [KnownDisplay(uuid: "uuid-1", identity: apple), KnownDisplay(uuid: "uuid-2", identity: dell, beside: ["uuid-3"]),
                               KnownDisplay(uuid: "uuid-3", identity: dell, beside: ["uuid-2"])],
               "each is remembered to have been beside the other: \(store.known)")
        expect(ZoneLayoutStore(defaults: defaults).wereTogether("uuid-3", "uuid-2"), "and that is kept between launches")
        store.noteConnected([laptop])

        // Another serial number, another model, another maker.
        let others = [DisplayIdentity(vendor: 0x10AC, model: 0xA0C4, serial: 78),
                      DisplayIdentity(vendor: 0x10AC, model: 0xA0C5, serial: 77),
                      DisplayIdentity(vendor: 0x1E6D, model: 0xA0C4, serial: 77)]
        for (offset, identity) in others.enumerated() {
            let other = monitor(UInt32(10 + offset), identity)
            store.noteConnected([laptop, other])
            expect(layout(store, other) == .halves, "a monitor that says something else about itself is another monitor: \(identity)")
            store.noteConnected([laptop])
        }

        // The twin, back by itself, is still not that monitor.
        store.noteConnected([laptop, monitor(3)])
        expect(layout(store, monitor(3)) == .halves, "a monitor that stood beside another is not given its layout later either")
        store.noteConnected([laptop])

        // A layout chosen for a monitor before it was ever plugged in is kept as well.
        store.choose("rows", forDisplay: "uuid-20")
        store.noteConnected([laptop, monitor(20)])
        expect(layout(store, monitor(20)) == .rows, "a layout chosen for a monitor is not replaced by another's")
    }

    // Monitors that say nothing about themselves are told apart only by UUID.
    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        for nameless in [DisplayIdentity.unknown, DisplayIdentity(vendor: DisplayIdentity.unknownVendor, model: 1, serial: 2)] {
            store.noteConnected([monitor(2, nameless)])
            store.choose("thirds", forDisplay: "uuid-2")
            store.noteConnected([])
            store.noteConnected([monitor(3, nameless)])
            expect(layout(store, monitor(3, nameless)) == .halves, "a monitor that names no maker is not matched to another")
            store.noteConnected([])
        }
    }

    // A monitor that was on its other port before a layout was chosen for it.
    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        var told = 0
        store.listen { told += 1 }
        // Seen on one port with nothing chosen, then given a layout on the other.
        store.noteConnected([laptop, monitor(3)])
        store.noteConnected([laptop])
        store.noteConnected([laptop, monitor(2)])
        expect(told == 2, "whoever listens is told when a monitor is plugged in, and not when one only leaves: \(told)")
        store.choose("thirds", forDisplay: "uuid-2")
        expect(told == 3, "and when a layout is chosen")
        store.noteConnected([laptop, monitor(2)])
        store.noteConnected([monitor(2), laptop])
        expect(told == 3, "being told of the same displays again is no news")
        store.noteConnected([laptop])
        store.noteConnected([laptop, monitor(3)])
        expect(layout(store, monitor(3)) == .thirds,
               "back on its first port it has the layout chosen on the other, though that UUID was seen before")
        expect(told == 4 && defaults.dictionary(forKey: "zoneLayouts") as? [String: String] == ["uuid-2": "thirds", "uuid-3": "thirds"],
               "which is saved, and told to whoever listens: \(told)")

        // A monitor that stays connected is given nothing behind its back,
        // only as it is plugged in.
        let other = DisplayIdentity(vendor: 0x1E6D, model: 7, serial: 7)
        store.noteConnected([laptop, monitor(6, other)])
        store.noteConnected([laptop])
        store.noteConnected([laptop, monitor(7, other)])
        store.choose("rows", forDisplay: "uuid-6")
        store.noteConnected([laptop, monitor(7, other)])
        expect(layout(store, monitor(7, other)) == .halves,
               "a monitor that stays connected is not given a layout chosen meanwhile for one like it")
        // Unplugged and plugged in again, it is. That alone is news then:
        // it was the one plugged in last already.
        store.noteConnected([laptop])
        let before = store.known
        told = 0
        store.noteConnected([laptop, monitor(7, other)])
        expect(layout(store, monitor(7, other)) == .rows && store.known == before && told == 1,
               "plugged in again it is, with nothing else about what is remembered changed: \(told)")
    }

    // What a monitor says about itself may come late.
    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        store.noteConnected([laptop, monitor(2, .unknown), monitor(3, .unknown)])
        expect(!store.wereTogether("uuid-2", "uuid-3") && store.known.map(\.identity) == [apple, .unknown, .unknown],
               "two monitors that say nothing about themselves are not alike")
        store.noteConnected([laptop, monitor(2), monitor(3, .unknown)])
        expect(!store.wereTogether("uuid-2", "uuid-3") && store.known.map(\.identity) == [apple, dell, .unknown],
               "what one says later is taken up while it stays connected")
        store.noteConnected([laptop, monitor(2), monitor(3)])
        expect(store.wereTogether("uuid-2", "uuid-3") && store.known.map(\.uuid) == ["uuid-1", "uuid-2", "uuid-3"],
               "and once both have said the same, they are known for two, in the order they were plugged in")
    }

    // And then its layout comes with it.
    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        store.noteConnected([laptop, monitor(2)])
        store.choose("thirds", forDisplay: "uuid-2")
        store.noteConnected([laptop])
        store.noteConnected([laptop, monitor(3, .unknown)])
        expect(layout(store, monitor(3, .unknown)) == .halves, "a display that says nothing about itself as it is plugged in is given no layout")
        store.noteConnected([laptop, monitor(3)])
        expect(layout(store, monitor(3)) == .thirds,
               "when it says who made it, a moment later, it is given the layout of the monitor it most likely is")
    }

    // Only so many of the others a monitor was beside are kept.
    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        expect(ZoneLayoutStore.mostBeside == 16, "how many others like it a monitor is remembered beside")
        let wall = (0...17).map { monitor(UInt32(200 + $0)) }
        store.noteConnected([wall[0]] + wall[1...8])
        store.noteConnected([wall[0]] + wall[1...8].reversed())
        expect(store.known.first?.beside == (1...8).map { "uuid-\(200 + $0)" }, "those it is beside are listed once, by UUID: \(String(describing: store.known.first?.beside))")
        store.noteConnected([wall[0]] + wall[9...17])
        expect(store.known.first { $0.uuid == "uuid-200" }?.beside == (2...17).map { "uuid-\(200 + $0)" },
               "the newest sixteen of them are kept")
        expect(store.wereTogether("uuid-200", "uuid-201") && store.wereTogether("uuid-201", "uuid-200"),
               "the one that fell off its list still has it on its own")
        // Each of them as it was saved by hand, with one side only.
        defaults.set(Data(#"[{"uuid": "a", "identity": {"vendor": 1, "model": 2, "serial": 3}, "beside": ["b"]}, {"uuid": "b", "identity": {"vendor": 1, "model": 2, "serial": 3}}]"#.utf8),
                     forKey: "knownDisplays")
        let lopsided = ZoneLayoutStore(defaults: defaults)
        expect(lopsided.known.map(\.beside) == [["b"], []], "a monitor saved with no word of those beside it was beside none")
        expect(lopsided.wereTogether("a", "b") && lopsided.wereTogether("b", "a") && !lopsided.wereTogether("a", "c") && !lopsided.wereTogether("c", "b"),
               "and one side's word is enough")
    }

    // MARK: What a monitor has come back as

    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        let other = DisplayIdentity(vendor: 0x1E6D, model: 7, serial: 7)
        expect(store.successor(of: "uuid-2") == nil, "a monitor that is not remembered has come back as nothing")
        store.noteConnected([laptop, monitor(2)])
        expect(store.successor(of: "uuid-2") == nil && store.successor(of: "uuid-1") == nil, "nor has one that is connected")
        store.noteConnected([laptop])
        expect(store.successor(of: "uuid-2") == nil, "nor one that is away, while nothing like it is connected")
        store.noteConnected([laptop, monitor(3)])
        expect(store.successor(of: "uuid-2") == "uuid-3",
               "the display that says the same about itself, and was never connected along with it, is what it has come back as")
        // With that one away as well, and a monitor of another kind in its place.
        store.noteConnected([laptop, monitor(4, other)])
        expect(store.successor(of: "uuid-2") == nil, "a display of another kind is not it, and one like it that is away is not connected")
        // Two that could both be it.
        store.noteConnected([laptop, monitor(3), monitor(5)])
        expect(store.successor(of: "uuid-2") == nil, "of two that could be it, neither is taken")
        store.noteConnected([laptop, monitor(5)])
        expect(store.successor(of: "uuid-2") == "uuid-5" && store.successor(of: "uuid-3") == nil,
               "of two that stood side by side, neither has come back as the other")
    }
    withDefaults { defaults in
        // Two that stood side by side are away, and one display like them
        // is connected.
        let store = ZoneLayoutStore(defaults: defaults)
        store.noteConnected([laptop, monitor(2), monitor(3)])
        store.noteConnected([laptop])
        store.noteConnected([laptop, monitor(4)])
        expect(store.successor(of: "uuid-2") == nil && store.successor(of: "uuid-3") == nil,
               "a display that could be either of two monitors that stood side by side is taken for neither")
        store.noteConnected([laptop, monitor(4), monitor(3)])
        expect(store.successor(of: "uuid-2") == "uuid-4", "with one of the two connected beside it, it can only be the other")
        store.noteConnected([laptop, monitor(4)])
        expect(store.successor(of: "uuid-2") == "uuid-4" && store.successor(of: "uuid-3") == nil, "and that it stays when that one leaves again")
    }
    withDefaults { defaults in
        // A monitor that says nothing about itself for once.
        let store = ZoneLayoutStore(defaults: defaults)
        store.noteConnected([laptop, monitor(2)])
        store.noteConnected([laptop, monitor(2, .unknown)])
        expect(store.known.map(\.identity) == [apple, dell], "a monitor that says nothing about itself for once is still known by what it said before")
        store.noteConnected([laptop])
        store.noteConnected([laptop, monitor(3)])
        expect(store.successor(of: "uuid-2") == "uuid-3", "and so is still known when it comes back under another UUID")
    }
    withDefaults { defaults in
        // One that stood beside it is another monitor.
        let store = ZoneLayoutStore(defaults: defaults)
        store.noteConnected([laptop, monitor(2), monitor(6)])
        store.noteConnected([laptop, monitor(6)])
        expect(store.successor(of: "uuid-2") == nil, "a monitor that was connected along with it is not what it has come back as")
        store.noteConnected([laptop, monitor(6), monitor(3)])
        expect(store.successor(of: "uuid-2") == "uuid-3", "which leaves the one that never was")
        // Saying nothing about itself, a monitor cannot be known again.
        store.noteConnected([laptop, monitor(8, .unknown)])
        store.noteConnected([laptop, monitor(9, .unknown)])
        expect(store.successor(of: "uuid-8") == nil, "a monitor that says nothing about itself has come back as nothing that can be told")
    }

    // A remembered monitor that never had a layout chosen has none to pass on.
    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        store.noteConnected([monitor(2)])
        store.noteConnected([])
        store.noteConnected([monitor(3)])
        expect(layout(store, monitor(3)) == .halves, "with no layout chosen there is none to start with")
        // Nor is one passed over for another that has.
        store.choose("thirds", forDisplay: "uuid-2")
        store.noteConnected([])
        store.noteConnected([monitor(4)])
        expect(layout(store, monitor(4)) == .thirds, "the one plugged in last with a layout to pass on is the one taken")
    }

    // MARK: Forgetting

    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        let count = ZoneLayoutStore.memory + 6
        // Each a different monitor, plugged in one after the other.
        for n in 1...count {
            let one = monitor(UInt32(100 + n), DisplayIdentity(vendor: 0x10AC, model: 1, serial: UInt32(n)))
            store.noteConnected([one])
            store.choose("thirds", forDisplay: one.uuid)
        }
        expect(store.known.count == ZoneLayoutStore.memory + 1, "only so many unplugged monitors are remembered: \(store.known.count)")
        expect(store.known.first?.uuid == "uuid-106", "those unplugged longest are forgotten: \(String(describing: store.known.first?.uuid))")
        expect(store.known.last?.uuid == "uuid-\(100 + count)", "the rest are not")
        expect(store.layout(forDisplay: "uuid-101", bounds: wide) == .halves, "a forgotten monitor's layout goes with it")
        expect(store.layout(forDisplay: "uuid-106", bounds: wide) == .thirds, "a remembered one's does not")
        expect(ZoneLayoutStore(defaults: defaults).known == store.known, "and that is how they are found at the next start")
    }

    // MARK: Layouts

    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        store.choose("thirds", forDisplay: "a")
        store.choose("no such layout", forDisplay: "a")
        expect(store.layout(forDisplay: "a", bounds: wide) == .thirds, "a layout that does not exist cannot be chosen")
        expect(ZoneLayoutStore(defaults: defaults).layout(forDisplay: "a", bounds: wide) == .thirds, "what is chosen is kept between launches")
    }
    withDefaults { defaults in
        // Something else wrote to the defaults.
        defaults.set(["a": 5, "b": "rows", "c": ["thirds"]], forKey: "zoneLayouts")
        let store = ZoneLayoutStore(defaults: defaults)
        expect(store.layout(forDisplay: "a", bounds: wide) == .halves, "a choice that is not the id of a layout is ignored")
        expect(store.layout(forDisplay: "b", bounds: wide) == .rows, "without spoiling the others")
        store.choose("grid", forDisplay: "c")
        expect(defaults.dictionary(forKey: "zoneLayouts") as? [String: String] == ["b": "rows", "c": "grid"],
               "and is gone at the next change: \(String(describing: defaults.dictionary(forKey: "zoneLayouts")))")

        // What is chosen is read when Doc Lock starts, and not again.
        defaults.set(["b": "thirds"], forKey: "zoneLayouts")
        expect(store.layout(forDisplay: "b", bounds: wide) == .rows, "what something else writes meanwhile is not taken up")

        // More choices than Doc Lock would ever have kept are not its own.
        let most = Dictionary(uniqueKeysWithValues: (1...128).map { ("display-\($0)", "rows") })
        defaults.set(most, forKey: "zoneLayouts")
        expect(ZoneLayoutStore(defaults: defaults).layout(forDisplay: "display-128", bounds: wide) == .rows, "as many choices as could have been kept are read")
        defaults.set(most.merging(["display-129": "rows"]) { first, _ in first }, forKey: "zoneLayouts")
        let swamped = ZoneLayoutStore(defaults: defaults)
        expect(swamped.layout(forDisplay: "display-1", bounds: wide) == .halves && swamped.layout(forDisplay: "display-129", bounds: wide) == .halves,
               "one more than that, and none of them is")
        defaults.set("thirds", forKey: "zoneLayouts")
        expect(ZoneLayoutStore(defaults: defaults).layout(forDisplay: "b", bounds: wide) == .halves, "nor is something that is no list of choices")
    }
    withDefaults { defaults in
        // A choice is for a UUID, and of an id: neither is longer than those are.
        let longest = String(repeating: "u", count: 64)
        let made = ZoneLayout(id: String(repeating: "i", count: 64), name: "Mine", zones: [whole])
        defaults.set(try! JSONEncoder().encode([made]), forKey: "customZoneLayouts")
        defaults.set([longest: "rows", longest + "u": "rows", "a": made.id, "b": made.id + "i", "c": "thirds"], forKey: "zoneLayouts")
        let store = ZoneLayoutStore(defaults: defaults)
        expect(store.layout(forDisplay: longest, bounds: wide) == .rows, "a choice for a UUID as long as one may be is read")
        expect(store.layout(forDisplay: longest + "u", bounds: wide) == .halves, "one for anything longer is not")
        expect(store.layout(forDisplay: "a", bounds: wide) == made, "a choice of an id as long as one may be is read")
        store.choose("grid", forDisplay: "c")
        expect(defaults.dictionary(forKey: "zoneLayouts") as? [String: String] == [longest: "rows", "a": made.id, "c": "grid"],
               "and what was not read is gone at the next change: \(String(describing: defaults.dictionary(forKey: "zoneLayouts")))")
    }

    // Saved layouts that Doc Lock could not have saved.
    do {
        let good = ZoneLayout(id: "mine", name: "Mine", zones: ZoneLayout.halves.zones)
        let longID = String(repeating: "i", count: 64)
        let saved = [
            good,
            ZoneLayout(id: "", name: "No id", zones: [whole]),
            ZoneLayout(id: "halves", name: "Posing as a preset", zones: [whole]),
            ZoneLayout(id: "mine", name: "The same id again", zones: [whole]),
            ZoneLayout(id: longID + "i", name: "An id too long to be one", zones: [whole]),
            ZoneLayout(id: longID, name: String(repeating: "n", count: 101), zones: [whole]),
            ZoneLayout(id: "odd", name: "Odd zones", zones: [
                whole,
                CGRect(x: 0.5, y: 0.5, width: 0, height: 0.5),
                CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0),
                CGRect(x: 0.5, y: 0.5, width: -0.25, height: 0.5),
                CGRect(x: 0.5, y: 0.5, width: 0.25, height: -0.5),
                CGRect(x: -0.1, y: 0, width: 0.5, height: 0.5),
                CGRect(x: 0, y: -0.1, width: 0.5, height: 0.5),
                CGRect(x: 0.6, y: 0, width: 0.5, height: 0.5),
                CGRect(x: 0, y: 0.6, width: 0.5, height: 0.5),
                CGRect(x: 1e-7, y: -1e-7, width: 1, height: 1),
            ]),
        ]
        let sound = ZoneLayoutStore.sound(saved)
        expect(sound.map(\.id) == ["mine", longID, "odd"],
               "layouts with no id, an overlong one, a preset's id or a used id are dropped: \(sound.map(\.id))")
        expect(sound.first == good, "a sound layout is kept as it is")
        expect(sound[1].name == String(repeating: "n", count: 100), "a name is cut to length")
        let pictured = ZoneLayoutStore.sound([ZoneLayout(id: String(repeating: "🔒", count: 32), name: String(repeating: "🔒", count: 60), zones: [whole]),
                                              ZoneLayout(id: String(repeating: "🔒", count: 32) + "i", name: "Too long an id", zones: [whole])])
        expect(pictured.map(\.name) == [String(repeating: "🔒", count: 50)], "names and ids are measured as other saved text is: \(pictured.map(\.name))")
        expect(sound.last?.zones == [whole, CGRect(x: 1e-7, y: -1e-7, width: 1, height: 1)],
               "zones that are empty, inside out or off the display are dropped: \(String(describing: sound.last?.zones))")

        // More than can be made, of layouts or of zones.
        let many = (1...101).map { ZoneLayout(id: "layout-\($0)", name: "Layout \($0)", zones: [whole]) }
        expect(ZoneLayoutStore.sound(many) == Array(many.prefix(100)), "only as many layouts as can be made are kept")
        let unsound = ZoneLayout(id: "", name: "Not counted", zones: [])
        expect(ZoneLayoutStore.sound([unsound] + Array(many.prefix(100))).count == 100, "those left out for other reasons not counting")
        let crowded = ZoneLayout(id: "crowded", name: "Crowded", zones:
            [CGRect(x: 0, y: 0, width: 0, height: 1)] + (0..<401).map { CGRect(x: 0, y: 0, width: 0.5, height: 0.5 + CGFloat($0) / 1000) })
        let thinned = ZoneLayoutStore.sound([crowded])
        expect(thinned.first?.zones == Array(crowded.zones.dropFirst().prefix(400)), "and of a layout's sound zones, only as many as a display has room for")

        // Just as small as the editor makes them, and just at the edge.
        let least = ZoneEditing.minimumSize - ZoneEditing.epsilon, most = 1 + ZoneEditing.epsilon
        let edge = ZoneLayoutStore.sound([ZoneLayout(id: "edge", name: "At the edge", zones: [
            CGRect(x: 0.5, y: 0.5, width: least, height: 0.5),
            CGRect(x: 0.5, y: 0.5, width: 0.5, height: least),
            CGRect(x: -ZoneEditing.epsilon, y: 0, width: 0.5, height: 0.5),
            CGRect(x: 0, y: -ZoneEditing.epsilon, width: 0.5, height: 0.5),
            CGRect(x: 0, y: 0, width: most, height: 0.5),
            CGRect(x: 0, y: 0, width: 0.5, height: most),
        ])])
        expect(edge.first?.zones.count == 6, "zones as small as the editor makes them, and at the very edge, are kept: \(edge)")
        let past = ZoneLayoutStore.sound([ZoneLayout(id: "past", name: "Past the edge", zones: [
            CGRect(x: 0.5, y: 0.5, width: least - 1e-6, height: 0.5),
            CGRect(x: 0.5, y: 0.5, width: 0.5, height: least - 1e-6),
            CGRect(x: -2e-6, y: 0, width: 0.5, height: 0.5),
            CGRect(x: 0, y: -2e-6, width: 0.5, height: 0.5),
            CGRect(x: 0, y: 0, width: most + 1e-6, height: 0.5),
            CGRect(x: 0, y: 0, width: 0.5, height: most + 1e-6),
        ])])
        expect(past.first?.zones.isEmpty == true, "anything smaller or further out is not: \(past)")
        expect(past.first?.name == "Past the edge", "which leaves a layout with no zones, not no layout")

        // One layout that cannot be read does not cost the others.
        withDefaults { defaults in
            let other = ZoneLayout(id: "other", name: "Other", zones: ZoneLayout.thirds.zones)
            let goodJSON = String(decoding: try! JSONEncoder().encode(good), as: UTF8.self)
            let otherJSON = String(decoding: try! JSONEncoder().encode(other), as: UTF8.self)
            for unreadable in [#"{"id": 7, "name": "A number for an id", "zones": []}"#, #"{"name": "No id at all"}"#,
                               #""a string""#, "null", "[1, 2]",
                               #"{"id": "x", "name": "Zones that are not rectangles", "zones": ["wide"]}"#] {
                defaults.set(Data("[\(goodJSON), \(unreadable), \(otherJSON)]".utf8), forKey: "customZoneLayouts")
                let store = ZoneLayoutStore(defaults: defaults)
                expect(store.custom == [good, other], "a layout that cannot be read is left out, and the others kept: \(unreadable)")
                // And they stay kept when the layouts are next saved.
                var changed = other
                changed.name = "Renamed"
                store.update(changed)
                expect(ZoneLayoutStore(defaults: defaults).custom == [good, changed], "also once they have been saved again")
            }

            // As long as anything Doc Lock saves, and a byte longer.
            let json = "[\(goodJSON)]"
            let padded = Data((json + String(repeating: " ", count: ZoneLayoutStore.longestSaved - json.utf8.count)).utf8)
            defaults.set(padded, forKey: "customZoneLayouts")
            expect(ZoneLayoutStore(defaults: defaults).custom == [good], "layouts saved in as much as Doc Lock ever saves are read")
            defaults.set(padded + Data([0x20]), forKey: "customZoneLayouts")
            expect(ZoneLayoutStore(defaults: defaults).custom.isEmpty, "a byte more than that was written by something else, and is not")
        }

        // Nor does one monitor that cannot be read cost the others.
        withDefaults { defaults in
            let store = ZoneLayoutStore(defaults: defaults)
            store.noteConnected([laptop, monitor(2)])
            let saved = String(decoding: defaults.data(forKey: "knownDisplays") ?? Data(), as: UTF8.self)
            for unreadable in [#""a string""#, #"{"uuid": "uuid-9"}"#, "null", #"{"uuid": 5, "identity": {}}"#,
                               #"{"identity": {"vendor": 1, "model": 2, "serial": 3}}"#] {
                defaults.set(Data("[\(unreadable), \(saved.dropFirst())".utf8), forKey: "knownDisplays")
                let reopened = ZoneLayoutStore(defaults: defaults)
                expect(reopened.known == store.known, "a monitor that cannot be read is left out, and the others kept: \(unreadable)")
            }
        }

        // Saved monitors that Doc Lock could not have saved.
        do {
            let long = String(repeating: "u", count: 64)
            let other = DisplayIdentity(vendor: 1, model: 2, serial: 3)
            let listed = [KnownDisplay(uuid: "a", identity: dell), KnownDisplay(uuid: "", identity: dell),
                          KnownDisplay(uuid: "b", identity: dell), KnownDisplay(uuid: long + "u", identity: dell),
                          KnownDisplay(uuid: "a", identity: other), KnownDisplay(uuid: long, identity: dell)]
            expect(ZoneLayoutStore.sound(listed) == [KnownDisplay(uuid: "b", identity: dell), KnownDisplay(uuid: "a", identity: other),
                                                     KnownDisplay(uuid: long, identity: dell)],
                   "a monitor with no UUID or an overlong one is dropped, and of one listed twice the later listing counts")
            let crowd = (1...130).map { KnownDisplay(uuid: "monitor-\($0)", identity: dell) }
            expect(ZoneLayoutStore.sound(crowd) == Array(crowd.suffix(128)), "only the last so many are kept, in their order")
            expect(ZoneLayoutStore.sound([KnownDisplay]()).isEmpty, "none is none")
            let half = String(repeating: "🔒", count: 32)
            expect(ZoneLayoutStore.sound([KnownDisplay(uuid: half, identity: dell), KnownDisplay(uuid: half + "u", identity: dell)]).map(\.uuid) == [half],
                   "a UUID is measured as other saved text is")
            // The others a monitor was beside are gone through the same way.
            let beside = ZoneLayoutStore.sound([KnownDisplay(uuid: "a", identity: dell, beside: ["b", "", "a", long + "u", "c", "b", long])])
            expect(beside.first?.beside == ["c", "b", long],
                   "of those a monitor was beside, itself, an empty or overlong one and an earlier listing are dropped: \(String(describing: beside.first?.beside))")
            let crowded = ZoneLayoutStore.sound([KnownDisplay(uuid: "a", identity: dell, beside: (1...17).map { "twin-\($0)" })])
            expect(crowded.first?.beside == (2...17).map { "twin-\($0)" }, "and only the newest sixteen are kept")
            withDefaults { defaults in
                defaults.set(try! JSONEncoder().encode(listed), forKey: "knownDisplays")
                expect(ZoneLayoutStore(defaults: defaults).known == ZoneLayoutStore.sound(listed), "and that is how saved monitors are read")
            }
        }

        withDefaults { defaults in
            defaults.set(try! JSONEncoder().encode(saved), forKey: "customZoneLayouts")
            expect(ZoneLayoutStore(defaults: defaults).custom == sound, "and that is how saved layouts are read")
            defaults.set(Data("not JSON".utf8), forKey: "customZoneLayouts")
            defaults.set(Data("nor this".utf8), forKey: "knownDisplays")
            let store = ZoneLayoutStore(defaults: defaults)
            expect(store.custom.isEmpty && store.known.isEmpty, "what cannot be read at all is taken as nothing")
            defaults.set("not even data", forKey: "customZoneLayouts")
            expect(ZoneLayoutStore(defaults: defaults).custom.isEmpty, "whatever it is")
            // Monitors as an earlier build of Doc Lock kept them, by UUID with a name and a time.
            defaults.set(Data(#"{"uuid-2": {"name": "Dell", "identity": {"vendor": 1, "model": 2, "serial": 3}, "lastSeen": 0}}"#.utf8),
                         forKey: "knownDisplays")
            expect(ZoneLayoutStore(defaults: defaults).known.isEmpty, "monitors kept another way are not read, and so not kept")
        }
    }

    // MARK: As many layouts as there is room for

    withDefaults { defaults in
        let store = ZoneLayoutStore(defaults: defaults)
        for number in 1...99 {
            expect(store.duplicate(.halves)?.name == "Custom Layout \(number)", "layout \(number) is made")
        }
        expect(store.canAdd, "with ninety-nine made there is room for one more")
        let last = store.duplicate(.thirds)
        expect(last?.name == "Custom Layout 100" && store.custom.count == 100 && !store.canAdd, "the hundredth is the last")
        expect(store.duplicate(.halves) == nil && store.custom.count == 100, "and no more can be made")
        expect(ZoneLayoutStore(defaults: defaults).custom == store.custom, "all hundred are found again at the next start")
        store.delete(id: last?.id ?? "")
        expect(store.canAdd && store.duplicate(.halves)?.name == "Custom Layout 100", "until one is deleted")
    }

    // Words for a new layout's name that leave its number out.
    withDefaults { defaults in
        Words.table = ["Custom Layout %1": "Sans nom"]
        defer { Words.table = [:] }
        let store = ZoneLayoutStore(defaults: defaults)
        let first = store.duplicate(.halves), second = store.duplicate(.halves)
        expect(first?.name == "Sans nom" && second?.name == "Sans nom" && first?.id != second?.id,
               "names that all come out alike are given out all the same, and the layouts are still two")
    }
}
