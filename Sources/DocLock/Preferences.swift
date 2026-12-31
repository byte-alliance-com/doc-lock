// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import Foundation

// What is saved may have been written by something else, at any length. So
// text is measured in UTF-16 units, which is known of a string without going
// through it, as its number of characters is not. And nothing longer than
// Doc Lock saves is gone through at all.

extension String {
    /// The start of it: as many whole characters as come to so many UTF-16
    /// units at most.
    func cut(to length: Int) -> String {
        var units = 0
        return String(prefix { character in
            units += character.utf16.count
            return units <= length
        })
    }
}

extension UserDefaults {
    /// A string saved under a key, unless it is longer than Doc Lock saves
    /// there.
    func string(_ key: String, atMost length: Int) -> String? {
        string(forKey: key).flatMap { $0.utf16.count <= length ? $0 : nil }
    }

    /// What was saved under a key as JSON, unless there is nothing there, or
    /// it cannot be read, or there are more bytes of it than Doc Lock saves
    /// there.
    func saved<Saved: Decodable>(_ key: String, atMost bytes: Int) -> Saved? {
        guard let data = data(forKey: key), data.count <= bytes else { return nil }
        return try? JSONDecoder().decode(Saved.self, from: data)
    }
}

/// An app whose windows are left alone when dragged.
struct ExcludedApp: Codable, Equatable {
    /// How many are kept, and how long what is kept about one may be.
    static let most = 200
    static let longestID = 255
    static let longestName = 100
    /// More bytes than a list of that many of them ever comes to.
    static let longestSaved = 1 << 19

    /// Its bundle identifier.
    let id: String
    /// Its name when it was chosen, to list it by while it is not running.
    let name: String

    /// A saved list, less whatever Doc Lock could not have saved itself: an
    /// app with no identifier or an overlong one, or one listed before, and
    /// anything past the most that are kept. Names are cut to length. The
    /// defaults may have been written by something else.
    static func sound(_ saved: [ExcludedApp]) -> [ExcludedApp] {
        var seen = Set<String>()
        let kept = saved.filter { !$0.id.isEmpty && $0.id.utf16.count <= longestID && seen.insert($0.id).inserted }
        return kept.prefix(most).map { ExcludedApp(id: $0.id, name: $0.name.cut(to: longestName)) }
    }
}

/// What was written about a release, kept to be shown again.
struct SavedNotes: Codable, Equatable {
    /// More bytes than one ever comes to when it is saved: each of the
    /// UTF-16 units of its text may take six.
    static let longestSaved = 1 << 17

    /// The version it is about, as that is written.
    let version: String
    let text: String

    /// As Doc Lock would have saved it: with a version no longer than one
    /// can be, and no more text than is kept. The defaults may have been
    /// written by something else.
    var sound: SavedNotes? {
        version.utf16.count <= Version.longest ? SavedNotes(version: version, text: text.cut(to: Release.longestNotes)) : nil
    }
}

