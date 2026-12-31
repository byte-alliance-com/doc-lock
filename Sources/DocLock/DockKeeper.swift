// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Deciding where the Dock belongs, when to guard it and when to bring it
// back, with no dependency on the live system. Everything about the Mac is
// handed to it, so it can be tested against made-up displays and a made-up
// clock (see Tests/KeeperTests.swift). AppDelegate.swift hands it the real
// ones.

import CoreGraphics
import Foundation

/// The Mac as the keeper finds it each time it looks.
struct Surroundings: Equatable {
    /// Doc Lock has Accessibility access.
    var trusted = false
    var displays: [Display] = []
    /// The edge of the screen the Dock is kept at.
    var dockEdge = DockEdge.bottom
    /// The display the Dock is on, if it could be found.
    var dockDisplay: Display?
    /// Seconds since the person last touched the keyboard or mouse.
    var secondsSinceInput: TimeInterval = 0
    var mouseButtonDown = false
    /// The person is in Doc Lock's Settings window, its zone editor or one
    /// of its alerts. A window left open behind another app's is in
    /// nobody's way.
    var ownWindowInUse = false
    /// This user has the Mac, and its screen is not locked.
    var sessionActive = true
    var displayAsleep = false

    /// Whether a login session, as `CGSessionCopyCurrentDictionary` describes
    /// it, is the one at the Mac's screen and is not locked.
    static func sessionIsActive(_ session: [String: Any]?) -> Bool {
        guard let session,
              (session["kCGSSessionOnConsoleKey"] as? NSNumber)?.boolValue == true,
              (session["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue != true else { return false }
        return true
    }
}

/// Keeps the Dock on the chosen display: guards the other displays while it
/// is there, and brings it back when it gets away.
final class DockKeeper {
    /// How long things take, or are left alone, in seconds.
    enum Timing {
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
        /// wait this long is no longer made for the asking.
        static let requestLifetime: TimeInterval = 10
        static let quickPoll: TimeInterval = 1.5
        static let slowPoll: TimeInterval = 10
        /// Word from outside the app that something happened is acted on no
        /// more often than this.
        static let wordInterval: TimeInterval = 0.5
        /// How long Doc Lock's Accessibility access is in doubt after word that
        /// the list of apps with such access changed.
        static let accessDoubt: TimeInterval = 2
        /// How often the Mac is looked at while that access is in doubt.
        static let accessPoll: TimeInterval = 0.5
    }

    /// Why a Dock on the wrong display has not been moved yet.
    enum Outlook: Equatable {
        /// A push is under way.
        case pushing
        /// Another display covers the whole of the chosen one's edge, the
        /// one the Dock is kept at, so there is nowhere to push the pointer.
        case impossible
        /// Too many pushes in a row failed.
        case gaveUp
        /// Not until something else changes, such as the screen being unlocked.
        case notNow
        /// Only time is needed: this many seconds.
        case waiting(TimeInterval)
        /// A push at this place along the edge can start now.
        case ready(at: CGFloat, automatic: Bool)
    }

    /// A Dock that Doc Lock is expected to move to `target`.
    struct Stray: Equatable {
        let target: Display
        let outlook: Outlook
    }

    /// What the menu bar icon says.
    enum Indicator: Equatable {
        /// The Dock is being held where it should be.
        case locked
        /// The Dock is not being held.
        case unlocked
        /// The person has to do something.
        case attention

        /// The picture for it in the menu bar: the name of the artwork that
        /// comes with Doc Lock, and of the system symbol to fall back on.
        var artwork: (name: String, fallback: String) {
            switch self {
            case .locked: return ("MenuLocked", "lock.display")
            case .unlocked: return ("MenuUnlocked", "lock.open.display")
            case .attention: return ("MenuAttention", "exclamationmark.lock")
            }
        }
    }

    /// How many quick checks a Dock that cannot be found gets before slow ones.
    static let dockSearchLimit = 20

    private let preferences: Preferences
    private let dockGuard: DockGuarding
    private let wereTogether: (String, String) -> Bool
    private let look: () -> Surroundings
    private let now: () -> Date
    private let pollAfter: (TimeInterval) -> Void
    private let after: (TimeInterval, @escaping () -> Void) -> Void

    /// Called at the end of every look, when what the menu bar shows may have
    /// changed.
    var onChange: () -> Void = {}

    /// The Mac as it was at the last look.
    private(set) var mac = Surroundings()
    private var hasRefreshed = false
    /// The event tap was needed but macOS did not provide a working one.
    private(set) var tapFailed = false
    /// Checks in a row that could not find the Dock.
    private var dockSearches = 0
    /// Set when the Dock is on the wrong display and is to be moved.
    private(set) var stray: Stray?

    private var retry = RetryPolicy()
    /// From the start of a push until the Dock has been located afterwards.
    private var pushInFlight = false
    /// When the person asked for the Dock to be moved. Set until a push starts
    /// for it, the Dock turns out to be there already, it cannot be done, or
    /// it has waited too long.
    private var requestedAt: Date?
    /// No push starts before this.
    private var quietUntil = Date.distantPast
    private var lastPushEnded = Date.distantPast
    private var menuIsOpen = false
    private var screenSaverStarted: Date?
    /// When word from outside the app last had the Mac looked at.
    private var lastWordLook = Date.distantPast
    /// Word has come since, and the Mac is to be looked at again for it.
    private var lookOwed = false
    /// Until then, whether Doc Lock has Accessibility access is in doubt.
    private var accessInDoubtUntil = Date.distantPast

    /// - Parameters:
    ///   - wereTogether: Whether the displays with these two UUIDs were
    ///     ever connected at the same time while saying the same about
    ///     themselves, which makes them two monitors.
    ///   - look: Reports how the Mac is now.
    ///   - now: The time.
    ///   - pollAfter: Arranges for `refresh` to be called once after this many
    ///     seconds, in place of any call arranged before.
    ///   - after: Runs a block once after this many seconds.
    init(preferences: Preferences, dockGuard: DockGuarding, wereTogether: @escaping (String, String) -> Bool,
         look: @escaping () -> Surroundings, now: @escaping () -> Date,
         pollAfter: @escaping (TimeInterval) -> Void,
         after: @escaping (TimeInterval, @escaping () -> Void) -> Void) {
        self.preferences = preferences
        self.dockGuard = dockGuard
        self.wereTogether = wereTogether
        self.look = look
        self.now = now
        self.pollAfter = pollAfter
        self.after = after
    }

    /// True while the way to the Accessibility settings is worth offering.
    var needsAccessibilitySettings: Bool {
        !mac.trusted || tapFailed
    }

    /// The display the person chose, if it is connected: under the UUID it
    /// was chosen by or, failing that, under one it has turned up under
    /// since. Should two of those be connected, it is the one it was taken
    /// for first, whichever way round the displays are listed.
    var chosenDisplay: Display? {
        guard let uuid = preferences.anchorUUID else { return nil }
        if let display = mac.displays.first(where: { $0.uuid == uuid }) { return display }
        for alias in standIns(for: uuid) {
            if let display = mac.displays.first(where: { $0.uuid == alias }) { return display }
        }
        return nil
    }

    /// The other UUIDs that the display chosen by `uuid` goes by, the one it
    /// was taken for first coming first.
    ///
    /// Two displays that were ever connected at once are two monitors, and
    /// that may come to light only after one was taken for the other. A
    /// UUID that has since been connected along with the one the display
    /// was chosen by, or with one it was taken for earlier, is left out.
    private func standIns(for uuid: String) -> [String] {
        var kept: [String] = []
        for alias in preferences.anchorAliases where !([uuid] + kept).contains(where: { wereTogether($0, alias) }) {
            kept.append(alias)
        }
        return kept
    }

    /// The name of the chosen display while it is unplugged.
    var disconnectedName: String? {
        guard chosenDisplay == nil, preferences.anchorUUID != nil else { return nil }
        return preferences.anchorName
    }

    /// The display the Dock is held on. Falls back to wherever the Dock is now
    /// while the chosen display is unplugged.
    private var anchor: Display? {
        chosenDisplay ?? mac.dockDisplay ?? mac.displays.first(where: \.isMain) ?? mac.displays.first
    }

    // MARK: - What happens

    /// Doc Lock has just started.
    func start() {
        // At login macOS is still arranging the displays and starting the Dock.
        holdOff(for: Timing.settle)
        refresh()
    }

    /// Doc Lock is about to quit.
    func stop() {
        dockGuard.stop()
    }

    /// The Mac woke, or this user came back to it. macOS says so itself.
    func systemResumed() {
        startOver()
        holdOff(for: Timing.settle)
        lookOnWord()
    }

    /// Word that the screen was unlocked. Anything running on the Mac can
    /// send it, so it is no more than a reason to look. Whether this user
    /// has the Mac again is for the look to say.
    func screenUnlocked() {
        lookOnWord()
    }

    func screenSaverDidStart() {
        screenSaverStarted = now()
    }

    func screenSaverDidStop() {
        screenSaverStarted = nil
        lookOnWord()
    }

    /// The list of apps with Accessibility access changed. Whether Doc Lock is
    /// on it shows only a moment after word of that comes, so for a little
    /// while the Mac is looked at more often. Losing access is then acted on
    /// in half a second or so, where it could have taken ten.
    func accessibilityChanged() {
        let watching = now() < accessInDoubtUntil
        accessInDoubtUntil = now().addingTimeInterval(Timing.accessDoubt)
        // While it is already being watched, the looks follow one another.
        // Arranging one more for each word would put them off for as long as
        // word kept coming.
        if !watching { scheduleRefresh() }
    }

    /// Looks at the Mac because of word from outside the app. Such word comes
    /// in bursts, several at once when the Mac wakes, and anything running on
    /// the Mac can send it. So it is acted on no more often than once in
    /// `Timing.wordInterval`: at once if it has been that long, and otherwise
    /// once, when it has.
    private func lookOnWord() {
        if now().timeIntervalSince(lastWordLook) >= Timing.wordInterval {
            lastWordLook = now()
            refresh()
        } else if !lookOwed {
            lookOwed = true
            scheduleRefresh()
        }
    }

    /// The menu in the menu bar is opening, or a list in the Settings
    /// window. Only one of them can be open at a time.
    func menuWillOpen() {
        menuIsOpen = true
    }

    func menuDidClose() {
        menuIsOpen = false
        // Wait for the menu to finish closing before borrowing the pointer.
        holdOff(for: Timing.menuClose)
        scheduleRefresh()
    }

    func toggleLock() {
        preferences.lockEnabled.toggle()
        startOver()
        // Turning the lock on asks for the Dock to be put where it belongs.
        requestedAt = preferences.lockEnabled ? now() : nil
        refresh()
    }

    /// The person chose the display with this UUID to keep the Dock on.
    func keepDock(onDisplay uuid: String) {
        guard let display = mac.displays.first(where: { $0.uuid == uuid }) else { return }
        // The display that is chosen already, under whichever UUID, stays
        // chosen as it is. Any other is a new choice.
        if display.uuid != chosenDisplay?.uuid { choose(display) }
        startOver()
        requestedAt = now()
        refresh()
    }

    // MARK: - State

    /// Looks at the Mac again and acts on what it finds. A look made as the
    /// menu opens passes false, since that is no time to borrow the pointer.
    func refresh(mayPush: Bool = true) {
        refresh(mayPush: mayPush, judgingPushFrom: nil)
    }

    /// `generation` is given after a push, and is the retry generation the
    /// push began under.
    private func refresh(mayPush: Bool, judgingPushFrom generation: Int?) {
        if lookOwed {
            // Whatever the word was about, this look sees it.
            lookOwed = false
            lastWordLook = now()
        }
        let before = mac
        mac = look()
        // The Dock is found through the Accessibility API.
        if !mac.trusted { mac.dockDisplay = nil }
        if hasRefreshed {
            if mac.trusted && !before.trusted { holdOff(for: Timing.afterAccessGranted) }
            // The screen was unlocked, or this user came back: what failed
            // before may work now, once macOS has settled.
            if mac.sessionActive && !before.sessionActive {
                startOver()
                holdOff(for: Timing.settle)
            }
            // Compared display by display: the same displays listed in
            // another order are not a change, and must not keep the retries
            // going. A Dock moved to another edge of the screen starts
            // again somewhere, like one whose displays changed.
            if Dictionary(grouping: mac.displays, by: \.id) != Dictionary(grouping: before.displays, by: \.id)
                || mac.dockEdge != before.dockEdge {
                startOver()
                holdOff(for: Timing.settle)
            }
        }
        hasRefreshed = true

        // The chosen monitor may be back under another UUID, as one moved to
        // another port can be. A display that says the same about itself as
        // the chosen one, while the chosen one is not connected, is taken
        // for it. Unless the two were ever connected at once: then they are
        // two monitors, however alike. Two displays that could both be it
        // cannot be told apart, and then neither is taken.
        //
        // Whether the display was seen before does not come into it. A
        // monitor may have been on its other port before it was chosen.
        //
        // The UUID it was chosen by is kept, and the new one added to it.
        // Monitors of one kind may say the same about themselves, the one
        // at home and the one at the office, and then each is known for the
        // chosen display where it is, and neither puts the other out.
        if chosenDisplay == nil, let uuid = preferences.anchorUUID, let identity = preferences.anchorIdentity, identity.isKnown {
            let names = [uuid] + standIns(for: uuid)
            let returned = mac.displays.filter { display in
                display.identity == identity && !names.contains { wereTogether($0, display.uuid) }
            }
            // Whatever turned out to be another monitor goes from the list
            // as the newcomer is added to it.
            if returned.count == 1 { preferences.anchorAliases = Array(names.dropFirst()) + [returned[0].uuid] }
        }
        // First run: adopt the display the Dock is already on.
        if preferences.anchorUUID == nil, let dockDisplay = mac.dockDisplay {
            choose(dockDisplay)
        }
        // Keep what is stored about the chosen display fresh: its name, so
        // a later "disconnected" entry reads well, and what it says about
        // itself, to know it by should its UUID change. A display that
        // says nothing for once is still known by what it said before.
        if let chosen = chosenDisplay {
            preferences.anchorName = chosen.name
            if chosen.identity.isKnown { preferences.anchorIdentity = chosen.identity }
        }

        if chosenDisplay.flatMap(exposedEdge(of:)) == nil {
            // What was asked for cannot be done. It is forgotten, not kept for
            // a day when it can, which would come as a surprise.
            requestedAt = nil
        }
        if !requestIsFresh {
            // Nor is a request kept that could not be carried out while it was
            // still expected. With the lock on the Dock is brought back all
            // the same, like any other that got away: when the Mac is idle.
            // With the lock off it stays where it is.
            requestedAt = nil
        }
        if let chosen = chosenDisplay, mac.dockDisplay?.id == chosen.id {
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

        if mac.dockDisplay == nil, mac.trusted, preferences.lockEnabled, mac.displays.count > 1 {
            dockSearches += 1
        } else {
            dockSearches = 0
        }

        applyGuard()
        stray = assess()
        if mayPush, let stray, case .ready(let place, let automatic) = stray.outlook {
            startPush(to: stray.target, at: place, automatic: automatic)
            self.stray = assess()
        }
        onChange()
        scheduleRefresh()
    }

    /// Makes a display the chosen one, in place of whichever was. What was
    /// known of the old choice goes with it.
    private func choose(_ display: Display) {
        preferences.anchorUUID = display.uuid
        preferences.anchorAliases = []
        preferences.anchorName = display.name
        preferences.anchorIdentity = display.identity
    }

    private func applyGuard() {
        let locking = preferences.lockEnabled && mac.displays.count > 1
        // A push needs the tap as well: it is what notices a click or the
        // mouse. With the lock off that means while the Dock is to be moved,
        // so that a tap macOS will not provide is found out and shown.
        guard mac.trusted, locking || pushInFlight || moveTarget != nil else {
            dockGuard.stop()
            tapFailed = false
            return
        }
        var zones: [GuardZone] = []
        if locking, let anchor {
            // The display the Dock is on needs no guarding, and guarding it
            // would get in the way of revealing a hidden Dock.
            var exempt: Set<CGDirectDisplayID> = [anchor.id]
            if let dockDisplay = mac.dockDisplay { exempt.insert(dockDisplay.id) }
            zones = GuardZone.zones(for: mac.displays, exempt: exempt, along: mac.dockEdge)
        }
        dockGuard.setZones(zones)
        tapFailed = !dockGuard.start()
    }

    /// Checks again later: soon while something is unsettled, rarely otherwise.
    private func scheduleRefresh() {
        let searching = dockSearches > 0 && dockSearches < Self.dockSearchLimit
        var interval = !mac.trusted || searching ? Timing.quickPoll : Timing.slowPoll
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
        let quiet = quietUntil.timeIntervalSince(now())
        if quiet > 0 { interval = min(interval, quiet) }
        // A look owed to word from outside comes when that may be acted on again.
        if lookOwed { interval = min(interval, Timing.wordInterval - now().timeIntervalSince(lastWordLook)) }
        if now() < accessInDoubtUntil { interval = min(interval, Timing.accessPoll) }
        pollAfter(max(interval, 0.1) + 0.05)
    }

    // MARK: - Bringing the Dock back

    /// Something changed that makes moving the Dock worth trying again.
    private func startOver() {
        retry.startOver()
        dockSearches = 0
    }

    /// Keeps the pointer alone for at least this long.
    private func holdOff(for seconds: TimeInterval) {
        quietUntil = max(quietUntil, now().addingTimeInterval(seconds))
    }

    private var requestIsFresh: Bool {
        guard let requestedAt else { return false }
        return now().timeIntervalSince(requestedAt) < Timing.requestLifetime
    }

    /// The display the Dock is to be moved to, if it is on another one. Where
    /// the Dock is, is only known with Accessibility access.
    private var moveTarget: Display? {
        guard let target = chosenDisplay,
              let dockDisplay = mac.dockDisplay, dockDisplay.id != target.id else { return nil }
        // With the lock off the Dock is only moved when the person asks.
        guard preferences.lockEnabled || requestedAt != nil || pushInFlight else { return nil }
        return target
    }

    /// Whether the Dock is on the wrong display and Doc Lock should move it.
    private func assess() -> Stray? {
        guard let target = moveTarget else { return nil }
        return Stray(target: target, outlook: outlook(for: target, asked: requestIsFresh))
    }

    /// The longest part of a display's edge, the one the Dock is kept at,
    /// that the pointer can be pushed against, or nil if other displays
    /// cover all of it.
    private func exposedEdge(of display: Display) -> (start: CGFloat, end: CGFloat)? {
        GuardZone.exposedSegments(of: display, among: mac.displays, along: mac.dockEdge)
            .max { $0.end - $0.start < $1.end - $1.start }
    }

    private func outlook(for target: Display, asked: Bool) -> Outlook {
        if pushInFlight { return .pushing }
        guard let longest = exposedEdge(of: target) else { return .impossible }
        // Asking starts the count over, in `toggleLock` and `keepDock`, so
        // this never turns down a push that was asked for.
        if retry.hasGivenUp { return .gaveUp }
        if tapFailed || pushIsUnwelcome(asked: asked) { return .notNow }

        var wait = quietUntil.timeIntervalSince(now())
        if !asked {
            // Never straight after another push, and never while the person is
            // working: taking the pointer from under them is the one thing
            // this must not do.
            let idle = min(mac.secondsSinceInput, now().timeIntervalSince(lastPushEnded))
            wait = max(wait, Timing.idle - idle)
        }
        // Nor in the middle of a click or a drag.
        if mac.mouseButtonDown { wait = max(wait, asked ? Timing.menuClose : Timing.idle) }
        if wait > 0 { return .waiting(wait) }
        return .ready(at: (longest.start + longest.end) / 2, automatic: !asked)
    }

    /// True while a push would be unwelcome for a reason that a few seconds of
    /// waiting will not cure.
    private func pushIsUnwelcome(asked: Bool) -> Bool {
        // The person is in Doc Lock's menu, or in one of the lists of its
        // Settings window. What they choose there is done once it has closed.
        if menuIsOpen { return true }
        // Or in its Settings window, its zone editor or one of its alerts,
        // where the pointer is not taken from under them unasked. A move
        // they have just asked for is another matter: it is asked for in the
        // Settings window, and they are waiting for it.
        if mac.ownWindowInUse && !asked { return true }
        // The screen is locked or another user has the Mac.
        if !mac.sessionActive { return true }
        // Pointer events would wake a sleeping display or end a screen saver.
        if mac.displayAsleep { return true }
        return screenSaverIsRunning()
    }

    private func screenSaverIsRunning() -> Bool {
        guard let started = screenSaverStarted else { return false }
        // Any input ends a screen saver. Input since it began means it is
        // over, even if word of that never arrived.
        if mac.secondsSinceInput < now().timeIntervalSince(started) - 1 {
            screenSaverStarted = nil
            return false
        }
        return true
    }

    private func startPush(to target: Display, at place: CGFloat, automatic: Bool) {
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
        dockGuard.push(against: mac.dockEdge, of: target.bounds, at: place, hold: retry.hold,
                       automatic: automatic) { [weak self] in
            // The Dock takes a moment to slide over before it can be located.
            self?.after(Timing.dockSlide) {
                guard let self else { return }
                self.pushInFlight = false
                self.lastPushEnded = self.now()
                self.refresh(mayPush: true, judgingPushFrom: generation)
            }
        }
    }

    // MARK: - What to show

    /// What the menu bar icon says, and the words for it. "Locked" is only
    /// shown while the Dock is being held where it should be.
    var indication: (indicator: Indicator, description: String) {
        if !mac.trusted { return (.attention, say("Doc Lock needs Accessibility access")) }
        // Only ever set while the tap is needed, which with the lock off is
        // while the person is waiting for the Dock to be moved.
        if tapFailed { return (.attention, say("Doc Lock could not start")) }
        if !preferences.lockEnabled { return (.unlocked, say("Dock unlocked")) }
        if mac.displays.count < 2 { return (.unlocked, say("Nothing to lock")) }
        switch stray?.outlook {
        case .impossible?, .gaveUp?: return (.attention, say("Dock is on the wrong display"))
        case .some: return (.unlocked, say("Dock is being moved back"))
        case nil: return (.locked, say("Dock locked"))
        }
    }

    /// The first line of the menu, which the Settings window says too.
    var statusText: String {
        if !mac.trusted { return say("Accessibility access is needed") }
        if tapFailed {
            return preferences.lockEnabled
                ? say("The lock could not be started. Try turning Accessibility access for Doc Lock off and on again")
                : say("The Dock could not be moved. Try turning Accessibility access for Doc Lock off and on again")
        }
        if !preferences.lockEnabled {
            // A display may have been chosen that the Dock cannot be brought
            // to. Nothing else would say why nothing came of choosing it.
            if let chosen = chosenDisplay, let dockDisplay = mac.dockDisplay, dockDisplay.id != chosen.id,
               exposedEdge(of: chosen) == nil {
                return whyImpossible(from: dockDisplay.name, to: chosen.name)
            }
            return say("Dock is not locked")
        }
        guard let anchor else { return say("No display found") }
        if mac.displays.count < 2 { return say("Only one display is connected") }
        if let name = disconnectedName {
            return say("“%1” is disconnected. Holding the Dock on “%2”", name, anchor.name)
        }
        if let dockDisplay = mac.dockDisplay, dockDisplay.id != anchor.id {
            switch stray?.outlook {
            case .impossible?:
                return whyImpossible(from: dockDisplay.name, to: anchor.name)
            case .gaveUp?:
                return howToBring(from: dockDisplay.name, to: anchor.name)
            case .notNow? where mac.ownWindowInUse:
                return say("Dock is on “%1”. Doc Lock will move it to “%2” when you have finished with Doc Lock’s own windows",
                           dockDisplay.name, anchor.name)
            // Asked for a moment ago and about to be made. That waits for
            // a menu to finish closing or for macOS to settle, and not for
            // the Mac to be idle, so it is as good as on its way.
            case .waiting? where requestIsFresh:
                fallthrough
            case .pushing?:
                return say("Dock is on “%1”. Doc Lock is moving it to “%2”", dockDisplay.name, anchor.name)
            default:
                return say("Dock is on “%1”. Doc Lock will move it to “%2” when the Mac is idle", dockDisplay.name, anchor.name)
            }
        }
        return say("Dock is locked to “%1”", anchor.name)
    }

    /// How things stand, for the diagnostics. A display is named by its
    /// place in the list and never by its name, which may say whose it is.
    var summary: String {
        func place(_ display: Display) -> String {
            mac.displays.firstIndex { $0.id == display.id }.map { String($0 + 1) } ?? "?"
        }
        let edge = mac.dockEdge.rawValue
        var parts = [
            "access \(mac.trusted ? "granted" : "missing")",
            "lock \(preferences.lockEnabled ? "on" : "off")",
            "displays \(mac.displays.count)",
            mac.dockDisplay.map { "at the \(edge) of display \(place($0))" } ?? "not found, kept at the \(edge)",
            "chosen display \(chosenDisplay.map(place) ?? (preferences.anchorUUID == nil ? "none" : "disconnected"))",
        ]
        if tapFailed { parts.append("no event tap") }
        switch stray?.outlook {
        case .pushing?: parts.append("being moved")
        case .impossible?: parts.append("cannot be moved")
        case .gaveUp?: parts.append("gave up moving it")
        case .notNow?: parts.append("to be moved, not now")
        case .waiting?: parts.append("to be moved, waiting")
        case .ready?: parts.append("to be moved, ready")
        case nil: break
        }
        return "Dock: " + parts.joined(separator: ", ")
    }

    /// Where the Dock is, and why it cannot be brought to the display it
    /// belongs on.
    private func whyImpossible(from here: String, to there: String) -> String {
        switch mac.dockEdge {
        case .bottom:
            return say("Dock is on “%1”. It can’t be moved to “%2” because another display covers the whole bottom edge of “%2”", here, there)
        case .left:
            return say("Dock is on “%1”. It can’t be moved to “%2” because another display covers the whole left side of “%2”", here, there)
        case .right:
            return say("Dock is on “%1”. It can’t be moved to “%2” because another display covers the whole right side of “%2”", here, there)
        }
    }

    /// Where the Dock is, and what the person can do to bring it to the
    /// display it belongs on.
    private func howToBring(from here: String, to there: String) -> String {
        switch mac.dockEdge {
        case .bottom:
            return say("Dock is on “%1”. Doc Lock couldn’t move it. Push the pointer against the bottom of “%2” to bring it over", here, there)
        case .left:
            return say("Dock is on “%1”. Doc Lock couldn’t move it. Push the pointer against the left side of “%2” to bring it over", here, there)
        case .right:
            return say("Dock is on “%1”. Doc Lock couldn’t move it. Push the pointer against the right side of “%2” to bring it over", here, there)
        }
    }
}
