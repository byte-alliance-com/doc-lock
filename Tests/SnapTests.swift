// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for telling a window being dragged from everything else the mouse
// does, and for what the snapper then draws and moves, against made-up
// windows and a made-up screen.

import CoreGraphics
import Foundation

extension ScreenArea {
    /// The same display under another UUID.
    func renamed(_ uuid: String) -> ScreenArea {
        ScreenArea(uuid: uuid, bounds: bounds, usable: usable)
    }
}

/// A screen with windows that only writes down what is done with it.
final class FakeSurface: SnapSurface {
    var handler: ((SnapEvent) -> Void)?
    var watches = 0
    /// Whether presses of the other mouse buttons were asked for.
    var watchingOtherButtons = false
    var pointer = CGPoint.zero
    var leftButtonDown = true
    /// The window under the pointer, wherever the pointer is.
    var windowUnderPointer: Int?
    /// Set to have the window under a point be the one whose frame the point
    /// is in, as it is on a real screen, and none where there is none.
    var findsWindowsByFrame = false
    var frames: [Int: CGRect] = [:]
    /// The bundle identifier of each window's app.
    var owners: [Int: String] = [:]
    var screenAreas: [ScreenArea] = []
    /// How often the displays were asked after.
    var areasRead = 0
    var lookups = 0
    /// How often a window was asked where it is, and how long its app
    /// takes to say.
    var framesAsked = 0
    /// Which windows were asked, in order.
    var asked: [Int] = []
    var answerDelay: TimeInterval = 0
    /// How much longer the apps of some windows take to say.
    var delays: [Int: TimeInterval] = [:]
    /// The windows whose apps will not tell of their changes.
    var unfollowable: Set<Int> = []

    /// What is on screen: nil while no zones are drawn.
    var shown: [SnapScreen]?
    var highlighted: SnapTarget?
    var showings = 0
    var highlights = 0
    var hidings = 0
    var placed: [(window: Int, frame: CGRect)] = []
    /// How long moving a window takes.
    var moveTime: TimeInterval = 0
    var resized: [(window: Int, size: CGSize)] = []

    /// Where the window server has the windows of each window's app, front
    /// to back. An app with none here has none on screen.
    var stands: [Int: [CGRect]] = [:]
    /// The windows that are being carried, and how often one was taken up
    /// and put down.
    var carrying: [Int] = []
    var takenUp = 0, putDown = 0
    var moved: [(window: Int, origin: CGPoint)] = []

    /// The windows being observed, and how often one was let go of.
    var observed: [Int] = []
    var stops = 0
    var onWindowChange: ((Int, Bool) -> Void)?

    /// Set to have the clock move on a little every time it is read, as a
    /// real one does. Otherwise it stands still but for `wait` and for apps
    /// taking their time.
    var ticking = false
    private var time: TimeInterval = 1000
    var now: TimeInterval {
        get {
            if ticking { time += 1.0 / 1_048_576 }
            return time
        }
        set { time = newValue }
    }
    private var timers: [(at: TimeInterval, block: () -> Void)] = []
    /// How many blocks are waiting for their time.
    var arranged: Int { timers.count }

    func watch(_ handler: ((SnapEvent) -> Void)?, otherButtons: Bool) {
        watches += 1
        self.handler = handler
        watchingOtherButtons = otherButtons
    }

    func after(_ delay: TimeInterval, _ block: @escaping () -> Void) {
        timers.append((now + delay, block))
    }

    /// Lets time pass, running whatever falls due.
    func wait(_ seconds: TimeInterval) {
        time += seconds
        let moment = time
        let due = timers.filter { $0.at <= moment }
        timers.removeAll { $0.at <= moment }
        due.forEach { $0.block() }
    }

    func window(at point: CGPoint) -> Int? {
        lookups += 1
        if findsWindowsByFrame { return frames.keys.sorted().first { frames[$0]?.contains(point) == true } }
        return windowUnderPointer
    }

    func isSame(_ a: Int, _ b: Int) -> Bool { a == b }
    func owner(of window: Int) -> String? { owners[window] }
    func frame(of window: Int) -> CGRect? {
        framesAsked += 1
        asked.append(window)
        now += answerDelay + (delays[window] ?? 0)
        return frames[window]
    }
    func areas() -> [ScreenArea] {
        areasRead += 1
        return screenAreas
    }

    func showZones(on screens: [SnapScreen]) {
        showings += 1
        shown = screens
        highlighted = nil
    }

    func highlight(_ target: SnapTarget?) {
        highlights += 1
        highlighted = target
    }

    func hideZones() {
        hidings += 1
        shown = nil
        highlighted = nil
    }

    func place(_ window: Int, in frame: CGRect) {
        placed.append((window, frame))
        time += moveTime
    }

    func resize(_ window: Int, to size: CGSize) {
        resized.append((window, size))
    }

    func standing(of window: Int) -> [CGRect] { stands[window] ?? [] }

    func beginCarrying(_ window: Int) {
        takenUp += 1
        carrying.append(window)
    }

    func move(_ window: Int, to origin: CGPoint) {
        moved.append((window, origin))
        time += moveTime
    }

    func endCarrying(_ window: Int) {
        putDown += 1
        carrying.removeAll { $0 == window }
    }

    func observe(_ window: Int) -> Bool {
        guard !unfollowable.contains(window) else { return false }
        observed.append(window)
        return true
    }

    func stopObserving(_ window: Int) {
        stops += 1
        observed.removeAll { $0 == window }
    }

    /// The app does as it was last asked: the window is where it was put.
    func settle() {
        guard let last = placed.last else { return }
        frames[last.window] = last.frame
    }

    /// Word from the window's app that it moved or changed size.
    func report(_ window: Int, closed: Bool = false) {
        onWindowChange?(window, closed)
    }
}

