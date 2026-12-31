// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Remembering the windows that were put into zones, with no dependency on the
// live system, so it can be tested with made-up windows (see
// Tests/MemoryTests.swift).

import CoreGraphics
import Foundation

/// The windows Doc Lock has put into zones, for as long as they stay there.
///
/// It is what lets a window dragged out of its zone have its old size back,
/// a window whose display was unplugged be put back in its zone when the
/// display returns, and a window be fitted to its zone again when the Dock
/// comes to its display or leaves it.
///
/// A window is forgotten when it is dragged away, when it is closed, and when
/// something other than Doc Lock moves or resizes it, since then it is no
/// longer where it was put. macOS itself moves windows about when displays
/// come and go, and that is not held against them: a change within `shuffle`
/// seconds of the displays changing, before or after, is put down to that.
/// Nothing is kept between one launch of Doc Lock and the next.
struct SnapMemory<Window> {
    /// A window in a zone.
    struct Entry {
        let window: Window
        /// The size it had before, which it gets back when it is dragged out.
        let formerSize: CGSize
        /// The zones it fills, each in the fractions that zones are kept in.
        let zones: [CGRect]
        /// Its display as that was when the window was last put in its
        /// place: where it was, and the part of it that windows could use.
        var area: ScreenArea
        /// Where it is in its zone, as far as is known: where it was asked
        /// to go, until its app has shown what it made of that.
        var frame: CGRect
        /// When Doc Lock last moved it.
        var placedAt: TimeInterval
        /// Its app has told of a change to it, at one time or another.
        var heard: Bool
        /// Its display is unplugged, and it is wherever macOS has put it.
        var away = false
        /// When something other than Doc Lock first moved or resized it.
        var disturbedAt: TimeInterval?
        /// Its app took too long to say where it is, when last asked.
        var late = false

        /// The UUID of the display it is on.
        var display: String { area.uuid }
    }

    /// What became of a window that was moved or resized.
    enum Outcome: Equatable {
        /// It is still remembered, or never was.
        case kept
        /// It is being dragged out of its zone, and had this size before it
        /// was snapped. It has been forgotten.
        case draggedOut(formerSize: CGSize)
        /// It can no longer be asked where it is. It has been forgotten.
        case gone
    }

    /// How many windows are remembered. The one snapped longest ago is
    /// forgotten first.
    static var limit: Int { 100 }
    /// For this long after Doc Lock moves a window, in seconds, word that the
    /// window moved is word of that. An app may take a moment over it.
    static var ownMoves: TimeInterval { 1 }
    /// A window moved within this many seconds of the displays changing was
    /// moved by macOS, rearranging.
    static var shuffle: TimeInterval { 5 }
    /// How far outside a window the pointer may be, in points, and still be
    /// what is dragging it. Word of where the window is trails the pointer.
    static var dragSlack: CGFloat { 20 }

    private(set) var entries: [Entry] = []
    /// When the displays last changed.
    private var lastShuffle = -TimeInterval.infinity
    private let same: (Window, Window) -> Bool

    /// `same` says whether two windows are one and the same.
    init(same: @escaping (Window, Window) -> Bool) {
        self.same = same
    }

    private func index(of window: Window) -> Int? {
        entries.firstIndex { same($0.window, window) }
    }

    func entry(for window: Window) -> Entry? {
        index(of: window).map { entries[$0] }
    }

    /// Remembers a window that is put into `zones` of the display `area` at
    /// `time`. `current` is the size it has as it is dropped, and `frame`
    /// where it is asked to go. Returns the windows forgotten to make room
    /// for it.
    mutating func remember(_ window: Window, current: CGSize, area: ScreenArea, zones: [CGRect], frame: CGRect,
                           at time: TimeInterval) -> [Window] {
        // A window that has been in a zone all along still has that zone's
        // size, and none of its own. The size to give back stays the one
        // from before it was first snapped. What is known of its app is
        // known still.
        var former = current
        var heard = false
        if let i = index(of: window) {
            if entries[i].frame.size == current { former = entries[i].formerSize }
            heard = entries[i].heard
            entries.remove(at: i)
        }
        entries.append(Entry(window: window, formerSize: former, zones: zones, area: area, frame: frame,
                             placedAt: time, heard: heard))
        let dropped = entries.dropLast(Self.limit).map(\.window)
        entries.removeFirst(dropped.count)
        return dropped
    }

    /// Returns false if the window was not remembered in the first place.
    @discardableResult
    mutating func forget(_ window: Window) -> Bool {
        guard let i = index(of: window) else { return false }
        entries.remove(at: i)
        return true
    }

    /// Forgets every window, and returns them.
    mutating func forgetAll() -> [Window] {
        defer { entries = [] }
        return entries.map(\.window)
    }

