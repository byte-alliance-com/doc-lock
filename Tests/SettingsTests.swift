// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for what the Settings window says, as plain values: its panes, the
// lists its buttons offer, the picture of the displays, the rows of the
// displays' layouts and what it says about Doc Lock itself. The window
// itself is in Tests/ViewTests.swift.

import CoreGraphics
import Foundation

func runSettingsTests() {
    let left = sideBySide["left"], right = sideBySide["right"]
    let editor = ExcludedApp(id: "com.example.editor", name: "Editor")
    let browser = ExcludedApp(id: "com.example.browser", name: "browser")
    let terminal = ExcludedApp(id: "com.example.terminal", name: "Terminal")
    let thisCopy = AboutContent(version: "2.0", build: "3", copyright: "Copyright © 2026 Byte Alliance")

    func content(login: Bool = false, updates: Bool = false, frequency: UpdateFrequency = .never, lock: Bool = true,
                 displays: [Display] = [left, right], chosen: String? = "uuid-1", disconnected: String? = nil,
                 dock: String? = "uuid-1", edge: DockEdge = .bottom, status: String = "Status",
                 snap: Bool = true, modifier: SnapModifier = .shift, otherButton: Bool = false, pointerOnly: Bool = false,
                 restores: Bool = true, putsBack: Bool = true, excluded: [ExcludedApp] = [], running: [ExcludedApp] = [],
                 layouts: [ZoneLayout] = [.none, .halves], ids: [String: String] = ["uuid-1": "halves", "uuid-2": "none"],
                 spacing: ZoneSpacing = .none, about: AboutContent = thisCopy) -> SettingsContent {
        SettingsContent(launchAtLogin: login, offersUpdates: updates, updateFrequency: frequency, lockEnabled: lock,
                        displays: displays, chosenUUID: chosen, disconnectedName: disconnected, dockUUID: dock, dockEdge: edge,
                        statusText: status, snapEnabled: snap, snapModifier: modifier, otherButtonToggles: otherButton,
                        pointerDisplayOnly: pointerOnly, restoresSize: restores, putsWindowsBack: putsBack, excluded: excluded,
                        runningApps: running, layouts: layouts, layoutIDs: ids, spacing: spacing, about: about)
    }
    /// Whether two rectangles are the same but for the last few bits.
    func near(_ a: CGRect?, _ b: CGRect) -> Bool {
        guard let a else { return false }
        return abs(a.minX - b.minX) < 1e-9 && abs(a.minY - b.minY) < 1e-9 && abs(a.width - b.width) < 1e-9
            && abs(a.height - b.height) < 1e-9
    }

    // MARK: The panes

    expect(SettingsPane.allCases == [.general, .dock, .snapping, .zones, .about], "the window has five panes, in this order")
    expect(SettingsPane.allCases.map(\.title) == ["General", "Dock", "Snapping", "Zones", "About"], "each with its name")
    expect(SettingsPane(rawValue: 0) == .general && SettingsPane(rawValue: 3) == .zones && SettingsPane(rawValue: 5) == nil,
           "numbered from the left")
    expect(SettingsPane.allCases.last == .about && SettingsPane(rawValue: 4) == .about,
           "the one that says which Doc Lock this is comes last, at the far right")

    // What is shown is compared with what was, to leave alone what has not changed.
    expect(content() == content() && content() != content(status: "Other") && content() != content(snap: false),
           "what the window shows is the same only if all of it is")
    expect(content() != content(about: AboutContent(version: "2.1", build: "3", copyright: thisCopy.copyright)),
           "what it says about Doc Lock included")

    // MARK: The display that keeps the Dock

    let both: [MenuEntry] = [.plain("left (Main)", .keepDock(onDisplay: "uuid-1")), .plain("right", .keepDock(onDisplay: "uuid-2"))]
    expect(content().dockEntries == both, "the displays are listed, the main one marked: \(content().dockEntries)")
    expect(content().dockIndex == 0, "with the chosen one shown as chosen")
    expect(content(chosen: "uuid-2").dockEntries == both && content(chosen: "uuid-2").dockIndex == 1, "whichever it is")
    expect(content(chosen: nil).dockIndex == nil, "with none chosen, none is shown as chosen")
    expect(content(chosen: "uuid-9").dockIndex == nil, "nor is one that is not among them")

    let away = content(chosen: nil, disconnected: "Studio")
    expect(away.dockEntries == both + [.note("Studio (Disconnected)")],
           "a chosen display that is unplugged is listed last, where it cannot be chosen: \(away.dockEntries)")
    expect(away.dockIndex == 2, "and is the one shown as chosen")
    expect(content(displays: [left], chosen: nil, disconnected: "Studio").dockIndex == 1, "wherever the last place is")
    let alone = content(displays: [left])
    expect(alone.dockEntries == [.plain("left (Main)", .keepDock(onDisplay: "uuid-1"))] && alone.dockIndex == 0,
           "a single display is listed alone")
    let nothing = content(displays: [], chosen: nil)
    expect(nothing.dockEntries.isEmpty && nothing.dockIndex == nil, "with no display none is listed")
    expect(content(displays: [], chosen: nil, disconnected: "Studio").dockIndex == 0, "but for the one that is away")

    expect(content().dockHint == "Click a display to keep the Dock there.", "with displays to choose between, the picture says how")
    expect(alone.dockHint == nil && nothing.dockHint == nil, "with one display or none there is nothing to say")
    expect(content(displays: threeInARow.displays).dockHint != nil, "with three there is")

    // MARK: The picture of the displays

    do {
        let size = SettingsContent.mapSize
        expect(size == CGSize(width: 360, height: 150) && SettingsContent.mapInset == CGSize(width: 22, height: 16)
            && SettingsContent.mapScale == 0.07, "the size of the picture, its margins and the most a display is enlarged")

        // Two side by side are small enough to be drawn as large as displays ever are.
        let tiles = content().tiles(in: size)
        expect(tiles.map(\.uuid) == ["uuid-1", "uuid-2"] && tiles.map(\.name) == ["left", "right"], "each display is drawn, under its name")
        expect(near(tiles.first?.frame, CGRect(x: 45.6, y: 37.2, width: 134.4, height: 75.6)),
               "the first where it is among them, in the middle of the picture: \(String(describing: tiles.first?.frame))")
        expect(near(tiles.last?.frame, CGRect(x: 180, y: 37.2, width: 134.4, height: 75.6)),
               "and the second beside it: \(String(describing: tiles.last?.frame))")
        expect(tiles.map(\.isMain) == [true, false], "the main display is marked")
        expect(tiles.map(\.isChosen) == [true, false] && tiles.map(\.hasDock) == [true, false], "as are the chosen one and the one with the Dock")
        expect(tiles.allSatisfy { !$0.standsIn }, "and no display stands in for the chosen one while it is connected")

        // A row too wide for that is drawn as wide as the picture has room for.
        let wide = (0..<3).map { display(UInt32($0 + 1), "d\($0)", x: CGFloat($0) * 2560, y: 0, w: 2560, h: 1440) }
        let row = content(displays: wide).tiles(in: size)
        let third: CGFloat = 316.0 / 3
        expect(near(row.first?.frame, CGRect(x: 22, y: 45.375, width: third, height: 59.25)),
               "a wide row reaches from margin to margin: \(String(describing: row.first?.frame))")
        expect(near(row.last?.frame, CGRect(x: 22 + 2 * third, y: 45.375, width: third, height: 59.25)),
               "all of it: \(String(describing: row.last?.frame))")

        // And a tall stack as tall.
        let stacked = [display(1, "top", x: 0, y: 0, w: 1920, h: 1080), display(2, "bottom", x: 0, y: 1080, w: 1920, h: 1080)]
        let stack = content(displays: stacked).tiles(in: size)
        let narrow: CGFloat = 1920.0 * 118 / 2160
        expect(near(stack.first?.frame, CGRect(x: 180 - narrow / 2, y: 16, width: narrow, height: 59)),
               "a tall stack reaches from the top margin: \(String(describing: stack.first?.frame))")
        expect(near(stack.last?.frame, CGRect(x: 180 - narrow / 2, y: 75, width: narrow, height: 59)),
               "to the bottom one: \(String(describing: stack.last?.frame))")

        // Displays above and to the left of the main one, which are at less than nothing.
        let under = content(displays: laptopUnderExternal.displays).tiles(in: size)
        let scale: CGFloat = 118.0 / 2422
        expect(near(under.last?.frame, CGRect(x: 180 - 1280 * scale, y: 16, width: 2560 * scale, height: 1440 * scale)),
               "a display above and to the left of the main one is drawn there: \(String(describing: under.last?.frame))")
        expect(near(under.first?.frame, CGRect(x: 180 - 1280 * scale + 524 * scale, y: 16 + 1440 * scale, width: 1512 * scale, height: 982 * scale)),
               "with the main one below it, as far in as it is: \(String(describing: under.first?.frame))")

        // In a picture of another size.
        let small = content().tiles(in: CGSize(width: 200, height: 100))
        let fit: CGFloat = 156.0 / 3840
        expect(near(small.first?.frame, CGRect(x: 22, y: 50 - 540 * fit, width: 1920 * fit, height: 1080 * fit)),
               "the picture may be of any size: \(String(describing: small.first?.frame))")
        expect(nothing.tiles(in: size).isEmpty, "and with no display nothing is drawn")

        // Which display is chosen, and which has the Dock.
        let apart = content(chosen: "uuid-2", dock: "uuid-1").tiles(in: size)
        expect(apart.map(\.isChosen) == [false, true] && apart.map(\.hasDock) == [true, false],
               "the chosen display and the one the Dock is on need not be the same")
        expect(apart.allSatisfy { !$0.standsIn }, "which makes neither of them a stand-in")
        let lost = content(chosen: "uuid-2", dock: nil).tiles(in: size)
        expect(lost.map(\.hasDock) == [false, false] && lost.map(\.isChosen) == [false, true], "a Dock that cannot be found is drawn nowhere")
        let unchosen = content(chosen: nil, dock: "uuid-2").tiles(in: size)
        expect(unchosen.map(\.isChosen) == [false, false] && unchosen.map(\.hasDock) == [false, true], "and with no display chosen none is marked")

        // The chosen display unplugged: the Dock is held where it is.
        let held = content(chosen: nil, disconnected: "Studio", dock: "uuid-2").tiles(in: size)
        expect(held.map(\.standsIn) == [false, true] && held.map(\.hasDock) == [false, true] && held.map(\.isChosen) == [false, false],
               "while the chosen display is unplugged, the display with the Dock stands in for it")
        expect(content(lock: false, chosen: nil, disconnected: "Studio", dock: "uuid-2").tiles(in: size).allSatisfy { !$0.standsIn },
               "unless the lock is off, when the Dock is held nowhere")
        expect(content(chosen: nil, disconnected: "Studio", dock: nil).tiles(in: size).allSatisfy { !$0.standsIn },
               "or the Dock cannot be found")
        expect(content(lock: false, chosen: "uuid-1", dock: "uuid-1").tiles(in: size).allSatisfy { !$0.standsIn },
               "and with the lock off and nothing unplugged there is no stand-in either")

        // Which display is at a point.
        let shown = content()
        expect(shown.display(at: CGPoint(x: 100, y: 75), in: size) == "uuid-1", "a point on the first display is on it")
        expect(shown.display(at: CGPoint(x: 250, y: 75), in: size) == "uuid-2", "and one on the second on that")
        expect(shown.display(at: CGPoint(x: 180, y: 75), in: size) == "uuid-2" && shown.display(at: CGPoint(x: 179.9, y: 75), in: size) == "uuid-1",
               "where they meet, a point belongs to one of them")
        expect(shown.display(at: CGPoint(x: 30, y: 75), in: size) == nil && shown.display(at: CGPoint(x: 100, y: 20), in: size) == nil
            && shown.display(at: CGPoint(x: 330, y: 75), in: size) == nil && shown.display(at: CGPoint(x: 100, y: 120), in: size) == nil,
               "and one beside, above or below them to none")
        expect(shown.display(at: CGPoint(x: 100, y: 50), in: CGSize(width: 200, height: 100)) == "uuid-2",
               "in a picture of another size the displays are elsewhere")
        expect(nothing.display(at: CGPoint(x: 100, y: 75), in: size) == nil, "with no display there is none to be at a point")
    }

    // MARK: Snapping

    expect(content().modifierEntries == [.plain("Shift (⇧)", .snapWhileHolding(.shift)), .plain("Control (⌃)", .snapWhileHolding(.control)),
                                         .plain("Command (⌘)", .snapWhileHolding(.command))], "the keys to snap with are listed")
    expect(content().modifierIndex == 0 && content(modifier: .control).modifierIndex == 1 && content(modifier: .command).modifierIndex == 2,
           "with the one in use shown as chosen")

    // The apps whose windows are left alone.
    expect(content().excludedApps.isEmpty, "to begin with no app is left alone")
    expect(content(excluded: [terminal, editor, browser]).excludedApps == [browser, editor, terminal],
           "the apps left alone are listed by name, whatever case it is in")
    let twin = ExcludedApp(id: "com.example.another", name: "Editor")
    expect(content(excluded: [editor, twin, editor]).excludedApps == [twin, editor],
           "an app listed twice is listed once, and apps of one name in the order of their identifiers")
    let renamed = ExcludedApp(id: editor.id, name: "Zed")
    expect(content(excluded: [editor, browser], running: [terminal, renamed]).excludedApps == [browser, renamed],
           "an app is known by its identifier, and listed under the name it has now if it is open")
    expect(content(excluded: [editor], running: [terminal]).excludedApps == [editor], "and under the name it had if it is not")

    // The apps that can be added to them.
    expect(content().addEntries == [.note("No Other Apps Are Open")], "with no app open there is none to add")
    expect(content(running: [terminal, editor, browser]).addEntries
        == [.plain("browser", .toggleExclusion(browser)), .plain("Editor", .toggleExclusion(editor)),
            .plain("Terminal", .toggleExclusion(terminal))], "the apps that are open can be added, listed by name")
    expect(content(excluded: [editor], running: [terminal, editor]).addEntries == [.plain("Terminal", .toggleExclusion(terminal))],
           "but for the ones left alone already")
    expect(content(excluded: [editor], running: [renamed]).addEntries == [.note("No Other Apps Are Open")],
           "under whatever name, which leaves none if no other is open")
    expect(content(running: [editor, twin, editor]).addEntries
        == [.plain("Editor", .toggleExclusion(twin)), .plain("Editor", .toggleExclusion(editor))],
           "an app open twice is offered once, and apps of one name in the order of their identifiers")

    // MARK: Each display's layout

    do {
        let rows = content().zoneRows
        expect(rows.map(\.title) == ["left (Main):", "right:"], "each display has a row, under its name: \(rows.map(\.title))")
        expect(rows.map(\.previewSize) == [CGSize(width: 71, height: 40), CGSize(width: 71, height: 40)], "with room for a picture in its shape")
        expect(rows.map(\.layout) == [.halves, ZoneLayout.none] && rows.map(\.index) == [1, 0], "of the layout it uses")
        expect(rows.first?.entries == [.plain("None", .useLayout("none", onDisplay: "uuid-1")),
                                       .plain("Halves", .useLayout("halves", onDisplay: "uuid-1"))],
               "and the layouts to choose from, each for that display: \(String(describing: rows.first?.entries))")
        expect(rows.last?.entries == [.plain("None", .useLayout("none", onDisplay: "uuid-2")),
                                      .plain("Halves", .useLayout("halves", onDisplay: "uuid-2"))], "and for no other")

        let unknown = content(ids: ["uuid-1": "gone"]).zoneRows
        expect(unknown.map(\.index) == [nil, nil] && unknown.map(\.layout) == [ZoneLayout.none, ZoneLayout.none],
               "a display with no layout, or one that is not among them, is shown with none")
        expect(unknown.first?.entries.count == 2, "and still offered them all")

        // A layout someone made, called what a preset is called.
        let mine = ZoneLayout(id: "mine", name: "Halves", zones: [CGRect(x: 0, y: 0, width: 1, height: 1)])
        let named = content(displays: [left], layouts: [.halves, mine], ids: ["uuid-1": "mine"]).zoneRows
        expect(named.first?.index == 1 && named.first?.layout == mine, "layouts are told apart by what they are, not what they are called")
        expect(named.first?.entries == [.plain("Halves", .useLayout("halves", onDisplay: "uuid-1")),
                                        .plain("Halves", .useLayout("mine", onDisplay: "uuid-1"))], "and both are offered")
        expect(content(displays: []).zoneRows.isEmpty, "with no display there are no rows")

        // The shape of the picture.
        expect(SettingsContent.previewRoom == CGSize(width: 72, height: 40), "the room there is for the picture of a layout")
        expect(SettingsContent.previewSize(for: CGSize(width: 1920, height: 1080)) == CGSize(width: 71, height: 40),
               "an ordinary display's picture is as tall as there is room for")
        expect(SettingsContent.previewSize(for: CGSize(width: 1200, height: 1920)) == CGSize(width: 25, height: 40),
               "as is that of one turned on its side, which is narrow")
        expect(SettingsContent.previewSize(for: CGSize(width: 3440, height: 1440)) == CGSize(width: 72, height: 30),
               "an ultrawide's is as wide as there is room for, and lower")
        expect(SettingsContent.previewSize(for: CGSize(width: 5120, height: 1440)) == CGSize(width: 72, height: 20), "the wider the lower")
        expect(SettingsContent.previewSize(for: CGSize(width: 72, height: 40)) == CGSize(width: 72, height: 40), "a display of just that shape fills it")
        for odd in [CGSize(width: 0, height: 1080), CGSize(width: 1920, height: 0), CGSize.zero, CGSize(width: -1920, height: 1080),
                    CGSize(width: 1920, height: -1080)] {
            expect(SettingsContent.previewSize(for: odd) == CGSize(width: 72, height: 40), "a display of no size has a picture all the same: \(odd)")
        }
    }

    // MARK: Space around the zones

    do {
        let none = content()
        expect(none.gapText == "0 pt" && none.marginText == "0 pt",
               "the space between zones and at the edges of the screen is said in points, and starts as none: \(none.gapText)")
        let spaced = content(spacing: ZoneSpacing(gap: 8, margin: 24))
        expect(spaced.gapText == "8 pt" && spaced.marginText == "24 pt", "each says what is in use: \(spaced.gapText), \(spaced.marginText)")
        let ends = content(spacing: ZoneSpacing(gap: 1, margin: 32))
        expect(ends.gapText == "1 pt" && ends.marginText == "32 pt", "from a single point to the most there may be")
        expect(SettingsContent.spaceText(ZoneSpacing.limit) == "32 pt" && SettingsContent.spaceText(7) == "7 pt" && SettingsContent.spaceText(0) == "0 pt",
               "any amount is said the same way")
        expect(spaced != none && spaced != content(spacing: ZoneSpacing(gap: 8, margin: 23)) && spaced == content(spacing: ZoneSpacing(gap: 8, margin: 24)),
               "and what the window shows differs by either amount")
        Words.table = ["%1 pt": "%1 Punkte"]
        expect(spaced.gapText == "8 Punkte" && spaced.marginText == "24 Punkte", "in another language it is said as that language says it")
        Words.table = [:]
    }

    // MARK: How often to look for a newer version

    do {
        let never = content()
        expect(never.frequencyEntries == [.plain("Daily", .setUpdateFrequency(.daily)), .plain("Weekly", .setUpdateFrequency(.weekly)),
                                          .plain("Monthly", .setUpdateFrequency(.monthly)), .plain("Never", .setUpdateFrequency(.never))],
               "how often to look for a newer version can be chosen, each line asking for what it says: \(never.frequencyEntries)")
        expect(never.updateFrequency == .never && never.frequencyIndex == 3, "never, where that was chosen, is the last of them")
        for (index, frequency) in UpdateFrequency.allCases.enumerated() {
            let chosen = content(frequency: frequency)
            expect(chosen.updateFrequency == frequency && chosen.frequencyIndex == index && chosen.frequencyEntries == never.frequencyEntries,
                   "\(frequency) shows as the one chosen, among the same lines")
        }
        expect(content(frequency: .weekly) != never && content(frequency: .weekly) != content(frequency: .monthly)
            && content(frequency: .weekly) == content(frequency: .weekly), "and what the window shows differs by it")
        Words.table = ["Daily": "Täglich", "Never": "Nie"]
        expect(never.frequencyEntries.map(\.title) == ["Täglich", "Weekly", "Monthly", "Nie"], "the lines are in the language of the moment")
        Words.table = [:]
    }

    // MARK: About Doc Lock

    do {
        expect(thisCopy.versionText == "Version 2.0 (3)", "the pane says which Doc Lock this is: \(thisCopy.versionText)")
        expect(AboutContent(version: "10.4.1", build: "88", copyright: nil).versionText == "Version 10.4.1 (88)",
               "the version first and then the build, whatever they are")
        expect(thisCopy.copyright == "Copyright © 2026 Byte Alliance", "and whose it is, as it was told")

        expect(thisCopy.words == "Support: support@bytealliance.com\nGitHub: github.com/byte-alliance-com/doc-lock\nLicensed under the Apache License 2.0",
               "then where to write for help, where Doc Lock is on GitHub and what it is licensed under, a paragraph to a line: \(thisCopy.words)")
        expect(!thisCopy.words.contains("Keeps the Dock"), "and nothing of what Doc Lock is for, which whoever has it knows")
        /// The words each link is on.
        func linked(_ about: AboutContent) -> [String] {
            about.links.map { (about.words as NSString).substring(with: $0.range) }
        }
        expect(linked(thisCopy) == ["support@bytealliance.com", "github.com/byte-alliance-com/doc-lock", "Apache License 2.0"],
               "the two addresses and the name of the licence are links: \(linked(thisCopy))")
        expect(thisCopy.links.map(\.place) == [.support, .repository, .licence],
               "to support, to Doc Lock's page on GitHub and to the licence, in the order they are said: \(thisCopy.links.map(\.place))")
        expect(AboutPlace.allCases == [.support, .repository, .licence], "which are the only three places the pane leads to")
        expect(AboutPlace.allCases.map(\.url.absoluteString)
            == ["mailto:support@bytealliance.com", "https://github.com/byte-alliance-com/doc-lock", "https://www.apache.org/licenses/LICENSE-2.0"],
               "a message to support, the page on GitHub, and the licence in full: \(AboutPlace.allCases.map(\.url))")
        expect(AboutPlace.support.url.absoluteString == "mailto:" + AboutContent.supportEmail, "the message goes to the address that is shown")
        expect(AboutPlace.repository.url.absoluteString == "https://" + AboutContent.repository && AboutPlace.repository.url.host == "github.com",
               "and the page that opens is the one that is named, at a secure address")
        expect(thisCopy.links[0].range == NSRange(location: "Support: ".utf16.count, length: "support@bytealliance.com".utf16.count)
            && thisCopy.links[1].range == NSRange(location: "Support: support@bytealliance.com\nGitHub: ".utf16.count,
                                                  length: "github.com/byte-alliance-com/doc-lock".utf16.count)
            && thisCopy.links[2].range == NSRange(location: thisCopy.words.utf16.count - 18, length: 18),
               "each where its words are among the rest, counted as AppKit counts: \(thisCopy.links.map(\.range))")
        let other = AboutContent(version: "1.0", build: "1", copyright: nil)
        expect(other.words == thisCopy.words && other.links == thisCopy.links && other != thisCopy,
               "the same words and links whichever version this is")

        // Another language puts the addresses and the licence where it likes.
        Words.table = ["Support: %1": "Write to %1 for help", "GitHub: %1": "The code is at %1, on GitHub",
                       "Licensed under the %1": "%1 licensed", "Apache License 2.0": "Apache 2.0", "Version %1 (%2)": "Build %2 of %1"]
        expect(thisCopy.words == "Write to support@bytealliance.com for help\nThe code is at github.com/byte-alliance-com/doc-lock, on GitHub\nApache 2.0 licensed",
               "in another language the words are that language's: \(thisCopy.words)")
        expect(linked(thisCopy) == ["support@bytealliance.com", "github.com/byte-alliance-com/doc-lock", "Apache 2.0"],
               "and the links are where it puts them: \(linked(thisCopy))")
        expect(thisCopy.links[1].range.location == "Write to support@bytealliance.com for help\nThe code is at ".utf16.count
            && thisCopy.links[2].range.location == thisCopy.words.utf16.count - "Apache 2.0 licensed".utf16.count,
               "in the middle of a line, and at its start as well as at its end")
        expect(thisCopy.links.map(\.place) == [.support, .repository, .licence], "leading where they did")
        expect(thisCopy.versionText == "Build 3 of 2.0", "the version and the build are said in its order too")

        // A link is only on words that are there.
        Words.table = ["Support: %1": "Write to us"]
        expect(thisCopy.links.map(\.place) == [.repository, .licence]
            && linked(thisCopy) == ["github.com/byte-alliance-com/doc-lock", "Apache License 2.0"],
               "an address that is not among the words is no link: \(thisCopy.links)")
        Words.table = ["GitHub: %1": "On GitHub"]
        expect(thisCopy.links.map(\.place) == [.support, .licence] && linked(thisCopy) == ["support@bytealliance.com", "Apache License 2.0"],
               "nor is a page whose address is not: \(thisCopy.links)")
        Words.table = ["Licensed under the %1": "Licensed"]
        expect(thisCopy.links.map(\.place) == [.support, .repository]
            && linked(thisCopy) == ["support@bytealliance.com", "github.com/byte-alliance-com/doc-lock"],
               "nor is a licence that is not named")
        Words.table = ["Support: %1": "Write to us", "GitHub: %1": "On GitHub", "Licensed under the %1": "Licensed"]
        expect(thisCopy.links.isEmpty, "and with none of them there are no links")
        Words.table = [:]
    }

    // MARK: The window as things stand

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let store = ZoneLayoutStore(defaults: scratchDefaults())
        store.choose("thirds", forDisplay: right.uuid)
        bench.preferences.snapModifier = .command
        bench.k.start()
        func updates(feed: Bool) -> UpdateChecker {
            UpdateChecker(feed: feed ? UpdateFeed(latest: "https://example.com/latest", page: "https://example.com/releases") : nil,
                          current: Version("2.0"), preferences: bench.preferences, fetch: { _, _ in },
                          now: { Date(timeIntervalSinceReferenceDate: 800_000_000) })
        }
        func live(feed: Bool = false, running: [ExcludedApp] = [], login: Bool = false, about: AboutContent = thisCopy) -> SettingsContent {
            SettingsContent(keeper: bench.k, preferences: bench.preferences, layouts: store, updates: updates(feed: feed),
                            runningApps: running, launchAtLogin: login, about: about)
        }

        let first = live(running: [editor], login: true)
        expect(first.launchAtLogin && !first.offersUpdates && first.updateFrequency == .daily,
               "the window says what starts with the Mac, and built with nowhere to ask, offers no updates")
        expect(first.lockEnabled && first.displays == [left, right] && first.chosenUUID == left.uuid && first.disconnectedName == nil,
               "which display keeps the Dock")
        expect(first.dockUUID == left.uuid && first.dockEdge == .bottom && first.statusText == "Dock is locked to “left”",
               "where the Dock is, and how things stand")
        expect(first.snapEnabled && first.snapModifier == .command, "whether windows snap, and with which key")
        expect(!first.otherButtonToggles && !first.pointerDisplayOnly && first.restoresSize && first.putsWindowsBack,
               "snapping behaves as it does to begin with")
        expect(first.excluded.isEmpty && first.runningApps == [editor], "no app is left alone, and the open ones are known")
        expect(first.layouts == store.all, "the layouts are listed")
        expect(first.layoutIDs == [left.uuid: "halves", right.uuid: "thirds"], "with the one each display uses: \(first.layoutIDs)")
        expect(first.spacing == .none, "and there is no space around the zones")
        expect(first.about == thisCopy, "and which Doc Lock this is, as it was told")
        let older = AboutContent(version: "1.1", build: "2", copyright: nil)
        expect(live(about: older).about == older && live(about: older) != live(), "whichever it is")
        expect(!live().launchAtLogin, "what does not start with the Mac is shown as not doing")

        // Each thing by itself.
        bench.preferences.updateFrequency = .weekly
        expect(live(feed: true).offersUpdates && live(feed: true).updateFrequency == .weekly && !live().offersUpdates,
               "where there is somewhere to ask, updates are offered, and how often Doc Lock looks for them is shown")
        expect(live().updateFrequency == .weekly, "as it is where there is not, though nothing shows it there")
        bench.preferences.updateFrequency = .never
        expect(live(feed: true).offersUpdates && live(feed: true).updateFrequency == .never, "never, if that is what was chosen")
        bench.preferences.otherButtonToggles = true
        expect(live().otherButtonToggles && !live().pointerDisplayOnly, "the other mouse button is one setting")
        bench.preferences.otherButtonToggles = false
        bench.preferences.pointerDisplayOnly = true
        expect(!live().otherButtonToggles && live().pointerDisplayOnly, "where the zones are drawn another")
        bench.preferences.restoresSize = false
        expect(!live().restoresSize && live().putsWindowsBack, "giving sizes back is one")
        bench.preferences.restoresSize = true
        bench.preferences.putsWindowsBack = false
        expect(live().restoresSize && !live().putsWindowsBack, "putting windows back another")
        bench.preferences.snapEnabled = false
        expect(!live().snapEnabled && live().lockEnabled, "snapping can be off with the lock on")
        bench.preferences.snapEnabled = true
        bench.preferences.zoneSpacing = ZoneSpacing(gap: 8, margin: 16)
        bench.preferences.snapExclusions = [terminal]
        expect(live().spacing == ZoneSpacing(gap: 8, margin: 16) && live().excluded == [terminal] && live().runningApps.isEmpty,
               "the space and the apps left alone are as they were chosen")

        // The Dock somewhere else, at another edge.
        bench.mac.dockDisplay = right
        bench.mac.dockEdge = .left
        bench.k.refresh()
        expect(live().dockUUID == right.uuid && live().chosenUUID == left.uuid && live().dockEdge == .left,
               "a Dock that has got away is shown where it is, at the edge it is kept at")
        expect(live().statusText == bench.k.statusText && live().statusText.hasPrefix("Dock is on “right”"),
               "and the window says so as the menu does: \(live().statusText)")

        // The chosen display unplugged, the lock off, and no access.
        bench.preferences.lockEnabled = false
        bench.preferences.anchorUUID = "uuid-9"
        bench.preferences.anchorName = "Studio"
        bench.k.refresh()
        let changed = live()
        expect(!changed.lockEnabled && changed.chosenUUID == nil && changed.disconnectedName == "Studio",
               "a chosen display that is unplugged is known by its name, and the lock shown as off")
        expect(changed.dockIndex == 2 && changed.dockEntries.last == .note("Studio (Disconnected)"), "and listed where it cannot be chosen")
        bench.mac.trusted = false
        bench.k.refresh()
        expect(live().dockUUID == nil && live().statusText == "Accessibility access is needed",
               "without access the Dock cannot be found, and the window says what is needed")
    }
}

private extension MenuEntry {
    var title: String? {
        switch self {
        case .command(let title, _, _, _), .note(let title): return title
        case .separator: return nil
        }
    }
}
