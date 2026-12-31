// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Finding out whether there is a newer Doc Lock, and what GitHub says of it,
// with no dependency on the network, so it can be tested against made-up
// answers (see Tests/AppTests.swift). UpdateFetcher.swift does the asking.
//
// Looking fetches a description of the newest release and nothing else. What
// is taken from it is a version number, what its author wrote about it, and
// the name, size and checksum of the disk image it is installed from. Where
// that image is fetched from is not taken from the answer at all. Fetching
// and installing it is seen to in Updater.swift, and only when the person
// asks.

import CryptoKit
import Foundation

/// A version number such as 2.0 or 2.1.3.
struct Version: Comparable, CustomStringConvertible {
    /// How many numbers one may have, of up to five digits each. Anything
    /// beyond that is not a version number of Doc Lock.
    static let mostParts = 4
    /// How long one is at its longest, written out: a v, four numbers of
    /// five digits and the three full stops between them.
    static let longest = 24

    /// The numbers, from the most significant.
    let parts: [Int]

    /// Reads a version as it is written, with or without a `v` before it.
    /// Nil for anything else: nothing but digits and full stops will do.
    init?(_ text: String) {
        let digits = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let pieces = digits.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count <= Self.mostParts else { return nil }
        var parts: [Int] = []
        for piece in pieces {
            // Five digits at most, and only the ten ASCII ones: no sign, no
            // space and no digit of another script. A piece with nothing in
            // it is no number either.
            guard piece.count <= 5, piece.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) }),
                  let number = Int(piece) else { return nil }
            parts.append(number)
        }
        self.parts = parts
    }

    /// As it is written: the numbers with full stops between them.
    var description: String {
        parts.map(String.init).joined(separator: ".")
    }

    /// All four numbers. One left out counts as nought, so 2 and 2.0 are
    /// the same version.
    private var whole: [Int] {
        (0..<Self.mostParts).map { $0 < parts.count ? parts[$0] : 0 }
    }

    /// The first number that differs decides.
    static func < (a: Version, b: Version) -> Bool {
        a.whole.lexicographicallyPrecedes(b.whole)
    }

    static func == (a: Version, b: Version) -> Bool {
        a.whole == b.whole
    }
}

/// Where to ask for the newest version, where to send the person to get it,
/// and where Doc Lock fetches it from itself. All are fixed when the app is
/// built, in its Info.plist.
struct UpdateFeed: Equatable {
    /// GitHub hands the files of releases out from hosts of its own, whose
    /// names end like this, and sends whoever asks for a file on to one.
    static let fileHosts = ".githubusercontent.com"

    /// Answers with a description of the latest release, as GitHub gives it.
    let latest: URL
    /// The page that lists the releases.
    let page: URL
    /// What the address of a release's file begins with: the release's tag
    /// and the file's name come after it. Nil if the app was built without
    /// one, and then it installs no update itself.
    let downloads: String?

    /// Nil unless the first two are addresses of secure web pages, so that
    /// the answer cannot be read or changed on the way, and nothing but a
    /// web page is ever opened.
    init?(latest: String?, page: String?, downloads: String? = nil) {
        guard let latest = latest.flatMap(Self.secure), let page = page.flatMap(Self.secure) else { return nil }
        self.latest = latest
        self.page = page
        // The same goes for where files come from. That has to be a folder
        // besides, with nothing after its path, so that what is put after
        // it is a file in it.
        self.downloads = downloads.flatMap { text in
            Self.secure(text).flatMap { $0.query == nil && $0.fragment == nil && text.hasSuffix("/") ? text : nil }
        }
    }

    /// Where the disk image of a release is fetched from. The answer has no
    /// say in it: all that goes into it is the release's tag and the file's
    /// name, each of them a version number and little else.
    func address(of image: ReleaseImage, in release: Release) -> URL? {
        downloads.flatMap { URL(string: $0 + release.tag + "/" + image.name) }
    }

