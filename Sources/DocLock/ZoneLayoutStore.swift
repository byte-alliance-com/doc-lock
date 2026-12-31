// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation

/// A monitor as it is remembered while it is unplugged: the UUID it went by,
/// and what it says about itself. Not its name, and not when it was plugged
/// in. Nothing here needs either, and they are nobody else's business.
struct KnownDisplay: Codable, Equatable {
    var uuid: String
    var identity: DisplayIdentity
    /// The UUIDs of the monitors that said the same about themselves while
    /// they were connected along with this one. Those are other monitors for
    /// certain, however alike. Any other that says the same may be this one
    /// on another port.
    var beside: [String] = []
}

extension KnownDisplay {
    /// A monitor saved with nothing said of the others like it was beside
    /// none that is known of.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        uuid = try saved.decode(String.self, forKey: .uuid)
        identity = try saved.decode(DisplayIdentity.self, forKey: .identity)
        beside = try saved.decodeIfPresent([String].self, forKey: .beside) ?? []
    }
}

/// Something saved that may not be readable any more. Read as part of a list,
/// it leaves a gap where the whole list would otherwise be lost.
private struct Readable<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) {
        value = try? Value(from: decoder)
    }
}

/// The zone layouts people have made, and which layout each monitor uses.
/// Kept in the user defaults, and read from them once, when Doc Lock starts.
///
/// Every monitor has a layout of its own, kept under the monitor's UUID.
/// macOS gives a monitor the same UUID each time it is plugged in, so a
/// monitor that goes away and comes back, as those on a docking station do,
/// finds its layout again.
final class ZoneLayoutStore {
    private enum Key {
        /// The layouts people have made, as JSON.
        static let custom = "customZoneLayouts"
        /// Display UUID to the id of its layout.
        static let chosen = "zoneLayouts"
        /// The monitors seen so far, as JSON: the one plugged in last is last.
        static let known = "knownDisplays"
    }

    /// How many unplugged monitors are remembered. The one that was last
    /// plugged in longest ago is forgotten first.
    static let memory = 64
    /// How many monitors are read back at most, and how many displays with a
    /// layout chosen: more than are ever kept, which is those remembered and
    /// those connected.
    static let mostMonitors = 128
    /// How many others like it a monitor is remembered to have been beside.
    static let mostBeside = 16
    /// How many layouts a person can make.
    static let mostLayouts = 100
    /// How many zones a layout can have. A display has room for this many
    /// of the smallest the editor makes, twenty across and twenty down.
    static let mostZones = 400
    /// How long a layout's name can be.
    static let longestName = 100
    /// More bytes than all the layouts that can be made ever come to.
    static let longestSaved = 8 << 20