func runSnapTests() {
    // MARK: The keys

    expect(SnapModifier.allCases == [.shift, .control, .command], "Option is left to macOS, which tiles with it")
    expect(SnapModifier.allCases.map(\.title) == ["Shift (⇧)", "Control (⌃)", "Command (⌘)"], "each key has a name")
    expect(SnapModifier.allCases.map(\.mask) == [1 << 17, 1 << 18, 1 << 20], "and its bit among the modifier flags")
    for modifier in SnapModifier.allCases {
        expect(modifier.isHeld(in: modifier.mask | 1 << 16), "\(modifier) is held when its bit is set, whatever else is")
        expect(!modifier.isHeld(in: ~modifier.mask), "\(modifier) is not held when only other bits are set")
    }

    // MARK: Following a drag

    // One 1000 by 800 display split into halves, with a 25-point menu bar.
    let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let usable = CGRect(x: 0, y: 25, width: 1000, height: 775)
    let halves = SnapScreen(uuid: "one", bounds: bounds, usable: usable, layout: .halves)
    let leftHalf = CGRect(x: 0, y: 25, width: 500, height: 775)
    let rightHalf = CGRect(x: 500, y: 25, width: 500, height: 775)
    let inLeft = CGPoint(x: 200, y: 400), inRight = CGPoint(x: 800, y: 400), onBorder = CGPoint(x: 505, y: 400)
    let start = CGRect(x: 100, y: 100, width: 400, height: 300)

    /// A desk with one window, counting how often it is asked, and a clock
    /// that stands still until it is set.
    final class Desk {
        var window: Int? = 7
        var frame: CGRect?
        var screens: [SnapScreen]
        var now: TimeInterval = 0
        var windowLookups = 0, frameLookups = 0, screenLookups = 0

        init(frame: CGRect?, screens: [SnapScreen]) {
            self.frame = frame
            self.screens = screens
        }

        var desk: SnapTracker<Int>.Desk {
            .init(window: { [unowned self] _ in self.windowLookups += 1; return self.window },
                  frame: { [unowned self] _ in self.frameLookups += 1; return self.frame },
                  screens: { [unowned self] in self.screenLookups += 1; return self.screens },
                  now: { [unowned self] in self.now })
        }
    }

    // An ordinary drag, with no modifier, costs nothing.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(desk.windowLookups == 0 && tracker.showing == nil, "with no button down nothing is looked up")
        tracker.mouseDown()
        tracker.update(armed: false, pointer: inLeft, desk: desk.desk)
        tracker.update(armed: false, pointer: inRight, desk: desk.desk)
        expect(desk.windowLookups == 0 && desk.frameLookups == 0, "without the modifier nothing is looked up")
        expect(tracker.mouseUp(armed: false) == nil, "and nothing is snapped")
    }

    // A window dragged with the modifier held snaps where it is let go.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(desk.windowLookups == 1 && tracker.showing == nil, "the window is looked up, but has not moved yet")
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing == nil, "a window that stays put is not being dragged")
        desk.frame = start.offsetBy(dx: 30, dy: 10)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing?.screens == [halves], "once the window moves the zones appear")
        expect(tracker.showing?.target == SnapTarget(screen: 0, zones: [0], frame: leftHalf), "with the one under the pointer lit")
        expect(desk.windowLookups == 1 && desk.screenLookups == 1, "the window and the displays are looked up once")

        tracker.update(armed: true, pointer: inRight, desk: desk.desk)
        expect(tracker.showing?.target?.frame == rightHalf, "the lit zone follows the pointer")
        tracker.update(armed: true, pointer: onBorder, desk: desk.desk)
        expect(tracker.showing?.target == SnapTarget(screen: 0, zones: [0, 1], frame: usable), "and spans both on their border")
        expect(desk.frameLookups == 3 && desk.screenLookups == 1, "nothing more is looked up once the drag is known")

        // Letting go of the modifier takes the zones away; holding it again brings them back.
        tracker.update(armed: false, pointer: inRight, desk: desk.desk)
        expect(tracker.showing == nil, "letting go of the modifier takes the zones away")
        let wide = SnapScreen(uuid: "one", bounds: bounds, usable: usable, layout: .thirds)
        desk.screens = [wide]
        tracker.update(armed: true, pointer: inRight, desk: desk.desk)
        expect(tracker.showing?.screens == [wide] && desk.screenLookups == 2, "and holding it again looks at the displays afresh")

        let drop = tracker.mouseUp(armed: true)
        expect(drop?.window == 7 && drop?.target.frame == wide.zones[2], "the window goes to the zone it was let go over")
        expect(tracker.showing == nil, "and the zones go away")
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing == nil && desk.windowLookups == 1, "after the button is up nothing more happens")
    }

    // Letting go of the modifier first leaves the window where it is dropped.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = start.offsetBy(dx: 5, dy: 0)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing != nil, "the zones are showing")
        expect(tracker.mouseUp(armed: false) == nil, "a window let go without the modifier is not snapped")
        expect(tracker.showing == nil, "and the zones go away")
    }

    // Let go outside every zone.
    do {
        let none = SnapScreen(uuid: "one", bounds: bounds, usable: usable, layout: .none)
        let desk = Desk(frame: start, screens: [none])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = start.offsetBy(dx: 5, dy: 0)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing == SnapShowing(screens: [none], under: 0, target: nil), "a display with no zones lights nothing")
        expect(tracker.mouseUp(armed: true) == nil, "and a window let go there is not snapped")
    }

    // Let go before the window ever moved.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.mouseUp(armed: true) == nil, "a click with the modifier held snaps nothing")
    }

    // Nothing to drag: no window there, or one that will not say where it is.
    for (window, frame) in [(nil, start), (7, nil)] as [(Int?, CGRect?)] {
        let desk = Desk(frame: frame, screens: [halves])
        desk.window = window
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.window = 7
        desk.frame = start.offsetBy(dx: 50, dy: 50)
        tracker.update(armed: true, pointer: inRight, desk: desk.desk)
        expect(tracker.showing == nil && desk.windowLookups == 1, "what cannot be snapped is looked up once and then left alone")
        expect(tracker.mouseUp(armed: true) == nil, "and is not snapped")
    }

    // While the window is watched, with the modifier let go it is not asked
    // anything, however far the pointer goes meanwhile.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = start.offsetBy(dx: 600, dy: 0)
        tracker.update(armed: false, pointer: inRight, desk: desk.desk)
        expect(tracker.showing == nil && desk.frameLookups == 1, "with the modifier let go the window is not even asked")
        tracker.update(armed: true, pointer: inRight, desk: desk.desk)
        expect(tracker.showing?.target?.frame == rightHalf,
               "a window found to have come along with the pointer is being dragged, however far that was")
    }

    // An app that stops saying where its window is, is asked nothing more.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = nil
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing == nil && desk.frameLookups == 2, "a window that stops answering is not taken to have moved")
        desk.frame = start.offsetBy(dx: 30, dy: 0)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing == nil && desk.frameLookups == 2, "and is not asked again")
        expect(tracker.mouseUp(armed: true) == nil, "nor snapped")
    }

    // A window that stays put while the pointer goes on is not being dragged:
    // something inside it is, such as a selection. But what an app says of a
    // window that is being dragged runs behind the pointer, so the window is
    // asked where it is until the pointer has been too far away for too long.
    do {
        let patience = SnapTracker<Int>.patience, grace = SnapTracker<Int>.grace
        expect(patience == 48 && grace == 0.5, "a window 48 points behind the pointer has half a second to be found moving")
        // Along either axis, either way.
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] as [(CGFloat, CGFloat)] {
            let desk = Desk(frame: start, screens: [halves])
            var tracker = SnapTracker<Int>()
            func pointer(_ gone: CGFloat) -> CGPoint { CGPoint(x: inLeft.x + dx * gone, y: inLeft.y + dy * gone) }
            tracker.mouseDown()
            tracker.update(armed: true, pointer: pointer(0), desk: desk.desk)
            // Within reach of where it began, time does not count.
            desk.now = 100
            tracker.update(armed: true, pointer: pointer(patience), desk: desk.desk)
            desk.now = 200
            tracker.update(armed: true, pointer: pointer(patience), desk: desk.desk)
            // Out of reach, it counts from here.
            tracker.update(armed: true, pointer: pointer(patience + 1), desk: desk.desk)
            desk.now = 200 + grace
            tracker.update(armed: true, pointer: pointer(patience + 2), desk: desk.desk)
            expect(desk.frameLookups == 5, "the window is asked for half a second after the pointer went out of reach (\(dx), \(dy)): \(desk.frameLookups)")
            desk.now = 200 + grace + 0.001
            tracker.update(armed: true, pointer: pointer(patience + 3), desk: desk.desk)
            desk.frame = start.offsetBy(dx: 50, dy: 50)
            tracker.update(armed: true, pointer: pointer(patience + 4), desk: desk.desk)
            expect(desk.frameLookups == 6 && tracker.showing == nil,
                   "and once more after that, for the last time (\(dx), \(dy)): \(desk.frameLookups)")
            expect(tracker.mouseUp(armed: true) == nil, "nor is it snapped")
        }

        // What went wrong on macOS 27: the pointer was 60 to 80 points on
        // before the app said its window had moved. Each of these was a
        // drag with no zones.
        for (gone, late) in [(61, 0.36), (67, 0.02), (79, 0.11), (250, 0.5)] as [(CGFloat, TimeInterval)] {
            let desk = Desk(frame: start, screens: [halves])
            var tracker = SnapTracker<Int>()
            tracker.mouseDown()
            tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
            desk.now = 7
            tracker.update(armed: true, pointer: CGPoint(x: inLeft.x + 49, y: inLeft.y), desk: desk.desk)
            desk.now = 7 + late
            tracker.update(armed: true, pointer: CGPoint(x: inLeft.x + gone - 1, y: inLeft.y), desk: desk.desk)
            expect(tracker.showing == nil, "a window whose app has not said it moved is not yet known to be dragged")
            desk.frame = start.offsetBy(dx: gone - 20, dy: 0)
            tracker.update(armed: true, pointer: CGPoint(x: inLeft.x + gone, y: inLeft.y), desk: desk.desk)
            expect(tracker.showing?.target?.frame == leftHalf,
                   "but is as soon as it says so, with the pointer \(gone) points on and \(late) seconds after it left")
        }

        // The half second runs from when the pointer was first found out of
        // reach, wherever it goes after that.
        do {
            let desk = Desk(frame: start, screens: [halves])
            var tracker = SnapTracker<Int>()
            tracker.mouseDown()
            tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
            desk.now = 50
            tracker.update(armed: true, pointer: CGPoint(x: inLeft.x + 49, y: inLeft.y), desk: desk.desk)
            desk.now = 50.2
            tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
            desk.now = 50.6
            tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
            desk.frame = start.offsetBy(dx: 5, dy: 0)
            tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
            expect(desk.frameLookups == 4 && tracker.showing == nil, "coming back within reach does not start the half second over")
        }

        // At the very end of that a window may still be found to have moved.
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        let away = CGPoint(x: inLeft.x + patience + 1, y: inLeft.y - patience - 1)
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.now = 3
        tracker.update(armed: true, pointer: away, desk: desk.desk)
        desk.now = 3 + grace + 10
        desk.frame = start.offsetBy(dx: patience, dy: -patience)
        tracker.update(armed: true, pointer: away, desk: desk.desk)
        expect(tracker.showing != nil, "a window found to have moved is being dragged, however late it is found")
    }

    // A resize that goes on and on is given up on as well.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        for step in 1...10 {
            let grown = CGFloat(step * 10)
            desk.now = Double(step) * 0.2
            desk.frame = CGRect(x: start.minX - grown, y: start.minY, width: start.width + grown, height: start.height)
            tracker.update(armed: true, pointer: CGPoint(x: inLeft.x - grown, y: inLeft.y), desk: desk.desk)
        }
        // Out of reach at the fifth step, a second in, and given up on at
        // the eighth, the first that is more than half a second after.
        expect(desk.frameLookups == 9 && tracker.showing == nil,
               "a window still being resized half a second after the pointer went out of reach is asked nothing more: \(desk.frameLookups)")
    }

    // MARK: Looking ahead

    // With another mouse button set to bring the zones up, a drag is looked
    // into from its start, and the zones are there the moment they are wanted.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        expect(desk.windowLookups == 0, "with no button down nothing is looked up, ahead or not")
        tracker.mouseDown()
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        expect(desk.windowLookups == 1 && desk.frameLookups == 1 && tracker.showing == nil,
               "looking ahead, the window is looked up as the drag begins")
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        expect(desk.frameLookups == 2 && tracker.showing == nil, "and asked where it is as the drag goes on")
        tracker.update(armed: false, pointer: inLeft, desk: desk.desk)
        expect(desk.frameLookups == 2, "but only by what is looking ahead: a key pressed asks nothing")
        desk.frame = start.offsetBy(dx: 30, dy: 10)
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        expect(desk.frameLookups == 3 && tracker.showing == nil && desk.screenLookups == 0,
               "a window found to be moving brings up no zones that nobody wants")
        tracker.update(armed: false, ahead: true, pointer: inRight, desk: desk.desk)
        expect(desk.frameLookups == 3, "and is asked nothing more")
        expect(tracker.mouseUp(armed: false) == nil, "let go like that, it is not snapped")

        // The same again, and this time the zones are wanted, with the
        // window standing still.
        tracker.mouseDown()
        desk.frame = start
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        desk.frame = start.offsetBy(dx: 30, dy: 10)
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        let asked = desk.frameLookups
        tracker.update(armed: true, pointer: inRight, desk: desk.desk)
        expect(tracker.showing?.target?.frame == rightHalf && desk.frameLookups == asked && desk.windowLookups == 2,
               "the zones appear the moment they are wanted, with nothing more to find out")
        tracker.update(armed: false, ahead: true, pointer: inRight, desk: desk.desk)
        expect(tracker.showing == nil, "and go when they no longer are")
        tracker.update(armed: true, ahead: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.mouseUp(armed: true)?.target.frame == leftHalf, "wanted again, the window snaps where it is let go")
    }

    // Looking ahead settles nothing but that. A window not yet found to be
    // moving when the zones are first wanted is asked about once more, and
    // if it is standing still the press is looked into afresh, as it would
    // have been without.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        desk.window = 8
        tracker.update(armed: true, ahead: true, pointer: inRight, desk: desk.desk)
        expect(desk.windowLookups == 2 && desk.frameLookups == 3 && tracker.showing == nil,
               "when the zones are first wanted the window watched is asked about once more, and the one under the pointer looked up afresh")
        tracker.update(armed: true, ahead: true, pointer: inRight, desk: desk.desk)
        expect(desk.windowLookups == 2 && desk.frameLookups == 4, "and only then")

        // With the zones no longer wanted, the drag goes on being looked
        // into ahead: a window found moving meanwhile is known of.
        tracker.update(armed: false, pointer: inRight, desk: desk.desk)
        expect(desk.frameLookups == 4, "with the zones no longer wanted, a key pressed asks nothing")
        tracker.update(armed: false, ahead: true, pointer: inRight, desk: desk.desk)
        expect(desk.frameLookups == 5 && tracker.dragged == nil, "and the drag goes on being looked into ahead")
        desk.frame = start.offsetBy(dx: 9, dy: 0)
        tracker.update(armed: false, ahead: true, pointer: inRight, desk: desk.desk)
        expect(tracker.dragged == 8 && tracker.showing == nil && desk.windowLookups == 2,
               "so a window found moving meanwhile is known of, and brings up no zones that nobody wants")
        tracker.update(armed: true, ahead: true, pointer: inRight, desk: desk.desk)
        expect(tracker.mouseUp(armed: true)?.window == 8, "the window that snaps is the one found when the zones were wanted")
    }

    // A short pull at a window and a pause: its app says that it moved, with
    // no word of the mouse since to have it asked. It may never move again,
    // if what has the zones wanted is the press at which macOS lets go of it.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        desk.frame = start.offsetBy(dx: 12, dy: 4)
        // Nothing would be found by looking afresh.
        desk.window = nil
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.dragged == 7 && tracker.showing?.target?.frame == leftHalf,
               "a window that moved since it was last asked about is found to have, when the zones are first wanted")
        expect(desk.windowLookups == 1 && desk.frameLookups == 2, "by asking about it once more, and with no looking afresh")
        tracker.update(armed: true, pointer: inRight, desk: desk.desk)
        expect(desk.frameLookups == 2 && tracker.mouseUp(armed: true)?.target.frame == rightHalf, "after which it is a drag like any other")
    }
    do {
        // One that changed size as it moved is being resized, or was tiled
        // and has its old size back. Either way it is looked into afresh.
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        desk.frame = CGRect(x: start.minX + 12, y: start.minY, width: start.width - 12, height: start.height)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.dragged == nil && tracker.showing == nil && desk.windowLookups == 2 && desk.frameLookups == 3,
               "a window that changed size as it moved is not taken for dragged when the zones are first wanted")
        desk.frame = CGRect(x: start.minX + 20, y: start.minY, width: start.width - 12, height: start.height)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.dragged == 7, "but is if it then moves at that size")
    }
    do {
        // And one whose app has stopped saying where it is.
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        desk.frame = nil
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = start.offsetBy(dx: 12, dy: 4)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.dragged == nil && desk.windowLookups == 2 && desk.frameLookups == 3,
               "a window whose app would not say where it is when the zones were first wanted is given up on for good")
    }

    // What looking ahead gave up on is not given up on for good.
    do {
        // No window under the pointer as the drag began.
        let desk = Desk(frame: start, screens: [halves])
        desk.window = nil
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        tracker.update(armed: false, ahead: true, pointer: inRight, desk: desk.desk)
        expect(desk.windowLookups == 1, "looking ahead, a drag of no window is looked up once")
        desk.window = 7
        tracker.update(armed: true, ahead: true, pointer: inRight, desk: desk.desk)
        expect(desk.windowLookups == 2 && desk.frameLookups == 1, "and again when the zones are wanted")
        desk.frame = start.offsetBy(dx: 5, dy: 0)
        tracker.update(armed: true, ahead: true, pointer: inRight, desk: desk.desk)
        expect(tracker.showing != nil, "so a window that came under the pointer since can be snapped")
    }
    do {
        // A window that stayed put for too long, or stopped answering.
        for silent in [false, true] {
            let desk = Desk(frame: start, screens: [halves])
            var tracker = SnapTracker<Int>()
            let away = CGPoint(x: inLeft.x + 60, y: inLeft.y)
            tracker.mouseDown()
            tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
            tracker.update(armed: false, ahead: true, pointer: away, desk: desk.desk)
            desk.now = 0.6
            if silent { desk.frame = nil }
            tracker.update(armed: false, ahead: true, pointer: away, desk: desk.desk)
            desk.frame = start
            tracker.update(armed: false, ahead: true, pointer: away, desk: desk.desk)
            expect(desk.frameLookups == 3 && desk.windowLookups == 1,
                   "looking ahead, a window is given up on as it is otherwise (silent: \(silent))")
            tracker.update(armed: true, ahead: true, pointer: away, desk: desk.desk)
            expect(desk.windowLookups == 2 && desk.frameLookups == 4, "and looked up again when the zones are wanted")
            desk.now = 0.7
            desk.frame = start.offsetBy(dx: 5, dy: 0)
            tracker.update(armed: true, ahead: true, pointer: away, desk: desk.desk)
            expect(tracker.showing != nil, "to be snapped if it is moving by then")
        }
    }

    // Given up on with the zones wanted, it is for good.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        let away = CGPoint(x: inLeft.x + 60, y: inLeft.y)
        tracker.mouseDown()
        tracker.update(armed: true, ahead: true, pointer: inLeft, desk: desk.desk)
        tracker.update(armed: true, ahead: true, pointer: away, desk: desk.desk)
        desk.now = 0.6
        tracker.update(armed: true, ahead: true, pointer: away, desk: desk.desk)
        tracker.update(armed: false, ahead: true, pointer: away, desk: desk.desk)
        desk.frame = start.offsetBy(dx: 5, dy: 0)
        tracker.update(armed: true, ahead: true, pointer: away, desk: desk.desk)
        tracker.update(armed: true, ahead: true, pointer: away, desk: desk.desk)
        expect(desk.windowLookups == 1 && desk.frameLookups == 3 && tracker.showing == nil,
               "a window given up on with the zones wanted is not looked up again, looking ahead or not")
    }
    do {
        // And so it is when nothing was there to begin with.
        let desk = Desk(frame: start, screens: [halves])
        desk.window = nil
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, ahead: true, pointer: inLeft, desk: desk.desk)
        desk.window = 7
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        tracker.update(armed: true, ahead: true, pointer: inLeft, desk: desk.desk)
        expect(desk.windowLookups == 1, "a drag of no window, found with the zones wanted, is not looked up again")
    }

    // A window resized by its bottom or right edge stays where it is.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = CGRect(x: start.minX, y: start.minY, width: start.width + 30, height: start.height + 20)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing == nil, "a window that grows where it stands is not being dragged")
        // What it grew to is what it is compared with from then on.
        desk.frame = CGRect(x: start.minX + 5, y: start.minY, width: start.width + 30, height: start.height + 20)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing != nil, "but if it then moves at that size, it is")
    }

    // The displays are rearranged in the middle of a drag.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = start.offsetBy(dx: 5, dy: 0)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing?.screens == [halves], "the zones are showing")
        let moved = SnapScreen(uuid: "one", bounds: bounds, usable: usable.insetBy(dx: 0, dy: 20), layout: .halves)
        desk.screens = [moved]
        tracker.displaysChanged()
        expect(tracker.showing == nil, "zones drawn for displays as they were are taken away")
        expect(tracker.mouseUp(armed: true) == nil, "a window let go before they are drawn again is left where it is")
    }
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = start.offsetBy(dx: 5, dy: 0)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        let moved = SnapScreen(uuid: "one", bounds: bounds, usable: usable.insetBy(dx: 0, dy: 20), layout: .halves)
        desk.screens = [moved]
        tracker.displaysChanged()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing?.screens == [moved] && desk.screenLookups == 2, "and worked out afresh as the drag goes on")
        expect(tracker.mouseUp(armed: true)?.target.frame == moved.zones[0], "so the window goes where the zone now is")
    }

    // A window resized by its top or left edge moves too, but changes size.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        for step in 1...5 {
            let grown = CGFloat(step * 20)
            desk.frame = CGRect(x: start.minX - grown, y: start.minY - grown,
                                width: start.width + grown, height: start.height + grown)
            tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
            expect(tracker.showing == nil, "a window being resized is not being dragged (step \(step))")
        }
        expect(tracker.mouseUp(armed: true) == nil, "and is not snapped")
    }

    // macOS gives a tiled window its old size back as a drag begins.
    do {
        let desk = Desk(frame: CGRect(x: 0, y: 25, width: 500, height: 775), screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = CGRect(x: 60, y: 40, width: 400, height: 300)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing == nil, "the change of size alone is not yet a drag")
        desk.frame = CGRect(x: 90, y: 60, width: 400, height: 300)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing != nil, "but the movement that follows is")
    }

    // A new press starts over, and cancelling forgets everything.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = start.offsetBy(dx: 5, dy: 0)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        tracker.mouseDown()
        expect(tracker.showing == nil, "a new press takes the zones away")
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(desk.windowLookups == 2, "and looks the window up again")
        desk.frame = start.offsetBy(dx: 10, dy: 0)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing != nil, "the zones are showing again")
        tracker.cancel()
        expect(tracker.showing == nil && tracker.mouseUp(armed: true) == nil, "cancelling forgets the drag")
    }

    // The window being dragged is known once it has been found moving, and
    // not before: nothing else is ever carried on.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        expect(tracker.dragged == nil, "with no button down no window is being dragged")
        tracker.mouseDown()
        expect(tracker.dragged == nil, "nor is one known of at the press")
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.dragged == nil, "a window that has been looked up is not known to be dragged until it moves")
        desk.frame = start.offsetBy(dx: 30, dy: 10)
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.dragged == 7 && tracker.showing == nil, "found moving, it is the window being dragged, zones or none")
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.dragged == 7 && tracker.showing != nil, "and still is with the zones up")
        expect(tracker.mouseUp(armed: true)?.window == 7 && tracker.dragged == nil, "until the button comes up")
    }
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        desk.window = nil
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.dragged == nil, "what is given up on is no window being dragged")
        tracker.mouseDown()
        desk.window = 7
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = start.offsetBy(dx: 5, dy: 0)
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        tracker.cancel()
        expect(tracker.dragged == nil, "and cancelling forgets the one that was")
    }

    // Word from elsewhere that a window was dragged settles it for the
    // window being watched, and for nothing else.
    do {
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        var asked: [Int] = []
        tracker.found { asked.append($0); return true }
        expect(tracker.dragged == nil && asked.isEmpty, "with no button down, word of a window dragged starts nothing")
        tracker.mouseDown()
        tracker.found { asked.append($0); return true }
        expect(tracker.dragged == nil && asked.isEmpty, "nor does it with nothing looked up yet")
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        tracker.found { asked.append($0); return false }
        expect(tracker.dragged == nil && asked == [7], "word of another window than the one being watched changes nothing")
        tracker.found { $0 == 7 }
        expect(tracker.dragged == 7 && tracker.showing == nil && desk.frameLookups == 1,
               "word of the window being watched settles that it is dragged, with nothing asked and no zones that nobody wants")
        // Gone from under the pointer, were anything to look afresh.
        desk.window = nil
        tracker.update(armed: true, pointer: inRight, desk: desk.desk)
        expect(tracker.showing?.target?.frame == rightHalf && desk.frameLookups == 1 && desk.windowLookups == 1,
               "the zones are then there the moment they are wanted, with nothing more to find out")
        tracker.found { asked.append($0); return true }
        expect(tracker.dragged == 7 && asked == [7], "word of a window when one is known to be dragged already changes nothing")
        expect(tracker.mouseUp(armed: true)?.window == 7, "and the window snaps where it is let go")
    }
    do {
        // A window watched with the zones wanted, and one that has changed
        // size since: all the same.
        let desk = Desk(frame: start, screens: [halves])
        var tracker = SnapTracker<Int>()
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        desk.frame = CGRect(x: start.minX + 30, y: start.minY + 10, width: 200, height: 150)
        tracker.found { $0 == 7 }
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        expect(tracker.showing != nil && desk.frameLookups == 1,
               "word that the window watched is dragged holds though the window has changed size since")
    }
    do {
        // What was given up on stays given up on.
        let desk = Desk(frame: start, screens: [halves])
        desk.window = nil
        var tracker = SnapTracker<Int>()
        var asked = 0
        tracker.mouseDown()
        tracker.update(armed: false, ahead: true, pointer: inLeft, desk: desk.desk)
        tracker.found { _ in asked += 1; return true }
        tracker.mouseDown()
        tracker.update(armed: true, pointer: inLeft, desk: desk.desk)
        tracker.found { _ in asked += 1; return true }
        expect(tracker.dragged == nil && asked == 0, "word of a window dragged does not bring back a press that was given up on, looking ahead or not")
    }

    // MARK: The snapper

    let shift = SnapModifier.shift.mask
    let control = SnapModifier.control.mask
    func event(_ kind: SnapEvent.Kind, _ flags: UInt = 0) -> SnapEvent { SnapEvent(kind: kind, flags: flags) }

    do {
        let surface = FakeSurface()
        surface.screenAreas = [ScreenArea(uuid: "one", bounds: bounds, usable: usable)]
        surface.windowUnderPointer = 7
        surface.frames[7] = start
        let snapper = WindowSnapper(surface: surface)
        expect(!snapper.isActive && surface.handler == nil, "a snapper does not watch until told to")
        snapper.setActive(false)
        expect(surface.watches == 0, "and stopping one that never started does nothing")
        snapper.setActive(true)
        snapper.setActive(true)
        expect(snapper.isActive && surface.handler != nil && surface.watches == 1, "starting it watches the mouse, once")

        // A drag with Shift held, as the surface would report it.
        surface.pointer = inLeft
        surface.handler?(event(.down, shift))
        surface.handler?(event(.dragged, shift))
        expect(surface.shown == nil && surface.lookups == 1, "the window is looked up, but has not moved yet")
        surface.frames[7] = start.offsetBy(dx: 40, dy: 0)
        surface.handler?(event(.dragged, shift))
        // A plain display gets halves unless a layout was chosen.
        expect(surface.shown == [halves], "the zones of the suggested layout are drawn")
        expect(surface.highlighted?.frame == leftHalf, "with the one under the pointer lit")
        expect(surface.showings == 1 && surface.highlights == 1, "drawn once")

        surface.handler?(event(.dragged, shift))
        expect(surface.showings == 1 && surface.highlights == 1, "nothing is drawn again while nothing changes")
        surface.pointer = inRight
        surface.handler?(event(.dragged, shift))
        expect(surface.highlighted?.frame == rightHalf, "the lit zone follows the pointer")
        expect(surface.showings == 1 && surface.highlights == 2, "without the zones being drawn again")

        // Shift let go and held again, with the mouse still.
        surface.handler?(event(.flagsChanged, 0))
        expect(surface.shown == nil && surface.hidings == 1, "letting go of Shift takes the zones away")
        surface.handler?(event(.flagsChanged, control))
        expect(surface.shown == nil, "Control is not the key")
        surface.handler?(event(.flagsChanged, shift))
        expect(surface.shown == [halves] && surface.showings == 2, "holding Shift again brings them back")

        surface.handler?(event(.up, shift))
        expect(surface.shown == nil && surface.hidings == 2, "letting go of the mouse takes the zones away")
        surface.wait(0.03)
        expect(surface.placed.isEmpty, "the window is not moved while the drag may still be ending")
        surface.wait(0.03)
        expect(surface.placed.count == 1, "a moment later, once the drag is over, it is snapped")
        if let placed = surface.placed.first {
            expect(placed.window == 7 && placed.frame == rightHalf, "into the zone that was lit")
        }
    }

    // Another key, another layout, and stopping in the middle of a drag.
    do {
        let surface = FakeSurface()
        surface.screenAreas = [ScreenArea(uuid: "one", bounds: bounds, usable: usable),
                               ScreenArea(uuid: "two", bounds: bounds.offsetBy(dx: 1000, dy: 0),
                                          usable: usable.offsetBy(dx: 1000, dy: 0))]
        surface.windowUnderPointer = 3
        surface.frames[3] = start
        let snapper = WindowSnapper(surface: surface)
        snapper.modifier = .control
        var asked: [String] = []
        snapper.layout = { uuid, _ in
            asked.append(uuid)
            return uuid == "one" ? .thirds : .none
        }
        snapper.setActive(true)
        surface.pointer = inLeft

        snapper.handle(event(.down, shift))
        snapper.handle(event(.dragged, shift))
        expect(surface.lookups == 0, "Shift is no longer the key")
        snapper.handle(event(.dragged, control))
        surface.frames[3] = start.offsetBy(dx: 0, dy: 40)
        snapper.handle(event(.dragged, control))
        expect(asked == ["one", "two"], "each display is asked for its layout")
        expect(surface.shown?.map(\.zones.count) == [3, 0], "and gets its own zones")
        expect(surface.highlighted?.zones == [0], "the first third is lit")

        snapper.setActive(false)
        expect(!snapper.isActive && surface.handler == nil, "stopping the snapper stops the watching")
        expect(surface.shown == nil, "and takes the zones away")
        snapper.handle(event(.up, control))
        surface.wait(0.0625)
        expect(surface.placed.isEmpty, "a drag that was under way is forgotten")
    }

    // A release that is never reported: the app whose window was being
    // dragged quit, or another user took the Mac over.
    do {
        let surface = FakeSurface()
        surface.screenAreas = [ScreenArea(uuid: "one", bounds: bounds, usable: usable)]
        surface.windowUnderPointer = 7
        surface.frames[7] = start
        let snapper = WindowSnapper(surface: surface)
        snapper.setActive(true)
        surface.pointer = inLeft
        snapper.handle(event(.down, shift))
        snapper.handle(event(.dragged, shift))
        surface.frames[7] = start.offsetBy(dx: 40, dy: 0)
        snapper.handle(event(.dragged, shift))
        expect(surface.shown == [halves], "the zones are showing")

        // Shift is let go and pressed again with the button still down: the
        // drag goes on.
        snapper.handle(event(.flagsChanged, 0))
        snapper.handle(event(.flagsChanged, shift))
        expect(surface.shown == [halves], "while the button is down the modifier brings the zones back")

        // The button comes up unreported, and Shift is let go.
        surface.leftButtonDown = false
        snapper.handle(event(.flagsChanged, 0))
        expect(surface.shown == nil, "the zones go with the modifier")
        // Typing a capital letter, any time later.
        snapper.handle(event(.flagsChanged, shift))
        expect(surface.shown == nil, "and do not come back at the next press of it with no button down")
        surface.leftButtonDown = true
        snapper.handle(event(.flagsChanged, shift))
        expect(surface.shown == nil, "nor after that: the drag is forgotten")
        snapper.handle(event(.up, shift))
        surface.wait(0.0625)
        expect(surface.placed.isEmpty, "and nothing is snapped")
    }

    // The zones are up when the button comes up unreported.
    do {
        let surface = FakeSurface()
        surface.screenAreas = [ScreenArea(uuid: "one", bounds: bounds, usable: usable)]
        surface.windowUnderPointer = 7
        surface.frames[7] = start
        let snapper = WindowSnapper(surface: surface)
        snapper.setActive(true)
        surface.pointer = inLeft
        snapper.handle(event(.down, shift))
        snapper.handle(event(.dragged, shift))
        surface.frames[7] = start.offsetBy(dx: 40, dy: 0)
        snapper.handle(event(.dragged, shift))
        surface.leftButtonDown = false
        snapper.handle(event(.flagsChanged, shift | control))
        expect(surface.shown == nil && surface.hidings == 1, "a change of modifiers with no button down takes the zones away")
    }

    // The displays are rearranged while the zones are up.
    do {
        let surface = FakeSurface()
        surface.screenAreas = [ScreenArea(uuid: "one", bounds: bounds, usable: usable)]
        surface.windowUnderPointer = 7
        surface.frames[7] = start
        let snapper = WindowSnapper(surface: surface)
        snapper.setActive(true)
        snapper.displaysChanged()
        expect(surface.hidings == 0, "with nothing drawn there is nothing to take away")
        surface.pointer = inLeft
        snapper.handle(event(.down, shift))
        snapper.handle(event(.dragged, shift))
        surface.frames[7] = start.offsetBy(dx: 40, dy: 0)
        snapper.handle(event(.dragged, shift))
        expect(surface.shown == [halves], "the zones are showing")

        // A second display is plugged in, and the first one's Dock moves.
        let lower = usable.insetBy(dx: 0, dy: 20)
        surface.screenAreas = [ScreenArea(uuid: "one", bounds: bounds, usable: lower),
                               ScreenArea(uuid: "two", bounds: bounds.offsetBy(dx: 1000, dy: 0),
                                          usable: usable.offsetBy(dx: 1000, dy: 0))]
        snapper.displaysChanged()
        expect(surface.shown == nil && surface.hidings == 1, "zones drawn for the displays as they were are taken away")
        snapper.handle(event(.dragged, shift))
        expect(surface.shown?.map(\.usable) == [lower, usable.offsetBy(dx: 1000, dy: 0)], "and drawn again where the displays now are")
        snapper.handle(event(.up, shift))
        surface.wait(0.0625)
        expect(surface.placed.first?.frame == ZoneLayout.halves.zones(in: lower)[0], "so the window goes where the zone now is")
    }

    // A snapper that is gone does nothing with what its surface still reports.
    do {
        let surface = FakeSurface()
        var snapper: WindowSnapper<FakeSurface>? = WindowSnapper(surface: surface)
        snapper?.setActive(true)
        snapper = nil
        surface.handler?(event(.down, shift))
        expect(surface.lookups == 0 && surface.hidings == 0, "a snapper that is gone does nothing")
    }
}