/// What the person has chosen, kept in the user defaults. Zone layouts are
/// kept by `ZoneLayoutStore`.
final class Preferences {
    private enum Key {
        static let lockEnabled = "lockEnabled"
        static let anchorUUID = "anchorDisplayUUID"
        static let anchorName = "anchorDisplayName"
        static let anchorIdentity = "anchorDisplayIdentity"
        static let anchorAliases = "anchorDisplayAliases"
        static let snapEnabled = "snapEnabled"
        static let snapModifier = "snapModifier"
        static let zoneGap = "zoneGap"
        static let zoneMargin = "zoneMargin"
        static let restoresSize = "restoreSizeOnUnsnap"
        static let putsWindowsBack = "putWindowsBack"
        static let pointerDisplayOnly = "zonesOnPointerDisplayOnly"
        static let otherButtonToggles = "otherMouseButtonTogglesZones"
        static let snapExclusions = "snapExclusions"
        static let updateFrequency = "updateFrequency"
        static let checksForUpdates = "checksForUpdates"
        static let lastUpdateCheck = "lastUpdateCheck"
        static let lastUpdateFailure = "lastUpdateFailure"
        static let updateFailures = "updateFailures"
        static let availableVersion = "availableVersion"
        static let releaseNotes = "releaseNotes"
        static let lastRunVersion = "lastRunVersion"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [Key.lockEnabled: true, Key.snapEnabled: true,
                                     Key.restoresSize: true, Key.putsWindowsBack: true])
    }

    /// Whether the Dock is held on its display.
    var lockEnabled: Bool {
        get { defaults.bool(forKey: Key.lockEnabled) }
        set { defaults.set(newValue, forKey: Key.lockEnabled) }
    }

    /// How long a display's UUID may be. Those macOS gives are 36 long.
    static let longestUUID = 64
    /// How much of a display's name is kept.
    static let longestName = 100
    /// More bytes than what a display says about itself ever comes to.
    static let longestIdentity = 256

    /// The display chosen to keep the Dock on. Stays the same across reboots
    /// and re-plugging.
    var anchorUUID: String? {
        get { defaults.string(Key.anchorUUID, atMost: Self.longestUUID) }
        set { defaults.set(newValue, forKey: Key.anchorUUID) }
    }

    /// That display's name when it was last seen, for when it is unplugged.
    var anchorName: String? {
        get { defaults.string(Key.anchorName, atMost: Self.longestName) }
        set { defaults.set(newValue?.cut(to: Self.longestName), forKey: Key.anchorName) }
    }

    /// What that display says about itself: its maker, model and serial
    /// number. Kept as JSON.
    var anchorIdentity: DisplayIdentity? {
        get { defaults.saved(Key.anchorIdentity, atMost: Self.longestIdentity) }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.anchorIdentity) }
    }

    /// How many other UUIDs the chosen display is known by.
    static let mostAliases = 8

    /// Other UUIDs the chosen display has turned up under, as a monitor
    /// moved to another port does. The newest is last.
    var anchorAliases: [String] {
        get {
            // As the list it was saved as, of which only the end is taken,
            // however long something else has made it.
            guard let saved = defaults.object(forKey: Key.anchorAliases) as? NSArray else { return [] }
            let newest = min(saved.count, Self.mostAliases)
            let end = saved.subarray(with: NSRange(location: saved.count - newest, length: newest))
            return Self.sound(aliases: end.compactMap { $0 as? String })
        }
        set { defaults.set(Self.sound(aliases: newValue), forKey: Key.anchorAliases) }
    }

    /// A list of them, less whatever Doc Lock could not have saved itself:
    /// one that is empty, overlong or listed before, and all but the newest
    /// few. The defaults may have been written by something else.
    static func sound(aliases saved: [String]) -> [String] {
        var seen = Set<String>()
        let kept = saved.filter { !$0.isEmpty && $0.utf16.count <= longestUUID && seen.insert($0).inserted }
        return Array(kept.suffix(mostAliases))
    }

    /// Whether windows snap to zones.
    var snapEnabled: Bool {
        get { defaults.bool(forKey: Key.snapEnabled) }
        set { defaults.set(newValue, forKey: Key.snapEnabled) }
    }

    /// The key held to snap a window. Shift unless another was chosen.
    var snapModifier: SnapModifier {
        get { defaults.string(forKey: Key.snapModifier).flatMap(SnapModifier.init) ?? .shift }
        set { defaults.set(newValue.rawValue, forKey: Key.snapModifier) }
    }

    /// The space left around windows in zones. None unless some was chosen.
    var zoneSpacing: ZoneSpacing {
        get {
            ZoneSpacing(gap: ZoneSpacing.sound(defaults.double(forKey: Key.zoneGap)),
                        margin: ZoneSpacing.sound(defaults.double(forKey: Key.zoneMargin)))
        }
        set {
            defaults.set(Double(newValue.gap), forKey: Key.zoneGap)
            defaults.set(Double(newValue.margin), forKey: Key.zoneMargin)
        }
    }

    /// Whether a window dragged out of its zone gets back the size it had.
    var restoresSize: Bool {
        get { defaults.bool(forKey: Key.restoresSize) }
        set { defaults.set(newValue, forKey: Key.restoresSize) }
    }

    /// Whether windows go back to their zones when their display returns.
    var putsWindowsBack: Bool {
        get { defaults.bool(forKey: Key.putsWindowsBack) }
        set { defaults.set(newValue, forKey: Key.putsWindowsBack) }
    }

    /// Whether zones are drawn only on the display the pointer is on.
    var pointerDisplayOnly: Bool {
        get { defaults.bool(forKey: Key.pointerDisplayOnly) }
        set { defaults.set(newValue, forKey: Key.pointerDisplayOnly) }
    }

    /// Whether another mouse button switches the zones on and off in the
    /// middle of a drag.
    var otherButtonToggles: Bool {
        get { defaults.bool(forKey: Key.otherButtonToggles) }
        set { defaults.set(newValue, forKey: Key.otherButtonToggles) }
    }

    /// The apps whose windows are left alone. Kept as JSON.
    var snapExclusions: [ExcludedApp] {
        get { ExcludedApp.sound(defaults.saved(Key.snapExclusions, atMost: ExcludedApp.longestSaved) ?? []) }
        set { defaults.set(try? JSONEncoder().encode(ExcludedApp.sound(newValue)), forKey: Key.snapExclusions) }
    }

    /// Starts leaving an app's windows alone, or stops if they already are.
    func toggleExclusion(_ app: ExcludedApp) {
        let others = snapExclusions.filter { $0.id != app.id }
        snapExclusions = others.count == snapExclusions.count ? others + [app] : others
    }

    /// How often Doc Lock looks for a newer version by itself. Daily, unless
    /// the person chose otherwise.
    var updateFrequency: UpdateFrequency {
        get {
            if let chosen = defaults.string(forKey: Key.updateFrequency).flatMap(UpdateFrequency.init) { return chosen }
            // Before there was a choice of how often there was a switch. A
            // copy on which that was switched off made a choice too, and
            // still does not look. Where it was never touched, none was made.
            let switchedOff = defaults.object(forKey: Key.checksForUpdates) != nil && !defaults.bool(forKey: Key.checksForUpdates)
            return switchedOff ? .never : .daily
        }
        set { defaults.set(newValue.rawValue, forKey: Key.updateFrequency) }
    }

    /// When it last looked and got an answer.
    var lastUpdateCheck: Date? {
        get { defaults.object(forKey: Key.lastUpdateCheck) as? Date }
        set { defaults.set(newValue, forKey: Key.lastUpdateCheck) }
    }

    /// When a look last failed, if none has got an answer since.
    var lastUpdateFailure: Date? {
        get { defaults.object(forKey: Key.lastUpdateFailure) as? Date }
        set { defaults.set(newValue, forKey: Key.lastUpdateFailure) }
    }

    /// No more failures than this are counted. The wait after a failure
    /// stops growing before then, however often Doc Lock looks.
    static let mostUpdateFailures = 16

    /// How many looks have failed in a row.
    var updateFailures: Int {
        get { min(max(defaults.integer(forKey: Key.updateFailures), 0), Self.mostUpdateFailures) }
        set { defaults.set(newValue, forKey: Key.updateFailures) }
    }

    /// The newer version it found, as it is written.
    var availableVersion: String? {
        get { defaults.string(Key.availableVersion, atMost: Version.longest) }
        set { defaults.set(newValue, forKey: Key.availableVersion) }
    }

    /// What was written about the newest release it has seen. Kept as JSON.
    var releaseNotes: SavedNotes? {
        get { (defaults.saved(Key.releaseNotes, atMost: SavedNotes.longestSaved) as SavedNotes?)?.sound }
        set { defaults.set(newValue?.sound.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.releaseNotes) }
    }

    /// The version of Doc Lock that ran here last, as it is written.
    var lastRunVersion: String? {
        get { defaults.string(Key.lastRunVersion, atMost: Version.longest) }
        set { defaults.set(newValue, forKey: Key.lastRunVersion) }
    }
}
