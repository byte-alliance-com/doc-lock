// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation

/// A display as the system reports it: where it is, and the part of it that
/// windows may use, which leaves out the menu bar and the Dock.
struct ScreenArea: Equatable {
    let uuid: String
    let bounds: CGRect
    let usable: CGRect
}

/// The windows on screen as the window server lists them, as far as the
/// snapper reads that list.
enum WindowList {
    /// Where the ordinary windows of the process `pid` are, in the order
    /// they are listed in, which is front to back. `list` is what
    /// `CGWindowListCopyWindowInfo` gives. Of each window only its layer,
    /// the process it belongs to and where it is are read.
    static func frames(of pid: Int, in list: [[String: Any]]) -> [CGRect] {
        list.compactMap { info in
            // Layer 0 is where ordinary windows are.
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? Int) == pid,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds as CFDictionary)
        }
    }
}

/// The mouse, the windows, the screen and the clock, as the snapper needs
/// them. The real ones are in SnapSurface.swift.
protocol SnapSurface: AnyObject {
    associatedtype Window

    /// Starts reporting the left mouse button and the modifier keys to
    /// `handler`, and presses of the other mouse buttons too if
    /// `otherButtons` is set. Stops if `handler` is nil.
    func watch(_ handler: ((SnapEvent) -> Void)?, otherButtons: Bool)
    /// Where the pointer is, in global Core Graphics coordinates.
    var pointer: CGPoint { get }
    /// Whether the left mouse button is down now, whatever has been reported.
    var leftButtonDown: Bool { get }
    /// The time in seconds, on a clock that only goes forwards.
    var now: TimeInterval { get }
    /// Runs a block once, after this many seconds.
    func after(_ delay: TimeInterval, _ block: @escaping () -> Void)

    /// The window under a point, if it can be moved and resized.
    func window(at point: CGPoint) -> Window?
    /// Whether two windows are one and the same.
    func isSame(_ a: Window, _ b: Window) -> Bool
    /// The bundle identifier of the app a window belongs to, if it has one.
    func owner(of window: Window) -> String?
    func frame(of window: Window) -> CGRect?
    func areas() -> [ScreenArea]

    /// Draws these displays' zones over them, in place of any drawn before.
    func showZones(on screens: [SnapScreen])
    /// Lights up where a window would go, or nothing.
    func highlight(_ target: SnapTarget?)
    func hideZones()

    /// Moves and resizes a window to fill `frame`, there and then.
    func place(_ window: Window, in frame: CGRect)
    /// Gives a window this size and leaves it where it is.
    func resize(_ window: Window, to size: CGSize)

    /// Where the window server has the windows on screen of the app that
    /// `window` belongs to, front to back, at this moment. What an app
    /// says of its own window runs behind while macOS is dragging it.
    func standing(of window: Window) -> [CGRect]
    /// Readies a window to be moved again and again, as `move` then does,
    /// until `endCarrying`.
    func beginCarrying(_ window: Window)
    /// Puts a window's top left corner at `origin`, and leaves its size alone.
    func move(_ window: Window, to origin: CGPoint)
    func endCarrying(_ window: Window)

    /// Called when a window being observed is moved or resized, or, with
    /// true, when it is closed.
    var onWindowChange: ((Window, Bool) -> Void)? { get set }
    /// Starts telling of a window's changes. False if its app will not
    /// tell of them, and then the window is not being observed.
    func observe(_ window: Window) -> Bool
    func stopObserving(_ window: Window)
}

