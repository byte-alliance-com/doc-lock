// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for putting a newer Doc Lock in place: what GitHub says of a release
// and which of it is taken, where its disk image may come from, how an
// update goes and what the window about it says, with made-up answers,
// downloads and installers. Nothing is fetched and nothing is installed.

import CryptoKit
import Foundation

/// An installer that does as the test says.
private final class FakeInstaller: UpdateInstalling {
    var obstacle: UpdateObstacle?
    var installs: [(image: Data, version: Version)] = []
    var verdicts: [(UpdateFailure?) -> Void] = []
    var restarts = 0

    func install(_ image: Data, version: Version, completion: @escaping (UpdateFailure?) -> Void) {
        installs.append((image, version))
        verdicts.append(completion)
    }

    func restart() {
        restarts += 1
    }
}

func runUpdaterTests() {
    func version(_ text: String) -> Version { Version(text) ?? Version("0")! }
    func hex(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// What stands in for a disk image.
    let payload = Data("a disk image, as far as these tests go".utf8)
    let sum = hex(payload)

    /// A file as GitHub lists it with a release.
    func file(name: Any? = "DocLock-2.1.dmg", state: Any? = "uploaded", size: Any? = nil, digest: Any? = nil) -> [String: Any] {
        var file: [String: Any] = ["label": "", "content_type": "application/octet-stream",
                                   "browser_download_url": "https://evil.example/DocLock-2.1.dmg"]
        file["name"] = name
        file["state"] = state
        file["size"] = size ?? payload.count
        file["digest"] = digest ?? "sha256:" + sum
        return file
    }
    /// GitHub's description of a release.
    func described(tag: String = "v2.1", body: Any? = "## New\n- Things", files: Any? = nil, _ more: [String: Any] = [:]) -> String {
        var release: [String: Any] = ["tag_name": tag, "name": "Doc Lock", "html_url": "https://evil.example/releases"]
        release["body"] = body
        release["assets"] = files ?? [file()]
        release.merge(more) { $1 }
        return String(decoding: (try? JSONSerialization.data(withJSONObject: release)) ?? Data(), as: UTF8.self)
    }

    // MARK: The disk image of a release

    do {
        let image = ReleaseImage(file(), version: version("2.1"))
        expect(image?.name == "DocLock-2.1.dmg" && image?.size == payload.count && image?.sha256 == sum,
               "the disk image of a release is the file build.sh names so, with its size and checksum: \(String(describing: image))")
        expect(ReleaseImage(file(digest: "sha256:" + sum.uppercased()), version: version("2.1"))?.sha256 == sum,
               "a checksum in capitals is the same checksum")
        expect(ReleaseImage(file(name: "DocLock-2.1.0.dmg"), version: version("2.1"))?.name == "DocLock-2.1.0.dmg"
            && ReleaseImage(file(name: "DocLock-v2.1.dmg"), version: version("2.1"))?.name == "DocLock-v2.1.dmg",
               "the version in its name may be written another way")
        for wrong in ["DocLock-2.0.dmg", "DocLock-2.1.zip", "Other-2.1.dmg", "docLock-2.1.dmg", "DocLock-.dmg", "DocLock-2.1.dmg ",
                      "DocLock-2.1/../x.dmg", "DocLock-2.1-beta.dmg", ".dmg", "DocLock-", "x/DocLock-2.1.dmg", "DocLock-2.1.DMG", ""] {
            expect(ReleaseImage(file(name: wrong), version: version("2.1")) == nil, "“\(wrong)” is not the disk image of version 2.1")
        }
        expect(ReleaseImage(file(name: nil), version: version("2.1")) == nil && ReleaseImage(file(name: 21), version: version("2.1")) == nil,
               "nor is a file with no name")
        for wrong in ["a file", 5, ["DocLock-2.1.dmg"], NSNull()] as [Any] {
            expect(ReleaseImage(wrong, version: version("2.1")) == nil, "nor something that describes no file: \(wrong)")
        }
        expect(ReleaseImage(file(state: "open"), version: version("2.1")) == nil
            && ReleaseImage(file(state: nil), version: version("2.1")) == nil, "a file that is not there in full is not taken")

        expect(ReleaseImage(file(size: 1), version: version("2.1"))?.size == 1
            && ReleaseImage(file(size: ReleaseImage.largest), version: version("2.1"))?.size == 1 << 26,
               "from one byte to sixty-four megabytes")
        for wrong in [0, -1, ReleaseImage.largest + 1, "3", 3.5, NSNull()] as [Any] {
            expect(ReleaseImage(file(size: wrong), version: version("2.1")) == nil, "\(wrong) is no size for one")
        }
        var sizeless = file()
        sizeless["size"] = nil
        expect(ReleaseImage(sizeless, version: version("2.1")) == nil, "nor is none at all")

        let short = String(sum.dropLast())
        let checksums: [String] = ["md5:\(sum)", "SHA256:\(sum)", sum, "sha256:\(short)", "sha256:\(sum)0", "sha256:",
                                   "sha256:\(short)g", "sha256:\(short)０", "sha256: \(short)"]
        for wrong in checksums {
            expect(ReleaseImage(file(digest: wrong), version: version("2.1")) == nil, "“\(wrong)” is no checksum")
        }
        var sumless = file()
        sumless["digest"] = nil
        expect(ReleaseImage(sumless, version: version("2.1")) == nil && ReleaseImage(file(digest: 64), version: version("2.1")) == nil,
               "and a file without one is not taken")

        // Whether what came is that file.
        expect(image?.matches(payload) == true, "what came is the file if it is as long and has the checksum")
        expect(image?.matches(payload + Data([0])) == false && image?.matches(Data()) == false, "longer or shorter, it is not")
        var changed = payload
        changed[0] ^= 1
        expect(image?.matches(changed) == false, "nor with one bit of it changed")
        let longer = ReleaseImage(file(size: payload.count + 1), version: version("2.1"))
        expect(longer?.matches(payload) == false, "nor with the right checksum and the wrong length")
        let abc = ReleaseImage(file(size: 3, digest: "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
                               version: version("2.1"))
        expect(abc?.matches(Data("abc".utf8)) == true, "the checksum is SHA-256")
    }

    // MARK: What GitHub says of a release

    do {
        func release(_ answer: String?) -> Release? { UpdateCheck.release(in: answer.map { Data($0.utf8) }) }
        let whole = release(described())
        expect(whole?.version == version("2.1") && whole?.tag == "v2.1" && whole?.notes == "## New\n- Things" && whole?.isFinished == true,
               "a release is its version, its tag and what was written about it: \(String(describing: whole))")
        expect(whole?.image == ReleaseImage(file(), version: version("2.1")) && whole?.image != nil, "with its disk image")
        expect(release(described(tag: "2.1"))?.tag == "2.1", "its tag is kept as it is written")
        expect(release(described(files: [file(name: "DocLock-2.1.zip"), file(name: "notes.txt"), "junk", file(size: 7), file(size: 8)]))?.image?.size == 7,
               "the image is the first of its files that can be taken")
        expect(release(described(files: [file(name: "DocLock-2.0.dmg")]))?.image == nil && whole?.version == release(described(files: []))?.version,
               "a release with no such file is still a release, with nothing to install it from")
        expect(release(described(files: "none"))?.image == nil && release(#"{"tag_name":"v2.1"}"#)?.image == nil,
               "as is one that lists no files")
        expect(release(#"{"tag_name":"v2.1"}"#)?.notes == "" && release(described(body: NSNull()))?.notes == ""
            && release(described(body: 7))?.notes == "", "and one with nothing written about it")
        let long = String(repeating: "é", count: Release.longestNotes + 50)
        expect(release(described(body: long))?.notes.utf16.count == Release.longestNotes && Release.longestNotes == 20_000,
               "no more is kept of what was written than twenty thousand units")
        expect(release(described(["draft": true]))?.isFinished == false && release(described(["prerelease": true]))?.isFinished == false,
               "a draft is not finished, nor a release put out for trying")
        expect(release(described(["draft": false, "prerelease": false]))?.isFinished == true
            && release(described(["draft": "yes", "prerelease": NSNull()]))?.isFinished == true, "anything else is")
        for wrong in [nil, "", "not json", "[]", "{}", #"{"tag_name":"release-2"}"#, #"{"tag_name":2.1}"#] as [String?] {
            expect(release(wrong) == nil, "an answer that describes no release is none: \(wrong ?? "nil")")
        }

        let finished = Release(version: version("2.1"), tag: "v2.1", notes: "", image: nil, isFinished: true)
        let draft = Release(version: version("2.1"), tag: "v2.1", notes: "", image: nil, isFinished: false)
        expect(UpdateCheck.outcome(of: finished, current: version("2.0")) == .available(version("2.1")), "a finished release that is later is offered")
        expect(UpdateCheck.outcome(of: finished, current: version("2.1")) == .upToDate
            && UpdateCheck.outcome(of: finished, current: version("3.0")) == .upToDate, "one that is not later is not")
        expect(UpdateCheck.outcome(of: draft, current: version("2.0")) == .upToDate, "nor one that is not finished")
        expect(UpdateCheck.outcome(of: nil as Release?, current: version("2.0")) == .failed, "and no release at all is a failure")
    }

    // MARK: Where a disk image comes from

    let folder = "https://github.com/example/doc-lock/releases/download/"
    func feed(downloads: String? = folder) -> UpdateFeed? {
        UpdateFeed(latest: "https://api.example.com/latest", page: "https://example.com/releases", downloads: downloads)
    }
    do {
        expect(feed()?.downloads == folder, "a feed may say where the files of releases are fetched from")
        expect(feed(downloads: nil) != nil && feed(downloads: nil)?.downloads == nil
            && UpdateFeed(latest: "https://api.example.com/latest", page: "https://example.com/releases")?.downloads == nil,
               "and is a feed without, which then fetches none")
        for wrong in ["http://github.com/example/doc-lock/releases/download/", "https://github.com/example/doc-lock/releases/download",
                      "https://github.com/example/download/?to=/", "https://github.com/example/download/#part/",
                      "https://user@github.com/example/download/", "ftp://github.com/example/download/", "/releases/download/", "", "/"] {
            expect(feed(downloads: wrong) != nil && feed(downloads: wrong)?.downloads == nil, "“\(wrong)” is nowhere to fetch files from")
        }

        let release = Release(version: version("2.1"), tag: "v2.1", notes: "", image: ReleaseImage(file(), version: version("2.1")), isFinished: true)
        expect(release.image.flatMap { feed()?.address(of: $0, in: release) }
                == URL(string: "https://github.com/example/doc-lock/releases/download/v2.1/DocLock-2.1.dmg"),
               "a disk image is fetched from that folder, under its release's tag and its own name")
        expect(release.image.flatMap { feed(downloads: nil)?.address(of: $0, in: release) } == nil, "and from nowhere when there is no folder")

        func follows(_ address: String, _ feed: UpdateFeed?) -> Bool { URL(string: address).map { feed?.mayFollow(to: $0) == true } == true }
        for allowed in ["https://release-assets.githubusercontent.com/github-production-release-asset/1/2?sig=3&x=y",
                        "https://objects.githubusercontent.com/a", "https://github.com/example/other", "https://GitHub.com/x",
                        "https://Release-Assets.GitHubUserContent.com/a"] {
            expect(follows(allowed, feed()), "a download may be sent on to \(allowed)")
        }
        for refused in ["http://release-assets.githubusercontent.com/a", "https://example.com/a", "https://evilgithubusercontent.com/a",
                        "https://githubusercontent.com.evil.example/a", "https://release-assets.githubusercontent.com:8443/a",
                        "https://github.com:8443/a", "https://user@release-assets.githubusercontent.com/a", "https://githubusercontent.com/a",
                        "file:///Applications/Evil.app", "ftp://github.com/a", "https://api.github.com/a"] {
            expect(!follows(refused, feed()), "but not to \(refused)")
        }
        expect(!follows("https://github.com/example/other", feed(downloads: nil))
            && follows("https://objects.githubusercontent.com/a", feed(downloads: nil)),
               "with no folder of its own to fetch from, a feed knows only GitHub's hosts for files")
        // A host has to be written as the name of one is.
        for name in ["https://a1.githubusercontent.com/a", "https://release-assets-2.githubusercontent.com/a", "https://x.y.githubusercontent.com/a",
                     "https://release-assets.githubusercontent.com?sig=3", "https://github.com#part", "https://github.com",
                     "https://objects.githubusercontent.com/a/b?to=https://example.com/@x:1#y"] {
            expect(follows(name, feed()), "\(name) is on a host with a name")
        }
        // And as it is written, not as it may be read: these are GitHub's
        // names to something that takes one character for another, and
        // other hosts, or none, to something that does not.
        for odd in ["https://github%2ecom/a", "https://%67ithub.com/a", "https://evil%2Eexample.githubusercontent.com/a",
                    "https://github%E3%80%82com/a", "https://github%EF%BC%8Ecom/a", "https://release-assets%2Egithubusercontent.com/a",
                    "https://evil.example%5C.githubusercontent.com/a", "https://[release-assets.githubusercontent.com]/a",
                    "HTTPS://github.com/a", "https:/github.com/a", "https:github.com/a"] {
            expect(URL(string: odd).map { $0.absoluteString == odd } != false && !follows(odd, feed()),
                   "\(odd) is not GitHub's as it is written: \(URL(string: odd)?.absoluteString ?? "no address")")
        }
        for odd in ["https://github\u{3002}com/latest", "https://\u{FF47}ithub.com/latest", "https://git\u{AD}hub.com/latest",
                    "https://ev\u{456}l.example.com/latest", "https://example.com\u{338}/latest", "https://example.com\u{301}/latest",
                    "https://example.com\\@evil.example/latest", "https://example.com\t/latest", " https://example.com/latest"] {
            expect(UpdateFeed(latest: odd, page: "https://example.com/releases") == nil
                && UpdateFeed(latest: "https://api.example.com/latest", page: odd) == nil
                && feed(downloads: odd + "/") != nil && feed(downloads: odd + "/")?.downloads == nil,
                   "an address whose host is not in plain letters is nowhere to ask, to show or to fetch from: \(odd.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " "))")
        }
        expect(UpdateFeed(latest: "https://API.Example.com/latest", page: "https://example.com/releases",
                          downloads: "https://GitHub.com/example/download/")?.mayFollow(to: URL(string: "https://github.com/x") ?? URL(fileURLWithPath: "/")) == true,
               "a host is the same in capitals or small letters, wherever it is written")
        for odd in ["https://evil.example%00.githubusercontent.com/a", "https://evil.example%2f.githubusercontent.com/a",
                    "https://evil.example%23.githubusercontent.com/a", "https://.githubusercontent.com/a",
                    "https://a..githubusercontent.com/a", "https://a_b.githubusercontent.com/a", "https://a%20b.githubusercontent.com/a",
                    "https://ex%C3%A4mple.githubusercontent.com/a", "https://%D9%A1.githubusercontent.com/a",
                    "https://a%2Eb.githubusercontent.com./a", "https://release-assets.githubusercontent.com./a"] {
            expect(!follows(odd, feed()), "\(odd) is not: \(String(describing: URL(string: odd)?.host?.debugDescription))")
        }
        for odd in ["https://api.example%00.com/latest", "https://.example.com/latest", "https://api_x.example.com/latest", "https:///latest"] {
            expect(UpdateFeed(latest: odd, page: "https://example.com/releases") == nil
                && UpdateFeed(latest: "https://api.example.com/latest", page: odd) == nil
                && feed(downloads: odd + "/") != nil && feed(downloads: odd + "/")?.downloads == nil,
                   "and \(odd) is nowhere to ask, to show or to fetch from")
        }
        expect(UpdateFeed.fileHosts == ".githubusercontent.com", "which are those of one domain")
    }

    // MARK: Whether an app is the one that was to come

    do {
        let said: [String: Any] = ["CFBundleIdentifier": "com.example.DocLock", "CFBundleShortVersionString": "2.1", "CFBundleVersion": "9"]
        func holds(_ described: [String: Any]?, _ wanted: String = "2.1", _ identifier: String = "com.example.DocLock") -> Bool {
            UpdateCheck.holds(described, version: version(wanted), identifier: identifier)
        }
        expect(holds(said), "an app is the one that was to come if it is this app, in the version asked for")
        expect(holds(said.merging(["CFBundleShortVersionString": "2.1.0"]) { $1 }), "however that version is written")
        expect(!holds(said, "2.2") && !holds(said, "2.0"), "an older or a newer one is not it")
        expect(!holds(said, "2.1", "com.example.Other"), "nor another app in the right version")
        expect(!holds(said, "2.2", "com.example.Other") && !holds(nil) && !holds([:]), "nor one that says nothing of itself")
        expect(!holds(said.merging(["CFBundleShortVersionString": 2.1]) { $1 }) && !holds(said.merging(["CFBundleIdentifier": 7]) { $1 })
            && !holds(said.merging(["CFBundleShortVersionString": "two"]) { $1 }), "or says it in some other way")

        // Whether this Mac can run it.
        func runs(_ least: Any?, on system: String = "14.2") -> Bool {
            var described = said
            described["LSMinimumSystemVersion"] = least
            return UpdateCheck.runs(described, on: version(system))
        }
        expect(runs("14.2") && runs("14.2.0") && runs("14.1.9") && runs("13.0") && runs("14"),
               "an app runs on the macOS it says is the least it needs, and on any after that")
        expect(!runs("14.2.1") && !runs("14.3") && !runs("15.0") && !runs("99"), "and on none before it")
        expect(runs(nil) && UpdateCheck.runs(nil, on: version("14.2")) && UpdateCheck.runs([:], on: version("14.2")),
               "one that names no macOS needs none in particular")
        expect(!runs(14.2) && !runs(14) && !runs("Sonoma") && !runs("") && !runs(["14.2"]),
               "one that names something that is no version cannot be told, and is taken not to run")
    }

    // MARK: What stands in the way, and what a signature has to be

    do {
        expect(UpdateObstacle.found(signed: true, writable: true) == nil, "a copy that is signed and can be replaced has nothing in its way")
        expect(UpdateObstacle.found(signed: false, writable: true) == .unsigned && UpdateObstacle.found(signed: false, writable: false) == .unsigned,
               "one that is not signed by its developer cannot tell a genuine update")
        expect(UpdateObstacle.found(signed: true, writable: false) == .unwritable, "and one that cannot be replaced where it is cannot be updated there")

        let developer = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"ABCDE12345\""
        expect(Signing.requirement(team: "ABCDE12345") == developer, "a disk image has to be signed with the team's Developer ID")
        expect(Signing.requirement(team: "ABCDE12345", identifier: "com.example.Doc-Lock2") == developer + " and identifier \"com.example.Doc-Lock2\"",
               "and the app in it has to be this app besides")
        expect(Signing.requirement(team: "a") != nil && Signing.requirement(team: "7") != nil
            && Signing.requirement(team: "A", identifier: ".") != nil && Signing.requirement(team: "A", identifier: "-") != nil,
               "letters, digits, full stops and hyphens are what teams and identifiers are made of")
        expect(Signing.byTeam("ABCDE12345", identifier: "com.example.Doc-Lock2")
            == "anchor apple generic and certificate leaf[subject.OU] = \"ABCDE12345\" and identifier \"com.example.Doc-Lock2\"",
               "the copy that asks has to be this app, signed with a certificate Apple issued its team, of whatever kind")
        for wrong in ["", "ABCDE\"12345", "ABCDE 12345", "ABCDÉ12345", "ABCDE12345\\", "AB_DE", "A\nB", "١٢٣", "ABC/DEF", "*"] {
            expect(Signing.requirement(team: wrong) == nil, "“\(wrong)” is no team")
            expect(Signing.requirement(team: "ABCDE12345", identifier: wrong) == nil, "and no identifier")
            expect(Signing.byTeam(wrong, identifier: "com.example.DocLock") == nil && Signing.byTeam("ABCDE12345", identifier: wrong) == nil,
                   "for the copy that asks no more than for an update")
        }
    }

    // MARK: What is kept between starts

    do {
        let defaults = scratchDefaults()
        let preferences = Preferences(defaults: defaults)
        expect(preferences.releaseNotes == nil && preferences.lastRunVersion == nil, "at first nothing is known of any release, nor of a version that ran")
        preferences.releaseNotes = SavedNotes(version: "2.1", text: "What is new")
        preferences.lastRunVersion = "2.0"
        expect(preferences.releaseNotes == SavedNotes(version: "2.1", text: "What is new") && preferences.lastRunVersion == "2.0",
               "what was written about a release is kept, and the version that ran last")
        let longest = String(repeating: "9", count: Version.longest)
        preferences.releaseNotes = SavedNotes(version: longest, text: String(repeating: "\u{1}", count: Release.longestNotes + 9))
        expect(preferences.releaseNotes?.version == longest && preferences.releaseNotes?.text.utf16.count == Release.longestNotes,
               "as much of it as is ever kept, at its longest")
        expect((defaults.data(forKey: "releaseNotes")?.count ?? .max) <= SavedNotes.longestSaved, "which is never more than is read back")
        preferences.releaseNotes = SavedNotes(version: longest + "9", text: "x")
        expect(preferences.releaseNotes == nil, "notes on a version whose name is too long are not kept")
        defaults.set(try? JSONEncoder().encode(SavedNotes(version: longest + "9", text: "x")), forKey: "releaseNotes")
        expect(preferences.releaseNotes == nil, "nor read, should something else have saved them")
        defaults.set(try? JSONEncoder().encode(SavedNotes(version: "2.1", text: String(repeating: "x", count: Release.longestNotes + 1))),
                     forKey: "releaseNotes")
        expect(preferences.releaseNotes?.text.utf16.count == Release.longestNotes, "and what is longer than is kept is read cut short")
        defaults.set(Data(count: SavedNotes.longestSaved + 1), forKey: "releaseNotes")
        expect(preferences.releaseNotes == nil, "more bytes than are ever saved are not gone through")
        defaults.set(Data("nonsense".utf8), forKey: "releaseNotes")
        expect(preferences.releaseNotes == nil, "nor is nonsense")
        preferences.releaseNotes = SavedNotes(version: "2.1", text: "x")
        preferences.releaseNotes = nil
        expect(preferences.releaseNotes == nil && defaults.object(forKey: "releaseNotes") == nil, "they can be forgotten")
        defaults.set(longest + "9", forKey: "lastRunVersion")
        expect(preferences.lastRunVersion == nil, "a version that ran last with a name too long is none")
        preferences.lastRunVersion = nil
        expect(defaults.object(forKey: "lastRunVersion") == nil, "and that too can be forgotten")
    }

    // MARK: What is new, as it is shown

    do {
        func line(_ kind: NotesLine.Kind, _ text: String = "") -> NotesLine { NotesLine(kind: kind, text: text) }
        expect(ReleaseNotes.lines(of: "").isEmpty && ReleaseNotes.lines(of: "\n\n  \n").isEmpty, "nothing written is nothing to show")
        expect(ReleaseNotes.lines(of: "Hello") == [line(.text, "Hello")], "a line is shown as it is written")
        expect(ReleaseNotes.lines(of: "\r\n\r\n## What’s New\r\n\r\n- One\r\n* Two\n+ Three\n\n\n\n  Done.  \n\n")
                == [line(.heading, "What’s New"), line(.space), line(.item, "One"), line(.item, "Two"), line(.item, "Three"), line(.space),
                    line(.text, "Done.")],
               "headings and lists are told from the rest, and empty lines make one gap between paragraphs and none at either end")
        expect(ReleaseNotes.lines(of: "# A\n###### F") == [line(.heading, "A"), line(.heading, "F")], "a heading has from one number sign to six")
        expect(ReleaseNotes.lines(of: "####### G\n#NoSpace\n#\n#  \n-\n-a\n*b*\n1. first\n---")
                == [line(.text, "####### G"), line(.text, "#NoSpace"), line(.text, "#"), line(.text, "#"), line(.text, "-"),
                    line(.text, "-a"), line(.text, "*b*"), line(.text, "1. first"), line(.text, "---")],
               "what only looks like a heading or a list is shown as it is written")
        expect(ReleaseNotes.lines(of: "-   spaced  \n#   Title  ") == [line(.item, "spaced"), line(.heading, "Title")],
               "the space around what a line says is not shown")
        expect(ReleaseNotes.lines(of: "a\u{2028}b") == [line(.text, "a"), line(.text, "b")], "whatever ends a line ends one")

        expect(ReleaseNotes.plain("**Full Changelog**: https://example.com/a...b") == "Full Changelog: https://example.com/a...b",
               "the marks for bold are left out")
        expect(ReleaseNotes.plain("run `./build.sh` twice") == "run ./build.sh twice", "and those for code")
        expect(ReleaseNotes.plain("see [the docs](https://example.com/a) and [more](u).") == "see the docs and more.",
               "a link is shown as what it is called")
        expect(ReleaseNotes.plain("![shot](https://example.com/a.png)") == "shot" && ReleaseNotes.plain("a ![b](c) d") == "a b d",
               "and so is a picture")
        expect(ReleaseNotes.plain("no! [l](u)") == "no! l", "an exclamation mark that is not right before a link is only that")
        expect(ReleaseNotes.plain("[a] and [b](c)") == "[a] and b", "square brackets alone are no link")
        expect(ReleaseNotes.plain("x](y) z") == "x](y) z" && ReleaseNotes.plain("[t](no end") == "[t](no end" && ReleaseNotes.plain("](") == "](",
               "nor is half of one")
        expect(ReleaseNotes.plain("x](y) and [l](u)") == "x](y) and l", "which does not keep a whole one after it from being read")
        expect(ReleaseNotes.plain("  padded  ") == "padded" && ReleaseNotes.plain("") == "", "and the space around the words goes")
        expect(ReleaseNotes.plain("[a [b](c) d") == "[a b d" && ReleaseNotes.plain("[a] b](c)") == "a] b",
               "a link is called what stands after the last square bracket that opened")
        expect(ReleaseNotes.plain("[a](b)[c](d)") == "ac" && ReleaseNotes.plain("[a](b)](c) [d](e)") == "a](c) d",
               "and one link ends before the next begins")
        expect(ReleaseNotes.plain("(a) [b](c)") == "(a) b" && ReleaseNotes.plain("[a](b") == "[a](b" && ReleaseNotes.plain("[a](b [c](d") == "[a](b [c](d",
               "a round bracket that closes before a link is not its end, and a link with no end is none")
        expect(ReleaseNotes.plain("![](u)") == "" && ReleaseNotes.plain("[](u)!") == "!" && ReleaseNotes.plain("!![p](u)") == "!p",
               "a picture called nothing is nothing, and only the one exclamation mark is the picture's")
        // Brackets by the thousand are gone through once, and not once for each.
        let brackets = String(repeating: "[x](", count: 5_000) + ")"
        let began = Date()
        expect(ReleaseNotes.plain(Substring(brackets)) == "x" && ReleaseNotes.lines(of: String(repeating: "](", count: 10_000)).first?.text.count == 20_000,
               "however many brackets there are")
        expect(Date().timeIntervalSince(began) < 2, "it does not take long: \(Date().timeIntervalSince(began)) s")
        expect(ReleaseNotes.lines(of: "* **Fix** [#12](https://example.com/12) by `me`") == [line(.item, "Fix #12 by me")],
               "all of which may come in one line")
    }

    // MARK: What the window says

    let cancel = UpdateButton(title: "Cancel", action: .cancel)
    let close = UpdateButton(title: "Close", action: .close)
    let page = UpdateButton(title: "Show Releases Page", action: .showPage)
    let later = UpdateButton(title: "Not Now", action: .close)
    do {
        let ready = UpdateContent.available(version("2.1"), current: "2.0", notes: "# New\nThings", installs: true, obstacle: nil)
        expect(ready == UpdateContent(heading: "Doc Lock 2.1 is available", detail: "You have version 2.0.",
                                      notes: [NotesLine(kind: .heading, text: "New"), NotesLine(kind: .text, text: "Things")], busy: false,
                                      buttons: [UpdateButton(title: "Update Now", action: .install), later]),
               "a newer version is offered with what is new in it, and to be put in place there and then: \(ready)")
        let byHand = UpdateContent.available(version("2.1"), current: "2.0", notes: nil, installs: false, obstacle: nil)
        expect(byHand.detail == "You have version 2.0. The releases page has the download." && byHand.buttons == [page, later] && byHand.notes.isEmpty,
               "a copy that was not built to fetch updates sends the person to the page: \(byHand)")
        let unsigned = UpdateContent.available(version("2.1"), current: "2.0", notes: nil, installs: true, obstacle: .unsigned)
        expect(unsigned.detail == "You have version 2.0. This copy of Doc Lock was not signed by its developer, so it has nothing to tell a genuine update by and installs none. The releases page has the download."
            && unsigned.buttons == [page, later], "so does one that cannot tell a genuine update, and says why: \(unsigned)")
        let stuck = UpdateContent.available(version("2.1"), current: "2.0", notes: nil, installs: true, obstacle: .unwritable)
        expect(stuck.detail == "You have version 2.0. Doc Lock cannot replace this copy of itself. Put a copy in the Applications folder yourself and it can update that one. The releases page has the download."
            && stuck.buttons == [page, later], "and one that cannot be replaced where it is: \(stuck)")
        expect(UpdateContent.available(version("2.1"), current: "2.0", notes: nil, installs: false, obstacle: .unwritable).buttons == [page, later],
               "whichever of the two it is")

        expect(UpdateContent.working(.idle) == nil && UpdateContent.working(.failed(.download)) == nil, "with no update under way there is none to tell of")
        expect(UpdateContent.working(.looking)
                == UpdateContent(heading: "Updating Doc Lock", detail: "Looking for the newest version…", notes: [], busy: true, buttons: [cancel]),
               "an update that is looking for the newest version says so, and can be called off")
        expect(UpdateContent.working(.downloading(version("2.1")))
                == UpdateContent(heading: "Updating Doc Lock", detail: "Downloading version 2.1…", notes: [], busy: true, buttons: [cancel]),
               "as can one that is fetching it")
        expect(UpdateContent.working(.installing(version("2.1")))
                == UpdateContent(heading: "Updating Doc Lock", detail: "Checking version 2.1 and putting it in place…", notes: [], busy: true, buttons: []),
               "one that is putting it in place cannot")
        expect(UpdateContent.working(.restarting(version("2.1")))
                == UpdateContent(heading: "Updating Doc Lock", detail: "Restarting…", notes: [], busy: true, buttons: []),
               "nor one that is starting it")

        func failed(_ failure: UpdateFailure) -> UpdateContent { UpdateContent.failed(failure, current: "2.0") }
        expect(failed(.nothingNewer) == UpdateContent(heading: "Doc Lock is up to date", detail: "Version 2.0 is the newest there is.",
                                                      notes: [], busy: false, buttons: [close]), "nothing newer after all is no failure")
        expect(failed(.noAnswer) == UpdateContent(heading: "Couldn’t update Doc Lock",
                                                  detail: "No answer came, or none that could be read. Check that this Mac is online and try again later.",
                                                  notes: [], busy: false, buttons: [close]), "no answer is said to be that")
        expect(failed(.noImage).detail == "This release has nothing Doc Lock can install by itself. The releases page has the download."
            && failed(.noImage).buttons == [page, close] && failed(.noImage).heading == "Couldn’t update Doc Lock",
               "a release with nothing to install from sends the person to the page")
        expect(failed(.download).detail == "The download did not arrive whole. Nothing was changed." && failed(.download).buttons == [close],
               "a download that did not come whole is said to be that")
        expect(failed(.signature).detail == "The download is not signed by the developer of this copy of Doc Lock, or macOS will not have it. Nothing was changed."
            && failed(.signature).buttons == [close], "one that is not the developer's is not something to fetch by hand either")
        expect(failed(.contents).detail == "The download does not hold the version it was said to. Nothing was changed."
            && failed(.contents).buttons == [close], "nor one that holds something else")
        expect(failed(.unfit).detail == "The new version does not run on this Mac, or needs a newer macOS than it has. Nothing was changed."
            && failed(.unfit).buttons == [close] && failed(.unfit).heading == "Couldn’t update Doc Lock",
               "nor one this Mac cannot run, which fetching by hand would not change")
        expect(failed(.place).detail == "The new version could not be put in place. Nothing was changed. The releases page has the download."
            && failed(.place).buttons == [page, close], "one that could not be put in place can be fetched by hand")
        expect(failed(.displaced).detail == "The new version could not be put in place, and this one could not be put back where it was. "
                + "Doc Lock keeps running until it is quit, and then has to be installed again. The releases page has the download."
            && failed(.displaced).buttons == [page, close] && !failed(.displaced).detail.contains("Nothing was changed"),
               "and where the copy in place was lost over it, the window does not say that nothing was changed")
        expect([.noAnswer, .nothingNewer, .noImage, .download, .signature, .contents, .unfit, .place, .displaced].allSatisfy { !failed($0).busy && failed($0).notes.isEmpty },
               "and none of them is still going on")

        expect(UpdateContent.updated(to: version("2.1"), hasNotes: true)
                == UpdateContent(heading: "Doc Lock was updated", detail: "Version 2.1 is now installed.", notes: [], busy: false,
                                 buttons: [close, UpdateButton(title: "Release Notes", action: .showNotes)]),
               "the first start of a new version says which, and offers what is new in it")
        expect(UpdateContent.updated(to: version("2.1"), hasNotes: false).buttons == [close, UpdateButton(title: "Release Notes", action: .showPage)],
               "which, when it is not known, is on the page that lists the releases")
        expect(UpdateContent.notes("- One", of: version("2.1"))
                == UpdateContent(heading: "What’s New in Doc Lock 2.1", detail: "", notes: [NotesLine(kind: .item, text: "One")], busy: false,
                                 buttons: [close]), "what is new is shown under the version it is new in")
    }

    // MARK: An update, from being asked for to starting the new version

    /// An updater whose questions, downloads and installer the test answers.
    final class Bench {
        let preferences = Preferences(defaults: scratchDefaults())
        var clock = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var asked: [URL] = []
        var answers: [(Data?) -> Void] = []
        var fetched: [(url: URL, bytes: Int)] = []
        var deliveries: [(Data?) -> Void] = []
        /// How many files on their way were given up on.
        var givenUp = 0
        let installer = FakeInstaller()
        var changes = 0
        var pages = 0
        var logged: [String] = []
        var checker: UpdateChecker?
        var updater: Updater?

        /// - Parameter chosen: The display that was chosen for the Dock
        ///   before this start, if one was.
        init(feed: Bool = true, downloads: String? = "https://github.com/example/doc-lock/releases/download/", current: String? = "2.0",
             chosen: String? = nil) {
            preferences.anchorUUID = chosen
            let checker = UpdateChecker(
                feed: feed ? UpdateFeed(latest: "https://api.example.com/latest", page: "https://example.com/releases", downloads: downloads) : nil,
                current: current.flatMap(Version.init), preferences: preferences,
                fetch: { [unowned self] url, completion in
                    self.asked.append(url)
                    self.answers.append(completion)
                },
                now: { [unowned self] in self.clock })
            let updater = Updater(checker: checker, installer: installer) { [unowned self] url, bytes, completion in
                self.fetched.append((url, bytes))
                self.deliveries.append(completion)
                return { [unowned self] in self.givenUp += 1 }
            }
            updater.onChange = { [unowned self] in self.changes += 1 }
            updater.openPage = { [unowned self] in self.pages += 1 }
            updater.log = { [unowned self] in self.logged.append($0) }
            self.checker = checker
            self.updater = updater
        }

        var u: Updater { updater! }

        func answer(_ text: String?) {
            answers.removeFirst()(text.map { Data($0.utf8) })
        }

        func deliver(_ data: Data?) {
            deliveries.removeFirst()(data)
        }

        func judge(_ failure: UpdateFailure?) {
            installer.verdicts.removeFirst()(failure)
        }
    }

    do {
        // From start to finish.
        let bench = Bench()
        expect(bench.u.isOffered && bench.u.stage == .idle && bench.u.content == nil, "a copy that can update itself offers to, and has nothing to show yet")
        bench.u.start()
        expect(bench.u.stage == .looking && bench.u.content == UpdateContent.working(.looking) && bench.changes == 1,
               "an update begins by asking which release is the newest")
        expect(bench.asked == [URL(string: "https://api.example.com/latest")!] && bench.fetched.isEmpty && bench.logged == ["Update: looking for the newest version"],
               "which asks the one address, and fetches nothing yet")
        bench.u.start()
        expect(bench.asked.count == 1 && bench.changes == 2 && bench.u.stage == .looking, "asked for again meanwhile, it shows how far it has got and starts no second one")

        bench.answer(described())
        expect(bench.u.stage == .downloading(version("2.1")) && bench.u.content == UpdateContent.working(.downloading(version("2.1"))) && bench.changes == 3,
               "told of a newer release, it fetches the disk image")
        expect(bench.fetched.count == 1 && bench.fetched.first?.bytes == payload.count
            && bench.fetched.first?.url == URL(string: "https://github.com/example/doc-lock/releases/download/v2.1/DocLock-2.1.dmg"),
               "from the folder it was built with, never from where the answer says, and of the length described: \(bench.fetched)")
        expect(bench.installer.installs.isEmpty && bench.logged.last == "Update: downloading version 2.1", "and installs nothing yet")
        expect(bench.checker?.newer == version("2.1") && bench.checker?.notes(for: version("2.1")) == "## New\n- Things",
               "the look it made is a look like any other: the newer version is known from then on, with what is new in it")

        bench.deliver(payload)
        expect(bench.u.stage == .installing(version("2.1")) && bench.u.content == UpdateContent.working(.installing(version("2.1"))) && bench.changes == 4,
               "what came being the file that was described, it is handed over to be checked and put in place")
        expect(bench.installer.installs.count == 1 && bench.installer.installs.first?.image == payload
            && bench.installer.installs.first?.version == version("2.1") && bench.installer.restarts == 0,
               "as the version it was said to be")
        expect(bench.logged.last == "Update: checking version 2.1 and putting it in place", "which is noted")
        bench.u.cancel()
        bench.u.start()
        expect(bench.u.stage == .installing(version("2.1")) && bench.asked.count == 1, "from here on it can be neither called off nor begun again")

        bench.judge(nil)
        expect(bench.u.stage == .restarting(version("2.1")) && bench.u.content == UpdateContent.working(.restarting(version("2.1"))),
               "once it is in place, Doc Lock starts again")
        expect(bench.installer.restarts == 1 && bench.logged.last == "Update: version 2.1 is in place; restarting" && bench.pages == 0,
               "as the new version")
        bench.u.cancel()
        expect(bench.u.stage == .restarting(version("2.1")), "which cannot be called off either")
    }
    do {
        // Answers that end it.
        let bench = Bench()
        bench.u.start()
        bench.answer(nil)
        expect(bench.u.stage == .failed(.noAnswer) && bench.u.content == UpdateContent.failed(.noAnswer, current: "2.0"),
               "with no answer there is no update, and the window says so")
        expect(bench.logged.last == "Update: no answer that could be read" && bench.fetched.isEmpty, "nothing is fetched")
        bench.u.cancel()
        expect(bench.u.stage == .failed(.noAnswer), "there is nothing left of it to call off")
        bench.u.act(.close)
        expect(bench.u.stage == .idle && bench.u.content == nil, "once the person has been told, that is the end of it")

        bench.u.act(.install)
        expect(bench.u.stage == .looking && bench.asked.count == 2, "the button for it begins another")
        bench.answer(described(tag: "v2.0"))
        expect(bench.u.stage == .failed(.nothingNewer) && bench.u.content == UpdateContent.failed(.nothingNewer, current: "2.0")
            && bench.logged.last == "Update: nothing newer after all", "an answer that there is nothing newer ends it too")

        bench.u.start()
        expect(bench.u.stage == .looking && bench.asked.count == 3, "an update that failed can be begun again from where it says so")
        bench.answer(described(files: [file(name: "DocLock-2.1.zip")]))
        expect(bench.u.stage == .failed(.noImage) && bench.fetched.isEmpty && bench.logged.last == "Update: the release has no disk image to install from",
               "a release with no disk image that would be taken is not fetched")
        bench.u.act(.showPage)
        expect(bench.pages == 1 && bench.u.stage == .idle && bench.u.content == nil, "the page that lists the releases is the way on from there")
    }
    do {
        // A copy that was built with nowhere to fetch files from.
        let bench = Bench(downloads: nil)
        expect(!bench.u.isOffered, "a copy built with no folder to fetch from does not offer to update itself")
        bench.u.start()
        bench.answer(described())
        expect(bench.u.stage == .failed(.noImage) && bench.fetched.isEmpty, "and asked all the same, fetches nothing")
        expect(!Bench(feed: false).u.isOffered && !Bench(current: nil).u.isOffered, "nor does one with nowhere to ask, or that does not know its own version")
        let nowhere = Bench(feed: false)
        nowhere.u.start()
        expect(nowhere.u.stage == .failed(.noAnswer) && nowhere.asked.isEmpty && nowhere.u.content == UpdateContent.failed(.noAnswer, current: "2.0"),
               "with nowhere to ask, no answer comes")
        let nameless = Bench(current: nil)
        nameless.u.start()
        expect(nameless.u.stage == .failed(.noAnswer) && nameless.u.content == UpdateContent.failed(.noAnswer, current: ""),
               "nor for a copy that does not know which version it is")
    }
    do {
        // What came is not the file.
        for wrong in [nil, payload + Data([0]), Data(payload.dropLast()), Data(repeating: 7, count: payload.count), Data()] as [Data?] {
            let bench = Bench()
            bench.u.start()
            bench.answer(described())
            bench.deliver(wrong)
            expect(bench.u.stage == .failed(.download) && bench.installer.installs.isEmpty,
                   "what is not the file that was described, to the byte, is not handed over: \(wrong?.count ?? -1) bytes")
            expect(bench.logged.last == "Update: the disk image did not come, or is not the file described"
                && bench.u.content == UpdateContent.failed(.download, current: "2.0"), "and the window says so")
        }
    }
    do {
        // The installer will not have it.
        let notes: [UpdateFailure: String] = [
            .signature: "Update: the disk image or the app in it is not signed by this copy's developer, or macOS refused it",
            .contents: "Update: the disk image does not hold the version described",
            .unfit: "Update: the new version does not run on this Mac or its macOS",
            .place: "Update: the new version could not be put in place",
            .displaced: "Update: the new version could not be put in place, and the copy that was there could not be put back",
        ]
        for failure in [UpdateFailure.signature, .contents, .unfit, .place, .displaced] {
            let bench = Bench()
            bench.u.start()
            bench.answer(described())
            bench.deliver(payload)
            bench.judge(failure)
            expect(bench.u.stage == .failed(failure) && bench.installer.restarts == 0 && bench.u.content == UpdateContent.failed(failure, current: "2.0"),
                   "an image that is refused is not started: \(failure)")
            expect(bench.logged.last == notes[failure], "and why is noted: \(bench.logged.last ?? "")")
        }
    }
    do {
        // Called off.
        let bench = Bench()
        bench.u.cancel()
        expect(bench.changes == 0 && bench.logged.isEmpty, "with no update under way there is none to call off")
        bench.u.start()
        bench.u.act(.cancel)
        expect(bench.u.stage == .idle && bench.u.content == nil && bench.logged.last == "Update: called off" && bench.changes == 2,
               "an update can be called off while it is looking")
        expect(bench.givenUp == 0, "when there is no file on its way to give up on")
        // Begun again before the answer to the first has come.
        bench.u.start()
        expect(bench.asked.count == 1 && bench.u.stage == .looking, "begun again at once, it waits for the answer already on its way")
        bench.answer(described())
        expect(bench.fetched.count == 1 && bench.u.stage == .downloading(version("2.1")), "which it takes once, and not once for each time it was begun")
        bench.u.cancel()
        expect(bench.u.stage == .idle && bench.u.content == nil, "it can be called off while it is fetching")
        expect(bench.givenUp == 1, "and the file on its way is given up on")
        bench.deliver(payload)
        expect(bench.u.stage == .idle && bench.installer.installs.isEmpty, "and what comes after that is not installed")
        bench.u.cancel()
        bench.u.start()
        bench.u.cancel()
        expect(bench.givenUp == 1 && bench.u.stage == .idle, "it is given up on once, and not again by an update that is called off later")
        // A file that has come is not given up on afterwards.
        let come = Bench()
        come.u.start()
        come.answer(described())
        come.deliver(nil)
        come.u.start()
        come.u.cancel()
        expect(come.givenUp == 0 && come.fetched.count == 1, "nor is one that has come, or failed to, by the next update")

        // Asked after from the menu, and then called off.
        let asked = Bench()
        asked.preferences.availableVersion = "2.1"
        asked.u.start()
        asked.u.showAvailable()
        expect(asked.u.content == UpdateContent.working(.looking) && asked.u.topic == .nothing, "asked after while it is under way, an update shows how far it has got")
        asked.u.cancel()
        expect(asked.u.content == nil && asked.u.topic == .nothing, "and called off then, it leaves nothing to show")
        // Called off with its window closed, and begun again.
        asked.u.start()
        asked.u.closed()
        asked.u.act(.cancel)
        asked.u.start()
        expect(asked.u.content == UpdateContent.working(.looking), "an update begun after one was called off out of sight is in sight")

        let late = Bench()
        late.u.start()
        late.u.cancel()
        late.answer(described())
        expect(late.u.stage == .idle && late.fetched.isEmpty, "nor is an answer that comes after it was called off acted on")
        expect(late.checker?.newer == version("2.1"), "though what it says is known from then on")
    }
    do {
        // The window is closed while it goes on.
        let bench = Bench()
        bench.u.start()
        bench.answer(described())
        bench.u.closed()
        expect(bench.u.stage == .downloading(version("2.1")) && bench.u.content == nil, "an update carries on with its window closed")
        bench.u.showAvailable()
        expect(bench.u.content == UpdateContent.working(.downloading(version("2.1"))) && bench.u.stage == .downloading(version("2.1")),
               "asked after from the menu, it is shown again")
        bench.u.closed()
        bench.u.start()
        expect(bench.u.content == UpdateContent.working(.downloading(version("2.1"))) && bench.asked.count == 1, "as it is when it is asked for again")
        bench.u.closed()
        bench.deliver(payload)
        expect(bench.u.content == nil && bench.u.stage == .installing(version("2.1")), "it stays out of sight from one step to the next")
        bench.judge(nil)
        expect(bench.installer.restarts == 1, "and starts the new version all the same")

        let failing = Bench()
        failing.u.start()
        failing.u.closed()
        failing.answer(nil)
        expect(failing.u.content == UpdateContent.failed(.noAnswer, current: "2.0"), "but if it fails, the window comes back to say so")
        failing.u.closed()
        expect(failing.u.stage == .idle && failing.u.content == nil, "and closing that is the end of it")
        failing.u.start()
        expect(failing.u.content == UpdateContent.working(.looking), "the next one is in sight again")
        failing.u.closed()
        failing.answer(described(files: [Any]()))
        expect(failing.u.content == UpdateContent.failed(.noImage, current: "2.0"), "and says so if it fails in its turn")
        failing.u.start()
        failing.answer(described())
        expect(failing.u.content == UpdateContent.working(.downloading(version("2.1"))) && failing.fetched.count == 1,
               "as is one begun straight from a window that says so")
    }
    do {
        // A copy that cannot be replaced.
        let bench = Bench()
        bench.installer.obstacle = .unwritable
        bench.preferences.availableVersion = "2.1"
        expect(!bench.u.isOffered, "a copy with something in its way does not offer to update itself")
        bench.u.start()
        expect(bench.u.stage == .idle && bench.asked.isEmpty && bench.changes == 1, "asked to all the same, it looks for nothing")
        expect(bench.u.content == UpdateContent.available(version("2.1"), current: "2.0", notes: nil, installs: true, obstacle: .unwritable),
               "and the window says what is in its way")
        let failed = Bench()
        failed.preferences.availableVersion = "2.1"
        failed.u.start()
        failed.answer(nil)
        failed.installer.obstacle = .unsigned
        failed.u.start()
        expect(failed.u.stage == .idle && failed.u.content?.buttons == [page, later], "also after an update that failed")
    }

    // MARK: A newer version, shown

    do {
        let bench = Bench()
        bench.u.showAvailable()
        expect(bench.u.content == nil && bench.changes == 1, "with nothing newer known there is nothing to show")
        bench.checker?.check { _ in }
        bench.answer(described())
        bench.u.showAvailable()
        expect(bench.u.topic == .available
            && bench.u.content == UpdateContent.available(version("2.1"), current: "2.0", notes: "## New\n- Things", installs: true, obstacle: nil),
               "a newer version that a look has found is shown with what is new in it")
        bench.u.act(.close)
        expect(bench.u.content == nil && bench.u.topic == .nothing, "until the person has seen enough")
        bench.u.showAvailable()
        bench.u.closed()
        expect(bench.u.content == nil && bench.u.topic == .nothing, "or closes the window")

        let byHand = Bench(downloads: nil)
        byHand.preferences.availableVersion = "2.1"
        byHand.u.showAvailable()
        expect(byHand.u.content == UpdateContent.available(version("2.1"), current: "2.0", notes: nil, installs: false, obstacle: nil),
               "a copy that fetches no updates sends the person to the page")
        byHand.u.act(.showPage)
        expect(byHand.pages == 1 && byHand.u.content == nil, "which closes the window")

        // The person asks for a look of their own.
        let aside = Bench()
        aside.u.setAside()
        expect(aside.u.stage == .idle && aside.changes == 0, "with no update that failed there is nothing to put away")
        aside.u.start()
        aside.u.setAside()
        expect(aside.u.stage == .looking && aside.changes == 1 && aside.u.content == UpdateContent.working(.looking),
               "nor is one that is under way put away")
        aside.answer(nil)
        expect(aside.u.content == UpdateContent.failed(.noAnswer, current: "2.0"), "one that failed says so")
        aside.u.setAside()
        expect(aside.u.stage == .idle && aside.u.content == nil && aside.u.topic == .nothing && aside.changes == 3,
               "until the person turns to a look of their own, which is what they are told of next")
        // Also when the window had a newer version to offer before that.
        let offered = Bench()
        offered.preferences.availableVersion = "2.1"
        offered.u.showAvailable()
        offered.u.start()
        offered.answer(nil)
        expect(offered.u.content == UpdateContent.failed(.noAnswer, current: "2.0"),
               "an update that failed from the window that offered it says so there")
        offered.u.setAside()
        expect(offered.u.stage == .idle && offered.u.topic == .nothing && offered.u.content == nil,
               "and put away, leaves the window with nothing to say, not with the offer, until the look has its answer")

        let after = Bench()
        after.preferences.availableVersion = "2.1"
        after.u.start()
        after.answer(nil)
        after.u.showAvailable()
        expect(after.u.stage == .idle && after.u.content?.heading == "Doc Lock 2.1 is available", "asked after from the menu, an update that failed gives way to what is known")
    }

    // MARK: The first start of a new version

    do {
        let bench = Bench()
        bench.u.arrive()
        expect(bench.u.content == nil && bench.changes == 0 && bench.preferences.lastRunVersion == "2.0",
               "the first start ever says nothing, and notes the version")
        bench.u.arrive()
        expect(bench.u.content == nil && bench.changes == 0, "nor does the next start of the same version")

        let updated = Bench(current: "2.1")
        updated.preferences.lastRunVersion = "2.0"
        updated.u.arrive()
        expect(updated.u.topic == .updated(version("2.1")) && updated.changes == 1
            && updated.u.content == UpdateContent.updated(to: version("2.1"), hasNotes: false),
               "the first start of a newer version says that Doc Lock was updated, and to which")
        expect(updated.preferences.lastRunVersion == "2.1", "and notes it, so as to say so once")
        updated.u.act(.showPage)
        expect(updated.pages == 1 && updated.u.content == nil, "what is new in it, when that is not known, is on the page")

        let known = Bench(current: "2.1")
        known.preferences.lastRunVersion = "2.0"
        known.preferences.releaseNotes = SavedNotes(version: "2.1", text: "- Faster")
        known.u.arrive()
        expect(known.u.content == UpdateContent.updated(to: version("2.1"), hasNotes: true), "when it is known, the window can show it")
        known.u.act(.showNotes)
        expect(known.u.topic == .notes(version("2.1"), "- Faster") && known.u.content == UpdateContent.notes("- Faster", of: version("2.1"))
            && known.pages == 0, "and does, in place of what it said before")
        known.preferences.releaseNotes = SavedNotes(version: "2.2", text: "- Faster still")
        expect(known.u.content == UpdateContent.notes("- Faster", of: version("2.1")),
               "what the person is reading stays, whatever is learned of another version meanwhile")
        known.preferences.releaseNotes = nil
        expect(known.u.content == UpdateContent.notes("- Faster", of: version("2.1")), "or forgotten of this one")
        let changes = known.changes
        known.u.act(.showNotes)
        expect(known.changes == changes && known.u.topic == .notes(version("2.1"), "- Faster"), "there is nothing more to show from there")
        known.u.act(.close)
        expect(known.u.content == nil && known.u.topic == .nothing, "but to close it")
        known.u.act(.showNotes)
        expect(known.u.content == nil && known.changes == changes + 1, "nor with the window closed")

        // What is new in it is forgotten while the window is open, for what
        // is new in a later version.
        let forgotten = Bench(current: "2.1")
        forgotten.preferences.lastRunVersion = "2.0"
        forgotten.preferences.releaseNotes = SavedNotes(version: "2.1", text: "- Faster")
        forgotten.u.arrive()
        expect(forgotten.u.content?.buttons.last?.action == .showNotes, "the window offers to show what is new")
        forgotten.preferences.releaseNotes = SavedNotes(version: "2.2", text: "- Faster still")
        forgotten.u.act(.showNotes)
        expect(forgotten.pages == 1 && forgotten.u.content == nil && forgotten.u.topic == .nothing,
               "a button that was to show what is no longer known opens the page, and the window has said what it had to")
    }
    do {
        // Which starts are the first of a newer version.
        func arrival(last: String?, chosen: String? = nil, current: String? = "2.0") -> (Version?, String?) {
            let bench = Bench(current: current, chosen: chosen)
            bench.preferences.lastRunVersion = last
            return (bench.checker?.arrival(), bench.preferences.lastRunVersion)
        }
        expect(arrival(last: "1.9") == (version("2.0"), "2.0") && arrival(last: "1.9.9.9") == (version("2.0"), "2.0"),
               "a start after an older version ran is the first of a newer one")
        expect(arrival(last: "2.0") == (nil, "2.0") && arrival(last: "2.0.0") == (nil, "2.0"), "a start after the same version is not")
        expect(arrival(last: "2.1") == (nil, "2.0"), "nor one after a newer version, which is noted all the same")
        expect(arrival(last: nil) == (nil, "2.0"), "nor the first start there ever was")
        expect(arrival(last: nil, chosen: "uuid-1") == (version("2.0"), "2.0"),
               "a Mac where a display was chosen has run an earlier version, which kept no note of itself")
        expect(arrival(last: "nonsense", chosen: "uuid-1") == (version("2.0"), "2.0") && arrival(last: "nonsense") == (nil, "2.0"),
               "a note that cannot be read is no note")
        expect(arrival(last: "1.9", current: nil) == (nil, "1.9"), "and a copy that does not know its own version says nothing and notes nothing")
        // A first start chooses a display as soon as it finds the Dock,
        // which may be before it asks whether it is an update.
        let fresh = Bench()
        fresh.preferences.anchorUUID = "uuid-1"
        fresh.u.arrive()
        expect(fresh.u.content == nil && fresh.changes == 0 && fresh.preferences.lastRunVersion == "2.0",
               "a display chosen since Doc Lock started does not make its first start an update")
    }

    // MARK: What a look leaves behind

    do {
        let bench = Bench()
        expect(bench.checker?.latest == nil && bench.checker?.notes(for: version("2.1")) == nil, "before any look nothing is known of the newest release")
        bench.checker?.check { _ in }
        bench.answer(described())
        expect(bench.checker?.latest?.version == version("2.1") && bench.checker?.latest?.image != nil, "a look leaves the newest release as it was described")
        expect(bench.preferences.releaseNotes == SavedNotes(version: "2.1", text: "## New\n- Things"), "and what was written about it")
        expect(bench.checker?.notes(for: version("2.1.0")) == "## New\n- Things" && bench.checker?.notes(for: version("2.0")) == nil,
               "which is what is new in that version, and in no other")

        bench.checker?.check { _ in }
        bench.answer(described(tag: "v2.0", body: "Older news"))
        expect(bench.checker?.notes(for: version("2.0")) == "Older news" && bench.checker?.latest?.version == version("2.0"),
               "what is new in the version that is running is kept as well, when that is the newest")
        bench.checker?.check { _ in }
        bench.answer(described(tag: "v2.2", body: "Not yet", ["draft": true]))
        expect(bench.checker?.notes(for: version("2.2")) == nil && bench.checker?.notes(for: version("2.0")) == "Older news"
            && bench.checker?.latest?.isFinished == false, "what is written about a release that is not finished is not")
        bench.checker?.check { _ in }
        bench.answer(nil)
        expect(bench.checker?.latest == nil && bench.checker?.notes(for: version("2.0")) == "Older news",
               "a look that fails leaves no release, and what was kept before")
        bench.checker?.check { _ in }
        bench.answer(described(tag: "v2.0", body: " \n\t\n"))
        expect(bench.checker?.notes(for: version("2.0")) == nil && bench.preferences.releaseNotes?.version == "2.0", "nothing but blank is nothing new")
        bench.checker?.check { _ in }
        bench.answer(described(tag: "v2.0", body: " \n x"))
        expect(bench.checker?.notes(for: version("2.0")) == " \n x", "anything more than blank is")
    }
}