    /// Whether a download that is sent on to `url` goes there: only to a
    /// secure address, on the host the files are asked of or on one of
    /// those GitHub hands them out from.
    func mayFollow(to url: URL) -> Bool {
        guard let host = Self.host(of: url.absoluteString) else { return false }
        return host == downloads.flatMap(Self.host) || host.hasSuffix(Self.fileHosts)
    }

    /// The address as one to ask, if it is that of a secure web page on a
    /// host that is plainly named.
    private static func secure(_ address: String) -> URL? {
        host(of: address) == nil ? nil : URL(string: address)
    }

    /// The host of a secure address, in small letters, read off the address
    /// as it is written: what stands between `https://` and the first `/`,
    /// `?` or `#`. Nil unless that is the name of a host and nothing else:
    /// letters, digits and hyphens, in parts with a full stop between each
    /// two.
    ///
    /// That leaves no room for a name to sign in with, which would be sent
    /// along, nor for a port. And it leaves none for anything that stands
    /// for another character or is taken for one: a host written like that
    /// need not be the same host to everything that reads the address, and
    /// what reads it here is not what connects to it.
    private static func host(of address: String) -> String? {
        let scheme = "https://"
        guard address.hasPrefix(scheme) else { return nil }
        let host = address.dropFirst(scheme.count).prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        let named = host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { part in
            !part.isEmpty && part.unicodeScalars.allSatisfy {
                $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil || $0 == "-")
            }
        }
        return named ? host.lowercased() : nil
    }
}

/// The disk image a release is installed from, as GitHub describes it.
struct ReleaseImage: Equatable {
    /// The largest that is ever fetched, in bytes. Doc Lock's own are a few
    /// megabytes.
    static let largest = 1 << 26
    /// What build.sh calls one, before the version number and after it.
    static let prefix = "DocLock-"
    static let suffix = ".dmg"
    /// What GitHub writes before the checksum of a file.
    static let checksum = "sha256:"

    /// Its name: DocLock-, a version number, .dmg.
    let name: String
    /// How many bytes it is.
    let size: Int
    /// The SHA-256 of them, as 64 hexadecimal digits in small letters.
    let sha256: String

    /// The image of version `version`, if that is what `file` describes:
    /// one of the files GitHub lists with a release. Nil unless it is there
    /// in full, by the name build.sh gives it, with its size and checksum.
    init?(_ file: Any, version: Version) {
        guard let file = file as? [String: Any], let name = file["name"] as? String,
              name.hasPrefix(Self.prefix), name.hasSuffix(Self.suffix) else { return nil }
        let number = String(name.dropFirst(Self.prefix.count).dropLast(Self.suffix.count))
        guard Version(number) == version, file["state"] as? String == "uploaded",
              let size = file["size"] as? Int, size > 0, size <= Self.largest,
              let digest = file["digest"] as? String, digest.hasPrefix(Self.checksum) else { return nil }
        let digits = digest.dropFirst(Self.checksum.count).unicodeScalars
        guard digits.count == 64, digits.allSatisfy(\.properties.isASCIIHexDigit) else { return nil }
        // Put together again from what was looked at, and so nothing but
        // letters, digits, full stops and a hyphen.
        self.name = Self.prefix + number + Self.suffix
        self.size = size
        self.sha256 = String(String.UnicodeScalarView(digits)).lowercased()
    }

    /// Whether `data` is that file, byte for byte.
    func matches(_ data: Data) -> Bool {
        data.count == size && SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == sha256
    }
}

/// Something on its way from an address: an answer to a question, or a
/// release's file. What is made of each thing the connection says of it is
/// decided here, and UpdateFetcher.swift does the asking.
struct Transfer {
    /// How many times a file may be sent on to another address. GitHub
    /// does that once.
    static let mostHops = 3