/// Snaps a window into a zone of its display. While a window is dragged with
/// the snap modifier held, the zones are drawn over the displays, with the
/// one under the pointer lit up. Letting go of the mouse there moves and
/// resizes the window to fill that zone, or, on the border between zones, to
/// stretch across all of them. Letting go of the modifier first leaves the
/// window wherever it was dropped.
///
/// A window it has snapped is remembered while it stays in its zone. Dragged
/// out again it gets back the size it had before. If its display is unplugged
/// it is put back in its zone when the display returns, and if the part of
/// its display that windows may use changes, as when the Dock comes or goes,
/// it is fitted to its zone as that now is.
///
/// macOS lets go of a window it is dragging when the right button is
/// pressed, and nothing an app does keeps it from that. Where that button is
/// set to bring the zones up, the window is carried on from there: put, each
/// time the mouse moves, where the pointer holds it, until the left button
/// comes up. It is held as it stood when macOS let go of it, so it goes on
/// from where it is. Only the first such press of a drag counts: after it
/// the window is no longer macOS's to let go of.
///
/// Only watches events and never changes or withholds them, so it cannot get
/// in the way of the Dock guard's tap. Everything happens on the main thread.
final class WindowSnapper<Surface: SnapSurface> {
    /// The window server may still be finishing the drag when the button
    /// comes up, so the window is placed a moment later, in seconds.
    static var settleDelay: TimeInterval { 0.05 }
    /// After the displays change, macOS is left this long to finish
    /// rearranging the windows before any are put back, in seconds. An app
    /// too busy to say where its window is, is given as long again.
    static var displaySettle: TimeInterval { 3 }
    /// Word that a window moved may come a moment after the button that was
    /// dragging it came up. For this long after, in seconds, it is still
    /// taken for the drag.
    static var dragTail: TimeInterval { 0.5 }
    /// An app that takes longer than this to say where a window is, in
    /// seconds, is taken for one that does not say. Its window is then
    /// left alone, which keeps a slow app from holding everything else up.
    static var slowAnswer: TimeInterval { 0.125 }
    /// How far outside a window the pointer may be, in points, going by
    /// where the window server has the window, for that still to be taken
    /// for the window the pointer was dragging. A window stopped by the menu
    /// bar is left behind by a pointer that goes on up, and the window
    /// server was found to have a window up to 50 points behind where the
    /// pointer had taken it.
    static var reach: CGFloat { 100 }

    var modifier = SnapModifier.shift
    /// The layout to use on a display, given its UUID and its bounds.
    var layout: (String, CGRect) -> ZoneLayout = { .suggested(for: $1) }
    /// The space left around windows in zones.
    var spacing = ZoneSpacing.none
    /// The bundle identifiers of the apps whose windows are left alone.
    /// Those that were snapped before their app was added are let go of:
    /// they are not given a size back, nor put back.
    var excluded: Set<String> = [] {
        didSet {
            let theirs = memory.entries.map(\.window).filter { surface.owner(of: $0).map(excluded.contains) == true }
            theirs.forEach(release)
        }
    }
    /// Whether the zones are drawn only on the display the pointer is on.
    var onlyPointerDisplay = false
    /// Whether another mouse button, pressed during a drag, switches the
    /// zones on and off. While it does, every drag is looked into as it
    /// begins, so that the zones can come up the moment the button is pressed.
    var otherButtonsToggle = false {
        didSet {
            if otherButtonsToggle != oldValue && isActive { watch() }
        }
    }
    /// Whether a window dragged out of its zone gets back its old size.
    var restoresSize = true
    /// Whether windows go back to their zones when their display returns,
    /// and are fitted to them again when the Dock comes to their display or
    /// leaves it. Switched off, no window is moved but as it is dropped, or
    /// carried on in the middle of a drag.
    var putsWindowsBack = true
    /// The UUID of the connected display that a monitor which is not
    /// connected has come back as, if it has come back under another.
    var returnedAs: (String) -> String? = { _ in nil }
    /// Told, in a few words, what was done. Never anything about a window
    /// but where it went.
    var log: (String) -> Void = { _ in }

