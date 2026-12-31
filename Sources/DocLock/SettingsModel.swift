// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// What the Settings window shows, with no dependency on a real window, so it
// can be tested as plain values (see Tests/SettingsTests.swift).
// SettingsWindow.swift turns it into a real one.

import CoreGraphics
import Foundation

/// A pane of the Settings window. The last of them has no settings in it:
/// it says which Doc Lock this is.
enum SettingsPane: Int, CaseIterable {
    case general, dock, snapping, zones, about

    /// What it is called in the toolbar, and what the window is called while
    /// it shows.
    var title: String {
        switch self {
        case .general: return say("General")
        case .dock: return say("Dock")
        case .snapping: return say("Snapping")
        case .zones: return say("Zones")
        case .about: return say("About")
        }
    }
}

/// Somewhere the About pane leads. These are the places Doc Lock was built
/// to lead to from there, and there are no others.
enum AboutPlace: CaseIterable {
    /// A message to support, in the person's mail app.
    case support
    /// Doc Lock's page on GitHub, where its code and its releases are, in
    /// their browser.
    case repository
    /// The licence in full, in their browser.
    case licence

    var url: URL {
        switch self {
        case .support: return URL(string: "mailto:\(AboutContent.supportEmail)")!
        case .repository: return URL(string: "https://\(AboutContent.repository)")!
        case .licence: return URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!
        }
    }
}

/// Words of the About pane that lead somewhere when they are clicked.
struct AboutLink: Equatable {
    /// Which of the words they are, in UTF-16 units, as AppKit counts them.
    let range: NSRange
    /// Where they lead.
    let place: AboutPlace
}

/// What the About pane says: which Doc Lock this is, where to write for
/// help, where it is on GitHub and what it is licensed under.
struct AboutContent: Equatable {
    /// Where to write for help.
    static let supportEmail = "support@bytealliance.com"
    /// Where Doc Lock's code is kept and its releases are listed, as it is
    /// said: without the `https://` its address begins with. It is the
    /// repository that the addresses for updates in the Info.plist name.
    static let repository = "github.com/byte-alliance-com/doc-lock"

    /// The version and the build of this copy of Doc Lock, as its
    /// Info.plist has them.
    let version: String
    let build: String
    /// Whose it is, if the Info.plist says.
    let copyright: String?

    /// Which Doc Lock this is, as it goes under the name.
    var versionText: String {
        say("Version %1 (%2)", version, build)
    }

    /// What the licence is called.
    private var licence: String {
        say("Apache License 2.0")
    }

    /// The rest of what the pane says, a paragraph to a line: where to
    /// write for help, where Doc Lock is on GitHub, and what it is licensed
    /// under.
    var words: String {
        [
            say("Support: %1", Self.supportEmail),
            say("GitHub: %1", Self.repository),
            say("Licensed under the %1", licence),
        ].joined(separator: "\n")
    }

    /// The two addresses and the licence are links, wherever a language
    /// puts them among those words.
    var links: [AboutLink] {
        let words = self.words as NSString
        return [(Self.supportEmail, AboutPlace.support), (Self.repository, .repository), (licence, .licence)].compactMap { linked, place in
            let range = words.range(of: linked)
            return range.location == NSNotFound ? nil : AboutLink(range: range, place: place)
        }
    }
}

/// A display in the Dock pane's picture of them all.
struct DisplayTile: Equatable {
    let uuid: String
    let name: String
    /// Where it is drawn, in points from the top left of the picture.
    let frame: CGRect
    let isMain: Bool
    /// It is the display chosen to keep the Dock on.
    let isChosen: Bool
    /// The Dock is on it now.
    let hasDock: Bool
    /// The Dock is held on it while the chosen display is unplugged.
    let standsIn: Bool
}

/// A display and its layout, as the Zones pane lists them.
struct ZoneRow: Equatable {
    /// The display's name, as it goes before its layout.
    let title: String
    /// How large the picture of its layout is drawn, in the display's shape.
    let previewSize: CGSize
    /// The layout it uses.
    let layout: ZoneLayout
    /// The layouts to choose from, each as it is chosen for this display.
    let entries: [MenuEntry]
    /// Which of them it uses.
    let index: Int?
}