    /// What has come of it so far.
    private(set) var data = Data()
    /// The most bytes of it that are taken.
    let limit: Int
    /// Whether it is followed to an address it is sent on to.
    let mayFollow: (URL) -> Bool
    /// How often it has been.
    private(set) var hops = 0
    /// Whether the answer that is coming is one to read. Until one has
    /// begun, none is.
    private(set) var isRead = false

    /// One that is followed nowhere, unless it is said where it may go.
    init(limit: Int, mayFollow: @escaping (URL) -> Bool = { _ in false }) {
        self.limit = limit
        self.mayFollow = mayFollow
    }

    /// Whether it goes where it is sent on to, which is then counted: only
    /// somewhere it may go, and a few times at most. Being sent nowhere
    /// that can be read is not followed either.
    mutating func follows(to url: URL?) -> Bool {
        guard hops < Self.mostHops, let url, mayFollow(url) else { return false }
        hops += 1
        return true
    }

    /// Whether the answer that begins is one to read: a plain success, and
    /// not said to be longer than is taken. One that does not say how long
    /// it is, is read until it turns out too long.
    mutating func wants(status: Int?, length: Int64) -> Bool {
        isRead = status == 200 && length <= Int64(limit)
        return isRead
    }

    /// Takes more of it. False if it is of an answer that is not read, and
    /// once more has come than is taken: the rest is not worth waiting for.
    mutating func take(_ more: Data) -> Bool {
        guard isRead else { return false }
        data.append(more)
        return data.count <= limit
    }

    /// What is handed over when it is over: all that came of an answer
    /// that was read, or nil if there was none, or it did not all come, or
    /// more came than is taken.
    func result(failed: Bool) -> Data? {
        failed || !isRead || data.count > limit ? nil : data
    }
}

/// A release, as far as Doc Lock reads GitHub's description of one.
struct Release: Equatable {
    /// How much of what is written about a release is kept, in UTF-16 units.
    static let longestNotes = 20_000

    let version: Version
    /// Its tag as it is written: the version number, with or without a v
    /// before it.
    let tag: String
    /// What its author wrote about it.
    let notes: String
    /// The disk image it is installed from. Nil if it has none that Doc Lock
    /// would take.
    let image: ReleaseImage?
    /// Neither a draft nor put out for trying.
    let isFinished: Bool
}

/// How a look for a newer version came out.
enum UpdateOutcome: Equatable {
    case upToDate
    case available(Version)
    /// The answer did not come, or made no sense.
    case failed
}

/// How often Doc Lock looks for a newer version by itself.
enum UpdateFrequency: String, CaseIterable {
    case daily, weekly, monthly, never

    /// How long it then waits after a look that got its answer before it
    /// looks again, in seconds: a day, seven of them or thirty. Nil for
    /// never.
    var interval: TimeInterval? {
        switch self {
        case .daily: return UpdateCheck.day
        case .weekly: return 7 * UpdateCheck.day
        case .monthly: return 30 * UpdateCheck.day
        case .never: return nil
        }
    }

    /// What it is called in the Settings window.
    var title: String {
        switch self {
        case .daily: return say("Daily")
        case .weekly: return say("Weekly")
        case .monthly: return say("Monthly")
        case .never: return say("Never")
        }
    }
}

enum UpdateCheck {
    /// A day, in seconds.
    static let day: TimeInterval = 24 * 60 * 60
    /// How long it waits after a look that failed before trying again by
    /// itself, in seconds. Every failure after that doubles the wait.
    static let firstRetry: TimeInterval = 60 * 60
    /// The longest answer that is read at all, in bytes.
    static let longestAnswer = 1 << 20

    /// The release an answer describes. The answer is GitHub's description
    /// of one. Nil if none came, or it is too long, or it is no such
    /// description, or the tag in it is not a version number.
    static func release(in answer: Data?) -> Release? {
        guard let answer, answer.count <= longestAnswer,
              let described = try? JSONSerialization.jsonObject(with: answer) as? [String: Any],
              let tag = described["tag_name"] as? String, let version = Version(tag) else { return nil }
        let files = described["assets"] as? [Any] ?? []
        return Release(version: version, tag: tag,
                       notes: (described["body"] as? String ?? "").cut(to: Release.longestNotes),
                       image: files.lazy.compactMap { ReleaseImage($0, version: version) }.first,
                       isFinished: described["draft"] as? Bool != true && described["prerelease"] as? Bool != true)
    }

