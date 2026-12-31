// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Putting a newer Doc Lock in the place of this one, and what the window
// about it says, with no dependency on the network, the disk or a real
// window, so it can be tested against made-up ones (see
// Tests/UpdaterTests.swift). UpdateFetcher.swift fetches the disk image,
// UpdateInstaller.swift checks whose it is and puts what is in it in place,
// and UpdateWindow.swift is the window.

import Foundation

/// What went wrong with an update.
enum UpdateFailure: Equatable {
    /// GitHub did not say which release is the newest.
    case noAnswer
    /// It did, and there is nothing newer after all.
    case nothingNewer
    /// The release has no disk image that Doc Lock would take.
    case noImage
    /// The disk image did not come, or is not the file GitHub described.
    case download
    /// It is not signed by the developer of this copy, or macOS would not
    /// have it.
    case signature
    /// What is in it is not the version it was said to be.
    case contents
    /// What is in it does not run on this Mac, or on its macOS.
    case unfit
    /// It could not be put in place.
    case place
    /// It could not be put in place, and the copy that was in place, moved
    /// out of the way for it, could not be put back.
    case displaced

    /// For the record of what Doc Lock has done.
    var note: String {
        switch self {
        case .noAnswer: return "no answer that could be read"
        case .nothingNewer: return "nothing newer after all"
        case .noImage: return "the release has no disk image to install from"
        case .download: return "the disk image did not come, or is not the file described"
        case .signature: return "the disk image or the app in it is not signed by this copy's developer, or macOS refused it"
        case .contents: return "the disk image does not hold the version described"
        case .unfit: return "the new version does not run on this Mac or its macOS"
        case .place: return "the new version could not be put in place"
        case .displaced: return "the new version could not be put in place, and the copy that was there could not be put back"
        }
    }
}

/// What installing an update takes of the Mac. UpdateInstaller.swift is the
/// real one.
protocol UpdateInstalling: AnyObject {
    /// What keeps this copy of Doc Lock from being replaced, if anything.
    var obstacle: UpdateObstacle? { get }

    /// Checks that `image`, a disk image, is the developer's and holds
    /// version `version` of Doc Lock, and puts that in the place of this
    /// copy. Says what went wrong, or nil if nothing did, on the main
    /// thread.
    func install(_ image: Data, version: Version, completion: @escaping (UpdateFailure?) -> Void)

    /// Starts the copy that is in place now, and ends this one.
    func restart()
}

/// One line of what is new in a release, as it is shown.
struct NotesLine: Equatable {
    enum Kind: Equatable {
        case heading
        /// One of a list.
        case item
        case text
        /// The gap between two paragraphs.
        case space
    }

    let kind: Kind
    let text: String
}

enum ReleaseNotes {
    /// What a release's author wrote, as lines to show. It is written in
    /// Markdown, of which this reads the little such notes are made of:
    /// headings, lists, and the marks for bold, for code and for links,
    /// which are left out. The rest is shown as it is written. Nothing in it
    /// is followed, fetched or run.
    static func lines(of notes: String) -> [NotesLine] {
        var lines: [NotesLine] = []
        for written in notes.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = written.trimmingCharacters(in: .whitespaces)
            let marks = line.prefix { $0 == "#" }
            let rest = line.dropFirst(marks.count)
            if line.isEmpty {
                // One gap between paragraphs, however many lines were left
                // empty, and none before the first.
                if let last = lines.last, last.kind != .space { lines.append(NotesLine(kind: .space, text: "")) }
            } else if marks.count <= 6 && rest.hasPrefix(" ") {
                // Number signs and a space: a heading, of one of six sizes.
                lines.append(NotesLine(kind: .heading, text: plain(rest)))
            } else if let mark = ["- ", "* ", "+ "].first(where: line.hasPrefix) {
                lines.append(NotesLine(kind: .item, text: plain(line.dropFirst(mark.count))))
            } else {
                lines.append(NotesLine(kind: .text, text: plain(Substring(line))))
            }
        }
        // Nor one after the last.
        return lines.last?.kind == .space ? Array(lines.dropLast()) : lines
    }

    /// What stands between what a link is called and where it leads.
    private static let middle = Array("](")

    /// Words without the marks that make them bold or set them as code, and
    /// with what a link or a picture is called in place of where it leads.
    ///
    /// A link is what it is called, between square brackets, and then where
    /// it leads, between round ones. The words are gone through once from
    /// end to end, however many brackets someone has put in them.
    static func plain(_ words: Substring) -> String {
        let marked = Array(words.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: ""))
        var result: [Character] = []
        /// Where in the result the last square bracket was opened, if no
        /// link has ended since.
        var open: Int?
        /// Where the next round bracket closes. Looked for onward from where
        /// it was last found, and so not over the same words twice.
        var close = marked.startIndex
        var i = marked.startIndex
        while i < marked.endIndex {
            guard marked[i...].starts(with: middle) else {
                if marked[i] == "[" { open = result.endIndex }
                result.append(marked[i])
                i = marked.index(after: i)
                continue
            }
            close = max(close, i)
            while close < marked.endIndex, marked[close] != ")" { close = marked.index(after: close) }
            guard let opened = open, close < marked.endIndex else {
                // Not a link after all.
                result += middle
                i += middle.count
                continue
            }
            // What it is called stays. The bracket before that goes, and
            // with it the exclamation mark that makes a picture of a link.
            result.remove(at: opened)
            if result[..<opened].last == "!" { result.remove(at: result.index(before: opened)) }
            open = nil
            i = marked.index(after: close)
        }
        return String(result).trimmingCharacters(in: .whitespaces)
    }
}