    private let surface: Surface
    private var tracker = SnapTracker<Surface.Window>()
    private var memory: SnapMemory<Surface.Window>
    /// What is drawn on screen now.
    private var drawn: SnapShowing?
    /// Another mouse button has switched the zones the other way for the
    /// drag in progress. Every press of the left button starts with it off.
    private var toggled = false
    /// A turn at which the windows in zones are gone through. A later one
    /// takes its place, and it is known by being the same one.
    private final class Turn {}
    /// The turn that has been arranged and is still to come, if any.
    private var turn: Turn?
    /// The displays have changed since the windows in zones were last all
    /// gone through, so where macOS has put them meanwhile is not held
    /// against them.
    private var rearranged = false
    /// Where each display was, and its shape, when the displays were last
    /// looked at.
    private var arrangement: [String: CGRect]?
    /// A window dragged out of its zone during the press of the button that
    /// is still going on.
    private var draggedOut: Surface.Window?
    /// A window that macOS let go of in the middle of a drag, and that is
    /// carried on until the left button comes up.
    private struct Carried {
        let window: Surface.Window
        /// Where on the window the pointer has it, from its top left corner.
        let grip: CGPoint
        /// Where it was last put.
        var put: CGPoint?
    }
    /// Who has hold of what is being dragged, in the press of the left
    /// button that is going on.
    private enum Hold {
        /// Nothing is being dragged yet: the mouse has not moved since the
        /// button went down.
        case none
        /// macOS, if it is a window, or else the app whose it is. Nothing
        /// of Doc Lock's doing either way.
        case macOS
        /// Nobody for now. macOS let go at a press of the right button,
        /// with the pointer here, and what it let go of is not yet known to
        /// be a window.
        case letGo(at: CGPoint)
        /// Doc Lock, which is carrying the window on.
        case carrying(Carried)
        /// Nobody, for what is left of the press: the window could not be
        /// taken up, or was put down again.
        case nobody
    }
    private var hold = Hold.none
    /// When the left button last came up.
    private var lastUp = -TimeInterval.infinity
    private(set) var isActive = false

    init(surface: Surface) {
        self.surface = surface
        memory = SnapMemory(same: surface.isSame)
        surface.onWindowChange = { [weak self] window, closed in self?.windowChanged(window, closed: closed) }
    }

    /// How many windows are remembered as being in zones.
    var remembered: Int { memory.entries.count }

    /// Starts or stops watching for drags. Needs Accessibility access to do
    /// anything useful. Stopping forgets the windows that were snapped.
    func setActive(_ active: Bool) {
        if active == isActive { return }
        isActive = active
        if active {
            watch()
        } else {
            surface.watch(nil, otherButtons: false)
            tracker.cancel()
            putDown()
            draggedOut = nil
            draw(nil)
            memory.forgetAll().forEach(surface.stopObserving)
        }
    }

    private func watch() {
        surface.watch({ [weak self] in self?.handle($0) }, otherButtons: otherButtonsToggle)
    }

    // MARK: - Following a drag

    func handle(_ event: SnapEvent) {
        switch event.kind {
        case .down:
            toggled = false
            draggedOut = nil
            putDown()
            hold = .none
            tracker.mouseDown()
        case .rightDown, .otherDown:
            // Only in the middle of a drag. At any other time a press of
            // another button is an ordinary click, and none of this
            // app's business.
            guard otherButtonsToggle, surface.leftButtonDown else { return }
            let pointer = event.pointer ?? surface.pointer
            toggled.toggle()
            tracker.update(armed: isArmed(by: event), pointer: pointer, desk: desk)
            // At the right button macOS lets go of the window it is
            // dragging, with the left button still down. Zones wanted or
            // not, that window is carried on. Only the first such press of
            // a drag is macOS letting go: before the mouse has moved it is
            // dragging nothing, and after that press it no longer is.
            if event.kind == .rightDown, case .macOS = hold { hold = .letGo(at: pointer) }
            takeUp()
        case .dragged where !surface.leftButtonDown:
            // The button is up already, and word of that is on its way
            // behind this. Where the pointer has got to since says nothing
            // of where the window was let go, so no zone is lit by it, and
            // no window moved.
            putDown()
        case .flagsChanged where !surface.leftButtonDown:
            // The button came up without word of it, as it does when the app
            // whose window was being dragged quits. Without this the zones
            // would appear at every press of the modifier from then on.
            tracker.cancel()
            putDown()
        case .dragged, .flagsChanged:
            // The mouse has moved with the button down. If that is a window
            // being dragged, macOS has it.
            if event.kind == .dragged, case .none = hold { hold = .macOS }
            carry()
            // With another button set to bring the zones up, a drag is
            // looked into as it begins: a press of that button can then
            // show them at once. A key pressed is no drag beginning.
            tracker.update(armed: isArmed(by: event), ahead: otherButtonsToggle && event.kind == .dragged,
                           pointer: surface.pointer, desk: desk)
            // Found to be a window on the move only now, after the press
            // that had macOS let go of it.
            takeUp()
        case .up:
            lastUp = surface.now
            draggedOut = nil
            putDown()
            if let drop = tracker.mouseUp(armed: isArmed(by: event)) { snap(drop) }
        }
        draw(visible(tracker.showing))
    }

