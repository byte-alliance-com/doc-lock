// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Telling a window being dragged from everything else the mouse does, with no
// dependency on the live system, so it can be tested with made-up windows
// (see Tests/SnapTests.swift).

import CoreGraphics
import Foundation

/// The modifier keys that can be chosen to snap with. Option is not among
/// them: from macOS 15 holding it during a drag is how the system tiles.
enum SnapModifier: String, CaseIterable {
    case shift, control, command

    var title: String {
        switch self {
        case .shift: return say("Shift (⇧)")
        case .control: return say("Control (⌃)")
        case .command: return say("Command (⌘)")
        }
    }

    /// The key's bit among an event's modifier flags, which are those of
    /// `NSEvent.ModifierFlags`.
    var mask: UInt {
        switch self {
        case .shift: return 1 << 17
        case .control: return 1 << 18
        case .command: return 1 << 20
        }
    }

    func isHeld(in flags: UInt) -> Bool {
        flags & mask != 0
    }
}

/// Something the mouse buttons or the modifier keys did.
struct SnapEvent: Equatable {
    enum Kind {
        /// The left button went down, moved while down, or came up.
        case down, dragged, up
        case flagsChanged
        /// Another button than the left went down: the right one, or any
        /// other. They are told apart because macOS lets go of a window it
        /// is dragging at a press of the right button, and of no other.
        case rightDown, otherDown
    }

    let kind: Kind
    /// The modifier keys held at the time, as in `NSEvent.ModifierFlags`.
    let flags: UInt
    /// Where the pointer was at the time, in global Core Graphics
    /// coordinates, if the event said. Without it, where the pointer is by
    /// the time the event is dealt with has to do.
    var pointer: CGPoint? = nil
}

extension SnapEvent.Kind {
    /// What an event of this type is to the snapper. `type` is the number
    /// macOS has for a kind of event, which is the same in AppKit as in
    /// Core Graphics. Of what the snapper is shown, whatever is not one of
    /// these doings of a mouse button is a change of the modifier keys.
    init(type: UInt) {
        switch CGEventType(rawValue: UInt32(truncatingIfNeeded: type)) {
        case .leftMouseDown?: self = .down
        case .leftMouseDragged?: self = .dragged
        case .leftMouseUp?: self = .up
        case .rightMouseDown?: self = .rightDown
        case .otherMouseDown?: self = .otherDown
        default: self = .flagsChanged
        }
    }

    /// Whether where the pointer was is taken from the event itself. Where
    /// another button was pressed matters to the point: the window macOS
    /// lets go of then stays where the pointer was just then.
    var saysWhere: Bool {
        self == .rightDown || self == .otherDown
    }
}

/// The zones drawn over the displays during a drag, and the place a window
/// dropped now would fill.
struct SnapShowing: Equatable {
    let screens: [SnapScreen]
    /// Which of them the pointer is on.
    var under: Int?
    var target: SnapTarget?
}

/// Follows one press of the left mouse button to find out whether it is a
/// window being dragged while snapping is wanted, and where it would snap to.
/// Snapping is wanted, and the tracker `armed`, while the modifier is held or
/// another mouse button has switched the zones on.
///
/// Nothing is looked up until then, so ordinary drags cost nothing. Then
/// the window under the pointer is watched: once it moves
/// without changing size, this is a drag of that window. A window that only
/// stays put is something else, such as a selection inside it, and one whose
/// size changes as it moves is being resized by its top or left edge.
///
/// Watching means asking the window's app where the window is, every time the
/// mouse moves. A dragged window keeps up with the pointer, but what its app
/// says of it does not: macOS moves the window itself and lets the app know
/// only now and then, about nine times a second on macOS 27. So the pointer
/// can be well on its way before the answer changes, by 60 to 80 points when
/// this was measured. A window is therefore given up on, and nothing more
/// asked for that press, only `grace` seconds after the pointer was first
/// found more than `patience` points away, if the window has still not moved.
///
/// A press of another mouse button is to bring the zones up there and then,
/// and the window may be standing still at that moment, so it cannot be
/// waited for to move. While such a button is in use the tracker is told to
/// look `ahead`: it watches the window from the moment a drag begins, wanted
/// or not, and so knows by the time the button is pressed. That is all that
/// looking ahead settles. When snapping is first wanted, a window watched
/// so far is asked about once more, in case it moved with the mouse standing
/// still since. If it is not on the move then either, the press is looked
/// into afresh from there, exactly as it would have been without.
struct SnapTracker<Window> {
    /// How far the pointer may go, in points, from where a window was first
    /// looked at, before the window is expected to have moved.
    static var patience: CGFloat { 48 }
    /// How long a window then has, in seconds, for its app to say that it
    /// moved. Four to five times what an app was found to be behind by.
    static var grace: TimeInterval { 0.5 }

    /// The windows and displays, as the tracker needs them.
    struct Desk {
        /// The window under a point, if it can be moved and resized.
        var window: (CGPoint) -> Window?
        /// Where a window is now, or nil if it cannot be told.
        var frame: (Window) -> CGRect?
        /// The displays with their zones.
        var screens: () -> [SnapScreen]
        /// The time in seconds, on a clock that only goes forwards.
        var now: () -> TimeInterval
    }

    /// A window let go of over a zone: the display it was over, and the
    /// place on it that the window is to fill.
    struct Drop {
        let window: Window
        let screen: SnapScreen
        let target: SnapTarget
    }