    private let defaults: UserDefaults
    private(set) var custom: [ZoneLayout] = []
    /// The monitors seen so far. The one plugged in last is last.
    private(set) var known: [KnownDisplay] = []
    /// The id of the layout chosen for each display, by the display's UUID.
    private var chosen: [String: String] = [:] {
        didSet { defaults.set(chosen, forKey: Key.chosen) }
    }
    /// The UUIDs of the displays connected when last told.
    private var connected: Set<String> = []
    /// Who is told when a layout, or a display's choice of one, may have
    /// changed.
    private var listeners: [() -> Void] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Read one by one: a layout or a monitor that cannot be read is left
        // out, and the others are kept.
        if let saved: [Readable<ZoneLayout>] = defaults.saved(Key.custom, atMost: Self.longestSaved) {
            custom = Self.sound(saved.compactMap(\.value))
        }
        if let saved: [Readable<KnownDisplay>] = defaults.saved(Key.known, atMost: Self.longestSaved) {
            known = Self.sound(saved.compactMap(\.value))
        }
        // More choices than Doc Lock would have kept were written by
        // something else, and are not gone through. Nor is one kept that is
        // not for a UUID, or not of an id.
        let saved = defaults.dictionary(forKey: Key.chosen) ?? [:]
        if saved.count <= Self.mostMonitors {
            chosen = saved.compactMapValues { $0 as? String }.filter {
                $0.key.utf16.count <= Preferences.longestUUID && $0.value.utf16.count <= Preferences.longestUUID
            }
        }
    }

    /// Saved layouts, less whatever Doc Lock could not have saved itself: a
    /// layout with no id or an overlong one, or the id of a preset or of a
    /// layout before it, more layouts than can be made, and any zone that is
    /// not a rectangle within the display, or is smaller than the editor
    /// makes them, or is one too many. Names are cut to length. The defaults
    /// may have been written by something else.
    static func sound(_ saved: [ZoneLayout]) -> [ZoneLayout] {
        var taken = Set(ZoneLayout.presets.map(\.id))
        let kept = saved.filter { !$0.id.isEmpty && $0.id.utf16.count <= Preferences.longestUUID && taken.insert($0.id).inserted }
        return kept.prefix(mostLayouts).map { layout in
            var layout = layout
            layout.name = layout.name.cut(to: longestName)
            layout.zones = Array(layout.zones.filter(isSound).prefix(mostZones))
            return layout
        }
    }

    private static func isSound(_ zone: CGRect) -> Bool {
        let slack = ZoneEditing.epsilon
        let least = ZoneEditing.minimumSize - slack
        // The sizes as saved, which for a rectangle saved inside out are
        // below zero.
        return zone.size.width >= least && zone.size.height >= least
            && zone.minX >= -slack && zone.minY >= -slack && zone.maxX <= 1 + slack && zone.maxY <= 1 + slack
    }

    /// Saved monitors, less whatever Doc Lock could not have saved itself: a
    /// monitor with no UUID or an overlong one, or one listed again later,
    /// and all but the last so many. The same goes for the others each was
    /// beside, and a monitor was never beside itself.
    static func sound(_ saved: [KnownDisplay]) -> [KnownDisplay] {
        func isUUID(_ text: String) -> Bool {
            !text.isEmpty && text.utf16.count <= Preferences.longestUUID
        }
        // From the end: of a monitor listed twice, the later listing counts.
        var seen = Set<String>()
        let kept = saved.reversed().filter { isUUID($0.uuid) && seen.insert($0.uuid).inserted }
        return kept.prefix(mostMonitors).reversed().map { monitor in
            var monitor = monitor
            var listed: Set = [monitor.uuid]
            monitor.beside = monitor.beside.reversed().filter { isUUID($0) && listed.insert($0).inserted }
                .prefix(mostBeside).reversed()
            return monitor
        }
    }

    /// Has `block` called whenever a layout, or a display's choice of one,
    /// may have changed, whoever changed it, for as long as the store lasts.
    /// The editor's window and the Settings window both show them, and
    /// either can change them while the other is open.
    func listen(_ block: @escaping () -> Void) {
        listeners.append(block)
    }

    private func tell() {
        listeners.forEach { $0() }
    }

    /// The presets, then the layouts people have made.
    var all: [ZoneLayout] { ZoneLayout.presets + custom }

    func layout(id: String) -> ZoneLayout? {
        all.first { $0.id == id }
    }

    // MARK: - Each monitor's layout

    /// The layout chosen for a display, or the one suggested for its shape if
    /// none was, or the chosen one has been deleted.
    func layout(forDisplay uuid: String, bounds: CGRect) -> ZoneLayout {
        chosen[uuid].flatMap(layout(id:)) ?? .suggested(for: bounds)
    }

    /// Has a display use a layout from now on. Nothing happens if there is no
    /// layout with that id.
    func choose(_ id: String, forDisplay uuid: String) {
        guard layout(id: id) != nil else { return }
        chosen[uuid] = id
        tell()
    }

    /// Whether these two were ever connected at the same time while saying
    /// the same about themselves. If so they are two monitors, and neither
    /// is the other under another UUID. Asked both ways round: each keeps
    /// only so many of the others it was beside.
    func wereTogether(_ one: String, _ other: String) -> Bool {
        known.contains {
            ($0.uuid == one && $0.beside.contains(other)) || ($0.uuid == other && $0.beside.contains(one))
        }
    }

    /// The connected display that a monitor which is not connected is taken
    /// to have come back as: the one connected display that says the same
    /// about itself and was never connected along with it. Nil if there is
    /// none such, or more than one, or the monitor is connected, or not
    /// remembered, or says nothing about itself.
    ///
    /// Nil too if a monitor that once stood beside this one could have come
    /// back as that same display. The display is one of the two then, and
    /// there is no telling which.
    func successor(of uuid: String) -> String? {
        guard !connected.contains(uuid), let monitor = known.first(where: { $0.uuid == uuid }),
              monitor.identity.isKnown else { return nil }
        let returned = comeback(of: monitor)
        guard returned.count == 1,
              !known.contains(where: { wereTogether(uuid, $0.uuid) && comeback(of: $0) == returned }) else { return nil }
        return returned[0]
    }

    /// The connected displays that a monitor could have come back as: those
    /// that say the same about themselves as it does, and were never
    /// connected along with it.
    private func comeback(of monitor: KnownDisplay) -> [String] {
        known.filter {
            connected.contains($0.uuid) && $0.identity == monitor.identity && !wereTogether(monitor.uuid, $0.uuid)
        }.map(\.uuid)
    }

    /// Takes the displays connected now, and remembers them.
    ///
    /// macOS can give a monitor a new UUID, when it is plugged into another
    /// port for one, and then its layout would be lost. So a display plugged
    /// in with no layout chosen for it starts with the layout of a remembered
    /// monitor that is not connected and has the same maker, model and serial
    /// number: most likely it is that monitor. Unless the two were ever
    /// connected at once, which makes them two monitors. If there are several
    /// it could be, the one plugged in last is taken.
    ///
    /// A display may not say who made it at once. One that says so only
    /// later is given its layout then.
    func noteConnected(_ displays: [Display]) {
        let present = Set(displays.map(\.uuid))
        let arrived = present.subtracting(connected)
        connected = present
        let remembered = known

        // A display plugged in with no layout takes that of the monitor it
        // most likely is, as it is plugged in or, if it says nothing about
        // itself then, as it first does. One that stays connected is given
        // nothing behind its back. Worked out from what was known before
        // this look: what follows adds to that only about displays that are
        // connected, and none of those is taken.
        var chosen = self.chosen
        for display in displays where chosen[display.uuid] == nil && display.identity.isKnown
            && (arrived.contains(display.uuid) || !known.contains(where: { $0.uuid == display.uuid && $0.identity.isKnown })) {
            let earlier = known.last {
                !present.contains($0.uuid) && $0.identity == display.identity && chosen[$0.uuid] != nil
                    && !wereTogether(display.uuid, $0.uuid)
            }
            if let earlier { chosen[display.uuid] = chosen[earlier.uuid] }
        }

        // What each says about itself now, and which others that say the
        // same are connected along with it. Looked at every time, and not
        // only as a display is plugged in: it may not say who made it at
        // once. One that says nothing for once is still known by what it
        // said before.
        for display in displays {
            let alike = display.identity.isKnown ? displays.filter { $0.identity == display.identity }.map(\.uuid) : []
            var monitor = known.first { $0.uuid == display.uuid } ?? KnownDisplay(uuid: display.uuid, identity: display.identity)
            if display.identity.isKnown { monitor.identity = display.identity }
            let joined = Set(alike).subtracting(monitor.beside).subtracting([display.uuid]).sorted()
            monitor.beside = Array((monitor.beside + joined).suffix(Self.mostBeside))
            if let index = known.firstIndex(where: { $0.uuid == display.uuid }) {
                known[index] = monitor
            } else {
                known.append(monitor)
            }
        }
        // Those just plugged in were plugged in last. By UUID, so that of
        // two plugged in at once the same one counts as the later every
        // time, whichever way round they are listed.
        known = known.filter { !arrived.contains($0.uuid) }
            + arrived.sorted().compactMap { uuid in known.first { $0.uuid == uuid } }

        // Of the monitors that are unplugged, those last plugged in longest
        // ago are forgotten, with their layouts.
        for monitor in known.filter({ !present.contains($0.uuid) }).dropLast(Self.memory) {
            known.removeAll { $0.uuid == monitor.uuid }
            chosen[monitor.uuid] = nil
        }

        if known == remembered && chosen == self.chosen { return }
        self.chosen = chosen
        if let data = try? JSONEncoder().encode(known) {
            defaults.set(data, forKey: Key.known)
        }
        tell()
    }

    // MARK: - Layouts people have made

    /// What a new layout is called until it is given a name.
    private static func name(_ number: Int) -> String {
        say("Custom Layout %1", String(number))
    }

    /// Whether there is room for another layout.
    var canAdd: Bool {
        custom.count < Self.mostLayouts
    }

    /// Makes a new layout with the zones of `original`, or one zone filling
    /// the display if it has none. Nil if there is no room for another.
    func duplicate(_ original: ZoneLayout) -> ZoneLayout? {
        guard canAdd else { return nil }
        let names = Set(all.map(\.name))
        // The first of these that is free. There are as many of them as
        // there are names, and the presets' names are not among them, so
        // one is. Unless they all come out alike, as they would with words
        // for them that leave the number out: then that one name has to do.
        let name = (1...names.count).lazy.map(Self.name).first { !names.contains($0) } ?? Self.name(1)
        let zones = original.zones.isEmpty ? [CGRect(x: 0, y: 0, width: 1, height: 1)] : original.zones
        let layout = ZoneLayout(id: UUID().uuidString, name: name, zones: zones)
        custom.append(layout)
        save()
        tell()
        return layout
    }

    /// Saves a change to a layout someone made. Presets cannot be changed.
    func update(_ layout: ZoneLayout) {
        guard let index = custom.firstIndex(where: { $0.id == layout.id }) else { return }
        custom[index] = layout
        save()
        tell()
    }

    /// Deletes a layout someone made. Displays that used it go back to the
    /// one suggested for them. Presets cannot be deleted.
    func delete(id: String) {
        guard let index = custom.firstIndex(where: { $0.id == id }) else { return }
        custom.remove(at: index)
        save()
        chosen = chosen.filter { $0.value != id }
        tell()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(custom) {
            defaults.set(data, forKey: Key.custom)
        }
    }
}