    /// Whether snapping is wanted as things stand: the modifier is held, or
    /// another button has switched the zones on. Each undoes the other.
    private func isArmed(by event: SnapEvent) -> Bool {
        modifier.isHeld(in: event.flags) != toggled
    }

    // MARK: - Carrying a window on

    /// Takes up the window that macOS let go of, once it is known which
    /// window that is. Nothing is taken up but a window known to have been
    /// dragged, and that may be known only a moment after the press that
    /// had macOS let go: an app is behind in saying that its window moved.
    /// A window let go of is taken to have stood still since. It is held
    /// by where it stands when it is taken up, and where the pointer was at
    /// the press.
    private func takeUp() {
        guard case .letGo(let pointer) = hold, let window = tracker.dragged else { return }
        guard let stand = whereabouts(of: window, heldBy: pointer) else {
            // Its app will not say where it is, or not promptly. It stays
            // where macOS left it.
            hold = .nobody
            return
        }
        hold = .carrying(Carried(window: window, grip: CGPoint(x: pointer.x - stand.minX, y: pointer.y - stand.minY)))
        surface.beginCarrying(window)
        log("Carried on a window that macOS let go of at a right click")
    }

    /// Where a window stands at this moment. What its app says runs behind
    /// while macOS is dragging it, so the window server's word is taken
    /// where it can be told which of the app's windows this one is: the one
    /// in front, of those of its size that the pointer that was dragging it
    /// is on or within `reach` of. A window being dragged is in front of
    /// its app's others.
    private func whereabouts(of window: Surface.Window, heldBy pointer: CGPoint) -> CGRect? {
        guard let said = frame(of: window) else { return nil }
        // A window dragged out of its zone in this press was given its old
        // size back, and may no longer reach anywhere near the pointer that
        // has it. Of those of its size it is the one in front all the same.
        let shrunk = draggedOut.map { surface.isSame($0, window) } ?? false
        /// How far outside a frame the pointer is. Less than nothing inside it.
        func away(_ frame: CGRect) -> CGFloat {
            max(frame.minX - pointer.x, pointer.x - frame.maxX, frame.minY - pointer.y, pointer.y - frame.maxY)
        }
        return surface.standing(of: window).first { $0.size == said.size && (shrunk || away($0) <= Self.reach) } ?? said
    }

    /// Puts the window being carried where the pointer now has it. Only
    /// ever called with the left button down.
    private func carry() {
        guard case .carrying(var carried) = hold else { return }
        let pointer = surface.pointer
        let target = CGPoint(x: pointer.x - carried.grip.x, y: pointer.y - carried.grip.y)
        // Word of the mouse moving can pile up behind a slow app, and the
        // pointer is asked after afresh for each: where it has not moved
        // on, nor need the window.
        guard target != carried.put else { return }
        let asked = surface.now
        surface.move(carried.window, to: target)
        carried.put = target
        hold = .carrying(carried)
        // Every movement of the mouse would wait on an app this slow to
        // move its window, so it is carried no further.
        if surface.now - asked > Self.slowAnswer { putDown() }
    }

    /// Lets go of the window being carried, if one is. For what is left of
    /// the press none is taken up, whether one was still to be or not.
    private func putDown() {
        if case .carrying(let carried) = hold { surface.endCarrying(carried.window) }
        hold = .nobody
    }

    private var desk: SnapTracker<Surface.Window>.Desk {
        .init(window: { [self] point in
            // A window dragged out of its zone during this very press is
            // the one being dragged, wherever the pointer is: given its old
            // size back, it may no longer reach as far as the pointer.
            guard let window = draggedOut ?? surface.window(at: point) else { return nil }
            if let owner = surface.owner(of: window), excluded.contains(owner) { return nil }
            return window
        }, frame: { [self] in frame(of: $0) }, screens: { [self] in
            look().map { area in
                SnapScreen(uuid: area.uuid, bounds: area.bounds, usable: area.usable,
                           layout: layout(area.uuid, area.bounds), spacing: spacing)
            }
        }, now: { [self] in surface.now })
    }

