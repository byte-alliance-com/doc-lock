// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// What the event tap decides about each event, and how a push is laid out,
// with no dependency on the live system, so both can be tested with made-up
// events (see Tests/TapTests.swift). The tap that feeds this real events is
// in EventTap.swift.

import CoreGraphics
import Foundation

/// A mouse event as the tap sees it, with only what the decisions need.
enum TapEvent: Equatable, Sendable {
    /// A new tap has been installed.
    case tapInstalled
    /// macOS switched the tap off, for being slow or because it was asked to.
    case tapDisabled
    case buttonDown(Int64)
    case buttonUp(Int64)
    case moved(to: CGPoint)
    case dragged(to: CGPoint, button: Int64)
    /// The phases are those of `CGScrollPhase`, and of the momentum after it.
    case scrolled(phase: Int64, momentumPhase: Int64)
    case other
}

/// What becomes of an event.
enum TapVerdict: Equatable, Sendable {
    case deliver
    case withhold
    /// Delivered, but said to be somewhere else.
    case deliverAt(CGPoint)
}

/// Decides which mouse events reach the rest of the system.
///
/// macOS moves the Dock to another display when the pointer is pushed against
/// the Dock's edge of that display: its bottom, or its left or right side if
/// that is where the Dock is kept. The Dock learns about that from ordinary
/// mouse-moved events, so withholding those events inside a thin strip along
/// that edge of the other displays stops the Dock from following. Clicks and
/// scrolling are left alone, and drags are always delivered, so everything in
/// the strip stays usable. A drag pressed against the edge of a strip is
/// reported a few points further in than it is, which is enough to stop the
/// Dock coming over to have something dropped on it.
///
/// It also looks after the person while Doc Lock is itself pushing the pointer
/// against an edge to summon the Dock. A click during a push would land on the
/// Dock, so it is withheld, with its release. A drag ends the push: whatever
/// is being dragged would be carried to the edge with the pointer and could
/// be let go of there. A click, moving the mouse or scrolling ends a push
/// that nobody asked for; one the person asked for carries on. Either way the
/// movement is withheld, and so is a scroll that begins meanwhile.
///
/// A push has a time by which it is over, whatever has become of the thread
/// carrying it out, so that nothing can leave clicks withheld for good.
struct TapPolicy: Sendable {
    /// The phases a trackpad scroll opens with: fingers resting, then moving.
    static let scrollBeginning = Int64(CGScrollPhase.mayBegin.rawValue | CGScrollPhase.began.rawValue)

    /// A push in progress.
    struct Push: Equatable, Sendable {
        /// Started by Doc Lock without being asked, so it gives way to the person.
        let automatic: Bool
        /// The time after which it counts as over, on the clock that events
        /// are timed by.
        var deadline = TimeInterval.infinity
        var interrupted = false
    }

    /// The strips in which pointer movement is withheld from the Dock.
    var zones: [GuardZone] = []
    private(set) var push: Push?
    private var filter = StripFilter()
    /// Buttons whose press was withheld, so the release is withheld as well.
    private var withheldButtons: Set<Int64> = []
    /// True from a scroll gesture that began during a push until the next one
    /// begins, so the rest of it is withheld as well.
    private var withholdingScroll = false

    /// From now until `endPush` the pointer is Doc Lock's, but in no case
    /// beyond `deadline`.
    mutating func beginPush(automatic: Bool, until deadline: TimeInterval = .infinity) {
        push = Push(automatic: automatic, deadline: deadline)
    }

    mutating func endPush() {
        push = nil
    }

    /// False once a push has been interrupted, or when there is none.
    var pushMayContinue: Bool {
        push?.interrupted == false
    }

    /// Decides what becomes of an event that comes at `time`. `synthetic`
    /// marks one that Doc Lock posted itself, which always goes through.
    mutating func verdict(on event: TapEvent, synthetic: Bool = false, at time: TimeInterval = 0) -> TapVerdict {
        switch event {
        case .tapInstalled:
            // A new tap begins with nothing withheld and no corner used.
            filter = StripFilter()
            withheldButtons.removeAll()
            withholdingScroll = false
            return .deliver
        case .tapDisabled:
            // A release, or the start of a new scroll, may have gone by while
            // the tap was off.
            withheldButtons.removeAll()
            withholdingScroll = false
            return .deliver
        default:
            if synthetic { return .deliver }
            // A push still here after its time has gone wrong somewhere. The
            // person gets the mouse back all the same.
            if let push, time > push.deadline { self.push = nil }
            return verdict(onReal: event)
        }
    }

