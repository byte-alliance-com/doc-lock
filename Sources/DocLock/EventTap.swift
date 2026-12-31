// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// The parts of the Dock guard that touch the live system: the event tap and
// the pointer. They decide nothing. What to do with each event is asked of
// the handler (see TapPolicy.swift), and a push is laid out by `PushPlan`.

import ApplicationServices
import CoreGraphics
import Foundation
import os

/// Marks the events this app posts itself, so the tap lets them through.
/// Different every time Doc Lock starts, so that nothing else can be built
/// to mark its events the same way. Never zero, which is what an unmarked
/// event carries.
private let syntheticMarker = Int64.random(in: 1...Int64.max)

/// A session event tap on the mouse, running on a thread of its own.
final class EventTap: EventTapping {
    /// Everything the tap is shown, which is the mouse and nothing else.
    /// Movement is what the Dock follows. Presses, releases and scrolling
    /// are watched only for what they mean during a push.
    static let watched: [CGEventType] = [
        .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
        .scrollWheel,
    ]

    var handler: (TapEvent, Bool) -> TapVerdict = { _, _ in .deliver }

    /// The tap's port. The tap's own thread reads it too, hence the lock.
    private let port = OSAllocatedUnfairLock<CFMachPort?>(uncheckedState: nil)
    private var tapRunLoop: CFRunLoop?

    var isEnabled: Bool {
        guard let existing = port.withLockUnchecked({ $0 }) else { return false }
        return CGEvent.tapIsEnabled(tap: existing)
    }

    /// macOS refuses a tap to an app without Accessibility access.
    func install() -> Bool {
        if let existing = port.withLockUnchecked({ $0 }) {
            if CFMachPortIsValid(existing) {
                if !CGEvent.tapIsEnabled(tap: existing) { CGEvent.tapEnable(tap: existing, enable: true) }
                return CGEvent.tapIsEnabled(tap: existing)
            }
            remove()
        }

        let mask = Self.watched.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        guard let created = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: eventTapCallback,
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
            _ = handler(.tapInstalled, false)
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

    func remove() {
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

    /// What becomes of an event the tap is shown, as the handler decides.
    /// Called by the tap on its own thread, and with made-up events where
    /// this is itself tried: see Tests/SystemTests.swift.
    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let deliver = Unmanaged.passUnretained(event)

        // These two are notices, not events: nothing about `event` is read.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            _ = handler(.tapDisabled, false)
            // macOS also switches the tap off when Doc Lock loses its
            // Accessibility access. Then it stays off: a tap switched back
            // on, but no longer allowed to answer, would hold up the mouse.
            // The keeper takes the tap away at its next look.
            if AXIsProcessTrusted(), let existing = port.withLockUnchecked({ $0 }) {
                CGEvent.tapEnable(tap: existing, enable: true)
            }
            return deliver
        }

        let synthetic = event.getIntegerValueField(.eventSourceUserData) == syntheticMarker
        switch handler(Self.describe(type, event), synthetic) {
        case .deliver:
            return deliver
        case .withhold:
            return nil
        case .deliverAt(let point):
            event.location = point
            return deliver
        }
    }

    /// Picks out of an event what the decisions about it need.
    private static func describe(_ type: CGEventType, _ event: CGEvent) -> TapEvent {
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            return .buttonDown(event.getIntegerValueField(.mouseEventButtonNumber))
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            return .buttonUp(event.getIntegerValueField(.mouseEventButtonNumber))
        case .mouseMoved:
            return .moved(to: event.location)
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return .dragged(to: event.location, button: event.getIntegerValueField(.mouseEventButtonNumber))
        case .scrollWheel:
            return .scrolled(phase: event.getIntegerValueField(.scrollWheelEventScrollPhase),
                             momentumPhase: event.getIntegerValueField(.scrollWheelEventMomentumPhase))
        default:
            return .other
        }
    }
}

private func eventTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                              userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<EventTap>.fromOpaque(userInfo).takeUnretainedValue()
    return tap.handle(type: type, event: event)
}

/// The real pointer.
struct SystemPointer: PointerDriving {
    private let source = CGEventSource(stateID: .hidSystemState)

    var location: CGPoint? {
        CGEvent(source: nil)?.location
    }

    func warp(to point: CGPoint) {
        CGWarpMouseCursorPosition(point)
    }

    func reassociate() {
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    func reportMove(to point: CGPoint, by delta: PointerDelta) {
        move(to: point, by: delta)?.post(tap: .cghidEventTap)
    }

    /// The event that tells of such a move, marked as Doc Lock's own.
    func move(to point: CGPoint, by delta: PointerDelta) -> CGEvent? {
        guard let event = CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                                  mouseCursorPosition: point, mouseButton: .left) else { return nil }
        event.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
        event.setIntegerValueField(.mouseEventDeltaX, value: delta.x)
        event.setIntegerValueField(.mouseEventDeltaY, value: delta.y)
        return event
    }
}