    /// What an answer means for someone running version `current`.
    static func outcome(of answer: Data?, current: Version) -> UpdateOutcome {
        outcome(of: release(in: answer), current: current)
    }

    /// What the newest release means for someone running version `current`.
    static func outcome(of release: Release?, current: Version) -> UpdateOutcome {
        guard let release else { return .failed }
        // One that is not finished is not offered.
        return release.isFinished && release.version > current ? .available(release.version) : .upToDate
    }

    /// Whether an app is the one an update was to bring, by what its
    /// Info.plist says of it: this app, and the version that was asked for.
    /// An older one that is passed off as a newer is not it.
    static func holds(_ described: [String: Any]?, version: Version, identifier: String) -> Bool {
        described?["CFBundleIdentifier"] as? String == identifier
            && (described?["CFBundleShortVersionString"] as? String).flatMap { Version($0) } == version
    }

    /// Whether an app runs on macOS `system`, by what its Info.plist says is
    /// the least it needs. One that names no version needs none. One that
    /// names something that is no version number cannot be told, and is
    /// taken not to.
    static func runs(_ described: [String: Any]?, on system: Version) -> Bool {
        guard let least = described?["LSMinimumSystemVersion"] else { return true }
        guard let needed = (least as? String).flatMap({ Version($0) }) else { return false }
        return needed <= system
    }

    /// How long to wait after a look that failed, the last of `failures` in
    /// a row: an hour, then two, four, eight and sixteen, and so on up to
    /// the `interval` that is waited after a look that got its answer. A
    /// place that cannot answer is asked as often as that and no more.
    static func retryDelay(after failures: Int, every interval: TimeInterval) -> TimeInterval {
        min(interval, firstRetry * pow(2, Double(failures) - 1))
    }

    /// Whether it is time to look again unasked.
    ///
    /// - Parameters:
    ///   - frequency: How often the person wants that done.
    ///   - last: When a look last got an answer.
    ///   - failed: When one last failed, if none has got an answer since.
    ///   - failures: How many have failed in a row.
    static func isDue(_ frequency: UpdateFrequency, last: Date?, failed: Date? = nil, failures: Int = 0, now: Date) -> Bool {
        // It never is, for someone who wants it never done.
        guard let interval = frequency.interval else { return false }
        return hasPassed(interval, since: last, now: now)
            && hasPassed(retryDelay(after: failures, every: interval), since: failed, now: now)
    }

    /// Whether `wait` seconds have gone by since `date`. A date in the
    /// future means the clock was set back, and is no reason to wait. Nor
    /// is one that is no time at all.
    private static func hasPassed(_ wait: TimeInterval, since date: Date?, now: Date) -> Bool {
        guard let date else { return true }
        let since = now.timeIntervalSince(date)
        return !(since >= 0 && since < wait)
    }
}

/// What to tell the person who asked for a look that found nothing newer,
/// or found nothing out.
struct UpdateNotice: Equatable {
    let title: String
    let detail: String

    /// Nil for a look that found a newer version. That is shown in a window
    /// of its own, with what is new in it (see Updater.swift).
    init?(_ outcome: UpdateOutcome, current: Version) {
        switch outcome {
        case .available:
            return nil
        case .upToDate:
            title = say("Doc Lock is up to date")
            detail = say("Version %1 is the newest there is.", current.description)
        case .failed:
            title = say("Couldn’t check for updates")
            detail = say("No answer came, or none that could be read. Check that this Mac is online and try again later.")
        }
    }
}

