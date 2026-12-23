// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit
import os

/// Keeps the Dock where it is by withholding pointer movement from it.
///
/// macOS moves the Dock to another display when the pointer is pushed against
/// the bottom edge of that display. The Dock learns about that from ordinary
/// mouse-moved events, so an event tap that drops those events inside a thin
/// strip along the bottom of the other displays stops the Dock from following.
/// Clicks and scrolling are left alone, and drags are always delivered, so
/// everything in the strip stays usable. A drag pressed against the bottom edge
/// of a strip is reported a few points higher than it is, which is enough to
/// stop the Dock coming over to have something dropped on it.
///
/// The same tap looks after the person while Doc Lock is itself pushing the
/// pointer against an edge to summon the Dock; see `push`.
final class DockGuard {
    /// Marks the events this app posts itself, so the tap lets them through.
    private static let syntheticMarker: Int64 = 0x444F434C4F434B // "DOCLOCK"
    /// The phases a trackpad scroll opens with: fingers resting, then moving.
    private static let scrollBeginning = Int64(CGScrollPhase.mayBegin.rawValue | CGScrollPhase.began.rawValue)

    /// A push in progress.
    private struct Push: Sendable {
        /// Started by Doc Lock without being asked, so it gives way to the person.
        let automatic: Bool
        var interrupted = false
    }

    private struct State: Sendable {
        var zones: [GuardZone] = []
        var push: Push?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    /// The tap's port. The tap's own thread reads it too, hence the lock.
    private let port = OSAllocatedUnfairLock<CFMachPort?>(uncheckedState: nil)
    private var tapRunLoop: CFRunLoop?
    /// Only touched on the tap thread.
    private var filter = StripFilter()
    /// Buttons whose press was withheld, so the release is withheld as well.
    /// Only touched on the tap thread.
    private var withheldButtons: Set<Int64> = []
    /// True from a scroll gesture that began during a push until the next one
    /// begins, so the rest of it is withheld as well. Only touched on the tap
    /// thread.
    private var withholdingScroll = false

    /// True while the tap is installed and macOS is sending it events.
    var isRunning: Bool {
        guard let existing = port.withLockUnchecked({ $0 }) else { return false }
        return CGEvent.tapIsEnabled(tap: existing)
    }

    func setZones(_ zones: [GuardZone]) {
        state.withLock { $0.zones = zones }
    }

    /// Installs the event tap, or switches it back on if macOS switched it off.
    /// Returns false if there is no working tap afterwards. macOS refuses a tap
    /// to an app without Accessibility access.
    @discardableResult
    func start() -> Bool {
        if let existing = port.withLockUnchecked({ $0 }) {
            if CFMachPortIsValid(existing) {
                if !CGEvent.tapIsEnabled(tap: existing) { CGEvent.tapEnable(tap: existing, enable: true) }
                return CGEvent.tapIsEnabled(tap: existing)
            }
            stop()
        }

        // Movement is what the Dock follows. Presses, releases and scrolling
        // are watched only for what they mean during a push.
        let types: [CGEventType] = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
            .scrollWheel,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        guard let created = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: dockGuardCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0) else {
            CFMachPortInvalidate(created)
            return false
        }
        port.withLockUnchecked { $0 = created }

        // The tap sees every pointer movement on the system, so it gets its own
        // thread: nothing the menu or the Accessibility API does can delay it.
        let ready = DispatchSemaphore(value: 0)
        var runLoop: CFRunLoop?
        let thread = Thread { [self] in
            filter = StripFilter()
            withheldButtons = []
            withholdingScroll = false
            runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: created, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Doc Lock event tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()

        tapRunLoop = runLoop
        return CGEvent.tapIsEnabled(tap: created)
    }

