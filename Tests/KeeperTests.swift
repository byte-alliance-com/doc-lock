// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for keeping the Dock on its display: when it is guarded, when it is
// brought back and when it is left alone, against a made-up Mac, a made-up
// clock and a guard that only writes down what it is asked to do.

import CoreGraphics
import Foundation

/// A guard that only writes down what it is asked to do.
final class FakeGuard: DockGuarding {
    struct Push {
        let edge: DockEdge
        let bounds: CGRect
        /// Where along the edge: the x coordinate for the bottom edge.
        let x: CGFloat
        let hold: TimeInterval
        let automatic: Bool
        let completion: () -> Void
    }

    var running = false
    /// Whether macOS provides a tap.
    var works = true
    /// If set, the tap is provided only this many more times.
    var startsLeft: Int?
    var zones: [GuardZone] = []
    var stops = 0
    var pushes: [Push] = []

    var isRunning: Bool { running }

    func setZones(_ zones: [GuardZone]) {
        self.zones = zones
    }

    func start() -> Bool {
        if let left = startsLeft {
            running = works && left > 0
            startsLeft = max(left - 1, 0)
        } else {
            running = works
        }
        return running
    }

    func stop() {
        stops += 1
        running = false
    }

    func push(against edge: DockEdge, of bounds: CGRect, at place: CGFloat, hold: TimeInterval, automatic: Bool,
              completion: @escaping () -> Void) {
        pushes.append(Push(edge: edge, bounds: bounds, x: place, hold: hold, automatic: automatic, completion: completion))
    }
}

/// A keeper with a Mac, a clock and a guard that the test controls.
final class KeeperBench {
    let preferences = Preferences(defaults: scratchDefaults())
    let dockGuard = FakeGuard()
    var keeper: DockKeeper?
    /// What the keeper finds when it looks.
    var mac: Surroundings
    var clock = Date(timeIntervalSinceReferenceDate: 800_000_000)
    /// The delays the keeper asked to be called back after.
    var polls: [TimeInterval] = []
    var later: [(delay: TimeInterval, block: () -> Void)] = []
    var changes = 0
    /// The monitors seen so far. It is told of them after every look, and
    /// asked which were connected at once, as in the app itself.
    let layouts = ZoneLayoutStore(defaults: scratchDefaults())

    /// A Mac that has been idle for a while, with Accessibility access.
    init(_ displays: [Display], dockOn dock: Display?) {
        mac = Surroundings(trusted: true, displays: displays, dockEdge: .bottom, dockDisplay: dock,
                           secondsSinceInput: 100, mouseButtonDown: false, ownWindowInUse: false,
                           sessionActive: true, displayAsleep: false)
        let keeper = DockKeeper(
            preferences: preferences, dockGuard: dockGuard,
            wereTogether: { [unowned self] in self.layouts.wereTogether($0, $1) },
            look: { [unowned self] in self.mac },
            now: { [unowned self] in self.clock },
            pollAfter: { [unowned self] in self.polls.append($0) },
            after: { [unowned self] delay, block in self.later.append((delay, block)) })
        keeper.onChange = { [unowned self] in
            self.changes += 1
            self.layouts.noteConnected(self.mac.displays)
        }
        self.keeper = keeper
    }

    var k: DockKeeper { keeper! }
    var outlook: DockKeeper.Outlook? { keeper?.stray?.outlook }

    func wait(_ seconds: TimeInterval) {
        clock = clock.addingTimeInterval(seconds)
    }

    /// Ends the push in flight: the pointer is back, and once the Dock has
    /// had time to slide over, it is looked for.
    func finishPush() {
        dockGuard.pushes.last?.completion()
        wait(DockKeeper.Timing.dockSlide)
        later.removeFirst().block()
    }
}