    /// Looks at the displays, and notes where each one is.
    private func look() -> [ScreenArea] {
        let areas = surface.areas()
        arrangement = areas.reduce(into: [:]) { $0[$1.uuid] = $1.bounds }
        return areas
    }

    /// What a window's app says when it is asked where the window is.
    private enum Answer {
        case at(CGRect)
        /// It cannot say. The window is gone.
        case gone
        /// It took too long over it.
        case late
    }

    private func ask(_ window: Surface.Window) -> Answer {
        let asked = surface.now
        let frame = surface.frame(of: window)
        if surface.now - asked > Self.slowAnswer { return .late }
        return frame.map(Answer.at) ?? .gone
    }

    /// Asks as one of several windows gone through together. `slow` are the
    /// apps that have been late with an answer in this round, by bundle
    /// identifier. They are not asked again in it, and their other windows
    /// count as late too: an app that is not answering would keep
    /// everything waiting once for each window it has.
    private func ask(_ window: Surface.Window, sparing slow: inout Set<String>) -> Answer {
        let owner = surface.owner(of: window)
        if let owner, slow.contains(owner) { return .late }
        let answer = ask(window)
        if case .late = answer, let owner { slow.insert(owner) }
        return answer
    }

    /// Where a window is, if its app says so, and says so promptly.
    private func frame(of window: Surface.Window) -> CGRect? {
        if case .at(let frame) = ask(window) { return frame }
        return nil
    }

    /// Puts a window that was let go of over a zone into it, and remembers it.
    private func snap(_ drop: SnapTracker<Surface.Window>.Drop) {
        let target = drop.target
        let window = drop.window
        // Read before the window is moved: its size is the one it gets back.
        let before = frame(of: window)
        let due = surface.now + Self.settleDelay
        surface.after(Self.settleDelay) { [self] in
            surface.place(window, in: target.frame)
            // Counted from when it was moved, which on a busy Mac is later
            // than it was due. The clock is read once: read again it says
            // something else, and the window is known a moment later by
            // when it was moved.
            let now = surface.now
            if let before, memory.moved(window, dueAt: due, at: now) {
                confirm([Moved(window: window, before: before, at: now)], after: SnapMemory<Surface.Window>.ownMoves)
            }
        }
        let zones = target.zones.map { String($0 + 1) }.joined(separator: "+")
        log("Snapped a window into display \(target.screen + 1), zone \(zones)")

        // A window that will not say where it is cannot be followed, nor
        // can one whose app will not tell of its moves. Neither is
        // remembered: left to itself it might be put back in a zone the
        // person has since taken it out of.
        guard let before else {
            // What was known of it is of the zone it has just left.
            if memory.forget(window) { surface.stopObserving(window) }
            return
        }
        guard memory.entry(for: window) != nil || surface.observe(window) else { return }
        let area = ScreenArea(uuid: drop.screen.uuid, bounds: drop.screen.bounds, usable: drop.screen.usable)
        memory.remember(window, current: before.size, area: area, zones: target.zones.map { drop.screen.layout[$0] },
                        frame: target.frame, at: due).forEach(surface.stopObserving)
    }

    /// A window Doc Lock has moved: where it was until then, and when.
    private struct Moved {
        let window: Surface.Window
        let before: CGRect
        let at: TimeInterval
    }

    /// Once windows that have just been moved have had time to get there,
    /// asks where each one is.
    ///
    /// What an app made of the frame it was given is not always that frame,
    /// and not every app says what it did. A window that has moved without
    /// its app ever having said a word of it is let go of: see
    /// `SnapMemory.settled`.
    private func confirm(_ moved: [Moved], after delay: TimeInterval) {
        surface.after(delay) { [weak self] in
            guard let self else { return }
            var slow = Set<String>()
            // Not a window forgotten meanwhile, nor one moved again since,
            // which has its own turn coming.
            for one in moved where self.memory.entry(for: one.window)?.placedAt == one.at {
                switch self.ask(one.window, sparing: &slow) {
                case .at(let frame):
                    if !self.memory.settled(one.window, frame: frame, before: one.before) {
                        self.surface.stopObserving(one.window)
                    }
                case .gone:
                    self.release(one.window)
                case .late:
                    // Busy with what it was asked to do, as likely as not.
                    // Nothing is made of that.
                    break
                }
            }
        }
    }