/// Everything the Settings window shows.
struct SettingsContent: Equatable {
    /// The size of the Dock pane's picture of the displays, in points.
    static let mapSize = CGSize(width: 360, height: 150)
    /// How far the displays in it stay from its edges.
    static let mapInset = CGSize(width: 22, height: 16)
    /// The most room a point of a display is given in it, which keeps a
    /// display that is by itself from filling it.
    static let mapScale: CGFloat = 0.07
    /// The most room the picture of one display's layout takes up, in points.
    static let previewRoom = CGSize(width: 72, height: 40)

    // General.
    let launchAtLogin: Bool
    /// Whether looking for a newer version is offered at all.
    let offersUpdates: Bool
    /// How often Doc Lock looks for one by itself.
    let updateFrequency: UpdateFrequency

    // The Dock.
    let lockEnabled: Bool
    let displays: [Display]
    /// The UUID of the display chosen to keep the Dock on, as it is
    /// connected now. Nil while it is unplugged, or if none was chosen.
    let chosenUUID: String?
    /// That display's name, while it is unplugged.
    let disconnectedName: String?
    /// The UUID of the display the Dock is on, if that is known.
    let dockUUID: String?
    /// The edge of the screen the Dock is kept at.
    let dockEdge: DockEdge
    /// How things stand with the Dock, as the first line of the menu has it.
    let statusText: String

    // Snapping.
    let snapEnabled: Bool
    let snapModifier: SnapModifier
    let otherButtonToggles: Bool
    let pointerDisplayOnly: Bool
    let restoresSize: Bool
    let putsWindowsBack: Bool
    /// The apps whose windows are left alone.
    let excluded: [ExcludedApp]
    /// The apps that are open now and have windows.
    let runningApps: [ExcludedApp]

    // Zones.
    let layouts: [ZoneLayout]
    /// The id of the layout each display uses, by the display's UUID.
    let layoutIDs: [String: String]
    let spacing: ZoneSpacing

    // About.
    let about: AboutContent

    // MARK: - General

    /// How often to look for a newer version, as the pop-up button lists
    /// the choices, and which of them is in force.
    var frequencyEntries: [MenuEntry] {
        UpdateFrequency.allCases.map { .plain($0.title, .setUpdateFrequency($0)) }
    }

    var frequencyIndex: Int? {
        UpdateFrequency.allCases.firstIndex(of: updateFrequency)
    }

    // MARK: - The Dock

    /// A display's name as it is listed, which says if it is the main one.
    private func title(of display: Display) -> String {
        display.isMain ? say("%1 (Main)", display.name) : display.name
    }

    /// The displays to keep the Dock on, as the pop-up button lists them.
    /// The chosen display is listed while it is unplugged too, last, where
    /// it cannot be chosen.
    var dockEntries: [MenuEntry] {
        var entries = displays.map { MenuEntry.plain(title(of: $0), .keepDock(onDisplay: $0.uuid)) }
        if let disconnectedName { entries.append(.note(say("%1 (Disconnected)", disconnectedName))) }
        return entries
    }

    /// Which of them is the chosen display, if one was chosen.
    var dockIndex: Int? {
        if disconnectedName != nil { return displays.count }
        return displays.firstIndex { $0.uuid == chosenUUID }
    }

    /// How to choose a display in the picture. With one display there is
    /// nothing to choose between, and nothing is said.
    var dockHint: String? {
        displays.count > 1 ? say("Click a display to keep the Dock there.") : nil
    }

    /// The displays as they are drawn in a picture of this size: each where
    /// it is among the others, all of them as large as fits, in the middle.
    func tiles(in size: CGSize) -> [DisplayTile] {
        let all = displays.reduce(CGRect.null) { $0.union($1.bounds) }
        let room = CGRect(origin: .zero, size: size).insetBy(dx: Self.mapInset.width, dy: Self.mapInset.height)
        let scale = min(room.width / all.width, room.height / all.height, Self.mapScale)
        let left = room.midX - all.width * scale / 2
        let top = room.midY - all.height * scale / 2
        return displays.map { display in
            let hasDock = display.uuid == dockUUID
            return DisplayTile(
                uuid: display.uuid, name: display.name,
                frame: CGRect(x: left + (display.bounds.minX - all.minX) * scale,
                              y: top + (display.bounds.minY - all.minY) * scale,
                              width: display.bounds.width * scale, height: display.bounds.height * scale),
                isMain: display.isMain, isChosen: display.uuid == chosenUUID, hasDock: hasDock,
                // Only a locked Dock is held anywhere.
                standsIn: hasDock && lockEnabled && disconnectedName != nil)
        }
    }