// MARK: - What the snapper is told

func runSnapEventTests() {
    // The numbers macOS has for the kinds of event, the same in AppKit as
    // in Core Graphics.
    let kinds: [(CGEventType, SnapEvent.Kind)] = [
        (.leftMouseDown, .down), (.leftMouseDragged, .dragged), (.leftMouseUp, .up),
        (.rightMouseDown, .rightDown), (.otherMouseDown, .otherDown), (.flagsChanged, .flagsChanged),
    ]
    for (type, kind) in kinds {
        expect(SnapEvent.Kind(type: UInt(type.rawValue)) == kind, "an event of type \(type.rawValue) is told of as what it is: \(kind)")
    }
    expect(SnapEvent.Kind(type: 1) == .down && SnapEvent.Kind(type: 6) == .dragged && SnapEvent.Kind(type: 2) == .up
        && SnapEvent.Kind(type: 3) == .rightDown && SnapEvent.Kind(type: 25) == .otherDown && SnapEvent.Kind(type: 12) == .flagsChanged,
           "by the numbers those have")
    for other in [CGEventType.mouseMoved, .rightMouseUp, .rightMouseDragged, .otherMouseUp, .otherMouseDragged, .scrollWheel, .keyDown] {
        expect(SnapEvent.Kind(type: UInt(other.rawValue)) == .flagsChanged, "anything else is no doing of a mouse button: \(other.rawValue)")
    }
    expect(SnapEvent.Kind(type: 0) == .flagsChanged && SnapEvent.Kind(type: 999) == .flagsChanged && SnapEvent.Kind(type: .max) == .flagsChanged,
           "nor is a number that stands for no kind of event")

    expect(SnapEvent.Kind.rightDown.saysWhere && SnapEvent.Kind.otherDown.saysWhere,
           "where another button was pressed is taken from the event")
    for kind in [SnapEvent.Kind.down, .dragged, .up, .flagsChanged] {
        expect(!kind.saysWhere, "and of no other event: \(kind)")
    }

    // The windows on screen, as the window server lists them.
    func listed(layer: Any?, pid: Any?, _ bounds: Any?) -> [String: Any] {
        var window: [String: Any] = ["kCGWindowNumber": 1, "kCGWindowAlpha": 1.0]
        window["kCGWindowLayer"] = layer
        window["kCGWindowOwnerPID"] = pid
        window["kCGWindowBounds"] = bounds
        return window
    }
    func bounds(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> [String: Any] {
        ["X": x, "Y": y, "Width": width, "Height": height]
    }
    expect(kCGWindowLayer as String == "kCGWindowLayer" && kCGWindowOwnerPID as String == "kCGWindowOwnerPID"
        && kCGWindowBounds as String == "kCGWindowBounds", "the window server's names for what is read")
    let list: [[String: Any]] = [
        listed(layer: 25, pid: 7, bounds(0, 0, 1440, 24)),
        listed(layer: 0, pid: 7, bounds(100, 50, 800, 600)),
        listed(layer: 0, pid: 8, bounds(0, 0, 500, 500)),
        listed(layer: NSNumber(value: 0), pid: NSNumber(value: 7), bounds(-300, 40, 640, 480)),
        listed(layer: 0, pid: 7, nil),
        listed(layer: 0, pid: 7, "nowhere"),
        listed(layer: 0, pid: 7, ["X": 1, "Y": 2]),
        listed(layer: nil, pid: 7, bounds(1, 1, 1, 1)),
        listed(layer: 0, pid: nil, bounds(2, 2, 2, 2)),
        listed(layer: 0, pid: "7", bounds(3, 3, 3, 3)),
        listed(layer: 0, pid: 7, bounds(5, 5, 50, 50)),
    ]
    expect(WindowList.frames(of: 7, in: list) == [CGRect(x: 100, y: 50, width: 800, height: 600),
                                                 CGRect(x: -300, y: 40, width: 640, height: 480), CGRect(x: 5, y: 5, width: 50, height: 50)],
           "the ordinary windows of a process, front to back, and nothing that is not one: \(WindowList.frames(of: 7, in: list))")
    expect(WindowList.frames(of: 8, in: list) == [CGRect(x: 0, y: 0, width: 500, height: 500)], "each process has its own")
    expect(WindowList.frames(of: 9, in: list).isEmpty && WindowList.frames(of: 7, in: []).isEmpty, "and one with none on screen has none")
    expect(WindowList.frames(of: 0, in: [listed(layer: 0, pid: 0, bounds(0, 0, 9, 9)), listed(layer: 1, pid: 0, bounds(0, 0, 8, 8))])
        == [CGRect(x: 0, y: 0, width: 9, height: 9)], "only what is in the layer ordinary windows are in")
}