    /// Forgets a window, and stops following it.
    private func release(_ window: Surface.Window) {
        memory.forget(window)
        surface.stopObserving(window)
    }

    // MARK: - Windows in zones

    /// A window that was snapped has been moved, resized or closed.
    private func windowChanged(_ window: Surface.Window, closed: Bool) {
        guard memory.entry(for: window) != nil else {
            // Word of a window that is no longer remembered.
            surface.stopObserving(window)
            return
        }
        let frame = closed ? nil : frame(of: window)
        let dragging = surface.leftButtonDown || surface.now - lastUp < Self.dragTail
        switch memory.changed(window, frame: frame, pointer: dragging ? surface.pointer : nil, at: surface.now) {
        case .kept:
            break
        case .gone:
            surface.stopObserving(window)
        case .draggedOut(let formerSize):
            surface.stopObserving(window)
            draggedOut = window
            // Its app has said that it moved, and the mouse may be standing
            // still, with nothing asked about the window since. Given its
            // old size back, it would not be taken for dragged by what it
            // says next either, having changed size as it moved. And it
            // may never move again, if macOS has let go of it. So this is
            // what the tracker goes by, if this is the window it is
            // watching, and the window is taken up if it was waiting to be.
            tracker.found { surface.isSame($0, window) }
            takeUp()
            guard restoresSize else { return }
            surface.resize(window, to: formerSize)
            log("Gave a window dragged out of its zone its size back")
        }
    }

    /// The displays were rearranged. Zones drawn for the old arrangement go,
    /// and the windows in zones are gone through once macOS has finished
    /// moving things about: see `fit`.
    func displaysChanged() {
        tracker.displaysChanged()
        draw(visible(tracker.showing))

        let present = Set(look().map(\.uuid))
        memory.displaysChanged(present: present, at: surface.now).forEach(surface.stopObserving)
        rearranged = true
        fit(after: Self.displaySettle)
    }

    /// The part of a display that windows may use may have changed, as it
    /// does when the Dock comes to a display or leaves it. There may be no
    /// other word of that. While the windows are waiting to be gone through
    /// anyway, that turn will see to it.
    ///
    /// This may be called at any time, before word of the displays changing
    /// as well as after: see `fit`.
    func areasChanged() {
        if turn == nil { fit() }
    }

    /// Goes through the windows in zones after `delay` seconds, in place of
    /// any turn arranged before.
    private func fit(after delay: TimeInterval) {
        let turn = Turn()
        self.turn = turn
        surface.after(delay) { [weak self] in
            // Arranged again meanwhile, and that turn is still to come.
            guard let self, self.turn === turn else { return }
            self.turn = nil
            self.fit()
        }
    }