/// What a button of the update window does.
enum UpdateAction: Equatable {
    /// Fetch the newest version and put it in place.
    case install
    /// Call off an update that is under way.
    case cancel
    /// Show what is new in the version that is running.
    case showNotes
    /// Open the page that lists the releases.
    case showPage
    case close
}

struct UpdateButton: Equatable {
    let title: String
    let action: UpdateAction
}

/// What the update window says.
struct UpdateContent: Equatable {
    let heading: String
    let detail: String
    /// What is new, for the part of the window that scrolls. Empty to leave
    /// that part out.
    let notes: [NotesLine]
    /// Whether something is going on that takes a while.
    let busy: Bool
    /// The buttons. The Return key presses the first.
    let buttons: [UpdateButton]

    /// A newer version has been found.
    ///
    /// - Parameters:
    ///   - installs: Whether the app was built to fetch updates itself.
    ///   - obstacle: What keeps this copy from being replaced, if anything.
    static func available(_ version: Version, current: String, notes: String?, installs: Bool,
                          obstacle: UpdateObstacle?) -> UpdateContent {
        var detail = [say("You have version %1.", current)]
        switch obstacle {
        case .unsigned:
            detail.append(say("This copy of Doc Lock was not signed by its developer, so it has nothing to tell a genuine update by and installs none."))
        case .unwritable:
            detail.append(say("Doc Lock cannot replace this copy of itself. Put a copy in the Applications folder yourself and it can update that one."))
        case nil:
            break
        }
        let updates = installs && obstacle == nil
        if !updates { detail.append(say("The releases page has the download.")) }
        return UpdateContent(
            heading: say("Doc Lock %1 is available", version.description), detail: detail.joined(separator: " "),
            notes: ReleaseNotes.lines(of: notes ?? ""), busy: false,
            buttons: [updates ? UpdateButton(title: say("Update Now"), action: .install)
                              : UpdateButton(title: say("Show Releases Page"), action: .showPage),
                      UpdateButton(title: say("Not Now"), action: .close)])
    }

    /// An update is under way, and has got as far as `stage`. Nil if none
    /// is.
    static func working(_ stage: Updater.Stage) -> UpdateContent? {
        let detail: String
        switch stage {
        case .idle, .failed:
            return nil
        case .looking:
            detail = say("Looking for the newest version…")
        case .downloading(let version):
            detail = say("Downloading version %1…", version.description)
        case .installing(let version):
            detail = say("Checking version %1 and putting it in place…", version.description)
        case .restarting:
            detail = say("Restarting…")
        }
        return UpdateContent(heading: say("Updating Doc Lock"), detail: detail, notes: [], busy: true,
                             buttons: stage.canBeCalledOff ? [UpdateButton(title: say("Cancel"), action: .cancel)] : [])
    }

    /// An update came to nothing.
    static func failed(_ failure: UpdateFailure, current: String) -> UpdateContent {
        let close = UpdateButton(title: say("Close"), action: .close)
        let page = UpdateButton(title: say("Show Releases Page"), action: .showPage)
        let elsewhere = say("The releases page has the download.")
        let unchanged = say("Nothing was changed.")
        var heading = say("Couldn’t update Doc Lock")
        let detail: [String]
        // The page is offered where getting the new version by hand is
        // the way on, and not where what came may not be the developer's.
        var buttons = [close]
        switch failure {
        case .nothingNewer:
            heading = say("Doc Lock is up to date")
            detail = [say("Version %1 is the newest there is.", current)]
        case .noAnswer:
            detail = [say("No answer came, or none that could be read. Check that this Mac is online and try again later.")]
        case .noImage:
            detail = [say("This release has nothing Doc Lock can install by itself."), elsewhere]
            buttons = [page, close]
        case .download:
            detail = [say("The download did not arrive whole."), unchanged]
        case .signature:
            detail = [say("The download is not signed by the developer of this copy of Doc Lock, or macOS will not have it."), unchanged]
        case .contents:
            detail = [say("The download does not hold the version it was said to."), unchanged]
        case .unfit:
            detail = [say("The new version does not run on this Mac, or needs a newer macOS than it has."), unchanged]
        case .place:
            detail = [say("The new version could not be put in place."), unchanged, elsewhere]
            buttons = [page, close]
        case .displaced:
            detail = [say("The new version could not be put in place, and this one could not be put back where it was. Doc Lock keeps running until it is quit, and then has to be installed again."),
                      elsewhere]
            buttons = [page, close]
        }
        return UpdateContent(heading: heading, detail: detail.joined(separator: " "), notes: [], busy: false, buttons: buttons)
    }

