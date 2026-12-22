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
/// Clicks and drags are left alone, so everything in the strip stays usable.
final class DockGuard {
    /// Marks the events this app posts itself, so the tap lets them through.
    private static let syntheticMarker: Int64 = 0x444F434C4F434B // "DOCLOCK"

    private struct State: Sendable {
        var zones: [GuardZone] = []
        var relocating = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private var tap: CFMachPort?
    private var tapRunLoop: CFRunLoop?
    /// Only touched on the tap thread.
    private var cornerLatched = false

    var isRunning: Bool { tap != nil }

    func setZones(_ zones: [GuardZone]) {
        state.withLock { $0.zones = zones }
    }

    /// Installs the event tap. Returns false if macOS refuses, which means
    /// Accessibility access has not been granted.
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }

        let mask = CGEventMask(1) << CGEventMask(CGEventType.mouseMoved.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: dockGuardCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }

        // The tap sees every pointer movement on the system, so it gets its own
        // thread: nothing the menu or the Accessibility API does can delay it.
        let ready = DispatchSemaphore(value: 0)
        var runLoop: CFRunLoop?
        let thread = Thread {
            runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Doc Lock event tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()

        tap = port
        tapRunLoop = runLoop
        return true
    }

    func stop() {
        guard let port = tap else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        if let runLoop = tapRunLoop { CFRunLoopStop(runLoop) }
        tap = nil
        tapRunLoop = nil
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = tap { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type == .mouseMoved else { return Unmanaged.passUnretained(event) }

        let (zones, relocating) = state.withLock { ($0.zones, $0.relocating) }

        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticMarker {
            return Unmanaged.passUnretained(event)
        }
        // While the Dock is being moved on purpose, real movement would
        // interfere with the synthetic push, so it is ignored for a moment.
        if relocating { return nil }

        let location = event.location
        guard let zone = zones.first(where: { $0.rect.contains(location) }) else {
            cornerLatched = false
            return Unmanaged.passUnretained(event)
        }

        // Let one event reach a bottom corner so hot corners keep working; a
        // single event is not the sustained push the Dock waits for.
        if zone.isCorner(location), !cornerLatched {
            cornerLatched = true
            return Unmanaged.passUnretained(event)
        }
        return nil
    }

    /// Summons the Dock to a display by doing what a person would do: pushing
    /// the pointer against its bottom edge. The pointer is put back afterwards.
    /// `completion` runs on the main queue.
    func summonDock(toBottomOf bounds: CGRect, atX x: CGFloat, completion: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let original = CGEvent(source: nil)?.location
            let source = CGEventSource(stateID: .hidSystemState)
            state.withLock { $0.relocating = true }

            func push(to point: CGPoint, deltaY: Int64) {
                CGWarpMouseCursorPosition(point)
                guard let event = CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                                          mouseCursorPosition: point, mouseButton: .left) else { return }
                event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
                event.setIntegerValueField(.mouseEventDeltaY, value: deltaY)
                event.post(tap: .cghidEventTap)
            }

            let edgeY = bounds.maxY - 1
            let startY = max(bounds.minY, bounds.maxY - 50)
            let steps = 8
            CGWarpMouseCursorPosition(CGPoint(x: x, y: startY))
            Thread.sleep(forTimeInterval: 0.03)
            for step in 1...steps {
                let y = startY + (edgeY - startY) * CGFloat(step) / CGFloat(steps)
                push(to: CGPoint(x: x, y: y), deltaY: Int64((edgeY - startY) / CGFloat(steps)))
                Thread.sleep(forTimeInterval: 0.015)
            }
            for _ in 0..<12 {
                push(to: CGPoint(x: x, y: edgeY), deltaY: 4)
                Thread.sleep(forTimeInterval: 0.025)
            }

            if let original { CGWarpMouseCursorPosition(original) }
            // Warping briefly decouples the mouse from the pointer; undo that.
            CGAssociateMouseAndMouseCursorPosition(1)
            state.withLock { $0.relocating = false }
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