    private enum Phase {
        /// No button is down.
        case idle
        /// The button is down, and nothing has been looked up yet.
        case pressed
        /// This window was under the pointer when it was at `since`, and had
        /// this frame when last looked at. `far` is when the pointer was
        /// first found more than `patience` from there, if it has been.
        /// `early` if this began before snapping was wanted.
        case watching(Window, CGRect, since: CGPoint, far: TimeInterval?, early: Bool)
        /// Whatever is being dragged cannot be snapped. If that was found
        /// `early`, looking ahead, it is not the last word.
        case dismissed(early: Bool)
        /// The window is being dragged.
        case moving(Window)
    }

    private var phase = Phase.idle
    /// Nil while no zones are drawn.
    private(set) var showing: SnapShowing?

    /// The button went down. Whatever was going on before is over.
    mutating func mouseDown() {
        phase = .pressed
        showing = nil
    }

    /// The mouse moved with the button down, or what arms the tracker
    /// changed. `ahead` is whether to look into the drag before snapping is
    /// wanted.
    mutating func update(armed: Bool, ahead: Bool = false, pointer: CGPoint, desk: Desk) {
        // Snapping is wanted, and so far the drag has only been looked into
        // ahead of that.
        if armed, isEarly {
            // The window may have moved since it was last asked about, with
            // the mouse standing still since: a short pull at it and a pause
            // will do that. And it may never move again, if what has snapping
            // wanted is the press at which macOS lets go of it. So it is
            // asked about once more. Short of a window on the move, what
            // looking ahead came to is put aside, and the press is looked
            // into as if nothing had been.
            if case .watching(let window, let last, _, _, _) = phase, let frame = desk.frame(window),
               Self.isDrag(from: last, to: frame) {
                phase = .moving(window)
            } else {
                phase = .pressed
            }
        }
        switch phase {
        case .idle, .dismissed:
            return
        case .pressed:
            guard armed || ahead else { return }
            if let window = desk.window(pointer), let frame = desk.frame(window) {
                phase = .watching(window, frame, since: pointer, far: nil, early: !armed)
            } else {
                phase = .dismissed(early: !armed)
            }
            return
        case .watching(let window, let last, let start, let far, let early):
            // Nothing is asked unless snapping is wanted, or the drag is to
            // be looked into ahead of that.
            guard armed || ahead else { return }
            guard let frame = desk.frame(window) else {
                // An app that has stopped saying where its window is, is
                // asked nothing more.
                phase = .dismissed(early: early)
                return
            }
            guard Self.isDrag(from: last, to: frame) else {
                // One whose size changed may yet be dragged: macOS puts a
                // tiled window back to its old size as the drag begins. So
                // it goes on being watched, as does one that has not moved
                // yet, until the pointer has been too far away for too long
                // for that.
                let gone = max(abs(pointer.x - start.x), abs(pointer.y - start.y))
                let now = desk.now()
                let far = far ?? (gone > Self.patience ? now : nil)
                if let far, now - far > Self.grace {
                    phase = .dismissed(early: early)
                } else {
                    phase = .watching(window, frame, since: start, far: far, early: early)
                }
                return
            }
            phase = .moving(window)
        case .moving:
            break
        }

        guard armed else {
            showing = nil
            return
        }
        // The displays are looked at afresh each time the zones appear.
        var shown = showing ?? SnapShowing(screens: desk.screens(), under: nil, target: nil)
        shown.under = ZonePicker.screen(at: pointer, on: shown.screens)
        shown.target = ZonePicker.target(at: pointer, on: shown.screens)
        showing = shown
    }

    /// Whether a window that went from one frame to another is being
    /// dragged: a window dragged by its title bar moves and keeps its size.
    private static func isDrag(from last: CGRect, to frame: CGRect) -> Bool {
        frame.origin != last.origin && frame.size == last.size
    }

    /// The button came up. Returns the window to snap and where, if it was
    /// being dragged over a zone with the tracker still armed.
    mutating func mouseUp(armed: Bool) -> Drop? {
        defer { cancel() }
        guard armed, case .moving(let window) = phase, let showing, let target = showing.target else { return nil }
        return Drop(window: window, screen: showing.screens[target.screen], target: target)
    }

    /// Word from elsewhere that a window was dragged in this press: its app
    /// said, unasked, that it moved under the pointer with the button down.
    /// If that is the window being watched, it settles what watching was to
    /// find out, at a time when the mouse may be standing still and nothing
    /// is being asked. `isWatched` says whether a window is the one meant.
    /// Nothing else is made of it: not a press with nothing looked up yet,
    /// nor one given up on, nor another window watched or found.
    mutating func found(dragging isWatched: (Window) -> Bool) {
        guard case .watching(let window, _, _, _, _) = phase, isWatched(window) else { return }
        phase = .moving(window)
    }

    /// The window that is being dragged, once it is known to be.
    var dragged: Window? {
        if case .moving(let window) = phase { return window }
        return nil
    }

    /// Whether all that is known of the press was found out looking ahead,
    /// and is short of a window on the move.
    private var isEarly: Bool {
        switch phase {
        case .watching(_, _, _, _, let early), .dismissed(let early): return early
        case .idle, .pressed, .moving: return false
        }
    }

    /// Forgets the press and takes the zones away.
    mutating func cancel() {
        phase = .idle
        showing = nil
    }

    /// The displays were rearranged. The zones drawn are for the displays as
    /// they were, so they go, and are worked out afresh if the drag goes on.
    mutating func displaysChanged() {
        showing = nil
    }
}