    /// This is the first start of a newer version than ran here before.
    ///
    /// - Parameter hasNotes: Whether what is new in it is known. If not,
    ///   the button for it leads to the page that lists the releases.
    static func updated(to version: Version, hasNotes: Bool) -> UpdateContent {
        UpdateContent(heading: say("Doc Lock was updated"), detail: say("Version %1 is now installed.", version.description),
                      notes: [], busy: false,
                      buttons: [UpdateButton(title: say("Close"), action: .close),
                                UpdateButton(title: say("Release Notes"), action: hasNotes ? .showNotes : .showPage)])
    }

    /// What is new in the version that is running.
    static func notes(_ notes: String, of version: Version) -> UpdateContent {
        UpdateContent(heading: say("What’s New in Doc Lock %1", version.description), detail: "",
                      notes: ReleaseNotes.lines(of: notes), busy: false,
                      buttons: [UpdateButton(title: say("Close"), action: .close)])
    }
}

/// Sees an update through when the person asks for one: finds the newest
/// release, fetches its disk image, has that checked and what is in it put
/// in place, and starts it. Also decides what the update window says, about
/// that and about a version that has just been installed.
final class Updater {
    /// How far an update has got.
    enum Stage: Equatable {
        case idle
        /// Asking which release is the newest.
        case looking
        case downloading(Version)
        case installing(Version)
        case restarting(Version)
        /// Until the person has been told.
        case failed(UpdateFailure)

        /// Whether an update is under way.
        var isUnderWay: Bool {
            switch self {
            case .idle, .failed: return false
            case .looking, .downloading, .installing, .restarting: return true
            }
        }

        /// Whether it can still be called off. Once the disk image is being
        /// checked it cannot: the old copy may be changing places with the
        /// new one.
        var canBeCalledOff: Bool {
            switch self {
            case .looking, .downloading: return true
            case .idle, .installing, .restarting, .failed: return false
            }
        }
    }

    /// What the window is about while no update is under way.
    enum Topic: Equatable {
        case nothing
        /// The newer version that has been found.
        case available
        /// This being the first start of this version.
        case updated(Version)
        /// What is new in this version, as it was known when the person
        /// asked to see it. It stays what they are reading whatever is
        /// learned of other versions meanwhile.
        case notes(Version, String)
    }

    private let checker: UpdateChecker
    private let installer: UpdateInstalling
    private let download: (URL, Int, @escaping (Data?) -> Void) -> () -> Void
    /// Gives up on the disk image that is being fetched, if one is.
    private var giveUp: () -> Void = {}
    private(set) var stage = Stage.idle
    private(set) var topic = Topic.nothing
    /// Counts the updates begun and called off, so that an answer which
    /// comes for one that was called off is known for that.
    private var round = 0
    /// The update whose window was closed while it was under way, by that
    /// count. It carries on out of sight.
    private var closedIn: Int?
    /// Called when what the window says may have changed.
    var onChange: () -> Void = {}
    /// Opens the page that lists the releases.
    var openPage: () -> Void = {}
    /// Told, in a few words, what becomes of an update.
    var log: (String) -> Void = { _ in }

    /// - Parameters:
    ///   - download: Fetches the file at an address, of so many bytes and
    ///     no more, and hands it over, or nil if it did not come. What it
    ///     returns gives up on the file, if it is still on its way.
    init(checker: UpdateChecker, installer: UpdateInstalling,
         download: @escaping (URL, Int, @escaping (Data?) -> Void) -> () -> Void) {
        self.checker = checker
        self.installer = installer
        self.download = download
    }

    /// Whether this copy of Doc Lock was built to fetch updates itself.
    private var installs: Bool {
        checker.isOffered && checker.feed?.downloads != nil
    }

    /// Whether it can put a newer version in its own place.
    var isOffered: Bool {
        installs && installer.obstacle == nil
    }