    /// Goes through the windows in zones, and moves those whose zone is no
    /// longer where they are:
    ///
    /// - A window whose display was away and is back goes back in its zone.
    /// - A window on a display whose shape, place or usable part has changed
    ///   since the window was put in its zone is fitted to the zone as it
    ///   now is. That is how a window stays clear of a Dock brought to its
    ///   display after the window was put back.
    ///
    /// A zone's place is worked out afresh each time, from the display as it
    /// is and the spacing as it is set.
    ///
    /// The windows are all asked where they are first, and then moved one
    /// after the other. An app that is busy moving one window may be slow
    /// to say where another is.
    private func fit() {
        guard !memory.entries.isEmpty else {
            rearranged = false
            return
        }
        let known = arrangement
        let areas = look()
        // The displays themselves are other than they were when last looked
        // at, and no word of that has come. It may be on its way, as when
        // word of the Dock comes first, and this does as well: macOS may
        // still be moving the windows about, and is given its time.
        if !rearranged, let known, known != arrangement {
            displaysChanged()
            return
        }
        let present = Set(areas.map(\.uuid))
        // A monitor may be back under another UUID, as one moved to another
        // port is. Its windows are that display's then.
        for display in Set(memory.entries.map(\.display)).subtracting(present).sorted() {
            if let now = returnedAs(display), present.contains(now) { memory.rename(display: display, to: now) }
        }

        let started = surface.now
        var slow = Set<String>()
        var moves: [(window: Surface.Window, area: ScreenArea, frame: CGRect, before: CGRect)] = []
        var back = 0, fitted = 0, waiting = false
        for entry in memory.entries {
            // Not while its display is away. Nor a window that is where it
            // was put on a display that is as it was, nor one that
            // something else has moved since: that one is in no zone now.
            guard let area = areas.first(where: { $0.uuid == entry.display }),
                  entry.away || (entry.area != area && entry.disturbedAt == nil) else {
                memory.passedOver(entry.window)
                continue
            }
            guard putsWindowsBack else {
                // The person would rather windows stayed where they are. One
                // whose display was away is in no zone any more.
                memory.passedOver(entry.window)
                if entry.away { release(entry.window) }
                continue
            }
            // Doc Lock has only just moved it, or is about to, and does not
            // know yet what its app made of that. It waits for the next
            // turn, when that is known.
            if started - entry.placedAt < SnapMemory<Surface.Window>.ownMoves {
                waiting = true
                continue
            }
            switch ask(entry.window, sparing: &slow) {
            case .late:
                // Once may be chance, and it is asked again later.
                if memory.wasLate(entry.window) {
                    surface.stopObserving(entry.window)
                } else {
                    waiting = true
                }
            case .gone:
                // Closed, without word of it.
                release(entry.window)
            case .at(let current):
                // Windows keep their place on a display that moves. Unless
                // the displays have been changing, or the window was away,
                // nothing but Doc Lock should have moved it. If it is not
                // where it was put, something else did, and its app has not
                // said so, or not yet. It is left where it is. Should word
                // follow that the displays are changing, it was macOS, and
                // the window is seen to then.
                let stayed = current.offsetBy(dx: -area.bounds.minX, dy: -area.bounds.minY)
                    == entry.frame.offsetBy(dx: -entry.area.bounds.minX, dy: -entry.area.bounds.minY)
                if !entry.away && !rearranged && !stayed {
                    memory.strayed(entry.window, at: started)
                    continue
                }
                let frame = ZoneLayout.frame(filling: entry.zones, in: area.usable, spacing: spacing)
                if current == frame {
                    // There already, as when macOS has put it back itself.
                    memory.placed(entry.window, area: area, frame: frame, at: nil)
                    continue
                }
                moves.append((entry.window, area, frame, current))
                if entry.away {
                    back += 1
                } else {
                    fitted += 1
                }
            }
        }
        if back > 0 { log("Windows put back in their zones on a display that returned: \(back)") }
        if fitted > 0 { log("Windows fitted to their zones again: \(fitted)") }
        if !moves.isEmpty {
            moves.forEach { surface.place($0.window, in: $0.frame) }
            // Moving them takes time, and word of each move comes only when
            // all are done. So they all count as moved now, when the last
            // one has been. The clock is read once: read again it says
            // something else, and each window is known a moment later by
            // when it was moved.
            let now = surface.now
            moves.forEach { memory.placed($0.window, area: $0.area, frame: $0.frame, at: now) }
            confirm(moves.map { Moved(window: $0.window, before: $0.before, at: now) },
                    after: SnapMemory<Surface.Window>.ownMoves)
        }
        if waiting {
            fit(after: Self.displaySettle)
        } else {
            rearranged = false
        }
    }

    // MARK: - Drawing

    /// What of `showing` is to be drawn: all of it, or only the display the
    /// pointer is on.
    private func visible(_ showing: SnapShowing?) -> SnapShowing? {
        guard let showing, onlyPointerDisplay else { return showing }
        guard let under = showing.under else { return SnapShowing(screens: [], under: nil, target: nil) }
        // A target is always on the display under the pointer.
        let target = showing.target.map { SnapTarget(screen: 0, zones: $0.zones, frame: $0.frame) }
        return SnapShowing(screens: [showing.screens[under]], under: 0, target: target)
    }

    /// Brings what is on screen into line with `showing`, touching only what
    /// has changed.
    private func draw(_ showing: SnapShowing?) {
        guard showing != drawn else { return }
        defer { drawn = showing }
        guard let showing else {
            surface.hideZones()
            return
        }
        if showing.screens != drawn?.screens { surface.showZones(on: showing.screens) }
        surface.highlight(showing.target)
    }
}