/// Why this copy of Doc Lock cannot put a newer one in its own place.
enum UpdateObstacle: Equatable {
    /// It was not signed with a certificate of its developer's, so it has
    /// no developer to tell a genuine update by.
    case unsigned
    /// It is somewhere this person cannot write to, such as a disk image.
    case unwritable

    /// What stands in the way, if anything.
    ///
    /// - Parameters:
    ///   - signed: Whether this copy is signed with a certificate Apple
    ///     issued to its developer.
    ///   - writable: Whether it can be replaced where it is.
    static func found(signed: Bool, writable: Bool) -> UpdateObstacle? {
        guard signed else { return .unsigned }
        return writable ? nil : .unwritable
    }
}

/// What a signature has to be for an update to be taken, in the language
/// macOS has for saying so.
enum Signing {
    /// The requirement that something was signed with the Developer ID of
    /// the team `team`, and, if `identifier` is given, that it is the app
    /// of that bundle identifier. Nil if either is anything but the letters,
    /// digits, full stops and hyphens such things are made of: they are put
    /// between quotation marks, and must not be able to end them.
    ///
    /// `build.sh` holds a release to these same words before it is given
    /// away, in a copy of its own. Change the two together.
    static func requirement(team: String, identifier: String? = nil) -> String? {
        guard isPlain(team), identifier.map(isPlain) != false else { return nil }
        // Apple's root, its certificate for Developer IDs, a certificate
        // for signing apps with one, and the team it was issued to.
        let developer = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
            + " and certificate leaf[subject.OU] = \"\(team)\""
        return identifier.map { developer + " and identifier \"\($0)\"" } ?? developer
    }

    /// The requirement that something is the app of bundle identifier
    /// `identifier`, signed with a certificate Apple issued to the team
    /// `team` for signing code: a Developer ID, or one for development.
    /// The copy that is running has to meet it for the team its signature
    /// names to be taken as its developer. An update is held to more: see
    /// `requirement(team:identifier:)`. Nil as that is.
    static func byTeam(_ team: String, identifier: String) -> String? {
        guard isPlain(team), isPlain(identifier) else { return nil }
        return "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and identifier \"\(identifier)\""
    }

    private static func isPlain(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy {
            $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil || $0 == "." || $0 == "-")
        }
    }
}

/// Looks for a newer version when asked to and, if the person wants, by
/// itself as often as they chose. After a look that failed it tries again
/// sooner, but waits longer each time.
final class UpdateChecker {
    /// Nil when the app was built without a place to ask.
    let feed: UpdateFeed?
    /// The version that is running.
    let current: Version?
    private let preferences: Preferences
    private let fetch: (URL, @escaping (Data?) -> Void) -> Void
    private let now: () -> Date
    /// The newest release, as it was last described since Doc Lock started.
    /// Nil until a look has got an answer, and after one that got none.
    private(set) var latest: Release?
    /// Who is waiting to hear how the look under way comes out. Nil while
    /// none is under way.
    private var waiting: [(UpdateOutcome) -> Void]?
    /// The person asked for a look, and has not been told how it came out.
    private var asked = false
    /// Whether a display was already chosen for the Dock when Doc Lock
    /// started, as it is on a Mac where Doc Lock has run before. Noted then
    /// and not asked later: a first start chooses one as soon as it finds
    /// the Dock.
    private let ranBefore: Bool
    /// Called when what the menu shows may have changed.
    var onChange: () -> Void = {}
    /// Called with how a look the person asked for came out.
    var onAnswer: (UpdateOutcome) -> Void = { _ in }
    /// Told, in a few words, how each look came out.
    var log: (String) -> Void = { _ in }

    /// - Parameters:
    ///   - fetch: Asks an address for its answer and hands it over, or nil if
    ///     none came.
    init(feed: UpdateFeed?, current: Version?, preferences: Preferences,
         fetch: @escaping (URL, @escaping (Data?) -> Void) -> Void, now: @escaping () -> Date) {
        self.feed = feed
        self.current = current
        self.preferences = preferences
        self.fetch = fetch
        self.now = now
        ranBefore = preferences.anchorUUID != nil
    }

