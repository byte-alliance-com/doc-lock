// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// The parts of window snapping that touch the live system: the global event
// monitor, other apps' windows through the Accessibility API, the displays
// and the overlays drawn on them. They decide nothing; see WindowSnapper.swift,
// SnapTracker.swift and SnapMemory.swift for what is done with them.

import AppKit
import ApplicationServices

final class LiveSnapSurface: SnapSurface {
    /// Never let a busy app stall a drag for longer than this, in seconds.
    /// Set on the system-wide element, as it is below and when Doc Lock
    /// starts, it is the limit for the whole app, and for each question.
    static let messagingTimeout: Float = 0.25
    /// Finding the window under the pointer takes several questions. Once
    /// they have taken this long in all, in seconds, no more are asked: an
    /// app that answers every one, but slowly, is not waited for either.
    static let lookupPatience: TimeInterval = 0.5
    /// Everything the snapper is told about: the left mouse button, and the
    /// modifier keys. No other key is ever seen.
    static let watched: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .flagsChanged]
    /// The same, with presses of the other mouse buttons, for when one of
    /// them is to switch the zones on and off during a drag.
    static let watchedWithOtherButtons = watched.union([.rightMouseDown, .otherMouseDown])
    /// What an app is asked to say about a window that is in a zone: that it
    /// moved, that its size changed, and that it is gone. Windows are told of
    /// under two names each, and apps differ in which they use.
    static let changes = ["AXWindowMoved", "AXMoved", "AXWindowResized", "AXResized"]
    static let closing = "AXUIElementDestroyed"

    /// An app with windows that are being followed.
    private struct Followed {
        /// Hears from the app when one of the windows changes.
        let observer: AXObserver
        var windows: [AXUIElement]
        /// Tells of the end of the app's process.
        let exit: DispatchSourceProcess
        /// Which of the processes followed so far this is.
        let serial: Int
    }

    private var monitor: Any?
    private var overlays: [ZoneOverlay] = []
    /// The app that was told not to animate changes of frame while a window
    /// of its is carried, to be told otherwise again after.
    private var steadied: pid_t?
    /// The apps with a window that is being followed, by process.
    private var followed: [pid_t: Followed] = [:]
    private var serials = 0
    var onWindowChange: ((AXUIElement, Bool) -> Void)?

    deinit {
        // What is left would call back into an object that is gone.
        followed.values.forEach(Self.retire)
    }

    /// Stops hearing from an app. Its observer may be the very one whose
    /// word is being acted on, so it is kept until that is over and done.
    private static func retire(_ app: Followed) {
        app.exit.cancel()
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(app.observer), .commonModes)
        DispatchQueue.main.async { withExtendedLifetime(app.observer) {} }
    }

    /// A process has ended, and every window of its that was being followed
    /// is gone with it.
    private func ended(_ pid: pid_t, serial: Int) {
        // Not if this is late word of an earlier process that went by the
        // same number.
        guard let app = followed[pid], app.serial == serial else { return }
        // Told as closed, each window is forgotten and no longer followed.
        app.windows.forEach { onWindowChange?($0, true) }
        // Should anything be left, it goes with the observer.
        if let left = followed.removeValue(forKey: pid) { Self.retire(left) }
    }

    // MARK: - The mouse and the clock

    /// A passive monitor: it is told about events and cannot change them.
    func watch(_ handler: ((SnapEvent) -> Void)?, otherButtons: Bool) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard let handler else { return }
        let mask = otherButtons ? Self.watchedWithOtherButtons : Self.watched
        monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { event in
            let kind: SnapEvent.Kind
            switch event.type {
            case .leftMouseDown: kind = .down
            case .leftMouseDragged: kind = .dragged
            case .leftMouseUp: kind = .up
            case .rightMouseDown: kind = .rightDown
            case .otherMouseDown: kind = .otherDown
            default: kind = .flagsChanged
            }
            // Where a button was pressed matters to the point: the window
            // macOS lets go of then stays where the pointer was just then.
            let pressed = kind == .rightDown || kind == .otherDown
            handler(SnapEvent(kind: kind, flags: event.modifierFlags.rawValue, pointer: pressed ? event.cgEvent?.location : nil))
        }
    }

    var pointer: CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    var leftButtonDown: Bool {
        NSEvent.pressedMouseButtons & 1 != 0
    }

    /// Time the Mac has been awake. Sleep does not count, so that what
    /// happens as the lid closes and what happens as it opens are close
    /// together, as they are to the person.
    var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    func after(_ delay: TimeInterval, _ block: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: block)
    }

    // MARK: - The displays

    private static var primaryHeight: CGFloat {
        NSScreen.screens.first?.frame.maxY ?? 0
    }

    func areas() -> [ScreenArea] {
        let primaryHeight = Self.primaryHeight
        return NSScreen.screens.compactMap { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
            let id = CGDirectDisplayID(number.uint32Value)
            return ScreenArea(uuid: Displays.uuid(of: id), bounds: CGDisplayBounds(id),
                              usable: screen.visibleFrame.flipped(primaryHeight: primaryHeight))
        }
    }

    func showZones(on screens: [SnapScreen]) {
        hideZones()
        let primaryHeight = Self.primaryHeight
        overlays = screens.map { ZoneOverlay(screen: $0, primaryHeight: primaryHeight) }
        overlays.forEach { $0.orderFrontRegardless() }
    }

    func highlight(_ target: SnapTarget?) {
        for (index, overlay) in overlays.enumerated() {
            overlay.highlight(target?.screen == index ? target : nil)
        }
    }

    func hideZones() {
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
    }

    // MARK: - Windows, through the Accessibility API

    /// The window under `point`, if it belongs to another app and can be
    /// moved and resized.
    func window(at point: CGPoint) -> AXUIElement? {
        let deadline = now + Self.lookupPatience
        /// Whether there is still time to ask something more.
        func inTime() -> Bool { now < deadline }
        /// What kind of thing an element is, if there is time to ask.
        func role(of element: AXUIElement) -> String? {
            inTime() ? Self.string(element, kAXRoleAttribute) : nil
        }

        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, Self.messagingTimeout)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &hit) == .success,
              var element = hit else { return nil }
        AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)

        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success,
              pid != ProcessInfo.processInfo.processIdentifier else { return nil }

        // Climb from whatever was hit, such as a title or a toolbar, to its window.
        if role(of: element) != kAXWindowRole as String {
            if inTime(), let window: AXUIElement = Self.attribute(element, kAXWindowAttribute),
               role(of: window) == kAXWindowRole as String {
                element = window
            } else {
                var steps = 0
                repeat {
                    guard steps < 20, inTime(), let parent: AXUIElement = Self.attribute(element, kAXParentAttribute)
                    else { return nil }
                    element = parent
                    AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
                    steps += 1
                } while role(of: element) != kAXWindowRole as String
            }
        }
        AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)

        // A window of the app that was hit, and of no other. An app says
        // what its window and its parents are, and may name anything at
        // all: a window of another app, or one of Doc Lock's own.
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid, inTime() else { return nil }

        if let fullScreen: Bool = Self.attribute(element, "AXFullScreen"), fullScreen { return nil }
        var settable: DarwinBoolean = false
        for name in [kAXPositionAttribute, kAXSizeAttribute] {
            guard inTime(), AXUIElementIsAttributeSettable(element, name as CFString, &settable) == .success,
                  settable.boolValue else { return nil }
        }
        return element
    }

    func isSame(_ a: AXUIElement, _ b: AXUIElement) -> Bool {
        CFEqual(a, b)
    }

    /// The app is named by the system, from the window's process, and not by
    /// anything the window says about itself.
    func owner(of window: AXUIElement) -> String? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success else { return nil }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

    func frame(of window: AXUIElement) -> CGRect? {
        guard let position: AXValue = Self.attribute(window, kAXPositionAttribute),
              let dimensions: AXValue = Self.attribute(window, kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(dimensions, .cgSize, &size)
        else { return nil }
        return CGRect(origin: origin, size: size)
    }

    func place(_ window: AXUIElement, in frame: CGRect) {
        Self.steadily(window) {
            var origin = frame.origin
            var size = frame.size
            guard let position = AXValueCreate(.cgPoint, &origin),
                  let dimensions = AXValueCreate(.cgSize, &size) else { return }
            // Sized first so the move is not cut short by the edge of a
            // display, then sized again in case the old display limited it.
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
        }
    }

    func resize(_ window: AXUIElement, to size: CGSize) {
        Self.steadily(window) {
            var size = size
            guard let dimensions = AXValueCreate(.cgSize, &size) else { return }
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
        }
    }

    // MARK: - A window carried on

    /// Asks the window server, and no app. Of each window on screen only
    /// its layer, the process it belongs to and where it is are read. A
    /// window's title is not even given to an app that may not record the
    /// screen, as Doc Lock may not and does not ask to.
    func standing(of window: AXUIElement) -> [CGRect] {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success else { return [] }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as NSArray? as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            // Layer 0 is where ordinary windows are.
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? Int) == Int(pid),
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds as CFDictionary)
        }
    }

    /// An app that animates every change of frame would have the window
    /// trail far behind the pointer, so it is told not to for the while,
    /// once, and not at every move as `steadily` would have it.
    func beginCarrying(_ window: AXUIElement) {
        endCarrying(window)
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.messagingTimeout)
        let enhanced: Bool = Self.attribute(app, "AXEnhancedUserInterface") ?? false
        guard enhanced else { return }
        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
        steadied = pid
    }

    func move(_ window: AXUIElement, to origin: CGPoint) {
        var origin = origin
        guard let position = AXValueCreate(.cgPoint, &origin) else { return }
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
    }

    func endCarrying(_ window: AXUIElement) {
        guard let pid = steadied else { return }
        steadied = nil
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.messagingTimeout)
        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }

    /// Changes a window's frame with its app's animation of such changes
    /// turned off. Apps that turn it on animate every change of frame, and
    /// lose track of the size halfway.
    private static func steadily(_ window: AXUIElement, _ change: () -> Void) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        let enhanced: Bool = attribute(app, "AXEnhancedUserInterface") ?? false
        if enhanced { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
        change()
        if enhanced { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
    }

    // MARK: - Windows being followed

    /// Told by the system, on the main thread, that a window being followed
    /// changed. All that is taken from it is which window, and whether it is
    /// gone: where the window is now is asked for afresh.
    private static let changed: AXObserverCallback = { _, element, notification, context in
        guard let context else { return }
        let surface = Unmanaged<LiveSnapSurface>.fromOpaque(context).takeUnretainedValue()
        surface.onWindowChange?(element, notification as String == closing)
    }

    func observe(_ window: AXUIElement) -> Bool {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success else { return false }
        let known = followed[pid]
        if known?.windows.contains(where: { CFEqual($0, window) }) == true { return true }

        var app: Followed
        if let known {
            app = known
        } else {
            var created: AXObserver?
            guard AXObserverCreate(pid, Self.changed, &created) == .success, let created else { return false }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
            // An app that quits takes its windows with it and says nothing
            // of them, and the number it went by may be given to another
            // process later. The system tells of the end of any process
            // this way. The workspace would tell only of apps in the Dock.
            serials += 1
            let serial = serials
            let exit = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
            exit.setEventHandler { [weak self] in self?.ended(pid, serial: serial) }
            exit.resume()
            app = Followed(observer: created, windows: [], exit: exit, serial: serial)
        }

        // Apps differ in which of the names they tell of a change under.
        // One that will tell of it under none cannot be followed.
        let context = Unmanaged.passUnretained(self).toOpaque()
        let told = Self.changes.filter { AXObserverAddNotification(app.observer, window, $0 as CFString, context) == .success }
        guard !told.isEmpty else {
            if known == nil { Self.retire(app) }
            return false
        }
        AXObserverAddNotification(app.observer, window, Self.closing as CFString, context)
        app.windows.append(window)
        followed[pid] = app
        return true
    }

    func stopObserving(_ window: AXUIElement) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success, var app = followed[pid],
              let index = app.windows.firstIndex(where: { CFEqual($0, window) }) else { return }
        for name in Self.changes + [Self.closing] {
            AXObserverRemoveNotification(app.observer, window, name as CFString)
        }
        app.windows.remove(at: index)
        if app.windows.isEmpty {
            // The last of the app's windows: nothing more is heard from it.
            followed[pid] = nil
            Self.retire(app)
        } else {
            followed[pid] = app
        }
    }

    // MARK: - Reading attributes

    private static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
              let value else { return nil }
        if T.self == AXUIElement.self {
            guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        } else if T.self == AXValue.self {
            guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        }
        return value as? T
    }

    private static func string(_ element: AXUIElement, _ name: String) -> String? {
        attribute(element, name)
    }
}
