// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit
import ApplicationServices
import ServiceManagement
import UniformTypeIdentifiers

/// Joins Doc Lock to the live system: the menu bar item, the notifications,
/// the timers and the windows. What is done with them is decided elsewhere:
/// about the Dock by `DockKeeper`, about the menu by `MenuContent`, about
/// the Settings window by `SettingsContent`, about snapping by
/// `WindowSnapper` and about newer versions by `UpdateChecker` and `Updater`.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// Matches every kind of input event.
    private static let anyInput = CGEventType(rawValue: ~0)!
    /// How often to see whether it is time to look for a newer version, in
    /// seconds. The look itself is made as often as the person chose, and
    /// after one that failed a few times more: `UpdateCheck` says when.
    private static let updatePoll: TimeInterval = 60 * 60

    private let preferences = Preferences()
    private let zoneLayouts = ZoneLayoutStore()
    private let snapper = WindowSnapper(surface: LiveSnapSurface())
    private let menuRenderer = MenuRenderer()
    private let diagnostics = Diagnostics(now: Date.init)
    private let fetcher = UpdateFetcher()
    private let setupWindow = SetupWindow()
    private let updateWindow = UpdateWindow()
    private lazy var updates = UpdateChecker(
        feed: UpdateFeed(latest: Self.info("DLUpdateFeedURL"), page: Self.info("DLReleasesPageURL"),
                         downloads: Self.info("DLDownloadsURL")),
        current: Self.info("CFBundleShortVersionString").flatMap(Version.init),
        preferences: preferences,
        fetch: { [fetcher] in fetcher.fetch($0, completion: $1) },
        now: Date.init)
    private lazy var updater = Updater(
        checker: updates,
        installer: UpdateInstaller(bundle: Bundle.main.bundleURL, identifier: Bundle.main.bundleIdentifier,
                                   trust: DeveloperTrust.ofRunningCopy(identifier: Bundle.main.bundleIdentifier),
                                   quit: { NSApp.terminate(nil) }),
        download: { [fetcher, updates] url, bytes, completion in
            fetcher.download(url, bytes: bytes, mayFollow: { updates.feed?.mayFollow(to: $0) == true }, completion: completion)
        })
    private lazy var keeper = DockKeeper(
        preferences: preferences,
        dockGuard: DockGuard(tap: EventTap(), pointer: SystemPointer()),
        wereTogether: { [zoneLayouts] in zoneLayouts.wereTogether($0, $1) },
        look: Self.look,
        now: Self.steadyNow,
        pollAfter: { [weak self] in self?.poll(after: $0) },
        after: { delay, block in DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: block) })
    private lazy var zoneEditor = ZoneEditor(store: zoneLayouts, screens: Self.editorScreens)
    /// Made when it is first opened.
    private var settingsWindow: SettingsWindow?
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var updateTimer: Timer?

    /// A word from the app's Info.plist.
    private static func info(_ key: String) -> String? {
        Bundle.main.object(forInfoDictionaryKey: key) as? String
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Before anything is said: the words of the language the Mac is set to,
        // if Doc Lock has them.
        if let table = Bundle.main.url(forResource: "Localizable", withExtension: "strings") {
            Words.table = Words.table(from: NSDictionary(contentsOf: table))
        }
        diagnostics.note("Doc Lock \(Self.info("CFBundleShortVersionString") ?? "?") started")

        snapper.returnedAs = { [zoneLayouts] in zoneLayouts.successor(of: $0) }
        snapper.layout = { [zoneLayouts] uuid, bounds in
            zoneLayouts.layout(forDisplay: uuid, bounds: bounds)
        }
        snapper.log = { [diagnostics] in diagnostics.note($0) }
        updates.log = { [diagnostics] in diagnostics.note($0) }
        updates.onAnswer = { [weak self] in self?.report($0) }
        // A look may change what an open window about updates has to say.
        updates.onChange = { [weak self] in self?.showUpdate() }
        updater.log = { [diagnostics] in diagnostics.note($0) }
        updater.onChange = { [weak self] in self?.showUpdate() }
        updater.openPage = { [weak self] in self?.showReleasesPage() }
        updateWindow.onAction = { [weak self] in self?.updater.act($0) }
        updateWindow.onClose = { [weak self] in self?.updater.closed() }
        setupWindow.onButton = { [weak self] in self?.setupButtonPressed() }
        menuRenderer.onCommand = { [weak self] in self?.carryOut($0) }
        keeper.onChange = { [weak self] in self?.keeperChanged() }
        // A layout made, changed or chosen in the zone editor shows in the
        // Settings window if that is open too.
        zoneLayouts.listen { [weak self] in self?.showSettings() }

        // Never shown, but where macOS looks up what Command-V and the like mean.
        NSApp.mainMenu = HiddenMenuBar.make()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        // Shows the system prompt the first time, and puts Doc Lock in the
        // list of apps that may be given access. A no-op once it has it.
        let prompt = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(prompt) {
            // The prompt says nothing of what the access is for. This does.
            showSetup(SetupModel.content(trusted: false, tapFailed: false))
        }
        // No other app, however busy, may stall this one for long. This is
        // the limit for every question put to one through the Accessibility
        // API, unless what is asked has been given a limit of its own.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), LiveSnapSurface.messagingTimeout)

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(systemResumed), name: name, object: nil)
        }
        let system = DistributedNotificationCenter.default()
        system.addObserver(self, selector: #selector(screenUnlocked),
                           name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
        system.addObserver(self, selector: #selector(screenSaverDidStart),
                           name: Notification.Name("com.apple.screensaver.didstart"), object: nil)
        system.addObserver(self, selector: #selector(screenSaverDidStop),
                           name: Notification.Name("com.apple.screensaver.didstop"), object: nil)
        // Sent when an app is given Accessibility access or has it taken away.
        system.addObserver(self, selector: #selector(accessibilityChanged),
                           name: Notification.Name("com.apple.accessibility.api"), object: nil)

        keeper.start()

        // Says so if this is a newer Doc Lock than ran here before.
        updater.arrive()

        // Asks as often as the person chose: daily if they made no choice,
        // and not at all if they chose never.
        updates.checkIfDue()
        let hourly = Timer(timeInterval: Self.updatePoll, repeats: true) { [weak self] _ in
            self?.updates.checkIfDue()
        }
        hourly.tolerance = Self.updatePoll * 0.1
        RunLoop.main.add(hourly, forMode: .common)
        updateTimer = hourly
    }

    /// Doc Lock has no windows for macOS to bring back, and so nothing
    /// saved for that. Were there ever something, it would be read with care.
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        keeper.stop()
        snapper.setActive(false)
    }

    @objc private func screensChanged() {
        // Zones drawn in the middle of a drag are for the displays as they
        // were, and the windows in zones wait for macOS to finish moving
        // things about. The snapper hears of it first: what the keeper finds
        // has it look at the displays too.
        snapper.displaysChanged()
        // This also arrives when nothing about the displays changed, so the
        // keeper compares them itself.
        keeper.refresh()
    }

    @objc private func systemResumed() {
        keeper.systemResumed()
    }

    @objc private func screenUnlocked() {
        keeper.screenUnlocked()
    }

    @objc private func screenSaverDidStart() {
        keeper.screenSaverDidStart()
    }

    @objc private func screenSaverDidStop() {
        keeper.screenSaverDidStop()
    }

    @objc private func accessibilityChanged() {
        keeper.accessibilityChanged()
    }

    // MARK: - What the keeper needs

    /// The Mac as it is now.
    private static func look() -> Surroundings {
        let trusted = AXIsProcessTrusted()
        let displays = Displays.current()
        let dockEdge = DockLocator.edge
        return Surroundings(
            trusted: trusted,
            displays: displays,
            dockEdge: dockEdge,
            // The Dock is found through the Accessibility API.
            dockDisplay: trusted ? DockLocator.display(in: displays, at: dockEdge) : nil,
            secondsSinceInput: CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput),
            mouseButtonDown: NSEvent.pressedMouseButtons != 0,
            // An alert, or the Settings window or the zone editor while Doc
            // Lock is the app in front. Left open behind another app's
            // windows they are in nobody's way, and must not stop the Dock
            // being kept.
            ownWindowInUse: NSApp.modalWindow != nil
                || NSApp.isActive && NSApp.windows.contains { $0.isVisible && $0.canBecomeKey },
            sessionActive: Surroundings.sessionIsActive(CGSessionCopyCurrentDictionary() as? [String: Any]),
            displayAsleep: displays.contains { CGDisplayIsAsleep($0.id) != 0 })
    }

    /// The time on a clock that only goes forwards, and goes on while the Mac
    /// sleeps. The keeper only compares its readings with one another, and
    /// the Mac's own clock can be set back, which would put everything that
    /// waits for a time off by as much.
    private static func steadyNow() -> Date {
        Date(timeIntervalSinceReferenceDate: TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000)
    }

    /// Has the keeper look again after `interval` seconds, in place of any
    /// look arranged before.
    private func poll(after interval: TimeInterval) {
        timer?.invalidate()
        let next = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            self?.keeper.refresh()
        }
        next.tolerance = interval * 0.2
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    /// The keeper has looked at the Mac again.
    private func keeperChanged() {
        zoneLayouts.noteConnected(keeper.mac.displays)
        applySnapSettings()
        snapper.setActive(keeper.mac.trusted && preferences.snapEnabled)
        // The Dock may have come to a display or left it since the last
        // look, which changes where that display's zones are.
        snapper.areasChanged()
        updateIcon()
        diagnostics.note(keeper.summary, subject: "dock")
        diagnostics.note(Diagnostics.describe(keeper.mac.displays), subject: "displays")
        // Left open, the window that asks for access says when it has come.
        if setupWindow.window?.isVisible == true {
            setupWindow.show(SetupModel.content(trusted: keeper.mac.trusted, tapFailed: keeper.tapFailed))
        }
        // So does the Settings window say where the Dock now is.
        showSettings()
    }

    /// Has the snapper behave as the person has chosen.
    private func applySnapSettings() {
        snapper.modifier = preferences.snapModifier
        snapper.spacing = preferences.zoneSpacing
        snapper.excluded = Set(preferences.snapExclusions.map(\.id))
        snapper.onlyPointerDisplay = preferences.pointerDisplayOnly
        snapper.otherButtonsToggle = preferences.otherButtonToggles
        snapper.restoresSize = preferences.restoresSize
        snapper.putsWindowsBack = preferences.putsWindowsBack
    }

    // MARK: - Menu bar

    private func updateIcon() {
        let (indicator, description) = keeper.indication
        // The bundled artwork, with a system symbol to fall back on.
        let (name, fallback): (String, String)
        switch indicator {
        case .locked: (name, fallback) = ("MenuLocked", "lock.display")
        case .unlocked: (name, fallback) = ("MenuUnlocked", "lock.open.display")
        case .attention: (name, fallback) = ("MenuAttention", "exclamationmark.lock")
        }
        let image = NSImage(named: name) ?? NSImage(systemSymbolName: fallback, accessibilityDescription: nil)
        image?.accessibilityDescription = description
        // Template images are drawn black or white to suit the menu bar.
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.title = image == nil ? "DL" : ""
        statusItem.button?.toolTip = say("Doc Lock: %1", keeper.statusText)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        // The menu is about to open, which is no time to borrow the pointer.
        keeper.refresh(mayPush: false)
        let content = MenuContent(keeper: keeper, preferences: preferences, updates: updates, canUpdate: updater.isOffered)
        menuRenderer.fill(menu, with: content.entries)
    }

    /// The apps that are open and have windows of their own, by the name
    /// and the identifier macOS has for them.
    private static func openApps() -> [ExcludedApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
            return ExcludedApp(id: id, name: app.localizedName ?? id)
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        keeper.menuWillOpen()
    }

    func menuDidClose(_ menu: NSMenu) {
        keeper.menuDidClose()
    }

    // MARK: - Actions

    /// Does what was asked for, in the menu or in the Settings window.
    private func carryOut(_ command: Command) {
        switch command {
        case .setUpAccessibility:
            showSetup(SetupModel.content(trusted: keeper.mac.trusted, tapFailed: keeper.tapFailed))
        case .showUpdate:
            updater.showAvailable()
        case .updateNow:
            updater.start()
        case .toggleLock:
            keeper.toggleLock()
        case .keepDock(let uuid):
            keeper.keepDock(onDisplay: uuid)
        case .toggleSnap:
            preferences.snapEnabled.toggle()
            keeper.refresh(mayPush: false)
        case .snapWhileHolding(let modifier):
            preferences.snapModifier = modifier
        case .useLayout(let id, let uuid):
            zoneLayouts.choose(id, forDisplay: uuid)
        case .editZones:
            editZones()
        case .toggleOtherButton:
            preferences.otherButtonToggles.toggle()
        case .showZonesOnPointerDisplayOnly(let only):
            preferences.pointerDisplayOnly = only
        case .setGap(let points):
            preferences.zoneSpacing.gap = points
        case .setMargin(let points):
            preferences.zoneSpacing.margin = points
        case .toggleRestoreSize:
            preferences.restoresSize.toggle()
        case .togglePutBack:
            preferences.putsWindowsBack.toggle()
        case .toggleExclusion(let app):
            preferences.toggleExclusion(app)
        case .toggleLaunchAtLogin:
            toggleLaunchAtLogin()
        case .setUpdateFrequency(let frequency):
            preferences.updateFrequency = frequency
            // Which may be due at once, having been put off for longer.
            updates.checkIfDue()
        case .checkForUpdates:
            updater.setAside()
            updates.ask()
        case .copyDiagnostics:
            copyDiagnostics()
        case .showSettings:
            openSettings()
        case .follow(let place):
            // A link in the About pane: a message to support in the
            // person's mail app, or Doc Lock's page on GitHub or the
            // licence in their browser.
            NSWorkspace.shared.open(place.url)
        case .quit:
            NSApp.terminate(nil)
        }
        applySnapSettings()
        // Whether or not anything came of it: a switch that was clicked
        // has changed, and is put back if what it stands for has not.
        showSettings()
    }

    // MARK: - Settings

    /// Opens the Settings window, or brings it forward, on the pane it was
    /// last on.
    private func openSettings() {
        let window = settingsWindow ?? makeSettingsWindow()
        // A window put away in the Dock is not on show either, and comes
        // back where it was.
        let opening = window.window?.isVisible != true && window.window?.isMiniaturized != true
        // Before it is shown, so that it opens saying how things are now.
        window.show(settingsContent())
        if opening { window.window?.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.showWindow(nil)
        window.window?.makeKeyAndOrderFront(nil)
    }

    private func makeSettingsWindow() -> SettingsWindow {
        let window = SettingsWindow(icon: Self.icon(ofApp:)) { menu, view in
            // Just under the view, as the menu of a button is.
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 4 : -4), in: view)
        }
        window.onCommand = { [weak self] in self?.carryOut($0) }
        window.onLook = { [weak self] in self?.showSettings() }
        // A list open in the window is a menu like the one in the menu bar:
        // the pointer is left alone while it is open, and for a moment
        // after it has closed.
        window.onMenu = { [weak self] open in
            if open { self?.keeper.menuWillOpen() } else { self?.keeper.menuDidClose() }
        }
        settingsWindow = window
        return window
    }

    /// Has the Settings window, if it is open, show how things are now.
    private func showSettings() {
        guard let settingsWindow, settingsWindow.window?.isVisible == true else { return }
        settingsWindow.show(settingsContent())
    }

    private func settingsContent() -> SettingsContent {
        SettingsContent(keeper: keeper, preferences: preferences, layouts: zoneLayouts, updates: updates,
                        runningApps: Self.openApps(), launchAtLogin: SMAppService.mainApp.status == .enabled,
                        about: AboutContent(version: Self.info("CFBundleShortVersionString") ?? "?",
                                            build: Self.info("CFBundleVersion") ?? "?",
                                            copyright: Self.info("NSHumanReadableCopyright")))
    }

    /// The icon of the app with this identifier, or the icon of any app if
    /// it is no longer on this Mac.
    private static func icon(ofApp id: String) -> NSImage {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            return NSWorkspace.shared.icon(for: .applicationBundle)
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    // MARK: - Accessibility access

    private func showSetup(_ content: SetupContent) {
        setupWindow.show(content)
        if setupWindow.window?.isVisible != true { setupWindow.window?.center() }
        NSApp.activate(ignoringOtherApps: true)
        setupWindow.showWindow(nil)
        setupWindow.window?.makeKeyAndOrderFront(nil)
    }

    /// The button in that window: the way to the settings while there is
    /// something to set, and the way out once there is not.
    private func setupButtonPressed() {
        guard SetupModel.content(trusted: keeper.mac.trusted, tapFailed: keeper.tapFailed).opensSettings else {
            setupWindow.close()
            return
        }
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    // MARK: - Newer versions

    /// Opens the page that lists the releases, in the person's browser. The
    /// address is the one the app was built with, never one from an answer.
    private func showReleasesPage() {
        guard let page = updates.feed?.page else { return }
        NSWorkspace.shared.open(page)
    }

    /// Says how a look the person asked for came out: a newer version in
    /// the window about updates, with what is new in it, and anything else
    /// in a few words.
    private func report(_ outcome: UpdateOutcome) {
        guard let current = updates.current else { return }
        guard let notice = UpdateNotice(outcome, current: current) else {
            updater.showAvailable()
            return
        }
        // An update that is under way was waiting for the same answer, and
        // its window says how it came out.
        guard updater.stage == .idle else { return }
        let alert = NSAlert()
        alert.messageText = notice.title
        alert.informativeText = notice.detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// Has the window about updates say what there is to say, and closes it
    /// when there is nothing. It is brought forward when it opens, and not
    /// again for as long as it stays open.
    private func showUpdate() {
        guard let content = updater.content else {
            updateWindow.close()
            return
        }
        updateWindow.show(content)
        guard updateWindow.window?.isVisible != true else { return }
        updateWindow.window?.center()
        NSApp.activate(ignoringOtherApps: true)
        updateWindow.showWindow(nil)
        updateWindow.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Diagnostics

    private func copyDiagnostics() {
        let version = "Doc Lock \(Self.info("CFBundleShortVersionString") ?? "?") (\(Self.info("CFBundleVersion") ?? "?"))"
        let heading = [
            version,
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Language: \(Bundle.main.preferredLocalizations.first ?? "?")",
            Diagnostics.describe(keeper.mac.displays),
            Diagnostics.describe(preferences, layoutsMade: zoneLayouts.custom.count),
            keeper.summary,
            "Windows in zones: \(snapper.remembered)",
        ]
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(diagnostics.report(heading: heading), forType: .string)

        let alert = NSAlert()
        alert.messageText = say("Diagnostics copied")
        alert.informativeText = say("A record of what Doc Lock has done since it started is on the clipboard, ready to paste into a message to %1. It names no display, app or window.", AboutContent.supportEmail)
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// The displays as the zone editor lists them.
    private static func editorScreens() -> [EditorScreen] {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return Displays.current().map { display in
            let screen = NSScreen.screens.first {
                ($0.deviceDescription[key] as? NSNumber)?.uint32Value == display.id
            }
            return EditorScreen(uuid: display.uuid, name: display.isMain ? say("%1 (Main)", display.name) : display.name,
                                bounds: display.bounds, usable: screen?.visibleFrame.size ?? display.bounds.size)
        }
    }

    private func editZones() {
        // Opens on the display the pointer is on, which is likely the one in mind.
        let pointer = CGEvent(source: nil)?.location ?? .zero
        let display = keeper.mac.displays.first { $0.bounds.contains(pointer) } ?? keeper.chosenDisplay
        zoneEditor.load(display: display?.uuid)
        if zoneEditor.window?.isVisible != true { zoneEditor.window?.center() }
        NSApp.activate(ignoringOtherApps: true)
        zoneEditor.showWindow(nil)
        zoneEditor.window?.makeKeyAndOrderFront(nil)
    }

    private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = say("Couldn’t change the Launch at Login setting")
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}