    /// A window was moved or resized. `frame` is where it is now, or nil if
    /// it can no longer be asked. `pointer` is where the pointer is if the
    /// left mouse button is down or only just came up, and nil otherwise.
    mutating func changed(_ window: Window, frame: CGRect?, pointer: CGPoint?, at time: TimeInterval) -> Outcome {
        guard let i = index(of: window) else { return .kept }
        guard let frame else {
            entries.remove(at: i)
            return .gone
        }
        // Whatever this is word of, the app does tell of its windows, and
        // has just said where this one is.
        entries[i].heard = true
        entries[i].late = false
        // Not in its place yet: this is the end of the drag that brought it.
        let sincePlaced = time - entries[i].placedAt
        if sincePlaced < 0 { return .kept }
        // Doc Lock's own doing. Where it is now is what the app made of
        // that: one that will not go as small as its zone is larger than
        // asked.
        if sincePlaced < Self.ownMoves {
            entries[i].frame = frame
            return .kept
        }
        // What becomes of a window while its display is away is not held
        // against it, and nor is what macOS does as the displays change.
        if entries[i].away || time - lastShuffle < Self.shuffle { return .kept }
        // Where it is known to be. Word of a move may come late, or more
        // than once, and nothing has happened to the window since.
        if frame == entries[i].frame { return .kept }
        // Moved under the pointer with the button down, and the same size as
        // it was: the person is dragging it away.
        if let pointer, frame.insetBy(dx: -Self.dragSlack, dy: -Self.dragSlack).contains(pointer),
           frame.size == entries[i].frame.size {
            let former = entries[i].formerSize
            entries.remove(at: i)
            return .draggedOut(formerSize: former)
        }
        // Something else moved or resized it.
        disturb(i, at: time)
        return .kept
    }

    /// Something other than Doc Lock moved or resized a window. Unless the
    /// displays turn out to be changing, it is no longer where it was put.
    /// The first time is the one that counts: whatever moves it again
    /// later, macOS as the displays change among them, it left its place
    /// back then.
    private mutating func disturb(_ i: Int, at time: TimeInterval) {
        if entries[i].disturbedAt == nil { entries[i].disturbedAt = time }
    }

    /// A window was found somewhere other than where it was put, at `time`,
    /// without its app having said so. Something else moved it, and it is
    /// treated like one whose app did say: if the displays turn out to be
    /// changing it was macOS, and otherwise it is in no zone any more.
    mutating func strayed(_ window: Window, at time: TimeInterval) {
        guard let i = index(of: window) else { return }
        disturb(i, at: time)
    }

    /// The displays changed, and those with these UUIDs are connected now.
    /// Returns the windows forgotten for having been moved by something else
    /// well before.
    mutating func displaysChanged(present: Set<String>, at time: TimeInterval) -> [Window] {
        lastShuffle = time
        // A window moved just before the displays changed was moved by that
        // change, word of which came second. One moved longer ago was not.
        func isStale(_ entry: Entry) -> Bool {
            entry.disturbedAt.map { time - $0 >= Self.shuffle } ?? false
        }
        let stale = entries.filter(isStale).map(\.window)
        entries.removeAll(where: isStale)
        for i in entries.indices {
            entries[i].disturbedAt = nil
            if !present.contains(entries[i].display) { entries[i].away = true }
        }
        return stale
    }

    /// The monitor that went by one UUID has come back under another. The
    /// windows that were on it are on a display of that name from now on.
    mutating func rename(display old: String, to new: String) {
        for i in entries.indices where entries[i].display == old {
            entries[i].area = ScreenArea(uuid: new, bounds: entries[i].area.bounds, usable: entries[i].area.usable)
        }
    }

    /// Doc Lock has moved a window that was to be moved at `due`, and did
    /// so at `time`, which is later if the Mac was busy. From then on that
    /// is when it was moved. Returns false if the window is no longer
    /// remembered, or has been dropped again since and is still to be moved
    /// for that.
    mutating func moved(_ window: Window, dueAt due: TimeInterval, at time: TimeInterval) -> Bool {
        guard let i = index(of: window), entries[i].placedAt == due else { return false }
        entries[i].placedAt = time
        return true
    }

    /// A window is in its zone on its display as that is now: `frame` is
    /// where, and `time` when it was moved there, or nil if it was found
    /// there and not moved.
    mutating func placed(_ window: Window, area: ScreenArea, frame: CGRect, at time: TimeInterval?) {
        guard let i = index(of: window) else { return }
        entries[i].area = area
        entries[i].frame = frame
        entries[i].placedAt = time ?? entries[i].placedAt
        entries[i].away = false
        entries[i].late = false
    }

    /// A moment after Doc Lock moved a window, this is where it is, and
    /// `before` where it was until then. That is where it is in its zone.
    ///
    /// Returns false if the window was forgotten instead. It moved, and its
    /// app has never said a word about it: an app that keeps its windows'
    /// moves to itself would not tell of the window leaving its zone either,
    /// and then the window might one day be put back where it no longer
    /// belongs.
    mutating func settled(_ window: Window, frame: CGRect, before: CGRect) -> Bool {
        guard let i = index(of: window) else { return true }
        if frame != before && !entries[i].heard {
            entries.remove(at: i)
            return false
        }
        entries[i].frame = frame
        entries[i].late = false
        return true
    }

    /// A window's app took too long to say where the window is. Once may be
    /// chance. Returns true if this was the second time running, with no
    /// answer in good time in between, and the window has been forgotten
    /// for it.
    mutating func wasLate(_ window: Window) -> Bool {
        guard let i = index(of: window) else { return false }
        if entries[i].late {
            entries.remove(at: i)
            return true
        }
        entries[i].late = true
        return false
    }

    /// The windows were gone through, and this one was not asked where it
    /// is. That it was late to say before is no longer held against it:
    /// only twice running counts.
    mutating func passedOver(_ window: Window) {
        guard let i = index(of: window) else { return }
        entries[i].late = false
    }
}
