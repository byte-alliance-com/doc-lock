// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for what the menu bar menu says, as plain values. What the Settings
// window says is in Tests/SettingsTests.swift.

import CoreGraphics
import Foundation

func runMenuTests() {
    let left = sideBySide["left"], right = sideBySide["right"]

    func content(status: String = "Status", offers: Bool = false, newer: String? = nil, canUpdate: Bool = false, lock: Bool = true,
                 snap: Bool = true, updates: Bool = false) -> MenuContent {
        MenuContent(statusText: status, offersAccessibilitySetup: offers, newerVersion: newer, canUpdate: canUpdate,
                    lockEnabled: lock, snapEnabled: snap, offersUpdates: updates)
    }

    expect(MenuEntry.plain("A", .quit) == .command("A", .quit, checked: false, key: ""), "a plain command has no tick or key")
    expect(MenuEntry.option("A", .quit, checked: true) == .command("A", .quit, checked: true, key: ""), "an option may be ticked")

    // Everything as it is to begin with: how things stand, the two switches
    // that are wanted often, and the ways to the rest.
    let usual: [MenuEntry] = [
        .note("Status"),
        .separator,
        .option("Lock Dock", .toggleLock, checked: true),
        .option("Snap Windows to Zones", .toggleSnap, checked: true),
        .separator,
        .command("Settings…", .showSettings, checked: false, key: ","),
        .separator,
        .command("Quit", .quit, checked: false, key: "q"),
    ]
    expect(content().entries == usual, "the menu as it is to begin with: \(content().entries)")
    expect(content(status: "Dock is locked to “left”").entries.first == .note("Dock is locked to “left”"),
           "its first line says how things stand")

    // What changes with the state of things.
    let offering = content(offers: true).entries
    expect(Array(offering.prefix(3)) == [.note("Status"), .plain("Set Up Accessibility Access…", .setUpAccessibility), .separator],
           "when access is missing the way to set it up is offered")
    expect(Array(offering.dropFirst(2)) == Array(usual.dropFirst(1)), "and the rest is as usual")
    let newer = content(newer: "2.1").entries
    expect(Array(newer.prefix(3)) == [.note("Status"), .plain("Doc Lock 2.1 Is Available…", .showUpdate), .separator],
           "a newer version that was found is offered at the top")
    expect(Array(newer.dropFirst(2)) == Array(usual.dropFirst(1)), "above the usual")
    let installable = content(newer: "2.1", canUpdate: true).entries
    expect(Array(installable.prefix(4)) == [.note("Status"), .plain("Doc Lock 2.1 Is Available…", .showUpdate),
                                           .plain("Update Now", .updateNow), .separator],
           "and with it, where this copy can do that, putting it in place there and then")
    expect(Array(installable.dropFirst(3)) == Array(usual.dropFirst(1)), "above the usual as well")
    expect(content(canUpdate: true).entries == usual, "with nothing newer found there is nothing to put in place")
    expect(Array(content(offers: true, newer: "2.1").entries.prefix(3))
        == [.note("Status"), .plain("Set Up Accessibility Access…", .setUpAccessibility),
            .plain("Doc Lock 2.1 Is Available…", .showUpdate)], "both may be offered at once")

    expect(content(lock: false).entries[2] == .option("Lock Dock", .toggleLock, checked: false), "the lock's tick follows the lock")
    expect(content(snap: false).entries[3] == .option("Snap Windows to Zones", .toggleSnap, checked: false),
           "and the tick for snapping follows snapping")
    expect(content(lock: false, snap: false).entries.count == usual.count, "switched off, they are still there to be switched on")

    // Looking for a newer version, where the app was built with a place to ask.
    let asking = content(updates: true).entries
    expect(Array(asking[5...6]) == [.command("Settings…", .showSettings, checked: false, key: ","),
                                   .plain("Check for Updates…", .checkForUpdates)],
           "looking for a newer version is offered after the settings: \(asking[5...6])")
    expect(asking.count == usual.count + 1 && Array(asking.suffix(2)) == Array(usual.suffix(2)), "as one more line")
    expect(!usual.contains(.plain("Check for Updates…", .checkForUpdates)), "and not offered at all where there is nowhere to ask")

    // Nothing but what is wanted often: every other setting is in the
    // Settings window.
    let fullest = content(offers: true, newer: "2.1", canUpdate: true, updates: true).entries
    expect(fullest.count == 12, "at its fullest the menu has twelve lines: \(fullest.count)")
    expect(fullest.filter { $0 == .separator }.count == 3, "in four groups")
    // What there is to say about Doc Lock itself is in the Settings window
    // as well, in the last of its panes.
    expect(fullest.allSatisfy { entry in
        if case .command(let title, _, _, _) = entry { return !title.contains("About") }
        return true
    }, "and none of them is about Doc Lock itself")

    // MARK: The menu as things stand

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        bench.k.start()
        func updates(feed: Bool) -> UpdateChecker {
            UpdateChecker(feed: feed ? UpdateFeed(latest: "https://example.com/latest", page: "https://example.com/releases") : nil,
                          current: Version("2.0"), preferences: bench.preferences, fetch: { _, _ in },
                          now: { Date(timeIntervalSinceReferenceDate: 800_000_000) })
        }

        let live = MenuContent(keeper: bench.k, preferences: bench.preferences, updates: updates(feed: false), canUpdate: false)
        expect(live.statusText == "Dock is locked to “left”" && !live.offersAccessibilitySetup, "the menu says how things stand")
        expect(live.lockEnabled && live.snapEnabled, "and what is switched on")
        expect(!live.offersUpdates && live.newerVersion == nil && !live.canUpdate, "built with nowhere to ask, it offers no updates")

        bench.preferences.lockEnabled = false
        bench.preferences.snapEnabled = false
        bench.preferences.availableVersion = "2.1"
        bench.mac.trusted = false
        bench.k.refresh()
        let changed = MenuContent(keeper: bench.k, preferences: bench.preferences, updates: updates(feed: true), canUpdate: true)
        expect(changed.statusText == "Accessibility access is needed" && changed.offersAccessibilitySetup,
               "without access the menu offers the way to set it up")
        expect(!changed.lockEnabled && !changed.snapEnabled, "what is switched off is shown as off")
        expect(changed.offersUpdates && changed.newerVersion == "2.1" && changed.canUpdate,
               "and where there is somewhere to ask, updates are offered, with the newer version that was found")

        // Each switch by itself.
        bench.preferences.lockEnabled = true
        let locked = MenuContent(keeper: bench.k, preferences: bench.preferences, updates: updates(feed: true), canUpdate: false)
        expect(locked.lockEnabled && !locked.snapEnabled && !locked.canUpdate, "the lock is one switch, snapping another")
        bench.preferences.lockEnabled = false
        bench.preferences.snapEnabled = true
        let snapping = MenuContent(keeper: bench.k, preferences: bench.preferences, updates: updates(feed: true), canUpdate: false)
        expect(!snapping.lockEnabled && snapping.snapEnabled, "either way round")
    }
}
