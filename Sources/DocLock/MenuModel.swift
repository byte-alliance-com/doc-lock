// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// What the menu bar menu says, with no dependency on a real menu, so it can
// be tested as plain values (see Tests/MenuTests.swift). MenuRenderer.swift
// turns it into a real one. The menu has only what is wanted often. Every
// other setting is in the Settings window, and so is what there is to say
// about Doc Lock itself: see SettingsModel.swift.

import CoreGraphics
import Foundation

/// Something the person asks for, from the menu or in the Settings window.
enum Command: Equatable {
    case setUpAccessibility
    /// Show the newer version that was found, and what is new in it.
    case showUpdate
    /// Fetch the newest version and put it in place.
    case updateNow
    case toggleLock
    /// Keep the Dock on the display with this UUID.
    case keepDock(onDisplay: String)
    case toggleSnap
    case snapWhileHolding(SnapModifier)
    /// Use the layout with this id on the display with this UUID.
    case useLayout(String, onDisplay: String)
    case editZones
    case toggleOtherButton
    /// Draw the zones on the pointer's display only, or on every display.
    case showZonesOnPointerDisplayOnly(Bool)
    /// Leave this many points between zones, or at the edges of the screen.
    case setGap(CGFloat)
    case setMargin(CGFloat)
    case toggleRestoreSize
    case togglePutBack
    /// Leave this app's windows alone, or stop leaving them alone.
    case toggleExclusion(ExcludedApp)
    case toggleLaunchAtLogin
    /// Look for a newer version this often, unasked.
    case setUpdateFrequency(UpdateFrequency)
    case checkForUpdates
    case copyDiagnostics
    /// Open the Settings window.
    case showSettings
    /// Go where a link in the About pane of the Settings window leads.
    case follow(AboutPlace)
    case quit
}

/// One line of a menu: of the menu bar menu, or of a menu that a button in
/// the Settings window opens.
enum MenuEntry: Equatable {
    case separator
    /// Words that cannot be chosen.
    case note(String)
    case command(String, Command, checked: Bool, key: String)

    /// A command with no tick and no key.
    static func plain(_ title: String, _ command: Command) -> MenuEntry {
        .command(title, command, checked: false, key: "")
    }

    /// A command that is ticked while what it stands for is so.
    static func option(_ title: String, _ command: Command, checked: Bool) -> MenuEntry {
        .command(title, command, checked: checked, key: "")
    }
}

/// Everything the menu shows.
struct MenuContent {
    /// The first line: how things stand.
    let statusText: String
    /// Whether to offer the window that asks for Accessibility access.
    let offersAccessibilitySetup: Bool
    /// A newer version that has been found, as it is written.
    let newerVersion: String?
    /// Whether this copy of Doc Lock can put a newer one in its own place.
    let canUpdate: Bool
    let lockEnabled: Bool
    let snapEnabled: Bool
    /// Whether looking for a newer version is offered at all.
    let offersUpdates: Bool

    var entries: [MenuEntry] {
        var entries: [MenuEntry] = [.note(statusText)]
        if offersAccessibilitySetup {
            entries.append(.plain(say("Set Up Accessibility Access…"), .setUpAccessibility))
        }
        if let newerVersion {
            entries.append(.plain(say("Doc Lock %1 Is Available…", newerVersion), .showUpdate))
            if canUpdate { entries.append(.plain(say("Update Now"), .updateNow)) }
        }
        entries += [
            .separator,
            .option(say("Lock Dock"), .toggleLock, checked: lockEnabled),
            .option(say("Snap Windows to Zones"), .toggleSnap, checked: snapEnabled),
            .separator,
            .command(say("Settings…"), .showSettings, checked: false, key: ","),
        ]
        if offersUpdates { entries.append(.plain(say("Check for Updates…"), .checkForUpdates)) }
        entries += [
            .separator,
            .command(say("Quit"), .quit, checked: false, key: "q"),
        ]
        return entries
    }
}

extension MenuContent {
    /// The menu as things stand.
    init(keeper: DockKeeper, preferences: Preferences, updates: UpdateChecker, canUpdate: Bool) {
        statusText = keeper.statusText
        offersAccessibilitySetup = keeper.needsAccessibilitySettings
        newerVersion = updates.newer?.description
        self.canUpdate = canUpdate
        lockEnabled = preferences.lockEnabled
        snapEnabled = preferences.snapEnabled
        offersUpdates = updates.isOffered
    }
}
