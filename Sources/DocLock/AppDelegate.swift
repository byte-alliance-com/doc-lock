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

    private static let supportEmail = "support@bytealliance.com"

    private let defaults = UserDefaults.standard
    private let dockGuard = DockGuard()
    private var statusItem: NSStatusItem!
    private var timer: Timer?

    private var displays: [Display] = []
    private var dockDisplay: Display?
    private var trusted = false
    private var dockAtBottom = true
    private var summoning = false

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

        refresh()
        summonDockIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        dockGuard.stop()
    }

    @objc private func screensChanged() {
        refresh()
        // Give macOS a moment to finish rearranging before moving the Dock back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.refresh()
            self?.summonDockIfNeeded()
        }
    }

    // MARK: - State

    private func refresh() {
        trusted = AXIsProcessTrusted()
        displays = Displays.current()
        dockAtBottom = DockLocator.orientation == "bottom"
        dockDisplay = trusted ? DockLocator.display(in: displays) : nil

        // First run: adopt the display the Dock is already on.
        if defaults.string(forKey: Key.anchorUUID) == nil, trusted, let initial = anchor {
            remember(initial)
        }
        // Keep the stored name fresh so a later "disconnected" entry reads well.
        if let chosen = chosenDisplay { defaults.set(chosen.name, forKey: Key.anchorName) }

        applyGuard()
        updateIcon()
        scheduleRefresh()
    }

    private func remember(_ display: Display) {
        defaults.set(display.uuid, forKey: Key.anchorUUID)
        defaults.set(display.name, forKey: Key.anchorName)
    }

    private func applyGuard() {
        guard lockEnabled, trusted, dockAtBottom, displays.count > 1, let anchor else {
            dockGuard.stop()
            return
        }
        // The display the Dock is on needs no guarding, and guarding it would
        // get in the way of revealing a hidden Dock.
        var exempt: Set<CGDirectDisplayID> = [anchor.id]
        if let dockDisplay { exempt.insert(dockDisplay.id) }
        dockGuard.setZones(GuardZone.zones(for: displays, exempt: exempt))
        dockGuard.start()
    }

    /// Checks again later: quickly while something is unsettled, rarely otherwise.
    private func scheduleRefresh() {
        let unsettled = !trusted || (lockEnabled && dockDisplay?.id != anchor?.id)
        let interval: TimeInterval = unsettled ? 1.5 : 10
        timer?.invalidate()
        let next = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            guard let self else { return }
            let wasTrusted = self.trusted
            self.refresh()
            if !wasTrusted && self.trusted { self.summonDockIfNeeded() }
        }
        next.tolerance = interval * 0.2
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    /// Brings the Dock to the chosen display if it is somewhere else.
    private func summonDockIfNeeded(evenIfUnlocked: Bool = false) {
        guard lockEnabled || evenIfUnlocked, trusted, dockAtBottom, !summoning,
              let target = chosenDisplay, let dockDisplay, dockDisplay.id != target.id,
              NSEvent.pressedMouseButtons == 0 else { return }
        let segments = GuardZone.exposedBottomSegments(of: target, among: displays)
        guard let widest = segments.max(by: { $0.end - $0.start < $1.end - $1.start }) else { return }

        summoning = true
        dockGuard.summonDock(toBottomOf: target.bounds, atX: (widest.start + widest.end) / 2) { [weak self] in
            // The Dock takes a moment to slide over before it can be located.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self?.summoning = false
                self?.refresh()
            }
        }
    }

    // MARK: - Menu bar

    private func updateIcon() {
        // The bundled artwork, with a system symbol to fall back on.
        let name: String
        let fallback: String
        let description: String
        if !trusted {
            (name, fallback) = ("MenuAttention", "exclamationmark.lock")
            description = "Doc Lock needs Accessibility access"
        } else if lockEnabled {
            (name, fallback) = ("MenuLocked", "lock.display")
            description = "Dock locked"
        } else {
            (name, fallback) = ("MenuUnlocked", "lock.open.display")
            description = "Dock unlocked"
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
        if !dockAtBottom { return "Only a Dock at the bottom of the screen can be locked" }
        if !lockEnabled { return "Dock is not locked" }
        guard let anchor else { return "No display found" }
        if displays.count < 2 { return "Only one display is connected" }
        if chosenDisplay == nil, let name = defaults.string(forKey: Key.anchorName) {
            return "“\(name)” is disconnected. Holding the Dock on “\(anchor.name)”"
        }
        if let dockDisplay, dockDisplay.id != anchor.id {
            return "Dock is on “\(dockDisplay.name)”. Push the pointer against the bottom of “\(anchor.name)” to bring it over"
        }
        return "Dock is locked to “\(anchor.name)”"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        menu.removeAllItems()

        let status = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)

        if !trusted {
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

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func toggleLock() {
        lockEnabled.toggle()
        refresh()
        summonDockIfNeeded()
    }

    @objc private func chooseDisplay(_ sender: NSMenuItem) {
        guard let uuid = sender.representedObject as? String,
              let display = displays.first(where: { $0.uuid == uuid }) else { return }
        remember(display)
        refresh()
        // Wait for the menu to close before borrowing the pointer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.summonDockIfNeeded(evenIfUnlocked: true)
        }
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