    /// Whether there is anything to offer in the menu at all.
    var isOffered: Bool {
        feed != nil && current != nil
    }

    /// A newer version that has been found, for as long as it is newer than
    /// the one that is running.
    var newer: Version? {
        guard isOffered, let current, let found = preferences.availableVersion.flatMap(Version.init),
              found > current else { return nil }
        return found
    }

    /// What was written about version `version`, if a look has found that
    /// and it is more than blank.
    func notes(for version: Version) -> String? {
        guard let saved = preferences.releaseNotes, Version(saved.version) == version,
              saved.text.contains(where: { !$0.isWhitespace }) else { return nil }
        return saved.text
    }

    /// The version that is running, if this is the first start of a newer
    /// Doc Lock than ran here before. Asked once, as Doc Lock starts: it
    /// also notes which version ran last.
    func arrival() -> Version? {
        guard let current else { return nil }
        let last = preferences.lastRunVersion.flatMap(Version.init)
        preferences.lastRunVersion = current.description
        if let last { return last < current ? current : nil }
        // Versions before 2.0 kept no note of themselves. They did keep
        // the display chosen for the Dock, from the first time they ran.
        return ranBefore ? current : nil
    }

    /// Looks, if the person wants that done by itself and it has not been
    /// done as lately as they chose.
    func checkIfDue() {
        guard UpdateCheck.isDue(preferences.updateFrequency, last: preferences.lastUpdateCheck,
                                failed: preferences.lastUpdateFailure, failures: preferences.updateFailures,
                                now: now()) else { return }
        check { _ in }
    }

    /// Looks because the person asked, and tells them how it came out
    /// through `onAnswer`: once, however often they ask before the answer
    /// has come.
    func ask() {
        if asked { return }
        // With nowhere to ask no answer comes, and asking again would bring
        // none either: there is nothing to tell the two apart by.
        asked = true
        check { [weak self] outcome in
            self?.asked = false
            self?.onAnswer(outcome)
        }
    }

    /// Looks now, and says how it came out. While an earlier look is still
    /// waiting for its answer, that answer is waited for and no second look
    /// is made. Nothing happens, and false is returned, if the app was built
    /// without a place to ask.
    @discardableResult
    func check(completion: @escaping (UpdateOutcome) -> Void) -> Bool {
        guard let feed, let current else { return false }
        if waiting != nil {
            waiting?.append(completion)
            return true
        }
        waiting = [completion]
        fetch(feed.latest) { [weak self] answer in
            guard let self, let waiting = self.waiting else { return }
            self.waiting = nil
            let release = UpdateCheck.release(in: answer)
            let outcome = UpdateCheck.outcome(of: release, current: current)
            self.latest = release
            if let release, release.isFinished {
                // What is new in it is kept, to be shown when asked for.
                self.preferences.releaseNotes = SavedNotes(version: release.version.description, text: release.notes)
            }
            switch outcome {
            case .failed:
                // Not counted as having looked, so the next try comes
                // sooner than the next look would. Counted as having
                // failed, so that it does not come at once, and comes
                // later each time.
                self.preferences.lastUpdateFailure = self.now()
                self.preferences.updateFailures += 1
                self.log("Update check: no answer that could be read")
            case .upToDate:
                self.looked()
                self.preferences.availableVersion = nil
                self.log("Update check: up to date")
            case .available(let version):
                self.looked()
                self.preferences.availableVersion = version.description
                self.log("Update check: version \(version) is available")
            }
            self.onChange()
            waiting.forEach { $0(outcome) }
        }
        return true
    }

    /// A look got its answer: the next is as far off as the person chose,
    /// and the failures before it are forgotten.
    private func looked() {
        preferences.lastUpdateCheck = now()
        preferences.lastUpdateFailure = nil
        preferences.updateFailures = 0
    }
}