    /// What the window says now. Nil if there is nothing for it to say, and
    /// it is closed.
    var content: UpdateContent? {
        let current = checker.current?.description ?? ""
        if case .failed(let failure) = stage { return UpdateContent.failed(failure, current: current) }
        if let working = UpdateContent.working(stage) { return closedIn == round ? nil : working }
        switch topic {
        case .nothing:
            return nil
        case .available:
            return checker.newer.map {
                UpdateContent.available($0, current: current, notes: checker.notes(for: $0), installs: installs,
                                        obstacle: installer.obstacle)
            }
        case .updated(let version):
            return UpdateContent.updated(to: version, hasNotes: checker.notes(for: version) != nil)
        case .notes(let version, let notes):
            return UpdateContent.notes(notes, of: version)
        }
    }

    /// As Doc Lock starts: says so if this is the first start of a newer
    /// version than ran here before.
    func arrive() {
        guard let version = checker.arrival() else { return }
        topic = .updated(version)
        onChange()
    }

    /// Shows what is known of the newer version, or how the update that is
    /// under way is coming on.
    func showAvailable() {
        if case .failed = stage { stage = .idle }
        if stage == .idle { topic = .available }
        closedIn = nil
        onChange()
    }

    /// Finds the newest release, fetches it and puts it in place. One at a
    /// time: asked again meanwhile, it shows how far that has got.
    func start() {
        if stage.isUnderWay {
            closedIn = nil
            onChange()
            return
        }
        // Not to be had by this copy after all. The window says why.
        guard installer.obstacle == nil else {
            stage = .idle
            topic = .available
            onChange()
            return
        }
        round += 1
        let round = round
        topic = .nothing
        stage = .looking
        log("Update: looking for the newest version")
        onChange()
        let asked = checker.check { [self] outcome in
            guard self.round == round else { return }
            found(outcome, round: round)
        }
        if !asked { fail(.noAnswer) }
    }

    /// The newest release is known, or is not.
    private func found(_ outcome: UpdateOutcome, round: Int) {
        guard case .available(let version) = outcome else {
            fail(outcome == .failed ? .noAnswer : .nothingNewer)
            return
        }
        guard let release = checker.latest, let image = release.image,
              let address = checker.feed?.address(of: image, in: release) else {
            fail(.noImage)
            return
        }
        stage = .downloading(version)
        log("Update: downloading version \(version)")
        onChange()
        giveUp = download(address, image.size) { [self] data in
            guard self.round == round else { return }
            // It has come, or will not: there is nothing left to give up on.
            giveUp = {}
            // What came has to be the file GitHub described, to the byte.
            guard let data, image.matches(data) else {
                fail(.download)
                return
            }
            stage = .installing(version)
            log("Update: checking version \(version) and putting it in place")
            onChange()
            installer.install(data, version: version) { [self] failure in
                if let failure {
                    fail(failure)
                    return
                }
                stage = .restarting(version)
                log("Update: version \(version) is in place; restarting")
                onChange()
                installer.restart()
            }
        }
    }

    /// The update has come to nothing, which the window says even if it
    /// was closed meanwhile.
    private func fail(_ failure: UpdateFailure) {
        stage = .failed(failure)
        log("Update: \(failure.note)")
        onChange()
    }

    /// Puts away what the window says of an update that failed. For when
    /// the person asks for a look of their own: how that comes out is what
    /// they are told next.
    func setAside() {
        guard case .failed = stage else { return }
        stage = .idle
        onChange()
    }

    /// Calls off an update that has not got as far as being put in place.
    func cancel() {
        guard stage.canBeCalledOff else { return }
        round += 1
        stage = .idle
        // A file on its way is not waited for. The look is: others may be
        // waiting for its answer too, and it is soon over.
        giveUp()
        giveUp = {}
        log("Update: called off")
        onChange()
    }

    /// A button of the window was pressed.
    func act(_ action: UpdateAction) {
        switch action {
        case .install:
            start()
        case .cancel:
            cancel()
        case .showNotes:
            guard case .updated(let version) = topic else { return }
            // What is new in it may have been forgotten since the button
            // was put there, for what is new in a version after it.
            guard let notes = checker.notes(for: version) else {
                openPage()
                dismiss()
                return
            }
            topic = .notes(version, notes)
            onChange()
        case .showPage:
            openPage()
            dismiss()
        case .close:
            dismiss()
        }
    }

    /// The window has said what it had to say.
    private func dismiss() {
        closed()
        onChange()
    }

    /// The window was closed. An update that is under way carries on, and
    /// the window comes back if it fails.
    func closed() {
        if case .failed = stage { stage = .idle }
        if stage == .idle {
            topic = .nothing
        } else {
            closedIn = round
        }
    }
}