    func stop() {
        let existing = port.withLockUnchecked { port -> CFMachPort? in
            defer { port = nil }
            return port
        }
        guard let existing else { return }
        CGEvent.tapEnable(tap: existing, enable: false)
        CFMachPortInvalidate(existing)
        if let runLoop = tapRunLoop { CFRunLoopStop(runLoop) }
        tapRunLoop = nil
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let deliver = Unmanaged.passUnretained(event)

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // A release, or the start of a new scroll, may have gone by while
            // the tap was off.
            withheldButtons.removeAll()
            withholdingScroll = false
            if let existing = port.withLockUnchecked({ $0 }) { CGEvent.tapEnable(tap: existing, enable: true) }
            return deliver
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticMarker {
            return deliver
        }

        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            // During a push the pointer is against the edge the Dock is coming
            // to, so a click would land on the Dock. Withhold it, and its
            // release, and end the push.
            let pushing = state.withLock { state -> Bool in
                guard state.push != nil else { return false }
                state.push?.interrupted = true
                return true
            }
            if pushing {
                withheldButtons.insert(button)
                return nil
            }
            // Whatever became of an earlier release, this is a new click.
            withheldButtons.remove(button)
            return deliver

        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            return withheldButtons.remove(button) == nil ? deliver : nil

        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            let (zones, pushing) = state.withLock { state -> ([GuardZone], Bool) in
                // A push nobody asked for stops as soon as the mouse moves.
                if state.push?.automatic == true { state.push?.interrupted = true }
                return (state.zones, state.push != nil)
            }
            // Real movement would interfere with the synthetic push, and it
            // would be movement from a place the person did not put the pointer.
            if pushing { return nil }
            if type == .mouseMoved {
                return filter.admits(event.location, zones: zones) ? deliver : nil
            }
            // A drag whose press was withheld never began as far as apps know.
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            if withheldButtons.contains(button) { return nil }
            // Only what the event says is changed. The pointer stays where it
            // is, and the release that ends the drag is delivered as it comes,
            // so a drop lands under the pointer.
            let location = event.location
            let reported = filter.placeDrag(location, zones: zones)
            if reported != location { event.location = reported }
            return deliver

        case .scrollWheel:
            let pushing = state.withLock { state -> Bool in
                // Scrolling is the person coming back, as much as moving the
                // mouse is. A trackpad scroll moves no pointer.
                if state.push?.automatic == true { state.push?.interrupted = true }
                return state.push != nil
            }
            // A scroll goes to whatever is under the pointer when it begins,
            // which during a push is not what the person is looking at. One
            // that begins then is withheld to its end; one already under way
            // belongs to the place it began and carries on.
            let phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
            if phase & Self.scrollBeginning != 0 {
                withholdingScroll = pushing
                return pushing ? nil : deliver
            }
            if phase == 0 && event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0 {
                // A click of a mouse wheel, which is no part of a gesture.
                return pushing ? nil : deliver
            }
            return withholdingScroll ? nil : deliver

        default:
            return deliver
        }
    }

    /// Summons the Dock to a display by doing what a person would do: pushing
    /// the pointer against its bottom edge, held there for `hold` seconds. The
    /// pointer is put back afterwards.
    ///
    /// While this runs the tap withholds any click, which also ends the push.
    /// Moving the mouse or scrolling ends an `automatic` push; a push the
    /// person asked for carries on. Either way the movement is ignored and a
    /// scroll begun meanwhile is withheld. The tap has to be running for any
    /// of that. Only one push may run at a time.
    ///
    /// `completion` runs on the main queue once the pointer is back.
    func push(toBottomOf bounds: CGRect, atX x: CGFloat, hold: TimeInterval, automatic: Bool,
              completion: @escaping () -> Void) {
        // Set here, not on the queue below, so the tap is watching from now on.
        state.withLock { $0.push = Push(automatic: automatic) }

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let original = CGEvent(source: nil)?.location
            let source = CGEventSource(stateID: .hidSystemState)

            // Where the pointer goes, what the Dock is told about the movement
            // that got it there (nothing, for the first), and the pause after.
            var steps: [(point: CGPoint, deltaY: Int64?, pause: TimeInterval)] = []
            let edgeY = bounds.maxY - 1
            let startY = max(bounds.minY, bounds.maxY - 50)
            steps.append((CGPoint(x: x, y: startY), nil, 0.03))
            let approach = 8
            for step in 1...approach {
                let y = startY + (edgeY - startY) * CGFloat(step) / CGFloat(approach)
                steps.append((CGPoint(x: x, y: y), Int64((edgeY - startY) / CGFloat(approach)), 0.015))
            }
            let pressInterval = 0.025
            let presses = max(1, Int((hold / pressInterval).rounded()))
            steps += Array(repeating: (CGPoint(x: x, y: edgeY), 4, pressInterval), count: presses)

            for step in steps {
                guard state.withLock({ $0.push?.interrupted == false }) else { break }
                CGWarpMouseCursorPosition(step.point)
                // After a warp macOS ignores the mouse for a moment. A push the
                // person asked for relies on that to hold the pointer still.
                // One they did not ask for has to notice the mouse at once, so
                // it ends that moment straight away.
                if automatic { CGAssociateMouseAndMouseCursorPosition(1) }
                if let deltaY = step.deltaY,
                   let event = CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                                       mouseCursorPosition: step.point, mouseButton: .left) {
                    event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
                    event.setIntegerValueField(.mouseEventDeltaY, value: deltaY)
                    event.post(tap: .cghidEventTap)
                }
                Thread.sleep(forTimeInterval: step.pause)
            }

            if let original { CGWarpMouseCursorPosition(original) }
            // Warping briefly decouples the mouse from the pointer; undo that.
            CGAssociateMouseAndMouseCursorPosition(1)
            state.withLock { $0.push = nil }
            DispatchQueue.main.async(execute: completion)
        }
    }
}

private func dockGuardCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                               userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let dockGuard = Unmanaged<DockGuard>.fromOpaque(userInfo).takeUnretainedValue()
    return dockGuard.handle(type: type, event: event)
}
