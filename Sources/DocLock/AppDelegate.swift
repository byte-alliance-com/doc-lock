// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit
import ApplicationServices
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum Key {
        static let lockEnabled = "lockEnabled"
        static let anchorUUID = "anchorDisplayUUID"
        static let anchorName = "anchorDisplayName"
    }

    /// How long things take, or are left alone, in seconds.
    private enum Timing {
        /// With no input for this long the Mac counts as idle, and Doc Lock may
        /// move the pointer without being asked.
        static let idle: TimeInterval = 4
        /// After the displays change or the Mac wakes, macOS is left to finish
        /// rearranging.
        static let settle: TimeInterval = 3
        /// After Accessibility access is granted the person is probably still
        /// in System Settings.
        static let afterAccessGranted: TimeInterval = 15
        /// A closing menu needs a moment before the pointer is borrowed.
        static let menuClose: TimeInterval = 0.3
        /// The Dock takes a moment to slide over before it can be located.
        static let dockSlide: TimeInterval = 1
        /// A push the person asked for is expected at once. One that has had to
        /// wait this long is treated like any other, and waits for an idle Mac.
        static let requestLifetime: TimeInterval = 10
        static let quickPoll: TimeInterval = 1.5
        static let slowPoll: TimeInterval = 10
    }

    /// Why a Dock on the wrong display has not been moved yet.
    private enum Outlook {
        /// A push is under way.
        case pushing
        /// Another display covers the whole bottom edge of the chosen one, so
        /// there is nowhere to push the pointer.
        case impossible
        /// Too many pushes in a row failed.
        case gaveUp
        /// Not until something else changes, such as the screen being unlocked.
        case notNow
        /// Only time is needed: this many seconds.
        case waiting(TimeInterval)
        /// A push at this x coordinate can start now.
        case ready(x: CGFloat, automatic: Bool)
    }

    /// A Dock that Doc Lock is expected to move to `target`.
    private struct Stray {
        let target: Display
        let outlook: Outlook
    }

    private static let supportEmail = "support@bytealliance.com"
    /// Matches every kind of input event.
    private static let anyInput = CGEventType(rawValue: ~0)!
    /// How many quick checks a Dock that cannot be found gets before slow ones.
    private static let dockSearchLimit = 20

    private let defaults = UserDefaults.standard
    private let dockGuard = DockGuard()
    private var statusItem: NSStatusItem!
    private var timer: Timer?

    private var displays: [Display] = []
    private var dockDisplay: Display?
    private var trusted = false
    private var dockAtBottom = true
    private var hasRefreshed = false
    /// The event tap was needed but macOS did not provide a working one.
    private var tapFailed = false
    /// Checks in a row that could not find the Dock.
    private var dockSearches = 0
    /// Set when the Dock is on the wrong display and is to be moved.
    private var stray: Stray?

    private var retry = RetryPolicy()
    /// From the start of a push until the Dock has been located afterwards.
    private var pushInFlight = false
    /// When the person asked for the Dock to be moved. Set until a push starts
    /// for it, the Dock turns out to be there already, or it cannot be done.
    private var requestedAt: Date?
    /// No push starts before this.
    private var quietUntil = Date.distantPast
    private var lastPushEnded = Date.distantPast
    private var menuIsOpen = false
    private var screenSaverStarted: Date?

    private var lockEnabled: Bool {
        get { defaults.bool(forKey: Key.lockEnabled) }
        set { defaults.set(newValue, forKey: Key.lockEnabled) }
    }

    /// The display the user chose, if it is connected.
    private var chosenDisplay: Display? {
        guard let uuid = defaults.string(forKey: Key.anchorUUID) else { return nil }
        return displays.first { $0.uuid == uuid }
    }

    /// The display the Dock is held on. Falls back to wherever the Dock is now
    /// while the chosen display is unplugged.
    private var anchor: Display? {
        chosenDisplay ?? dockDisplay ?? displays.first(where: \.isMain) ?? displays.first
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: [Key.lockEnabled: true])

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        // Shows the system prompt the first time; a no-op once access is granted.
        let prompt = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(systemResumed), name: name, object: nil)
        }
        let system = DistributedNotificationCenter.default()
        system.addObserver(self, selector: #selector(systemResumed),
                           name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
        system.addObserver(self, selector: #selector(screenSaverDidStart),
                           name: Notification.Name("com.apple.screensaver.didstart"), object: nil)
        system.addObserver(self, selector: #selector(screenSaverDidStop),
                           name: Notification.Name("com.apple.screensaver.didstop"), object: nil)

        // At login macOS is still arranging the displays and starting the Dock.
        holdOff(for: Timing.settle)
        refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        dockGuard.stop()
    }

    @objc private func screensChanged() {
        // This also arrives when nothing about the displays changed, so
        // `refresh` compares them itself.
        refresh()
    }

    /// The Mac woke, the screen was unlocked, or this user came back.
    @objc private func systemResumed() {
        startOver()
        holdOff(for: Timing.settle)
        refresh()
    }

    @objc private func screenSaverDidStart() {
        screenSaverStarted = Date()
    }

    @objc private func screenSaverDidStop() {
        screenSaverStarted = nil
        refresh()
    }

    // MARK: - State

    /// Looks at the system again and acts on what it finds. `judgingPushFrom`
    /// is given after a push, with the retry generation the push began under.
    private func refresh(mayPush: Bool = true, judgingPushFrom generation: Int? = nil) {
        let wasTrusted = trusted
        trusted = AXIsProcessTrusted()
        let connected = Displays.current()
        if hasRefreshed {
            if trusted && !wasTrusted { holdOff(for: Timing.afterAccessGranted) }
            // Compared in a fixed order: the same displays listed differently
            // are not a change, and must not keep the retries going.
            let byID: (Display, Display) -> Bool = { $0.id < $1.id }
            if connected.sorted(by: byID) != displays.sorted(by: byID) {
                startOver()
                holdOff(for: Timing.settle)
            }
        }
        hasRefreshed = true
        displays = connected
        dockAtBottom = DockLocator.orientation == "bottom"
        dockDisplay = trusted ? DockLocator.display(in: displays, dockAtBottom: dockAtBottom) : nil

        // First run: adopt the display the Dock is already on.
        if defaults.string(forKey: Key.anchorUUID) == nil, let dockDisplay {
            remember(dockDisplay)
        }
        // Keep the stored name fresh so a later "disconnected" entry reads well.
        if let chosen = chosenDisplay { defaults.set(chosen.name, forKey: Key.anchorName) }

        if requestedAt != nil, !dockAtBottom || chosenDisplay.flatMap(exposedEdge(of:)) == nil {
            // What was asked for cannot be done. It is forgotten, not kept for
            // a day when it can, which would come as a surprise.
            requestedAt = nil
        }
        if let chosen = chosenDisplay, dockDisplay?.id == chosen.id {
            // The Dock is where it belongs, however it got there.
            if retry.failures > 0 { startOver() }
            // After a push the Dock takes a moment to leave, so until that push
            // has been judged this may be the display it is about to leave.
            if !pushInFlight { requestedAt = nil }
        } else if let generation {
            // The push did not bring it over. Being interrupted is no excuse:
            // otherwise interruptions could keep the retries going for ever.
            retry.recordFailure(from: generation)
        }

        if dockDisplay == nil, trusted, lockEnabled, dockAtBottom, displays.count > 1 {
            dockSearches += 1
        } else {
            dockSearches = 0
        }

        applyGuard()
        stray = assess()
        if mayPush, let stray, case .ready(let x, let automatic) = stray.outlook {
            startPush(to: stray.target, atX: x, automatic: automatic)
            self.stray = assess()
        }
        updateIcon()
        scheduleRefresh()
    }

    private func remember(_ display: Display) {
        defaults.set(display.uuid, forKey: Key.anchorUUID)
        defaults.set(display.name, forKey: Key.anchorName)
    }

    private func applyGuard() {
        let locking = lockEnabled && dockAtBottom && displays.count > 1
        // A push needs the tap as well: it is what notices a click or the
        // mouse. With the lock off that means while the Dock is to be moved,
        // so that a tap macOS will not provide is found out and shown.
        guard trusted, locking || pushInFlight || moveTarget != nil else {
            dockGuard.stop()
            tapFailed = false
            return
        }
        var zones: [GuardZone] = []
        if locking, let anchor {
            // The display the Dock is on needs no guarding, and guarding it
            // would get in the way of revealing a hidden Dock.
            var exempt: Set<CGDirectDisplayID> = [anchor.id]
            if let dockDisplay { exempt.insert(dockDisplay.id) }
            zones = GuardZone.zones(for: displays, exempt: exempt)
        }
        dockGuard.setZones(zones)
        tapFailed = !dockGuard.start()
    }

    /// Checks again later: soon while something is unsettled, rarely otherwise.
    private func scheduleRefresh() {
        let searching = dockSearches > 0 && dockSearches < Self.dockSearchLimit
        var interval = !trusted || searching ? Timing.quickPoll : Timing.slowPoll
        // A push that only needs time is looked at again when the time is up.
        // Once Doc Lock has stopped trying, or cannot succeed, nothing is
        // pending and the slow poll is enough.
        switch stray?.outlook {
        case .waiting(let seconds)?: interval = min(interval, seconds)
        // Held back only because a menu was about to open: look again at once.
        case .ready?: interval = 0
        // The person is waiting for this one, so it should go as soon as
        // whatever is in its way has gone.
        case .notNow? where requestIsFresh: interval = min(interval, Timing.quickPoll)
        default: break
        }
        // And the Dock is looked for again once macOS has finished rearranging.
        let quiet = quietUntil.timeIntervalSinceNow
        if quiet > 0 { interval = min(interval, quiet) }
        interval = max(interval, 0.1) + 0.05

        timer?.invalidate()
        let next = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            self?.refresh()
        }
        next.tolerance = interval * 0.2
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    // MARK: - Bringing the Dock back

    /// Something changed that makes moving the Dock worth trying again.
    private func startOver() {
        retry.startOver()
        dockSearches = 0
    }

    /// Keeps the pointer alone for at least this long.
    private func holdOff(for seconds: TimeInterval) {
        quietUntil = max(quietUntil, Date().addingTimeInterval(seconds))
    }

    private var requestIsFresh: Bool {
        guard let requestedAt else { return false }
        return Date().timeIntervalSince(requestedAt) < Timing.requestLifetime
    }

    /// Seconds since the person last touched the keyboard or mouse.
    private var secondsSinceInput: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: Self.anyInput)
    }

    /// The display the Dock is to be moved to, if it is on another one.
    private var moveTarget: Display? {
        guard trusted, dockAtBottom, let target = chosenDisplay,
              let dockDisplay, dockDisplay.id != target.id else { return nil }
        // With the lock off the Dock is only moved when the person asks.
        guard lockEnabled || requestedAt != nil || pushInFlight else { return nil }
        return target
    }

    /// Whether the Dock is on the wrong display and Doc Lock should move it.
    private func assess() -> Stray? {
        guard let target = moveTarget else { return nil }
        // A request that has waited too long is no longer expected at once.
        // It is still carried out, but like any other push, on an idle Mac.
        return Stray(target: target, outlook: outlook(for: target, asked: requestIsFresh))
    }

    /// The widest part of a display's bottom edge that the pointer can be
    /// pushed against, or nil if other displays cover all of it.
    private func exposedEdge(of display: Display) -> (start: CGFloat, end: CGFloat)? {
        GuardZone.exposedBottomSegments(of: display, among: displays)
            .max { $0.end - $0.start < $1.end - $1.start }
    }

    private func outlook(for target: Display, asked: Bool) -> Outlook {
        if pushInFlight { return .pushing }
        guard let widest = exposedEdge(of: target) else { return .impossible }
        if !asked && retry.hasGivenUp { return .gaveUp }
        if tapFailed || pushIsUnwelcome { return .notNow }

        var wait = quietUntil.timeIntervalSinceNow
        if !asked {
            // Never straight after another push, and never while the person is
            // working: taking the pointer from under them is the one thing
            // this must not do.
            let idle = min(secondsSinceInput, Date().timeIntervalSince(lastPushEnded))
            wait = max(wait, Timing.idle - idle)
        }
        // Nor in the middle of a click or a drag.
        if NSEvent.pressedMouseButtons != 0 { wait = max(wait, asked ? Timing.menuClose : Timing.idle) }
        if wait > 0 { return .waiting(wait) }
        return .ready(x: (widest.start + widest.end) / 2, automatic: !asked)
    }

    /// True while a push would be unwelcome for a reason that a few seconds of
    /// waiting will not cure.
    private var pushIsUnwelcome: Bool {
        // Doc Lock's menu, its About panel or one of its alerts is open.
        if menuIsOpen || NSApp.modalWindow != nil { return true }
        if NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeKey }) { return true }
        // The screen is locked or another user has the Mac.
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              (session["kCGSSessionOnConsoleKey"] as? NSNumber)?.boolValue == true,
              (session["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue != true else { return true }
        // Pointer events would wake a sleeping display or end a screen saver.
        if displays.contains(where: { CGDisplayIsAsleep($0.id) != 0 }) { return true }
        return screenSaverIsRunning()
    }

    private func screenSaverIsRunning() -> Bool {
        guard let started = screenSaverStarted else { return false }
        // Any input ends a screen saver. Input since it began means it is
        // over, even if word of that never arrived.
        if secondsSinceInput < Date().timeIntervalSince(started) - 1 {
            screenSaverStarted = nil
            return false
        }
        return true
    }

    private func startPush(to target: Display, atX x: CGFloat, automatic: Bool) {
        pushInFlight = true
        // Makes sure the tap is running.
        applyGuard()
        guard dockGuard.isRunning else {
            // No push without the tap. `applyGuard` notes the failure, which
            // holds further tries back and is shown in the menu bar.
            pushInFlight = false
            applyGuard()
            return
        }
        requestedAt = nil
        let generation = retry.generation
        dockGuard.push(toBottomOf: target.bounds, atX: x, hold: retry.hold, automatic: automatic) { [weak self] in
            // The Dock takes a moment to slide over before it can be located.
            DispatchQueue.main.asyncAfter(deadline: .now() + Timing.dockSlide) {
                guard let self else { return }
                self.pushInFlight = false
                self.lastPushEnded = Date()
                self.refresh(judgingPushFrom: generation)
            }
        }
    }

    // MARK: - Menu bar

    private func updateIcon() {
        // The bundled artwork, with a system symbol to fall back on.
        let locked = ("MenuLocked", "lock.display")
        let unlocked = ("MenuUnlocked", "lock.open.display")
        let attention = ("MenuAttention", "exclamationmark.lock")

        // "Locked" is only shown while the Dock is being held where it should
        // be. "Attention" means the person has to do something.
        let (name, fallback): (String, String)
        let description: String
        if !trusted {
            (name, fallback) = attention
            description = "Doc Lock needs Accessibility access"
        } else if tapFailed {
            // Only ever set while the tap is needed, which with the lock off
            // is while the person is waiting for the Dock to be moved.
            (name, fallback) = attention
            description = "Doc Lock could not start"
        } else if !lockEnabled {
            (name, fallback) = unlocked
            description = "Dock unlocked"
        } else if !dockAtBottom || displays.count < 2 {
            (name, fallback) = unlocked
            description = "Nothing to lock"
        } else if let stray {
            switch stray.outlook {
            case .impossible, .gaveUp:
                (name, fallback) = attention
                description = "Dock is on the wrong display"
            default:
                (name, fallback) = unlocked
                description = "Dock is being moved back"
            }
        } else {
            (name, fallback) = locked
            description = "Dock locked"
        }
        let image = NSImage(named: name) ?? NSImage(systemSymbolName: fallback, accessibilityDescription: nil)
        image?.accessibilityDescription = description
        // Template images are drawn black or white to suit the menu bar.
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.title = image == nil ? "DL" : ""
        statusItem.button?.toolTip = "Doc Lock: \(statusText)"
    }

    private var statusText: String {
        if !trusted { return "Accessibility access is needed" }
        if tapFailed {
            let trouble = lockEnabled ? "The lock could not be started" : "The Dock could not be moved"
            return "\(trouble). Try turning Accessibility access for Doc Lock off and on again"
        }
        if !dockAtBottom { return "Only a Dock at the bottom of the screen can be locked" }
        if !lockEnabled { return "Dock is not locked" }
        guard let anchor else { return "No display found" }
        if displays.count < 2 { return "Only one display is connected" }
        if chosenDisplay == nil, let name = defaults.string(forKey: Key.anchorName) {
            return "“\(name)” is disconnected. Holding the Dock on “\(anchor.name)”"
        }
        if let dockDisplay, dockDisplay.id != anchor.id {
            let whereabouts = "Dock is on “\(dockDisplay.name)”."
            switch stray?.outlook {
            case .impossible?:
                return "\(whereabouts) It can’t be moved to “\(anchor.name)” because another display covers the whole bottom edge of “\(anchor.name)”"
            case .gaveUp?:
                return "\(whereabouts) Doc Lock couldn’t move it. Push the pointer against the bottom of “\(anchor.name)” to bring it over"
            default:
                return "\(whereabouts) Doc Lock will move it to “\(anchor.name)” when the Mac is idle"
            }
        }
        return "Dock is locked to “\(anchor.name)”"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        // The menu is about to open, which is no time to borrow the pointer.
        refresh(mayPush: false)
        menu.removeAllItems()

        let status = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)

        if !trusted || tapFailed {
            menu.addItem(item("Open Accessibility Settings…", #selector(openAccessibilitySettings)))
        }
        menu.addItem(.separator())

        let lock = item("Lock Dock", #selector(toggleLock))
        lock.state = lockEnabled ? .on : .off
        menu.addItem(lock)
        menu.addItem(.separator())

        menu.addItem(.sectionHeader(title: "Keep Dock On"))
        let chosenUUID = defaults.string(forKey: Key.anchorUUID)
        for display in displays {
            let entry = item(display.isMain ? "\(display.name) (Main)" : display.name, #selector(chooseDisplay(_:)))
            entry.representedObject = display.uuid
            entry.state = display.uuid == chosenUUID ? .on : .off
            menu.addItem(entry)
        }
        if chosenDisplay == nil, chosenUUID != nil, let name = defaults.string(forKey: Key.anchorName) {
            let missing = NSMenuItem(title: "\(name) (Disconnected)", action: nil, keyEquivalent: "")
            missing.state = .on
            missing.isEnabled = false
            menu.addItem(missing)
        }
        menu.addItem(.separator())

        let login = item("Launch at Login", #selector(toggleLaunchAtLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())

        menu.addItem(item("About…", #selector(showAbout)))
        menu.addItem(.separator())
        menu.addItem(item("Quit", #selector(quit), key: "q"))
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        // Wait for the menu to finish closing before borrowing the pointer.
        holdOff(for: Timing.menuClose)
        scheduleRefresh()
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func toggleLock() {
        lockEnabled.toggle()
        startOver()
        // Turning the lock on asks for the Dock to be put where it belongs.
        requestedAt = lockEnabled ? Date() : nil
        refresh()
    }

    @objc private func chooseDisplay(_ sender: NSMenuItem) {
        guard let uuid = sender.representedObject as? String,
              let display = displays.first(where: { $0.uuid == uuid }) else { return }
        remember(display)
        startOver()
        requestedAt = Date()
        refresh()
    }

    @objc private func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn’t change the Launch at Login setting"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func showAbout() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
        let credits = NSMutableAttributedString(
            string: "Keeps the Dock on the display you choose, so it stays put when the pointer rests at the bottom of another screen.\n\nSupport: ",
            attributes: attributes)
        var linkAttributes = attributes
        linkAttributes[.link] = URL(string: "mailto:\(Self.supportEmail)")
        credits.append(NSAttributedString(string: Self.supportEmail, attributes: linkAttributes))
        credits.append(NSAttributedString(string: "\n\nLicensed under the ", attributes: attributes))
        linkAttributes[.link] = URL(string: "https://www.apache.org/licenses/LICENSE-2.0")
        credits.append(NSAttributedString(string: "Apache License 2.0", attributes: linkAttributes))
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Doc Lock",
            .credits: credits,
        ])
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
