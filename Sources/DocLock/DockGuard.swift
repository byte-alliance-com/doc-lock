// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import os

/// The event tap as the guard needs it. The real one is in EventTap.swift.
protocol EventTapping: AnyObject {
    /// Asked about every event the tap sees, on the tap's own thread. The
    /// second argument is true for an event Doc Lock posted itself. Set once,
    /// before the tap is first installed.
    var handler: (TapEvent, Bool) -> TapVerdict { get set }
    /// True while the tap is installed and macOS is sending it events.
    var isEnabled: Bool { get }
    /// Installs the tap, or switches it back on if macOS switched it off.
    /// Returns false if there is no working tap afterwards.
    func install() -> Bool
    func remove()
}

/// The pointer as a push needs it. The real one is in EventTap.swift.
protocol PointerDriving {
    /// Where the pointer is, in global Core Graphics coordinates.
    var location: CGPoint? { get }
    func warp(to point: CGPoint)
    /// Ties the pointer to the mouse again at once. After a warp macOS
    /// ignores the mouse for a moment.
    func reassociate()
    /// Tells the system the pointer moved to `point`, having come `delta`,
    /// in a way the tap will know for Doc Lock's own.
    func reportMove(to point: CGPoint, by delta: PointerDelta)
}

/// The guard as the rest of the app needs it.
protocol DockGuarding: AnyObject {
    /// True while the tap is installed and macOS is sending it events.
    var isRunning: Bool { get }
    func setZones(_ zones: [GuardZone])
    /// Returns false if there is no working tap afterwards.
    func start() -> Bool
    func stop()
    func push(against edge: DockEdge, of bounds: CGRect, at place: CGFloat, hold: TimeInterval, automatic: Bool,
              completion: @escaping () -> Void)
}

/// Keeps the Dock where it is by withholding pointer movement from it, and
/// summons it by pushing the pointer against an edge. What is withheld, and
/// what gives way to what during a push, is decided by `TapPolicy`. This puts
/// those decisions to work on an event tap and on the pointer.
final class DockGuard: DockGuarding {
    /// How a push is carried out: where its steps run, how it waits between
    /// them, and where it reports back.
    struct Pacing {
        var start: (@escaping () -> Void) -> Void = { DispatchQueue.global(qos: .userInitiated).async(execute: $0) }
        var pause: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
        var finish: (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }
        /// The time, in seconds, on a clock that only goes forwards.
        var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    }

    private let tap: EventTapping
    private let pointer: PointerDriving
    private let pacing: Pacing
    /// Shared by the tap's thread, the main thread and a push in progress.
    private let policy = OSAllocatedUnfairLock(initialState: TapPolicy())

    init(tap: EventTapping, pointer: PointerDriving, pacing: Pacing = Pacing()) {
        self.tap = tap
        self.pointer = pointer
        self.pacing = pacing
        tap.handler = { [policy, now = pacing.now] event, synthetic in
            let time = now()
            return policy.withLock { $0.verdict(on: event, synthetic: synthetic, at: time) }
        }
    }

    var isRunning: Bool { tap.isEnabled }

    func setZones(_ zones: [GuardZone]) {
        policy.withLock { $0.zones = zones }
    }

    func start() -> Bool {
        tap.install()
    }

    func stop() {
        tap.remove()
    }

    /// Summons the Dock to a display by doing what a person would do: pushing
    /// the pointer against the Dock's edge of it, at `place` along that edge,
    /// held there for `hold` seconds. The pointer is put back afterwards.
    ///
    /// While this runs the tap withholds any click, and a drag ends the
    /// push. A click, moving the mouse or scrolling ends an `automatic` push;
    /// a push the person asked for carries on. Either way the movement is
    /// ignored and a scroll begun meanwhile is withheld. The tap has to be
    /// running for any of that. Only one push may run at a time.
    ///
    /// Should the push be held up, the tap stops treating the mouse as being
    /// in the middle of one `PushPlan.grace` seconds after it was due to end,
    /// and what is left of the push is abandoned.
    ///
    /// `completion` runs on the main queue once the pointer is back.
    func push(against edge: DockEdge, of bounds: CGRect, at place: CGFloat, hold: TimeInterval, automatic: Bool,
              completion: @escaping () -> Void) {
        let steps = PushPlan.steps(against: edge, of: bounds, at: place, hold: hold)
        let deadline = pacing.now() + PushPlan.duration(of: steps) + PushPlan.grace
        // Set here, not on the queue below, so the tap is watching from now on.
        policy.withLock { $0.beginPush(automatic: automatic, until: deadline) }

        pacing.start { [self] in
            let original = pointer.location
            for step in steps {
                guard policy.withLock({ $0.pushMayContinue }) else { break }
                pointer.warp(to: step.point)
                // After a warp macOS ignores the mouse for a moment. A push the
                // person asked for relies on that to hold the pointer still.
                // One they did not ask for has to notice the mouse at once, so
                // it ends that moment straight away.
                if automatic { pointer.reassociate() }
                if let moved = step.moved { pointer.reportMove(to: step.point, by: moved) }
                pacing.pause(step.pause)
            }

            if let original { pointer.warp(to: original) }
            // Warping briefly decouples the mouse from the pointer; undo that.
            pointer.reassociate()
            policy.withLock { $0.endPush() }
            pacing.finish(completion)
        }
    }
}