    /// The UUID of the display drawn at a point of that picture, if one is.
    func display(at point: CGPoint, in size: CGSize) -> String? {
        tiles(in: size).first { $0.frame.contains(point) }?.uuid
    }

    // MARK: - Snapping

    /// The keys to snap with, as the pop-up button lists them.
    var modifierEntries: [MenuEntry] {
        SnapModifier.allCases.map { .plain($0.title, .snapWhileHolding($0)) }
    }

    var modifierIndex: Int? {
        SnapModifier.allCases.firstIndex(of: snapModifier)
    }

    /// The apps whose windows are left alone, as they are listed: by name,
    /// whatever case it is in, each under the name it has now if it is open.
    var excludedApps: [ExcludedApp] {
        Self.inOrder(excluded.map { app in runningApps.first { $0.id == app.id } ?? app })
    }

    /// The apps that could join them: the lines of the menu the + button
    /// opens. Those are the apps that are open and not among them already.
    var addEntries: [MenuEntry] {
        let chosen = Set(excluded.map(\.id))
        let entries = Self.inOrder(runningApps.filter { !chosen.contains($0.id) })
            .map { MenuEntry.plain($0.name, .toggleExclusion($0)) }
        return entries.isEmpty ? [.note(say("No Other Apps Are Open"))] : entries
    }

    /// Apps in the order they are listed in, each of them once.
    private static func inOrder(_ apps: [ExcludedApp]) -> [ExcludedApp] {
        var seen = Set<String>()
        return apps.filter { seen.insert($0.id).inserted }
            .sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }

    // MARK: - Zones

    /// Each display with the layout it uses, and the layouts to choose from.
    var zoneRows: [ZoneRow] {
        displays.map { display in
            let index = layouts.firstIndex { $0.id == layoutIDs[display.uuid] }
            let name = title(of: display)
            return ZoneRow(title: say("%1:", name), previewSize: Self.previewSize(for: display.bounds.size),
                           layout: index.map { layouts[$0] } ?? ZoneLayout.none,
                           entries: layouts.map { .plain($0.title, .useLayout($0.id, onDisplay: display.uuid)) },
                           index: index)
        }
    }

    /// How large the picture of a display's layout is drawn: in the shape of
    /// the display, as large as there is room for.
    static func previewSize(for display: CGSize) -> CGSize {
        guard display.width > 0, display.height > 0 else { return previewRoom }
        let scale = min(previewRoom.width / display.width, previewRoom.height / display.height)
        return CGSize(width: (display.width * scale).rounded(), height: (display.height * scale).rounded())
    }

    /// The space left between zones, and at the edges of the screen, as
    /// each is said beside its slider.
    var gapText: String { Self.spaceText(spacing.gap) }
    var marginText: String { Self.spaceText(spacing.margin) }

    /// An amount of space as it is said, in points.
    static func spaceText(_ points: CGFloat) -> String {
        say("%1 pt", String(Int(points)))
    }
}

extension SettingsContent {
    /// The window as things stand.
    init(keeper: DockKeeper, preferences: Preferences, layouts: ZoneLayoutStore, updates: UpdateChecker,
         runningApps: [ExcludedApp], launchAtLogin: Bool, about: AboutContent) {
        self.launchAtLogin = launchAtLogin
        offersUpdates = updates.isOffered
        updateFrequency = preferences.updateFrequency

        lockEnabled = preferences.lockEnabled
        displays = keeper.mac.displays
        // The chosen display as it is connected now, which may be under
        // another UUID than the one it was chosen by.
        chosenUUID = keeper.chosenDisplay?.uuid
        disconnectedName = keeper.disconnectedName
        dockUUID = keeper.mac.dockDisplay?.uuid
        dockEdge = keeper.mac.dockEdge
        statusText = keeper.statusText

        snapEnabled = preferences.snapEnabled
        snapModifier = preferences.snapModifier
        otherButtonToggles = preferences.otherButtonToggles
        pointerDisplayOnly = preferences.pointerDisplayOnly
        restoresSize = preferences.restoresSize
        putsWindowsBack = preferences.putsWindowsBack
        excluded = preferences.snapExclusions
        self.runningApps = runningApps

        self.layouts = layouts.all
        var ids: [String: String] = [:]
        for display in displays {
            ids[display.uuid] = layouts.layout(forDisplay: display.uuid, bounds: display.bounds).id
        }
        layoutIDs = ids
        spacing = preferences.zoneSpacing

        self.about = about
    }
}
