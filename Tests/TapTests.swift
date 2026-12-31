// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for what the event tap decides about each event, how a push is laid
// out, and how the guard carries a push out, against a made-up tap and a
// made-up pointer.

import CoreGraphics
import Foundation

/// A tap that is told what to answer.
final class FakeTap: EventTapping {
    var handler: (TapEvent, Bool) -> TapVerdict = { _, _ in .deliver }
    var enabled = false
    /// What `install` comes to.
    var works = true
    var installs = 0
    var removals = 0

    var isEnabled: Bool { enabled }

    func install() -> Bool {
        installs += 1
        enabled = works
        return works
    }

    func remove() {
        removals += 1
        enabled = false
    }
}

/// A pointer that only writes down what is done with it.
final class FakePointer: PointerDriving {
    var location: CGPoint?
    var warps: [CGPoint] = []
    var reassociations = 0
    var reports: [(point: CGPoint, delta: PointerDelta)] = []

    init(at location: CGPoint?) {
        self.location = location
    }

    func warp(to point: CGPoint) { warps.append(point) }
    func reassociate() { reassociations += 1 }
    func reportMove(to point: CGPoint, by delta: PointerDelta) { reports.append((point, delta)) }
}

func runTapTests() {
    let began = Int64(CGScrollPhase.began.rawValue)
    let mayBegin = Int64(CGScrollPhase.mayBegin.rawValue)
    let changed = Int64(CGScrollPhase.changed.rawValue)
    let ended = Int64(CGScrollPhase.ended.rawValue)

    // One display's strip: the bottom of a 1000 by 800 display at the origin.
    let screen = display(1, "only", x: 0, y: 0, w: 1000, h: 800)
    let other = display(2, "other", x: 1000, y: 0, w: 1000, h: 800)
    let strips = GuardZone.zones(for: [screen, other], exempt: [other.id])
    let inStrip = CGPoint(x: 500, y: 795)
    let atEdge = CGPoint(x: 500, y: 799)
    let clear = CGPoint(x: 500, y: 400)
    let corner = CGPoint(x: 0, y: 799)

    // MARK: Movement with no push

    do {
        var policy = TapPolicy()
        expect(policy.verdict(on: .moved(to: inStrip)) == .deliver, "with no strips every movement should be delivered")
        policy.zones = strips
        expect(policy.verdict(on: .moved(to: inStrip)) == .withhold, "movement in a strip should be withheld")
        expect(policy.verdict(on: .moved(to: clear)) == .deliver, "movement outside the strips should be delivered")
        expect(policy.verdict(on: .moved(to: inStrip), synthetic: true) == .deliver,
               "Doc Lock's own movement should be delivered even in a strip")
        expect(policy.verdict(on: .other) == .deliver, "an event of no interest should be delivered")
        expect(policy.verdict(on: .other, synthetic: true) == .deliver, "as should one of Doc Lock's own")

        // A corner gets one movement, until the pointer has been away.
        expect(policy.verdict(on: .moved(to: corner)) == .deliver, "a corner should get its one movement")
        expect(policy.verdict(on: .moved(to: corner)) == .withhold, "and no second one")
        // A tap macOS switched off and on again has missed nothing about corners.
        expect(policy.verdict(on: .tapDisabled) == .deliver, "the notice that the tap was switched off is passed on")
        expect(policy.verdict(on: .moved(to: corner)) == .withhold, "a corner stays used when the tap is switched back on")
        // A new tap starts afresh.
        expect(policy.verdict(on: .tapInstalled) == .deliver, "the notice of a new tap is passed on")
        expect(policy.verdict(on: .moved(to: corner)) == .deliver, "a new tap should give the corner its movement again")
    }

    // MARK: Drags with no push

    do {
        var policy = TapPolicy()
        policy.zones = strips
        expect(policy.verdict(on: .dragged(to: clear, button: 0)) == .deliver, "a drag outside the strips is left alone")
        expect(policy.verdict(on: .dragged(to: inStrip, button: 0)) == .deliver,
               "a drag in a strip but off its edge is left alone")
        expect(policy.verdict(on: .dragged(to: atEdge, button: 0))
                == .deliverAt(CGPoint(x: 500, y: 800 - GuardZone.dragReach - 1)),
               "a drag against the edge should be reported just above it")
        expect(policy.verdict(on: .dragged(to: atEdge, button: 0), synthetic: true) == .deliver,
               "Doc Lock's own drag would be delivered where it is")
        expect(policy.verdict(on: .buttonDown(0)) == .deliver, "a click with no push is delivered")
        expect(policy.verdict(on: .buttonUp(0)) == .deliver, "and so is its release")
        expect(!policy.pushMayContinue, "with no push there is none to continue")
    }

    // MARK: A push the person asked for

    do {
        var policy = TapPolicy()
        policy.zones = strips
        policy.beginPush(automatic: false)
        expect(policy.push == TapPolicy.Push(automatic: false, interrupted: false), "the push should be noted")
        expect(policy.pushMayContinue, "a new push may continue")
        expect(policy.verdict(on: .moved(to: clear)) == .withhold, "real movement during a push is withheld")
        expect(policy.pushMayContinue, "the mouse does not end a push that was asked for")
        expect(policy.verdict(on: .moved(to: atEdge), synthetic: true) == .deliver, "the push's own movement goes through")
        expect(policy.verdict(on: .scrolled(phase: 0, momentumPhase: 0)) == .withhold,
               "a click of a mouse wheel during a push is withheld")
        expect(policy.pushMayContinue, "nor does scrolling end a push that was asked for")

        // A click would land on the Dock.
        expect(policy.verdict(on: .buttonDown(0)) == .withhold, "a click during a push is withheld")
        expect(policy.pushMayContinue && policy.push?.interrupted == false,
               "and does not end a push that was asked for: it is as likely the second of a double click")
        expect(policy.verdict(on: .dragged(to: clear, button: 0)) == .withhold && policy.pushMayContinue,
               "nor does the hand moving while that button is down, since the click never began")
        expect(policy.verdict(on: .buttonUp(0)) == .withhold && policy.pushMayContinue, "its release is withheld with it")
        expect(policy.verdict(on: .buttonDown(0)) == .withhold && policy.pushMayContinue, "and so is a third click")
        expect(policy.verdict(on: .dragged(to: clear, button: 1)) == .withhold, "a drag with a button that was down before is withheld")
        expect(!policy.pushMayContinue && policy.push?.interrupted == true, "and ends the push, since it may be holding something")
        policy.endPush()
        expect(policy.push == nil, "an ended push is gone")
        expect(policy.verdict(on: .dragged(to: clear, button: 0)) == .withhold,
               "a drag whose press was withheld never began")
        expect(policy.verdict(on: .dragged(to: clear, button: 1)) == .deliver, "a drag with another button is unaffected")
        expect(policy.verdict(on: .buttonUp(0)) == .withhold, "the release of a withheld click is withheld")
        expect(policy.verdict(on: .buttonUp(0)) == .deliver, "but only the one release")
    }

    // MARK: A drag under way when a push begins

    // The button went down before the push, so the click was never withheld.
    // What it holds would be carried to the edge and could be dropped there.
    for automatic in [false, true] {
        var policy = TapPolicy()
        policy.zones = strips
        policy.beginPush(automatic: automatic)
        expect(policy.verdict(on: .dragged(to: atEdge, button: 0), synthetic: true) == .deliver && policy.pushMayContinue,
               "Doc Lock's own drag would not end its push")
        expect(policy.verdict(on: .dragged(to: clear, button: 0)) == .withhold, "a real drag during a push is withheld")
        expect(!policy.pushMayContinue && policy.push?.interrupted == true,
               "and ends the push, asked for or not (automatic: \(automatic))")
        expect(policy.verdict(on: .dragged(to: clear, button: 0)) == .withhold, "as is the rest of it while the push winds up")
        policy.endPush()
        expect(policy.verdict(on: .dragged(to: clear, button: 0)) == .deliver, "after the push the drag goes on as it was")
        expect(policy.verdict(on: .dragged(to: atEdge, button: 0))
                == .deliverAt(CGPoint(x: 500, y: 800 - GuardZone.dragReach - 1)), "kept off a guarded edge as ever")
        expect(policy.verdict(on: .buttonUp(0)) == .deliver, "and its release is delivered")
    }

    // MARK: A push that outlasts its time

    do {
        var policy = TapPolicy()
        policy.beginPush(automatic: false, until: 10)
        expect(policy.push == TapPolicy.Push(automatic: false, deadline: 10, interrupted: false),
               "a push should note the time it is over by")
        expect(policy.verdict(on: .moved(to: clear), at: 9) == .withhold, "before its time is up a push is a push")
        expect(policy.verdict(on: .moved(to: clear), at: 10) == .withhold && policy.pushMayContinue,
               "and at the very moment it is up")
        expect(policy.verdict(on: .tapDisabled, at: 11) == .deliver && policy.verdict(on: .tapInstalled, at: 11) == .deliver,
               "notices about the tap are passed on whatever the time")
        expect(policy.verdict(on: .buttonDown(0), at: 10.001) == .deliver, "after its time a click is delivered")
        expect(policy.push == nil && !policy.pushMayContinue, "and the push is over, whatever became of it")
        expect(policy.verdict(on: .buttonUp(0), at: 10.002) == .deliver, "the click's release is delivered with it")
        expect(policy.verdict(on: .moved(to: clear), at: 10.003) == .deliver, "and the mouse is the person's again")

        // A push given no time has all the time there is.
        policy.beginPush(automatic: false)
        expect(policy.push?.deadline == .infinity, "a push given no time has no end but its own")
        expect(policy.verdict(on: .buttonDown(1), at: .greatestFiniteMagnitude) == .withhold, "and is a push for as long as it lasts")
        policy.endPush()

        // A click withheld before the time ran out still has its release withheld.
        policy.beginPush(automatic: true, until: 20)
        expect(policy.verdict(on: .buttonDown(2), at: 19) == .withhold, "a click in time is withheld")
        expect(policy.verdict(on: .buttonUp(2), at: 21) == .withhold, "and its release with it, though the push has run out")
        expect(policy.push == nil, "which it has")
    }

    // MARK: Buttons whose release went missing

    do {
        var policy = TapPolicy()
        policy.beginPush(automatic: false)
        _ = policy.verdict(on: .buttonDown(0))
        policy.endPush()
        // The release never came; the next press is a new click all the same.
        expect(policy.verdict(on: .buttonDown(0)) == .deliver, "a new click is delivered")
        expect(policy.verdict(on: .buttonUp(0)) == .deliver, "and its release with it")

        policy.beginPush(automatic: false)
        _ = policy.verdict(on: .buttonDown(2))
        policy.endPush()
        _ = policy.verdict(on: .tapDisabled)
        expect(policy.verdict(on: .buttonUp(2)) == .deliver,
               "after the tap was off, a release is no longer assumed to belong to a withheld click")

        policy.beginPush(automatic: false)
        _ = policy.verdict(on: .buttonDown(1))
        policy.endPush()
        _ = policy.verdict(on: .tapInstalled)
        expect(policy.verdict(on: .buttonUp(1)) == .deliver, "a new tap withholds no releases")
    }

    // MARK: A push nobody asked for

    do {
        var policy = TapPolicy()
        policy.beginPush(automatic: true)
        expect(policy.verdict(on: .moved(to: clear), synthetic: true) == .deliver, "the push's own movement goes through")
        expect(policy.pushMayContinue, "and does not end it")
        expect(policy.verdict(on: .moved(to: clear)) == .withhold, "real movement during a push is withheld")
        expect(!policy.pushMayContinue, "and ends a push nobody asked for")
        policy.endPush()

        policy.beginPush(automatic: true)
        expect(policy.verdict(on: .dragged(to: clear, button: 0)) == .withhold, "a drag during a push is withheld")
        expect(!policy.pushMayContinue, "and ends it too")
        policy.endPush()

        // The person is back, whatever a click during it was meant for.
        policy.beginPush(automatic: true)
        expect(policy.verdict(on: .buttonDown(0)) == .withhold, "a click during a push is withheld")
        expect(!policy.pushMayContinue && policy.push?.interrupted == true, "and ends a push nobody asked for")
        expect(policy.verdict(on: .dragged(to: clear, button: 0)) == .withhold, "the rest of that click is withheld")
        policy.endPush()
        expect(policy.verdict(on: .buttonUp(0)) == .withhold, "to its release")
        expect(policy.verdict(on: .buttonDown(0)) == .deliver, "and the next click is the person's own")

        policy.beginPush(automatic: true)
        expect(policy.verdict(on: .scrolled(phase: changed, momentumPhase: 0)) == .deliver,
               "a scroll already under way carries on")
        expect(!policy.pushMayContinue, "but ends the push")
        policy.endPush()
    }

    // MARK: Scrolling

    do {
        var policy = TapPolicy()
        expect(TapPolicy.scrollBeginning == began | mayBegin, "a scroll opens with fingers resting or moving")
        // With no push everything is delivered.
        for phase in [mayBegin, began, changed, ended] {
            expect(policy.verdict(on: .scrolled(phase: phase, momentumPhase: 0)) == .deliver,
                   "a scroll with no push should be delivered (phase \(phase))")
        }
        expect(policy.verdict(on: .scrolled(phase: 0, momentumPhase: 1)) == .deliver, "as should its momentum")
        expect(policy.verdict(on: .scrolled(phase: 0, momentumPhase: 0)) == .deliver, "and a click of a mouse wheel")

        // A scroll that begins during a push is withheld to its end.
        policy.beginPush(automatic: false)
        expect(policy.verdict(on: .scrolled(phase: mayBegin, momentumPhase: 0)) == .withhold,
               "a scroll beginning during a push is withheld")
        expect(policy.verdict(on: .scrolled(phase: began, momentumPhase: 0)) == .withhold, "as it starts to move")
        policy.endPush()
        expect(policy.verdict(on: .scrolled(phase: changed, momentumPhase: 0)) == .withhold,
               "the rest of it is withheld after the push")
        expect(policy.verdict(on: .scrolled(phase: ended, momentumPhase: 0)) == .withhold, "to its end")
        expect(policy.verdict(on: .scrolled(phase: 0, momentumPhase: 2)) == .withhold, "and through its momentum")
        expect(policy.verdict(on: .scrolled(phase: 0, momentumPhase: 0)) == .deliver,
               "a click of a mouse wheel is no part of that gesture")
        expect(policy.verdict(on: .scrolled(phase: began, momentumPhase: 0)) == .deliver, "the next scroll is delivered")
        expect(policy.verdict(on: .scrolled(phase: changed, momentumPhase: 0)) == .deliver, "all of it")

        // The tap going off, or a new one, forgets the scroll being withheld.
        for notice in [TapEvent.tapDisabled, .tapInstalled] {
            policy.beginPush(automatic: false)
            _ = policy.verdict(on: .scrolled(phase: began, momentumPhase: 0))
            policy.endPush()
            _ = policy.verdict(on: notice)
            expect(policy.verdict(on: .scrolled(phase: changed, momentumPhase: 0)) == .deliver,
                   "a scroll is no longer withheld after \(notice)")
        }
    }

    // MARK: The plan of a push

    do {
        let steps = PushPlan.steps(against: .bottom, of: screen.bounds, at: 500, hold: 0.3)
        expect(steps.count == 1 + PushPlan.approach + 12, "a push held for 0.3 s takes 21 steps, not \(steps.count)")
        expect(steps[0] == PushStep(point: CGPoint(x: 500, y: 750), moved: nil, pause: 0.03),
               "a push starts above the edge and is not reported: \(steps[0])")
        expect(steps[1].point == CGPoint(x: 500, y: 756.125) && steps[1].moved == PointerDelta(x: 0, y: 6),
               "the approach comes down in equal strides: \(steps[1])")
        expect(steps[PushPlan.approach].point == CGPoint(x: 500, y: 799), "the approach ends on the last row")
        expect(steps.dropFirst(1 + PushPlan.approach).allSatisfy {
            $0 == PushStep(point: CGPoint(x: 500, y: 799), moved: PointerDelta(x: 0, y: 4), pause: PushPlan.pressInterval)
        }, "the rest press on against the edge")
        expect(steps.allSatisfy { screen.bounds.contains($0.point) }, "every step stays on the display")

        expect(abs(PushPlan.duration(of: steps) - 0.45) < 1e-9,
               "the run-up, eight strides and twelve presses take 0.45 s: \(PushPlan.duration(of: steps))")
        expect(PushPlan.duration(of: []) == 0, "no steps take no time")
        expect(PushPlan.grace == 2, "a push may overrun by two seconds")

        expect(PushPlan.steps(against: .bottom, of: screen.bounds, at: 500, hold: 0).count == 1 + PushPlan.approach + 1,
               "a push always presses at least once")
        let short = PushPlan.steps(against: .bottom, of: CGRect(x: 0, y: 100, width: 300, height: 30), at: 10, hold: 0.05)
        expect(short[0].point == CGPoint(x: 10, y: 100), "the run-up should not start above a short display")
        expect(short.last?.point == CGPoint(x: 10, y: 129), "and still ends on its last row")
    }

    // MARK: The guard

    /// A guard whose pushes run at once, on this thread.
    func bench(pointerAt location: CGPoint?) -> (guard: DockGuard, tap: FakeTap, pointer: FakePointer, pauses: () -> [TimeInterval], onPause: (@escaping (Int) -> Void) -> Void) {
        let tap = FakeTap()
        let pointer = FakePointer(at: location)
        var pauses: [TimeInterval] = []
        var hook: (Int) -> Void = { _ in }
        let pacing = DockGuard.Pacing(start: { $0() }, pause: { pauses.append($0); hook(pauses.count) }, finish: { $0() })
        let dockGuard = DockGuard(tap: tap, pointer: pointer, pacing: pacing)
        return (dockGuard, tap, pointer, { pauses }, { hook = $0 })
    }

    do {
        let (dockGuard, tap, _, _, _) = bench(pointerAt: clear)
        expect(!dockGuard.isRunning, "a guard does not run until started")
        expect(dockGuard.start() && dockGuard.isRunning, "starting the guard installs the tap")
        dockGuard.stop()
        expect(!dockGuard.isRunning && tap.removals == 1, "stopping the guard removes the tap")
        tap.works = false
        expect(!dockGuard.start() && !dockGuard.isRunning, "a tap macOS will not provide is reported")
        expect(tap.installs == 2, "each start asks for the tap")

        expect(tap.handler(.moved(to: inStrip), false) == .deliver, "with no strips nothing is withheld")
        dockGuard.setZones(strips)
        expect(tap.handler(.moved(to: inStrip), false) == .withhold, "the guard withholds movement in its strips")
        expect(tap.handler(.moved(to: inStrip), true) == .deliver, "but not Doc Lock's own")
    }

    // A push the person asked for runs to its end.
    do {
        let (dockGuard, tap, pointer, pauses, onPause) = bench(pointerAt: clear)
        var duringPush: [TapVerdict] = []
        onPause { count in
            if count == 3 { duringPush.append(tap.handler(.moved(to: clear), false)) }
        }
        var completed = 0
        dockGuard.push(against: .bottom, of: screen.bounds, at: 500, hold: 0.1, automatic: false) { completed += 1 }
        let steps = PushPlan.steps(against: .bottom, of: screen.bounds, at: 500, hold: 0.1)
        expect(completed == 1, "the push should report back once")
        expect(pointer.warps == steps.map(\.point) + [clear], "the pointer should take every step and be put back")
        expect(pointer.reports.map(\.point) == steps.dropFirst().map(\.point), "every step but the first is reported")
        expect(pointer.reports.map(\.delta) == steps.compactMap(\.moved), "with how far down it came")
        expect(pauses() == steps.map(\.pause), "and waited for")
        expect(pointer.reassociations == 1, "the mouse is tied to the pointer again only at the end")
        expect(duringPush == [.withhold], "the mouse is ignored meanwhile")
        expect(tap.handler(.moved(to: clear), false) == .deliver, "and heeded again afterwards")
    }

    // A push nobody asked for keeps the mouse tied to the pointer, and gives way to it.
    do {
        let (dockGuard, tap, pointer, pauses, onPause) = bench(pointerAt: clear)
        onPause { count in
            if count == 4 { _ = tap.handler(.moved(to: clear), false) }
        }
        var completed = 0
        dockGuard.push(against: .bottom, of: screen.bounds, at: 500, hold: 0.1, automatic: true) { completed += 1 }
        expect(pauses().count == 4, "the push should stop at the first step after the mouse moved")
        expect(pointer.warps.count == 5 && pointer.warps.last == clear, "and put the pointer back")
        expect(pointer.reassociations == 5, "tying the mouse to the pointer after every step, and at the end")
        expect(completed == 1, "an interrupted push still reports back")
        expect(tap.handler(.moved(to: clear), false) == .deliver, "the mouse is heeded again afterwards")
    }

    // A click does not end a push that was asked for. Someone who double
    // clicks the display they want the Dock on still gets it there.
    do {
        let (dockGuard, tap, pointer, pauses, onPause) = bench(pointerAt: nil)
        var verdicts: [TapVerdict] = []
        onPause { count in
            if count == 2 { verdicts.append(tap.handler(.buttonDown(0), false)) }
            if count == 3 { verdicts.append(tap.handler(.dragged(to: clear, button: 0), false)) }
        }
        var completed = 0
        dockGuard.push(against: .bottom, of: screen.bounds, at: 500, hold: 0.1, automatic: false) { completed += 1 }
        let steps = PushPlan.steps(against: .bottom, of: screen.bounds, at: 500, hold: 0.1)
        expect(verdicts == [.withhold, .withhold], "the click is withheld, and the hand moving with the button down: \(verdicts)")
        expect(pauses().count == steps.count && completed == 1, "and the push carries on to its end: \(pauses().count) steps")
        expect(pointer.warps == steps.map(\.point), "a pointer whose place could not be told is not put anywhere")
        expect(pointer.reassociations == 1, "but the mouse is still tied to it again")
        expect(tap.handler(.buttonUp(0), false) == .withhold, "the click's release is withheld after the push")
        expect(tap.handler(.buttonDown(0), false) == .deliver, "and the next click is delivered")
    }

    // A click ends a push nobody asked for.
    do {
        let (dockGuard, tap, pointer, pauses, onPause) = bench(pointerAt: clear)
        onPause { count in
            if count == 2 { _ = tap.handler(.buttonDown(0), false) }
        }
        dockGuard.push(against: .bottom, of: screen.bounds, at: 500, hold: 0.1, automatic: true) {}
        expect(pauses().count == 2, "a click should end the push: \(pauses().count) steps")
        expect(pointer.warps.count == 3 && pointer.warps.last == clear, "with the pointer put back")
        expect(tap.handler(.buttonUp(0), false) == .withhold, "the click's release is withheld after the push")
    }

    // A drag ends even a push that was asked for, at its next step.
    do {
        let (dockGuard, tap, pointer, pauses, onPause) = bench(pointerAt: clear)
        var verdicts: [TapVerdict] = []
        onPause { count in
            if count == 3 { verdicts.append(tap.handler(.dragged(to: clear, button: 0), false)) }
        }
        dockGuard.push(against: .bottom, of: screen.bounds, at: 500, hold: 0.1, automatic: false) {}
        expect(verdicts == [.withhold] && pauses().count == 3, "a drag should end the push: \(pauses().count) steps")
        expect(pointer.warps.last == clear, "with the pointer put back where what is dragged was")
        expect(tap.handler(.dragged(to: clear, button: 0), false) == .deliver, "and the drag carries on from there")
    }

    // A push that is held up is over by its time all the same.
    do {
        let tap = FakeTap()
        let pointer = FakePointer(at: clear)
        var clock: TimeInterval = 1000
        var paused = 0
        var verdicts: [TapVerdict] = []
        let steps = PushPlan.steps(against: .bottom, of: screen.bounds, at: 500, hold: 0.1)
        let due = 1000 + PushPlan.duration(of: steps) + PushPlan.grace
        let pacing = DockGuard.Pacing(start: { $0() }, pause: { _ in
            paused += 1
            guard paused == 2 else { return }
            // The Mac stalls for as long as the push was to take, and longer.
            clock = due
            verdicts.append(tap.handler(.moved(to: clear), false))
            clock = due + 0.001
            verdicts.append(tap.handler(.buttonDown(0), false))
            verdicts.append(tap.handler(.moved(to: clear), false))
        }, finish: { $0() }, now: { clock })
        let dockGuard = DockGuard(tap: tap, pointer: pointer, pacing: pacing)
        var completed = 0
        dockGuard.push(against: .bottom, of: screen.bounds, at: 500, hold: 0.1, automatic: false) { completed += 1 }
        expect(verdicts == [.withhold, .deliver, .deliver],
               "up to its time the mouse is ignored, after it clicks and movement go through: \(verdicts)")
        expect(paused == 2 && completed == 1, "what was left of the push is abandoned: \(paused) steps")
        expect(pointer.warps.count == 3 && pointer.warps.last == clear, "and the pointer put back")
        expect(tap.handler(.buttonUp(0), false) == .deliver, "the click's release is delivered too")
    }

    // The same with the real pacing: on another queue, with real waits.
    do {
        let tap = FakeTap()
        let pointer = FakePointer(at: clear)
        let dockGuard = DockGuard(tap: tap, pointer: pointer)
        var completed = false
        dockGuard.push(against: .bottom, of: screen.bounds, at: 500, hold: 0, automatic: false) { completed = true }
        let deadline = Date().addingTimeInterval(10)
        while !completed && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        expect(completed, "a push at its real pace should report back on the main queue")
        expect(pointer.warps.count == 1 + PushPlan.approach + 1 + 1, "having taken every step and put the pointer back")
    }
}