    private mutating func verdict(onReal event: TapEvent) -> TapVerdict {
        switch event {
        case .buttonDown(let button):
            // During a push the pointer is against the edge the Dock is coming
            // to, so a click would land on the Dock. Withhold it, and its
            // release.
            if let push {
                // It ends a push nobody asked for: the person is back. One
                // they asked for is over in half a second, and a click in
                // that time is more likely the second of a double click on
                // what they chose than a change of mind. That push carries on.
                if push.automatic { self.push?.interrupted = true }
                withheldButtons.insert(button)
                return .withhold
            }
            // Whatever became of an earlier release, this is a new click.
            withheldButtons.remove(button)
            return .deliver

        case .buttonUp(let button):
            return withheldButtons.remove(button) == nil ? .deliver : .withhold

        case .moved(let location):
            // Real movement would interfere with the synthetic push, and it
            // would be movement from a place the person did not put the pointer.
            if personIsBack() { return .withhold }
            return filter.admits(location, zones: zones) ? .deliver : .withhold

        case .dragged(let location, let button):
            // A drag whose press was withheld never began as far as apps
            // know, and holds nothing. The hand seldom keeps quite still
            // through a click, so this is no more than that click was.
            if withheldButtons.contains(button) { return .withhold }
            // Any other has a button down that went down before the push,
            // and whatever it holds would be carried to the edge with the
            // pointer. That ends any push, asked for or not.
            if push != nil {
                push?.interrupted = true
                return .withhold
            }
            // Only what the event says is changed. The pointer stays where it
            // is, and the release that ends the drag is delivered as it comes,
            // so a drop lands under the pointer.
            let reported = filter.placeDrag(location, zones: zones)
            return reported == location ? .deliver : .deliverAt(reported)

        case .scrolled(let phase, let momentumPhase):
            // Scrolling is the person coming back, as much as moving the
            // mouse is. A trackpad scroll moves no pointer.
            let pushing = personIsBack()
            // A scroll goes to whatever is under the pointer when it begins,
            // which during a push is not what the person is looking at. One
            // that begins then is withheld to its end; one already under way
            // belongs to the place it began and carries on.
            if phase & Self.scrollBeginning != 0 {
                withholdingScroll = pushing
                return pushing ? .withhold : .deliver
            }
            if phase == 0 && momentumPhase == 0 {
                // A click of a mouse wheel, which is no part of a gesture.
                return pushing ? .withhold : .deliver
            }
            return withholdingScroll ? .withhold : .deliver

        case .tapInstalled, .tapDisabled, .other:
            return .deliver
        }
    }

    /// Notes that the person moved the mouse or scrolled, which ends a push
    /// nobody asked for. Returns true while any push is under way.
    private mutating func personIsBack() -> Bool {
        if push?.automatic == true { push?.interrupted = true }
        return push != nil
    }
}

/// How far the pointer came in one movement, as the Dock is told: to the
/// right and down, in points.
struct PointerDelta: Equatable {
    let x: Int64
    let y: Int64
}

/// One movement of the pointer during a push.
struct PushStep: Equatable {
    /// Where the pointer goes.
    let point: CGPoint
    /// What the Dock is told about the movement that got it there. Nil for
    /// the first step, which is not reported.
    let moved: PointerDelta?
    /// How long to wait afterwards, in seconds.
    let pause: TimeInterval
}

/// Lays out a push: doing what a person would do to summon the Dock to a
/// display, pushing the pointer against the Dock's edge of it and holding it
/// there.
enum PushPlan {
    /// How far back from the edge the pointer starts, in points.
    static let runUp: CGFloat = 50
    /// How many movements bring it up to the edge.
    static let approach = 8
    /// How far each press against the edge is said to have gone, in points.
    static let press: CGFloat = 4
    /// Seconds between the presses that hold it against the edge.
    static let pressInterval: TimeInterval = 0.025
    /// How long past its planned end a push may run, on a busy Mac, before
    /// it counts as over regardless.
    static let grace: TimeInterval = 2

    /// How long a push takes if nothing holds it up, in seconds.
    static func duration(of steps: [PushStep]) -> TimeInterval {
        steps.reduce(0) { $0 + $1.pause }
    }

    /// The steps of a push against one edge of `bounds`, at `place` along
    /// that edge, held there for `hold` seconds.
    static func steps(against edge: DockEdge, of bounds: CGRect, at place: CGFloat, hold: TimeInterval) -> [PushStep] {
        let depth = edge.depth(of: bounds)
        // The last point before the edge, and the one the pointer starts
        // from: `runUp` back from the edge, or as far back as the display
        // goes.
        let last = edge.isFar ? depth.end - 1 : depth.start
        let first = edge.isFar ? max(depth.start, depth.end - runUp) : min(depth.end - 1, depth.start + runUp)

        /// A step to `across`, having come `amount` towards the edge.
        func step(to across: CGFloat, havingCome amount: CGFloat?, pause: TimeInterval) -> PushStep {
            let moved = amount.map { edge.point(along: 0, across: $0) }
            return PushStep(point: edge.point(along: place, across: across),
                            moved: moved.map { PointerDelta(x: Int64($0.x), y: Int64($0.y)) }, pause: pause)
        }

        var steps = [step(to: first, havingCome: nil, pause: 0.03)]
        let stride = (last - first) / CGFloat(approach)
        for n in 1...approach {
            steps.append(step(to: first + stride * CGFloat(n), havingCome: stride, pause: 0.015))
        }
        let presses = max(1, Int((hold / pressInterval).rounded()))
        steps += Array(repeating: step(to: last, havingCome: edge.isFar ? press : -press, pause: pressInterval),
                       count: presses)
        return steps
    }
}