func runKeeperTests() {
    let left = sideBySide["left"], right = sideBySide["right"]
    let leftGuarded = GuardZone.zones(for: [left, right], exempt: [right.id], along: .bottom)
    let rightGuarded = GuardZone.zones(for: [left, right], exempt: [left.id], along: .bottom)
    func close(_ a: TimeInterval?, _ b: TimeInterval) -> Bool {
        a.map { abs($0 - b) < 1e-6 } ?? false
    }
    let retryAdvice = "Try turning Accessibility access for Doc Lock off and on again"

    // MARK: Whether this user has the Mac

    expect(!Surroundings.sessionIsActive(nil), "with no session nobody has the Mac")
    expect(!Surroundings.sessionIsActive([:]), "nor with a session that says nothing")
    expect(Surroundings.sessionIsActive(["kCGSSessionOnConsoleKey": true]), "a session at the screen has it")
    expect(Surroundings.sessionIsActive(["kCGSSessionOnConsoleKey": true, "CGSSessionScreenIsLocked": false]),
           "also when it says it is not locked")
    expect(!Surroundings.sessionIsActive(["kCGSSessionOnConsoleKey": true, "CGSSessionScreenIsLocked": true]),
           "a locked screen does not")
    expect(!Surroundings.sessionIsActive(["kCGSSessionOnConsoleKey": false]), "nor a session behind another user's")
    expect(!Surroundings.sessionIsActive(["kCGSSessionOnConsoleKey": "yes"]), "nor one that answers in riddles")

    // MARK: Before the first look

    do {
        // What is taken for granted about a Mac nobody has looked at: nothing
        // that would have the Dock guarded or moved, and nothing in the way.
        let unseen = Surroundings()
        expect(!unseen.trusted && unseen.displays.isEmpty && unseen.dockDisplay == nil, "no access, no displays and no Dock")
        expect(unseen.dockEdge == .bottom && unseen.sessionActive, "a Dock at the bottom, and this user at the Mac")
        expect(!unseen.mouseButtonDown && !unseen.ownWindowInUse && !unseen.displayAsleep && unseen.secondsSinceInput == 0,
               "no button held, no window of Doc Lock's in use, no display asleep, and the person just now at work")
        let bench = KeeperBench([left, right], dockOn: left)
        expect(bench.k.mac == unseen && !bench.k.tapFailed && bench.k.stray == nil, "a keeper that has not looked yet knows nothing, and nothing has failed")
        expect(bench.k.needsAccessibilitySettings, "except that access has not been seen yet")
    }

    // MARK: What is kept between launches

    do {
        let defaults = scratchDefaults()
        let preferences = Preferences(defaults: defaults)
        expect(preferences.lockEnabled && preferences.snapEnabled, "the lock and snapping start switched on")
        expect(preferences.anchorUUID == nil && preferences.anchorName == nil, "no display is chosen to begin with")
        expect(preferences.snapModifier == .shift, "Shift is the key to snap with to begin with")

        preferences.lockEnabled = false
        preferences.snapEnabled = false
        preferences.anchorUUID = "a display"
        preferences.anchorName = "Its Name"
        preferences.snapModifier = .command
        let again = Preferences(defaults: defaults)
        expect(!again.lockEnabled && !again.snapEnabled, "switching them off should be kept")
        expect(again.anchorUUID == "a display" && again.anchorName == "Its Name", "the chosen display should be kept")
        expect(again.snapModifier == .command, "the key to snap with should be kept")
        defaults.set("hyper", forKey: "snapModifier")
        expect(again.snapModifier == .shift, "a key that does not exist should fall back to Shift")
        again.anchorUUID = nil
        expect(preferences.anchorUUID == nil, "the chosen display can be forgotten")
    }

    // MARK: First run, and a Dock that stays put

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        expect(keeper.indication == (.attention, "Doc Lock needs Accessibility access"),
               "before the first look nothing is known, least of all access")
        keeper.start()
        expect(bench.preferences.anchorUUID == left.uuid && bench.preferences.anchorName == "left",
               "the display the Dock is on should be adopted on first run")
        expect(keeper.chosenDisplay == left && keeper.disconnectedName == nil, "and be the chosen display")
        expect(bench.dockGuard.running && bench.dockGuard.zones == rightGuarded, "the other display should be guarded")
        expect(keeper.stray == nil, "a Dock on its display is no stray")
        expect(keeper.indication == (.locked, "Dock locked"), "the icon should say locked: \(keeper.indication)")
        expect(keeper.statusText == "Dock is locked to “left”", "the menu should say so: \(keeper.statusText)")
        expect(!keeper.needsAccessibilitySettings && !keeper.tapFailed, "nothing is wrong")
        expect(bench.changes == 1, "each look reports once")
        expect(close(bench.polls.last, 3.05), "at launch the next look comes once macOS has settled: \(bench.polls)")

        // The moment the settling time is over there is nothing left to wait for.
        bench.wait(3)
        keeper.refresh()
        expect(close(bench.polls.last, 10.05), "once macOS has had its three seconds the next look is a slow one: \(bench.polls)")
        // Nothing changes: the slow poll.
        bench.wait(2)
        keeper.refresh()
        expect(close(bench.polls.last, 10.05), "with nothing going on the next look is a slow one")
        // The same displays listed the other way round are not a change.
        bench.mac.displays = [right, left]
        keeper.refresh()
        expect(close(bench.polls.last, 10.05), "displays listed in another order are the same displays")
        // A display that changed its name is a change, and the name is kept up.
        let renamed = Display(id: left.id, uuid: left.uuid, name: "Left Renamed", bounds: left.bounds, isMain: true)
        bench.mac.displays = [renamed, right]
        bench.mac.dockDisplay = renamed
        keeper.refresh()
        expect(bench.preferences.anchorName == "Left Renamed", "the chosen display's name should be kept up to date")
        expect(close(bench.polls.last, 3.05), "after the displays change macOS is given time to settle")

        keeper.stop()
        expect(!bench.dockGuard.running && bench.dockGuard.stops == 1, "stopping the keeper stops the guard")
    }

    // MARK: A Dock that gets away is brought back when the Mac is idle

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)

        // It gets away while the person is working.
        bench.mac.dockDisplay = right
        bench.mac.secondsSinceInput = 1
        keeper.refresh()
        expect(bench.outlook == .waiting(3), "a stray Dock waits for the Mac to be idle: \(String(describing: bench.outlook))")
        expect(keeper.stray?.target == left, "it is to go back to the chosen display")
        expect(bench.dockGuard.pushes.isEmpty, "the pointer is not taken from someone at work")
        expect(bench.dockGuard.running && bench.dockGuard.zones.isEmpty,
               "neither the chosen display nor the one the Dock is on is guarded")
        expect(keeper.indication == (.unlocked, "Dock is being moved back"), "the icon: \(keeper.indication)")
        expect(keeper.statusText == "Dock is on “right”. Doc Lock will move it to “left” when the Mac is idle",
               "the menu: \(keeper.statusText)")
        expect(close(bench.polls.last, 3.05), "the next look comes when the wait is over")

        // Idle, but in the middle of a click or a drag.
        bench.mac.secondsSinceInput = 10
        bench.mac.mouseButtonDown = true
        keeper.refresh()
        expect(bench.outlook == .waiting(4), "a held mouse button is someone at work")
        expect(close(bench.polls.last, 4.05), "and is looked at again when it should be over")

        // Idle.
        bench.mac.mouseButtonDown = false
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1, "an idle Mac gets its Dock pushed back")
        if let push = bench.dockGuard.pushes.first {
            expect(push.bounds == left.bounds && push.x == 960, "against the middle of the chosen display's edge")
            expect(push.hold == RetryPolicy.firstHold && push.automatic, "briefly, and ready to give way")
        }
        expect(bench.outlook == .pushing, "a push is under way")
        expect(keeper.statusText == "Dock is on “right”. Doc Lock is moving it to “left”",
               "and the menu says the Dock is on its way: \(keeper.statusText)")
        expect(close(bench.polls.last, 10.05), "nothing is pending while it is")
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1 && bench.outlook == .pushing, "no second push starts meanwhile")

        // It worked.
        bench.mac.dockDisplay = left
        bench.finishPush()
        expect(bench.later.isEmpty, "the Dock is looked for once it has had time to slide over")
        expect(keeper.stray == nil && keeper.indication == (.locked, "Dock locked"), "the Dock is back")
        expect(bench.dockGuard.zones == rightGuarded, "and the other display is guarded again")
    }

    // MARK: Pushes that fail try harder, then stop

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.dockDisplay = right
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1, "an idle Mac is pushed at once")

        bench.finishPush()
        expect(bench.outlook == .waiting(4), "never straight after another push")
        expect(close(bench.polls.last, 4.05), "but as soon as that is over")
        bench.wait(4)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 2 && bench.dockGuard.pushes.last?.hold == 0.6,
               "the second push holds twice as long")

        bench.finishPush()
        bench.wait(4)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 3 && bench.dockGuard.pushes.last?.hold == 1.2, "and the third twice that")

        bench.finishPush()
        expect(bench.outlook == .gaveUp, "after three failures it stops trying")
        expect(keeper.indication == (.attention, "Dock is on the wrong display"), "and asks for attention")
        expect(keeper.statusText == "Dock is on “right”. Doc Lock couldn’t move it. Push the pointer against the bottom of “left” to bring it over",
               "the menu says what to do: \(keeper.statusText)")
        expect(close(bench.polls.last, 10.05), "nothing is pending any more")
        bench.wait(60)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 3, "it stays stopped")

        // The person brings it over, and the count starts again.
        bench.mac.dockDisplay = left
        keeper.refresh()
        expect(keeper.stray == nil, "the Dock is back")
        bench.mac.dockDisplay = right
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 4 && bench.dockGuard.pushes.last?.hold == 0.3,
               "after the Dock has been back, trying starts afresh")

        // One failure, then the displays change: the count starts again.
        bench.finishPush()
        let third = display(3, "third", x: 3840, y: 0, w: 1920, h: 1080)
        bench.mac.displays = [left, right, third]
        keeper.refresh()
        expect(bench.outlook == .waiting(4), "macOS is given time to settle, and the last push time to be over")
        bench.wait(5)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 5 && bench.dockGuard.pushes.last?.hold == 0.3,
               "a change of displays makes trying worthwhile again")

        // A push that was under way when the count started over is not held
        // against the new start.
        keeper.systemResumed()
        bench.finishPush()
        expect(bench.outlook == .waiting(4), "after waking macOS is given time to settle")
        bench.wait(5)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 6 && bench.dockGuard.pushes.last?.hold == 0.3,
               "a failure from before the Mac woke does not count")
    }

    // Word that the screen was unlocked, which anything running on the Mac
    // can send, is a reason to look and no more.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.dockDisplay = right
        keeper.refresh()
        for _ in 0..<2 {
            bench.finishPush()
            bench.wait(4)
            keeper.refresh()
        }
        bench.finishPush()
        expect(bench.dockGuard.pushes.count == 3 && bench.outlook == .gaveUp, "three pushes have failed, and no more are made")

        bench.wait(60)
        let looks = bench.changes
        keeper.screenUnlocked()
        expect(bench.changes == looks + 1, "word that the screen was unlocked has the Mac looked at")
        keeper.screenUnlocked()
        expect(bench.changes == looks + 1 && close(bench.polls.last, 0.55), "no more often than any other word from outside")
        bench.wait(60)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 3 && bench.outlook == .gaveUp, "and does not by itself start the trying again")

        // The look sees the screen locked, and later unlocked.
        bench.mac.sessionActive = false
        keeper.refresh()
        bench.wait(60)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 3, "nor does locking the screen")
        bench.mac.sessionActive = true
        keeper.screenUnlocked()
        expect(bench.outlook == .waiting(3) && bench.dockGuard.pushes.count == 3,
               "once the screen really is unlocked, macOS is given time to settle: \(String(describing: bench.outlook))")
        bench.wait(3)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 4 && bench.dockGuard.pushes.last?.hold == 0.3, "and then trying starts afresh")
        for _ in 0..<2 {
            bench.finishPush()
            bench.wait(4)
            keeper.refresh()
        }
        bench.finishPush()
        expect(bench.dockGuard.pushes.count == 6 && bench.outlook == .gaveUp, "for three tries, as before")
        bench.wait(60)
        keeper.refresh()
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 6, "a look that finds the screen still unlocked starts nothing")
    }

    // A push that did not bring the Dock over has failed, even if the Dock
    // was seen on its display for a moment on the way.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.dockDisplay = right
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1, "an idle Mac is pushed at once")
        bench.mac.dockDisplay = left
        keeper.refresh()
        expect(keeper.stray == nil && bench.dockGuard.pushes.count == 1, "seen where it belongs while the push is still under way")
        bench.mac.dockDisplay = right
        bench.finishPush()
        bench.wait(4)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 2 && bench.dockGuard.pushes.last?.hold == 0.6,
               "it is elsewhere when the push is judged, so the next one tries harder: \(String(describing: bench.dockGuard.pushes.last?.hold))")
    }

    // MARK: A push the person asks for goes at once

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.secondsSinceInput = 0

        keeper.keepDock(onDisplay: "no such display")
        expect(bench.preferences.anchorUUID == left.uuid && bench.changes == 1, "a display that is not there cannot be chosen")

        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.preferences.anchorUUID == right.uuid && bench.preferences.anchorName == "right",
               "the choice should be kept")
        expect(bench.dockGuard.pushes.count == 1, "what was asked for is done at once, idle or not")
        if let push = bench.dockGuard.pushes.first {
            expect(push.bounds == right.bounds && push.x == 2880 && !push.automatic,
                   "against the newly chosen display, and without giving way to the mouse")
        }

        // Changing one's mind while the Dock is still on its way.
        keeper.keepDock(onDisplay: left.uuid)
        expect(bench.dockGuard.pushes.count == 1 && keeper.stray == nil,
               "the Dock has not left yet, so there is nothing to do yet")
        bench.mac.dockDisplay = right
        bench.finishPush()
        expect(bench.dockGuard.pushes.count == 2, "once it has arrived, it is sent back as asked")
        if let push = bench.dockGuard.pushes.last {
            expect(push.bounds == left.bounds && !push.automatic && push.hold == 0.3,
                   "at once, and without counting the first push as a failure")
        }
    }

    // Asking for the Dock where it already is asks for nothing more. Should
    // the Dock get away a moment later, that is not what was asked about.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.secondsSinceInput = 1
        keeper.keepDock(onDisplay: left.uuid)
        expect(keeper.stray == nil && bench.dockGuard.pushes.isEmpty, "the Dock is already there")
        bench.mac.dockDisplay = right
        keeper.refresh()
        expect(bench.outlook == .waiting(3) && bench.dockGuard.pushes.isEmpty,
               "a Dock that then gets away is brought back like any other, when the Mac is idle: \(String(describing: bench.outlook))")
    }
    // With the lock off it is then left where it went.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        keeper.toggleLock()
        bench.wait(5)
        keeper.keepDock(onDisplay: left.uuid)
        expect(keeper.stray == nil && bench.dockGuard.pushes.isEmpty && !bench.dockGuard.running, "the Dock is already there")
        bench.mac.dockDisplay = right
        keeper.refresh()
        expect(keeper.stray == nil && bench.dockGuard.pushes.isEmpty && !bench.dockGuard.running,
               "with the lock off a Dock that then moves is left alone: \(String(describing: keeper.stray))")
    }

    // Not in the middle of a click, even when asked.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.mouseButtonDown = true
        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.outlook == .waiting(0.3), "a push that was asked for waits only for the button to come up")
        expect(close(bench.polls.last, 0.35), "and looks again very soon")
        bench.mac.mouseButtonDown = false
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.pushes.first?.automatic == false, "then it goes")
    }

    // A request that had to wait too long is no longer expected at once.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.sessionActive = false
        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.outlook == .notNow, "nothing is pushed while the screen is locked")
        expect(close(bench.polls.last, 1.55), "someone is waiting for it, so it is looked at again soon")
        bench.wait(11)
        keeper.refresh()
        expect(bench.outlook == .notNow && close(bench.polls.last, 10.05), "after a while nobody is waiting any more")
        bench.mac.sessionActive = true
        bench.mac.secondsSinceInput = 1
        keeper.refresh()
        expect(bench.outlook == .waiting(3), "and it is carried out like any other, when the Mac is idle")
        bench.mac.secondsSinceInput = 100
        keeper.refresh()
        expect(bench.outlook == .waiting(3) && bench.dockGuard.pushes.isEmpty,
               "and macOS has had time to settle after the unlocking: \(String(describing: bench.outlook))")
        bench.wait(3)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.pushes.first?.automatic == true,
               "ready to give way to the mouse")
    }

    // MARK: A display the Dock cannot be pushed to

    do {
        let large = smallAboveLarge["large"], small = smallAboveLarge["small"]
        let bench = KeeperBench([large, small], dockOn: large)
        bench.preferences.anchorUUID = small.uuid
        let keeper = bench.k
        keeper.start()
        expect(bench.outlook == .impossible, "a display with no free bottom edge cannot have the Dock pushed to it")
        expect(keeper.indication == (.attention, "Dock is on the wrong display"), "which needs attention")
        expect(keeper.statusText == "Dock is on “large”. It can’t be moved to “small” because another display covers the whole bottom edge of “small”",
               "and explaining: \(keeper.statusText)")
        expect(bench.dockGuard.pushes.isEmpty, "nothing is pushed")

        // Asking does not help, and is not kept for when it would.
        bench.wait(5)
        keeper.keepDock(onDisplay: small.uuid)
        expect(bench.outlook == .impossible && bench.dockGuard.pushes.isEmpty, "asking does not make it possible")
        let moved = Display(id: small.id, uuid: small.uuid, name: "small",
                            bounds: CGRect(x: 2560, y: 0, width: 1024, height: 768), isMain: false)
        bench.mac.displays = [large, moved]
        bench.mac.secondsSinceInput = 1
        keeper.refresh()
        bench.wait(5)
        keeper.refresh()
        expect(bench.outlook == .waiting(3) && bench.dockGuard.pushes.isEmpty,
               "once it is possible, what was asked earlier is not sprung on the person: \(String(describing: bench.outlook))")
    }

    do {
        // With the lock off the Dock is not held, and the menu says no more
        // than that, but for this: a display was chosen, and the Dock did
        // not go there.
        let large = smallAboveLarge["large"], small = smallAboveLarge["small"]
        let bench = KeeperBench([large, small], dockOn: large)
        bench.preferences.lockEnabled = false
        let keeper = bench.k
        keeper.start()
        expect(keeper.statusText == "Dock is not locked", "with the lock off, that is all there is to say: \(keeper.statusText)")
        bench.wait(5)
        keeper.keepDock(onDisplay: small.uuid)
        expect(bench.dockGuard.pushes.isEmpty, "a display with no free bottom edge is chosen, and nothing is pushed")
        expect(keeper.statusText == "Dock is on “large”. It can’t be moved to “small” because another display covers the whole bottom edge of “small”",
               "and the menu says why nothing came of it: \(keeper.statusText)")
        expect(keeper.indication == (.unlocked, "Dock unlocked"), "though the Dock is no more locked than it was")

        // A Dock that cannot be found is not said to be anywhere.
        bench.mac.dockDisplay = nil
        keeper.refresh()
        expect(keeper.statusText == "Dock is not locked", "a Dock that cannot be found is not said to be on another display: \(keeper.statusText)")
        // However it got there, a Dock on the display chosen leaves nothing
        // to explain.
        bench.mac.dockDisplay = small
        keeper.refresh()
        expect(keeper.statusText == "Dock is not locked", "with the Dock on that display there is nothing to explain: \(keeper.statusText)")
        // Nor does a display the Dock can be brought to.
        keeper.keepDock(onDisplay: large.uuid)
        expect(bench.dockGuard.pushes.count == 1, "a display with a free bottom edge is chosen, and the Dock is pushed there")
        expect(keeper.statusText == "Dock is not locked", "of which the menu makes nothing: \(keeper.statusText)")
        // Nor one that is not connected.
        keeper.keepDock(onDisplay: small.uuid)
        bench.mac.displays = [large]
        bench.mac.dockDisplay = large
        keeper.refresh()
        expect(keeper.statusText == "Dock is not locked", "and a chosen display that is unplugged is not one the Dock failed to reach: \(keeper.statusText)")
    }

    // A display with another below part of it is pushed at the widest free
    // stretch of its bottom edge.
    do {
        let upper = display(1, "upper", x: 0, y: 0, w: 3000, h: 1000)
        let lower = display(2, "lower", x: 500, y: 1000, w: 1000, h: 800)
        let bench = KeeperBench([upper, lower], dockOn: lower)
        bench.preferences.anchorUUID = upper.uuid
        bench.k.start()
        bench.wait(5)
        bench.k.refresh()
        expect(bench.dockGuard.pushes.first?.x == 2250, "the push goes to the middle of the widest free stretch: \(String(describing: bench.dockGuard.pushes.first?.x))")
    }

    // Which stretch is widest does not depend on where along the desktop the
    // display is, or on which of the stretches comes first.
    do {
        let side = display(1, "side", x: 0, y: 0, w: 1000, h: 1000)
        let upper = display(2, "upper", x: 1000, y: 0, w: 2000, h: 1000)
        func pushedAt(lowerFrom x: CGFloat, width: CGFloat) -> CGFloat? {
            let lower = display(3, "lower", x: x, y: 1000, w: width, h: 500)
            let bench = KeeperBench([side, upper, lower], dockOn: side)
            bench.preferences.anchorUUID = upper.uuid
            bench.k.start()
            bench.wait(5)
            bench.k.refresh()
            return bench.dockGuard.pushes.first?.x
        }
        expect(pushedAt(lowerFrom: 1400, width: 600) == 2500, "a narrow stretch, then the wide one: \(String(describing: pushedAt(lowerFrom: 1400, width: 600)))")
        expect(pushedAt(lowerFrom: 2000, width: 600) == 1500, "the wide stretch, then a narrow one: \(String(describing: pushedAt(lowerFrom: 2000, width: 600)))")
        expect(pushedAt(lowerFrom: 1500, width: 1000) == 1250, "of two as wide as each other, the left: \(String(describing: pushedAt(lowerFrom: 1500, width: 1000)))")
    }

    // MARK: Without Accessibility access

    do {
        let bench = KeeperBench([left, right], dockOn: right)
        bench.preferences.anchorUUID = left.uuid
        bench.mac.trusted = false
        let keeper = bench.k
        keeper.start()
        expect(keeper.mac.dockDisplay == nil, "without access the Dock cannot be found, whatever is said")
        expect(keeper.indication == (.attention, "Doc Lock needs Accessibility access"), "the icon asks for access")
        expect(keeper.statusText == "Accessibility access is needed", "and so does the menu")
        expect(keeper.needsAccessibilitySettings, "which offers the way to the settings")
        expect(!bench.dockGuard.running && keeper.stray == nil, "nothing is guarded or moved")
        expect(close(bench.polls.last, 1.55), "access is looked for again soon")

        // Granted: the person is probably still in System Settings.
        bench.wait(20)
        bench.mac.trusted = true
        keeper.refresh()
        expect(bench.outlook == .waiting(15), "after access is granted the pointer is left alone for a while")
        expect(close(bench.polls.last, 10.05), "and the slow poll is soon enough")
        expect(bench.dockGuard.running && !keeper.needsAccessibilitySettings, "but the guard starts at once")
        bench.wait(16)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1, "then the Dock is brought back")
    }

    // Looking again without access puts nothing off: the time macOS is given
    // to settle after launch still ends when it would have.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        bench.mac.trusted = false
        let keeper = bench.k
        keeper.start()
        bench.wait(2)
        keeper.refresh()
        expect(close(bench.polls.last, 1.05), "the next look is when the three seconds are up: \(bench.polls)")
        bench.wait(1)
        keeper.refresh()
        expect(close(bench.polls.last, 1.55), "and after that at the pace access is looked for: \(bench.polls)")
    }

    // Without access a first run adopts nothing.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        bench.mac.trusted = false
        bench.k.start()
        expect(bench.preferences.anchorUUID == nil && bench.k.chosenDisplay == nil, "no display is adopted unseen")
    }

    // MARK: A tap macOS will not provide

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        bench.dockGuard.works = false
        let keeper = bench.k
        keeper.start()
        expect(keeper.tapFailed && keeper.needsAccessibilitySettings, "a tap that cannot be had is noted")
        expect(keeper.indication == (.attention, "Doc Lock could not start"), "the icon asks for attention")
        expect(keeper.statusText == "The lock could not be started. \(retryAdvice)", "the menu: \(keeper.statusText)")

        bench.wait(5)
        bench.mac.dockDisplay = right
        keeper.refresh()
        expect(bench.outlook == .notNow && bench.dockGuard.pushes.isEmpty, "there is no pushing without the tap")
        bench.dockGuard.works = true
        keeper.refresh()
        expect(!keeper.tapFailed && bench.dockGuard.pushes.count == 1, "once the tap can be had, things go on")
    }

    // With the lock off the tap is only needed to move the Dock when asked.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        keeper.toggleLock()
        bench.wait(5)
        bench.dockGuard.works = false
        keeper.keepDock(onDisplay: right.uuid)
        expect(keeper.tapFailed && bench.outlook == .notNow, "the Dock cannot be moved without the tap")
        expect(keeper.indication == (.attention, "Doc Lock could not start"), "the icon asks for attention")
        expect(keeper.statusText == "The Dock could not be moved. \(retryAdvice)", "the menu: \(keeper.statusText)")
        expect(close(bench.polls.last, 1.55), "someone is waiting, so it is looked at again soon")
    }

    // A tap that is lost just as a push is to begin.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.dockDisplay = right
        bench.dockGuard.startsLeft = 1
        keeper.refresh()
        expect(bench.dockGuard.pushes.isEmpty, "no push begins without the tap")
        expect(keeper.tapFailed && bench.outlook == .notNow, "and the failure is noted")
    }

    // MARK: The lock switched off and on

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        keeper.toggleLock()
        expect(!bench.preferences.lockEnabled && !bench.dockGuard.running, "switching the lock off stops the guard")
        expect(keeper.indication == (.unlocked, "Dock unlocked"), "the icon: \(keeper.indication)")
        expect(keeper.statusText == "Dock is not locked", "the menu: \(keeper.statusText)")

        bench.mac.dockDisplay = right
        keeper.refresh()
        expect(keeper.stray == nil && bench.dockGuard.pushes.isEmpty, "with the lock off the Dock may go where it likes")

        bench.mac.secondsSinceInput = 0
        keeper.toggleLock()
        expect(bench.preferences.lockEnabled, "the lock is on again")
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.pushes.first?.automatic == false,
               "switching the lock on asks for the Dock to be put where it belongs")
    }

    // With the lock off the Dock is still moved when asked, and the tap is
    // kept just for that.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        keeper.toggleLock()
        bench.wait(5)
        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.running, "the Dock is moved, with the tap watching")
        expect(bench.dockGuard.zones.isEmpty, "but nothing is guarded")
        keeper.refresh()
        expect(bench.outlook == .pushing && bench.dockGuard.running, "the tap stays for as long as the push")
        bench.mac.dockDisplay = right
        keeper.refresh()
        expect(keeper.stray == nil && bench.dockGuard.running, "even once the Dock has arrived")
        bench.finishPush()
        expect(!bench.dockGuard.running, "and goes when the push has been judged")
        expect(keeper.indication == (.unlocked, "Dock unlocked"), "the lock is still off")
    }

    // With a third display too, which neither has the Dock nor is to have it.
    do {
        let third = display(3, "third", x: 3840, y: 0, w: 1920, h: 1080)
        let bench = KeeperBench([left, right, third], dockOn: left)
        let keeper = bench.k
        keeper.start()
        expect(bench.dockGuard.zones.count == 2, "with the lock on the other two displays are guarded")
        keeper.toggleLock()
        bench.wait(5)
        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.running, "the Dock is moved, with the tap watching")
        expect(bench.dockGuard.zones.isEmpty, "and no display is guarded, the third included: \(bench.dockGuard.zones)")
    }

    // Switching the lock off while the Dock is away, waiting to be brought
    // back: it is left where it is.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.dockDisplay = right
        bench.mac.secondsSinceInput = 1
        keeper.refresh()
        expect(bench.outlook == .waiting(3), "a stray Dock, waiting for the Mac to be idle")
        keeper.toggleLock()
        expect(keeper.stray == nil && bench.dockGuard.pushes.isEmpty && !bench.dockGuard.running,
               "switching the lock off is not asking for the Dock to be moved")
        bench.mac.secondsSinceInput = 100
        keeper.refresh()
        expect(keeper.stray == nil && bench.dockGuard.pushes.isEmpty, "nor is it moved once the Mac is idle")
    }

    // MARK: Nothing to lock

    do {
        let bench = KeeperBench([left], dockOn: left)
        let keeper = bench.k
        keeper.start()
        expect(!bench.dockGuard.running, "one display needs no guard")
        expect(keeper.indication == (.unlocked, "Nothing to lock"), "the icon: \(keeper.indication)")
        expect(keeper.statusText == "Only one display is connected", "the menu: \(keeper.statusText)")

        bench.mac.displays = []
        bench.mac.dockDisplay = nil
        keeper.refresh()
        expect(keeper.statusText == "No display found", "with no display at all the menu says so: \(keeper.statusText)")
        expect(keeper.indication == (.unlocked, "Nothing to lock"), "and there is nothing to lock")
    }

    // MARK: The chosen display unplugged

    do {
        let bench = KeeperBench([left, right], dockOn: right)
        bench.preferences.anchorUUID = "uuid-9"
        bench.preferences.anchorName = "Studio"
        let keeper = bench.k
        keeper.start()
        expect(keeper.chosenDisplay == nil && keeper.disconnectedName == "Studio", "the chosen display is known to be away")
        expect(bench.preferences.anchorUUID == "uuid-9", "and stays the chosen one")
        expect(bench.dockGuard.zones == leftGuarded, "meanwhile the Dock is held where it is")
        expect(keeper.statusText == "“Studio” is disconnected. Holding the Dock on “right”", "the menu: \(keeper.statusText)")
        expect(keeper.stray == nil && keeper.indication == (.locked, "Dock locked"), "and that counts as locked")

        // The Dock cannot be found: hold it on the main display.
        bench.mac.dockDisplay = nil
        keeper.refresh()
        expect(bench.dockGuard.zones == rightGuarded, "a Dock that cannot be found is taken to be on the main display")
        expect(keeper.statusText == "“Studio” is disconnected. Holding the Dock on “left”", "the menu: \(keeper.statusText)")

        // No display is the main one: the first will do.
        let five = Display(id: 5, uuid: "uuid-5", name: "five", bounds: CGRect(x: 100, y: 100, width: 800, height: 600), isMain: false)
        let six = Display(id: 6, uuid: "uuid-6", name: "six", bounds: CGRect(x: 900, y: 100, width: 800, height: 600), isMain: false)
        bench.mac.displays = [five, six]
        keeper.refresh()
        expect(keeper.statusText == "“Studio” is disconnected. Holding the Dock on “five”", "the menu: \(keeper.statusText)")

        // It comes back, and so does the Dock.
        let studio = display(9, "Studio Display", x: 1700, y: 100, w: 2560, h: 1440)
        bench.mac.displays = [five, six, studio]
        bench.mac.dockDisplay = five
        keeper.refresh()
        bench.wait(5)
        keeper.refresh()
        expect(keeper.disconnectedName == nil && bench.preferences.anchorName == "Studio Display",
               "a display that comes back is the chosen one again")
        expect(bench.dockGuard.pushes.first?.bounds == studio.bounds, "and the Dock is brought back to it")
    }

    // A chosen display whose name was never kept.
    do {
        let bench = KeeperBench([left, right], dockOn: right)
        bench.preferences.anchorUUID = "uuid-9"
        let keeper = bench.k
        keeper.start()
        expect(keeper.disconnectedName == nil, "there is no name to give")
        expect(keeper.statusText == "Dock is locked to “right”", "so the menu says where the Dock is held: \(keeper.statusText)")
    }

    // A name left behind with no display chosen is nobody's name.
    do {
        let bench = KeeperBench([left, right], dockOn: nil)
        bench.preferences.anchorName = "Left Behind"
        let keeper = bench.k
        keeper.start()
        expect(bench.preferences.anchorUUID == nil && keeper.disconnectedName == nil, "no display is missing when none was chosen")
        expect(keeper.statusText == "Dock is locked to “left”", "and the menu does not speak of one: \(keeper.statusText)")
    }

    // MARK: A Dock that cannot be found

    do {
        let bench = KeeperBench([left, right], dockOn: nil)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        expect(bench.preferences.anchorUUID == nil, "nothing is adopted until the Dock is found")
        expect(keeper.statusText == "Dock is locked to “left”", "meanwhile it is taken to be on the main display")
        for look in 2..<DockKeeper.dockSearchLimit {
            keeper.refresh()
            expect(close(bench.polls.last, 1.55), "a Dock that cannot be found is looked for again soon (look \(look))")
        }
        keeper.refresh()
        expect(close(bench.polls.last, 10.05), "but not for ever")

        bench.mac.dockDisplay = left
        keeper.refresh()
        expect(bench.preferences.anchorUUID == left.uuid, "once found, its display is adopted")
        bench.mac.dockDisplay = nil
        keeper.refresh()
        expect(close(bench.polls.last, 1.55), "and if it is lost again, the looking starts afresh")

        // There is nothing to look for with the lock off or a single display.
        keeper.toggleLock()
        expect(close(bench.polls.last, 10.05), "with the lock off the Dock is not looked for")
        keeper.toggleLock()
        expect(close(bench.polls.last, 1.55), "with it on again it is")
        bench.mac.displays = [left]
        keeper.refresh()
        bench.wait(5)
        keeper.refresh()
        expect(close(bench.polls.last, 10.05), "nor is the Dock of a single display")
    }

    // Looks made without access do not count towards giving up the search.
    do {
        let bench = KeeperBench([left, right], dockOn: nil)
        bench.mac.trusted = false
        let keeper = bench.k
        keeper.start()
        for _ in 0..<DockKeeper.dockSearchLimit + 5 { keeper.refresh() }
        bench.mac.trusted = true
        keeper.refresh()
        expect(close(bench.polls.last, 1.55), "the search only begins once there is access")
    }

    // MARK: Times when the pointer is not to be borrowed

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.dockDisplay = right

        // The menu: a look as it opens may not push.
        keeper.refresh(mayPush: false)
        expect(bench.outlook == .ready(at: 960, automatic: true) && bench.dockGuard.pushes.isEmpty,
               "a look made as the menu opens does not push")
        expect(close(bench.polls.last, 0.15), "but looks again at once")
        keeper.menuWillOpen()
        keeper.refresh()
        expect(bench.outlook == .notNow, "nothing is pushed while the menu is open")
        expect(close(bench.polls.last, 10.05), "and there is nothing to wait for")
        keeper.menuDidClose()
        expect(close(bench.polls.last, 0.35), "when the menu closes it gets a moment to finish closing")
        keeper.refresh()
        // The clock counts in steps too coarse for this to come to exactly 0.3.
        if case .waiting(let seconds)? = bench.outlook {
            expect(close(seconds, 0.3), "and until then the pointer is left alone: \(seconds)")
        } else {
            expect(false, "and until then the pointer is left alone: \(String(describing: bench.outlook))")
        }

        bench.wait(1)
        bench.mac.ownWindowInUse = true
        keeper.refresh()
        expect(bench.outlook == .notNow, "nothing is pushed while the person is in one of Doc Lock's windows")
        expect(keeper.statusText == "Dock is on “right”. Doc Lock will move it to “left” when you have finished with Doc Lock’s own windows",
               "and the menu says what it is waiting for: \(keeper.statusText)")
        bench.mac.ownWindowInUse = false

        bench.mac.sessionActive = false
        keeper.refresh()
        expect(bench.outlook == .notNow, "nor while the screen is locked or another user has the Mac")
        expect(keeper.statusText == "Dock is on “right”. Doc Lock will move it to “left” when the Mac is idle",
               "which the menu does not put down to Doc Lock's windows: \(keeper.statusText)")
        bench.mac.sessionActive = true

        bench.mac.displayAsleep = true
        keeper.refresh()
        expect(bench.outlook == .notNow, "nor while a display sleeps")
        bench.mac.displayAsleep = false

        // A screen saver, with no input since it began.
        keeper.screenSaverDidStart()
        bench.wait(10)
        keeper.refresh()
        expect(bench.outlook == .notNow, "nor while a screen saver runs")
        // Input since it began means it is over, even if word never came.
        bench.mac.secondsSinceInput = 2
        keeper.refresh()
        expect(bench.outlook == .waiting(2), "input ends a screen saver: \(String(describing: bench.outlook))")
        bench.mac.secondsSinceInput = 100
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1, "and it stays ended")
    }

    // Input from just before the screen saver began is not input since. The
    // two times are not measured together, so a second of slack is allowed.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.dockDisplay = right
        keeper.screenSaverDidStart()
        bench.wait(10)
        for (idle, running) in [(10.5, true), (10, true), (9.25, true), (9, true), (8.75, false)] {
            bench.mac.secondsSinceInput = idle
            keeper.screenSaverDidStart()
            bench.wait(10)
            keeper.refresh()
            expect((bench.outlook == .notNow) == running,
                   "ten seconds into a screen saver, input \(idle) seconds ago \(running ? "is from before it" : "has ended it"): \(String(describing: bench.outlook))")
            expect(bench.dockGuard.pushes.isEmpty == running, "and the Dock is \(running ? "left alone" : "brought back")")
        }
    }

    // Word that the screen saver stopped.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.dockDisplay = right
        keeper.screenSaverDidStart()
        keeper.refresh()
        expect(bench.outlook == .notNow, "nothing is pushed while a screen saver runs")
        keeper.screenSaverDidStop()
        expect(bench.dockGuard.pushes.count == 1, "when it stops the Dock is brought back")
    }

    // MARK: A move asked for in one of Doc Lock's own windows

    // In the Settings window a display is chosen to keep the Dock on. The
    // person is waiting for the Dock to go there, and it goes.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.ownWindowInUse = true
        bench.mac.secondsSinceInput = 0
        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.pushes.first?.automatic == false,
               "a move asked for in one of Doc Lock's windows is made there and then: \(String(describing: bench.outlook))")
        expect(bench.outlook == .pushing, "with that window still in use")
        expect(keeper.statusText == "Dock is on “left”. Doc Lock is moving it to “right”",
               "and the window says the Dock is on its way, not that it waits for the Mac to be idle: \(keeper.statusText)")
        bench.mac.dockDisplay = right
        bench.finishPush()
        expect(keeper.statusText == "Dock is locked to “right”", "until it has arrived: \(keeper.statusText)")
    }

    // A display chosen from a list in that window waits for the list to
    // finish closing, as one chosen in the menu does. It is on its way all
    // the same, as far as anyone is told.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.ownWindowInUse = true
        keeper.menuWillOpen()
        keeper.menuDidClose()
        keeper.keepDock(onDisplay: right.uuid)
        var wait: TimeInterval?
        if case .waiting(let seconds)? = bench.outlook { wait = seconds }
        expect(close(wait, 0.3) && bench.dockGuard.pushes.isEmpty,
               "the pointer is not borrowed while the list is still closing: \(String(describing: bench.outlook))")
        expect(keeper.statusText == "Dock is on “left”. Doc Lock is moving it to “right”",
               "which is not waiting for the Mac to be idle, and is not said to be: \(keeper.statusText)")
        bench.wait(0.3)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.pushes.first?.automatic == false,
               "a third of a second later it goes, as asked: \(String(describing: bench.outlook))")
    }

    // An asked push that does not bring the Dock over is not made again for
    // the asking. With the lock on the Dock is still to be brought back, like
    // any other that is away: when Doc Lock's windows are done with.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.ownWindowInUse = true
        bench.mac.secondsSinceInput = 0
        keeper.keepDock(onDisplay: right.uuid)
        bench.finishPush()
        expect(bench.outlook == .notNow && bench.dockGuard.pushes.count == 1,
               "a second try is not asked for, and waits for the window: \(String(describing: bench.outlook))")
        expect(keeper.statusText == "Dock is on “left”. Doc Lock will move it to “right” when you have finished with Doc Lock’s own windows",
               "which the window says: \(keeper.statusText)")
        bench.mac.ownWindowInUse = false
        bench.mac.secondsSinceInput = 100
        bench.wait(4)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 2 && bench.dockGuard.pushes.last?.automatic == true
                && bench.dockGuard.pushes.last?.hold == 0.6,
               "and then it is tried again, harder, and ready to give way: \(String(describing: bench.outlook))")
    }
    // With the lock off it was the one try. The display stays chosen, and
    // choosing it again asks again.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        keeper.toggleLock()
        bench.wait(5)
        bench.mac.ownWindowInUse = true
        keeper.keepDock(onDisplay: right.uuid)
        bench.finishPush()
        expect(keeper.stray == nil && bench.dockGuard.pushes.count == 1 && !bench.dockGuard.running,
               "with the lock off a push that fails is not followed by another: \(String(describing: keeper.stray))")
        expect(keeper.statusText == "Dock is not locked" && bench.preferences.anchorUUID == right.uuid,
               "and the display stays chosen: \(keeper.statusText)")
        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.dockGuard.pushes.count == 2 && bench.dockGuard.pushes.last?.automatic == false
                && bench.dockGuard.pushes.last?.hold == 0.3,
               "choosing it again asks again, and the Dock is pushed at once as it was the first time")
    }

    // The same with the lock off, and for the lock being switched on there.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        keeper.toggleLock()
        bench.wait(5)
        bench.mac.ownWindowInUse = true
        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.pushes.first?.automatic == false,
               "with the lock off too, a move asked for in one of Doc Lock's windows is made at once")
    }
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        keeper.toggleLock()
        bench.mac.dockDisplay = right
        bench.wait(5)
        bench.mac.ownWindowInUse = true
        keeper.toggleLock()
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.pushes.first?.automatic == false,
               "as is the one that switching the lock on there asks for")
    }

    // What was not asked for still waits for the window to be done with, and
    // so does a move that was asked for too long ago to be expected now.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.ownWindowInUse = true
        bench.mac.mouseButtonDown = true
        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.outlook == .waiting(0.3), "asked for in the middle of a click, it waits for the button to come up")
        bench.wait(9.75)
        keeper.refresh()
        expect(bench.outlook == .waiting(0.3), "for ten seconds it is still expected")
        bench.wait(0.25)
        bench.mac.mouseButtonDown = false
        keeper.refresh()
        expect(bench.outlook == .notNow && bench.dockGuard.pushes.isEmpty,
               "after that it is no longer expected, and the pointer is not taken from someone in Doc Lock's window: \(String(describing: bench.outlook))")
        expect(keeper.statusText == "Dock is on “left”. Doc Lock will move it to “right” when you have finished with Doc Lock’s own windows",
               "which is what the window says: \(keeper.statusText)")
        bench.mac.ownWindowInUse = false
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.pushes.first?.automatic == true,
               "it goes when the window is done with, ready to give way to the mouse")
    }

    // The menu is another matter: what is chosen there is done once it has
    // closed, asked for or not.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        keeper.menuWillOpen()
        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.outlook == .notNow && bench.dockGuard.pushes.isEmpty, "nothing is pushed while the menu is open, even when asked")
        keeper.menuDidClose()
        bench.wait(1)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.pushes.first?.automatic == false,
               "once it has closed, what was asked for is done: \(String(describing: bench.outlook))")
    }

    // MARK: With the lock off, a request that cannot be carried out in time

    // The displays go to sleep as the person asks for the Dock to be moved.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        keeper.toggleLock()
        bench.wait(5)
        bench.mac.displayAsleep = true
        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.outlook == .notNow && bench.dockGuard.running, "the Dock is to be moved once the displays are awake")
        bench.wait(9.75)
        keeper.refresh()
        expect(bench.outlook == .notNow && bench.dockGuard.running, "for ten seconds that is still expected")
        expect(close(bench.polls.last, 1.55), "and looked into again soon")
        bench.wait(0.25)
        keeper.refresh()
        expect(keeper.stray == nil, "after ten seconds it no longer is: \(String(describing: keeper.stray))")
        expect(!bench.dockGuard.running, "and the tap that was kept for it goes")
        expect(close(bench.polls.last, 10.05), "nothing is pending")
        bench.mac.displayAsleep = false
        keeper.refresh()
        bench.wait(60)
        keeper.refresh()
        expect(bench.dockGuard.pushes.isEmpty && keeper.stray == nil, "the Dock is not moved later, out of the blue")
        expect(keeper.indication == (.unlocked, "Dock unlocked"), "the lock is still off")
    }

    // Within the ten seconds it is carried out as soon as it can be.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        keeper.toggleLock()
        bench.wait(5)
        bench.mac.displayAsleep = true
        keeper.keepDock(onDisplay: right.uuid)
        bench.wait(9.75)
        bench.mac.displayAsleep = false
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1 && bench.dockGuard.pushes.first?.automatic == false,
               "a request that can be carried out while it is expected is, as asked")
    }

    // MARK: Word from outside the app

    // Word that comes the moment Doc Lock has started is acted on at once:
    // no word has been acted on before it.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        expect(bench.changes == 1, "starting looks once")
        keeper.screenSaverDidStop()
        expect(bench.changes == 2, "and the first word from outside has it look again straight away")
    }

    // Several words at once, as when the Mac wakes, are one look.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        let looks = bench.changes
        keeper.systemResumed()
        expect(bench.changes == looks + 1, "word that the Mac woke has it looked at, at once")
        let polls = bench.polls.count
        keeper.screenSaverDidStop()
        expect(bench.changes == looks + 1, "more word straight after is not acted on at once")
        expect(bench.polls.count == polls + 1 && close(bench.polls.last, 0.55), "but half a second later: \(bench.polls)")
        keeper.systemResumed()
        keeper.screenSaverDidStop()
        bench.wait(0.25)
        keeper.screenSaverDidStop()
        expect(bench.changes == looks + 1 && bench.polls.count == polls + 1,
               "however much of it comes meanwhile, that one look is all it gets")

        // The look that was owed. Whatever the word was about, it sees it.
        bench.wait(0.25)
        keeper.refresh()
        expect(bench.changes == looks + 2, "the look that was owed is made")
        expect(close(bench.polls.last, 2.55), "after which things go on as they would have: \(bench.polls)")
        keeper.screenSaverDidStop()
        expect(bench.changes == looks + 2, "word straight after that look waits again")
        expect(bench.polls.count == polls + 3 && close(bench.polls.last, 0.55), "for another half second: \(bench.polls)")
    }

    // How long word waits.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        keeper.screenSaverDidStop()
        let looks = bench.changes
        bench.wait(0.25)
        keeper.screenSaverDidStop()
        expect(bench.changes == looks && close(bench.polls.last, 0.30), "word a quarter of a second after a look waits for the other quarter: \(bench.polls)")
        bench.wait(0.25)
        keeper.screenSaverDidStop()
        expect(bench.changes == looks + 1, "word half a second after a look is acted on at once")
        bench.wait(0.4375)
        keeper.screenSaverDidStop()
        expect(bench.changes == looks + 1 && close(bench.polls.last, 0.15), "no look is arranged for sooner than a tenth of a second: \(bench.polls)")
    }

    // Anything running on the Mac can send such word, as often as it likes.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        let looks = bench.changes
        // The look the keeper last asked for, as the app would make it.
        var due = Date.distantFuture, asked = bench.polls.count
        func note() {
            guard bench.polls.count != asked else { return }
            asked = bench.polls.count
            due = bench.clock.addingTimeInterval(bench.polls[asked - 1])
        }
        // Ten seconds of it, four times a second.
        for _ in 0..<40 {
            if bench.clock >= due {
                due = .distantFuture
                keeper.refresh()
                note()
            }
            keeper.screenSaverDidStop()
            note()
            bench.wait(0.25)
        }
        expect(bench.changes - looks == 20, "the Mac is looked at twice a second for it, and no more: \(bench.changes - looks)")
    }
    // And with the looks it asks for made on time, in between.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        let looks = bench.changes
        var due = Date.distantFuture, asked = bench.polls.count
        func note() {
            guard bench.polls.count != asked else { return }
            asked = bench.polls.count
            due = bench.clock.addingTimeInterval(bench.polls[asked - 1])
        }
        // Ten seconds, a sixteenth at a time, with word at three in every four.
        for step in 0..<160 {
            if bench.clock >= due {
                due = .distantFuture
                keeper.refresh()
                note()
            }
            if step % 4 != 0 {
                keeper.systemResumed()
                note()
            }
            bench.wait(0.0625)
        }
        expect(bench.changes - looks <= 20, "word that comes between the looks gets no more of them: \(bench.changes - looks)")
        expect(bench.changes - looks >= 15, "nor is it put off for ever: \(bench.changes - looks)")
    }

    // MARK: Accessibility access in doubt

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        keeper.refresh()
        expect(close(bench.polls.last, 10.05), "with nothing going on the next look is a slow one")
        let looks = bench.changes, polls = bench.polls.count

        keeper.accessibilityChanged()
        expect(bench.changes == looks, "word that the list of apps with access changed comes before the change shows")
        expect(bench.polls.count == polls + 1 && close(bench.polls.last, 0.55), "so the Mac is looked at half a second later: \(bench.polls)")
        keeper.accessibilityChanged()
        expect(bench.polls.count == polls + 1, "more such word meanwhile arranges nothing more")

        for half in 1...3 {
            bench.wait(0.5)
            keeper.refresh()
            expect(close(bench.polls.last, 0.55), "and every half second for two seconds (\(half)): \(bench.polls)")
        }
        bench.wait(0.5)
        keeper.refresh()
        expect(close(bench.polls.last, 10.05), "when the two seconds are up the slow looks are enough again: \(bench.polls)")
    }

    // Word that comes while the Mac is being watched keeps it watched.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        keeper.accessibilityChanged()
        let polls = bench.polls.count
        bench.wait(1.75)
        keeper.accessibilityChanged()
        expect(bench.polls.count == polls, "a look is already on its way")
        bench.wait(1.75)
        keeper.refresh()
        expect(close(bench.polls.last, 0.55), "three and a half seconds after the first word, the second still has the Mac watched")
        bench.wait(0.25)
        keeper.refresh()
        expect(close(bench.polls.last, 10.05), "until two seconds after the second")
        keeper.accessibilityChanged()
        expect(bench.polls.count == polls + 3 && close(bench.polls.last, 0.55), "word after that starts the watching again: \(bench.polls)")
        bench.wait(2)
        keeper.accessibilityChanged()
        expect(bench.polls.count == polls + 4, "as does word at the very moment the watching ends")
    }

    // Access taken away while Doc Lock runs, and given back.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        keeper.refresh()
        expect(bench.dockGuard.running, "the guard is up")
        keeper.accessibilityChanged()
        bench.wait(0.5)
        bench.mac.trusted = false
        keeper.refresh()
        expect(!bench.dockGuard.running, "half a second after word of it, a Doc Lock without access has stopped its guard")
        expect(keeper.indication == (.attention, "Doc Lock needs Accessibility access") && keeper.needsAccessibilitySettings,
               "and says what it needs")
        expect(close(bench.polls.last, 0.55), "while it goes on looking: \(bench.polls)")

        keeper.accessibilityChanged()
        bench.wait(0.5)
        bench.mac.trusted = true
        keeper.refresh()
        expect(bench.dockGuard.running && !keeper.needsAccessibilitySettings, "access given back is acted on as quickly")
    }

    // MARK: A keeper that is gone before its push has been judged

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        bench.k.start()
        bench.wait(5)
        bench.mac.dockDisplay = right
        bench.k.refresh()
        let changes = bench.changes
        bench.dockGuard.pushes.last?.completion()
        expect(bench.later.count == 1, "the Dock is to be looked for after the push")
        bench.keeper = nil
        bench.later.removeFirst().block()
        expect(bench.changes == changes, "a keeper that is gone does nothing more")
    }
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        bench.k.start()
        bench.wait(5)
        bench.mac.dockDisplay = right
        bench.k.refresh()
        bench.keeper = nil
        bench.dockGuard.pushes.last?.completion()
        expect(bench.later.isEmpty, "nor does one that went while the push was under way")
    }
}

// MARK: - The menu bar icon

func runIndicatorTests() {
    // The names build.sh gives the pictures it makes for the menu bar, and
    // symbols macOS has, for where a picture is missing.
    expect(DockKeeper.Indicator.locked.artwork == ("MenuLocked", "lock.display"), "a locked Dock has its picture")
    expect(DockKeeper.Indicator.unlocked.artwork == ("MenuUnlocked", "lock.open.display"), "and one that is not held")
    expect(DockKeeper.Indicator.attention.artwork == ("MenuAttention", "exclamationmark.lock"), "and one that needs the person")
}
