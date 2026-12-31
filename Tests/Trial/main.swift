// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tries the installer of updates itself, which the other tests leave alone:
// UpdateInstaller.swift, with real signatures, real disk images and a real
// folder to install into. Scripts/update-trial.sh makes those, all of them
// made up and signed with no identity, in the folder given here as the first
// argument, and runs this. The second argument is a folder on a disk that
// cannot exchange two things in one step.
//
// Besides those folders the installer uses the one it always works in, which
// macOS gives it among this user's temporary files, and clears it away. No
// window is opened, nothing is fetched, nothing is started, and Doc Lock
// itself is not replaced. What cannot be tried this way is the trust Doc
// Lock really goes by, a Developer ID and Apple's notarization, since
// nothing here has either: only that it refuses what has neither.

import Foundation

/// The trust these made-up apps and images can meet: who they say they are,
/// with no certificate behind it.
struct TrialTrust: UpdateTrust {
    var imageRequirement = "identifier \"trial-image\""
    var appRequirement = "identifier \"com.example.trial\""
    var accepted = true

    func accepts(image: URL) -> Bool { accepted }
}

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let installed = root.appendingPathComponent("Applications/Doc Lock.app")
let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
let whole = "identifier \"com.example.trial\""
var checks = 0
var failures = 0
var quits = 0

func expect(_ condition: Bool, _ message: String) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL: \(message)")
    }
}

/// The version of the app at `url`, as it says itself.
func version(at url: URL) -> String {
    let said = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
    return said?["CFBundleShortVersionString"] as? String ?? "none"
}

/// How many of the installer's disk images are open.
func attached() -> Int {
    let pipe = Pipe()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
    process.arguments = ["info"]
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try? process.run()
    let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return said.components(separatedBy: "\n").filter { $0.contains("DocLock.dmg") }.count
}

/// Copies an app as the installer does when nothing is made to go wrong.
func faithfully(_ from: URL, _ to: URL) throws {
    try FileManager.default.copyItem(at: from, to: to)
}

/// A file that begins as `program`, a signed program, and ends as `image`,
/// a disk image, set right so that it still opens as that image: where its
/// parts are is written in its last 512 bytes, counted from the start of
/// the file, which the program has moved.
func joined(_ program: Data, _ image: Data) -> Data? {
    var image = Data(image)
    let trailer = image.count - 512
    guard trailer >= 0, image[trailer..<trailer + 4] == Data("koly".utf8) else { return nil }
    // The image itself, what describes it, and its signature if it has one.
    for field in [24, 216, 232] {
        let at = trailer + field
        let value = image[at..<at + 8].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        if field == 232, value == 0 { continue }
        let moved = value + UInt64(program.count)
        for byte in 0..<8 { image[at + byte] = UInt8(truncatingIfNeeded: moved >> UInt64(8 * (7 - byte))) }
    }
    return program + image
}

/// Has the installer put the image called `name` in place as version
/// `wanted`, and says how that came out.
func install(_ name: String, as wanted: String, trust: UpdateTrust? = TrialTrust(),
             copy: ((URL, URL) throws -> Void)? = nil,
             exchange: @escaping (URL, URL) -> UpdateInstaller.Exchange = { UpdateInstaller.exchange($0, with: $1) }) -> UpdateFailure? {
    // Unless something is to go wrong with it, the app is copied as the
    // installer copies one by itself.
    let installer = copy.map {
        UpdateInstaller(bundle: installed, identifier: "com.example.trial", trust: trust, quit: { quits += 1 }, copy: $0, exchange: exchange)
    } ?? UpdateInstaller(bundle: installed, identifier: "com.example.trial", trust: trust, quit: { quits += 1 }, exchange: exchange)
    guard let image = try? Data(contentsOf: root.appendingPathComponent(name)), let version = Version(wanted) else {
        expect(false, "\(name) should be there to try")
        return nil
    }
    var verdict: UpdateFailure??
    installer.install(image, version: version) { verdict = .some($0) }
    while verdict == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    return verdict ?? nil
}

// MARK: Signatures

expect(DeveloperTrust.ofRunningCopy(identifier: "com.example.trial") == nil,
       "a copy that no team signed, as nobody signed this trial, can tell no update")
expect(Signing.requirement(team: "ABCDE12345", identifier: "com.bytealliance.DocLock").flatMap(UpdateInstaller.requirement) != nil,
       "what a signature has to be is written in the language macOS reads")
expect(UpdateInstaller.requirement("anchor apple generic and and") == nil, "which nonsense is not")
expect(Signing.byTeam("ABCDE12345", identifier: "com.bytealliance.DocLock").flatMap(UpdateInstaller.requirement) != nil,
       "what the copy that asks has to be signed as is written in it too")
expect(!UpdateInstaller.isSigned(calculator, meeting: Signing.byTeam("ABCDE12345", identifier: "com.apple.calculator") ?? "", flags: 0),
       "and an app of Apple's own, which no team signed, does not meet it")
expect(UpdateInstaller.isSigned(calculator, meeting: "anchor apple", flags: UpdateInstaller.thorough),
       "an app of Apple's meets the requirement of being Apple's")
expect(!UpdateInstaller.isSigned(calculator, meeting: Signing.requirement(team: "ABCDE12345") ?? "", flags: UpdateInstaller.thorough),
       "and not that of being signed with some team's Developer ID")
expect(!DeveloperTrust(imageRequirement: "", appRequirement: "").accepts(image: root.appendingPathComponent("good.dmg")),
       "macOS will not have a disk image that nobody notarized")
expect(DeveloperTrust(imageRequirement: "", appRequirement: "").accepts(image: URL(fileURLWithPath: "/bin/ls")),
       "and it is asked in a way it understands: it will have something of Apple's own")
expect(DeveloperTrust.gatekeeper(URL(fileURLWithPath: "/bin/ls")) && !DeveloperTrust.gatekeeper(DeveloperTrust.unsigned),
       "Gatekeeper, which has to be turned on for this trial, refuses a file nobody signed")
// A Gatekeeper that is turned off has no objection to anything.
let good = root.appendingPathComponent("good.dmg")
var asked: [URL] = []
let off = DeveloperTrust(imageRequirement: "", appRequirement: "", assess: { asked.append($0); return true })
expect(!off.accepts(image: good) && asked == [good, DeveloperTrust.unsigned],
       "with a Gatekeeper that says yes to a file nobody signed, a disk image nobody notarized is refused all the same")
expect(UpdateInstaller.requirement("notarized") != nil && !UpdateInstaller.isSigned(good, meeting: "notarized", flags: 0)
        && UpdateInstaller.isSigned(good, meeting: "identifier \"trial-image\"", flags: UpdateInstaller.thorough),
       "by a rule that can be asked of a signature, and that a signed image nobody notarized does not meet")
asked = []
let on = DeveloperTrust(imageRequirement: "", appRequirement: "", assess: { asked.append($0); return $0 != DeveloperTrust.unsigned })
expect(on.accepts(image: good) && asked == [good, DeveloperTrust.unsigned], "one that can say no is taken at its word when it says yes")
asked = []
let never = DeveloperTrust(imageRequirement: "", appRequirement: "", assess: { asked.append($0); return false })
expect(!never.accepts(image: good) && asked == [good], "and at its word when it says no, without being asked more")

// MARK: What stands in the way

expect(UpdateInstaller(bundle: installed, identifier: "com.example.trial", trust: TrialTrust(), quit: {}).obstacle == nil,
       "a copy that can tell an update, where it can be replaced, has nothing in its way")
expect(UpdateInstaller(bundle: installed, identifier: "com.example.trial", trust: nil, quit: {}).obstacle == .unsigned,
       "one that cannot tell an update has")
expect(UpdateInstaller(bundle: calculator, identifier: "com.apple.calculator", trust: TrialTrust(), quit: {}).obstacle == .unwritable,
       "and so has one where this person cannot write")
// In a folder this person can write to, an app they cannot write to itself.
let locked = root.appendingPathComponent("locked/Doc Lock.app")
try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
let lockedObstacle = UpdateInstaller(bundle: locked, identifier: "com.example.trial", trust: TrialTrust(), quit: {}).obstacle
try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
expect(lockedObstacle == .unwritable, "or one they may not write to, wherever it is: \(String(describing: lockedObstacle))")
expect(UpdateInstaller(bundle: locked, identifier: "com.example.trial", trust: TrialTrust(), quit: {}).obstacle == nil,
       "which is all that was in its way")

// MARK: Images that are refused

expect(version(at: installed) == "1.0", "the trial starts with version 1.0 in place")
expect(install("unsigned.dmg", as: "2.0") == .signature, "an image nobody signed is refused")
expect(install("good.dmg", as: "2.0", trust: TrialTrust(imageRequirement: "identifier \"another\"")) == .signature,
       "and one signed as something else")
expect(install("good.dmg", as: "2.0", trust: TrialTrust(accepted: false)) == .signature, "and one macOS would not open")
expect(install("good.dmg", as: "2.0", trust: nil) == .signature, "with no trust to go by, nothing is taken")
expect(install("tampered.dmg", as: "2.0") == .signature, "an app that was changed after it was signed is refused")
// These two pass for signed if a signature is only glanced at.
let glance = "identifier \"com.example.trial\""
for (name, what) in [("rooted", "something put beside what was signed"), ("slice", "the program for the other kind of Mac changed")] {
    let app = root.appendingPathComponent("\(name)/Doc Lock.app")
    expect(UpdateInstaller.isSigned(app, meeting: glance, flags: 0) && !UpdateInstaller.isSigned(app, meeting: glance, flags: UpdateInstaller.thorough),
           "an app with \(what) passes a glance at its signature, and not a thorough look")
    expect(install("\(name).dmg", as: "2.0") == .signature, "and is refused")
}
// A signed program with a disk image nobody signed after it.
let program = (try? Data(contentsOf: root.appendingPathComponent("program"))) ?? Data()
let unsigned = (try? Data(contentsOf: root.appendingPathComponent("unsigned.dmg"))) ?? Data()
let both = root.appendingPathComponent("both.dmg")
try? joined(program, unsigned)?.write(to: both)
let image = "identifier \"trial-image\""
expect(UpdateInstaller.isSigned(both, meeting: image, flags: 0) && !UpdateInstaller.isSigned(both, meeting: image, flags: UpdateInstaller.thorough),
       "a signed program with an unsigned disk image after it passes a glance for signed, and not a thorough look")
expect(install("both.dmg", as: "2.0") == .signature, "and is refused before anything in it is opened")
// What this Mac cannot run.
expect(install("future.dmg", as: "2.0") == .unfit, "an app that needs a macOS this Mac has not got is refused")
expect(install("foreign.dmg", as: "2.0") == .unfit, "and one for the other kind of Mac alone")
// A copy that went wrong between the disk image and its place.
let spoiled = install("good.dmg", as: "2.0", copy: { from, to in
    try faithfully(from, to)
    try Data("Changed on the way".utf8).write(to: to.appendingPathComponent("Contents/Resources/note.txt"))
})
expect(spoiled == .signature, "a copy that is not what was on the disk image is refused: \(String(describing: spoiled))")
let swapped = install("good.dmg", as: "2.0", copy: { _, to in
    try faithfully(root.appendingPathComponent("old/Doc Lock.app"), to)
})
expect(swapped == .contents, "and so is a copy that is another version, however well signed: \(String(describing: swapped))")
let failing = install("good.dmg", as: "2.0", copy: { _, _ in throw CocoaError(.fileWriteNoPermission) })
expect(failing == .place, "and one that could not be made: \(String(describing: failing))")
expect(install("other.dmg", as: "2.0") == .signature, "and another app altogether")
expect(install("link.dmg", as: "2.0") == .contents, "and one that only points somewhere else")
expect(install("empty.dmg", as: "2.0") == .contents, "and an image with no app in it")
expect(install("old.dmg", as: "2.0") == .contents, "an older version passed off as a newer one is refused")
expect(install("good.dmg", as: "2.1") == .contents, "and the right image asked for as another version")
var torn = (try? Data(contentsOf: root.appendingPathComponent("good.dmg"))) ?? Data()
if !torn.isEmpty { torn[torn.count / 2] ^= 0xFF }
try? torn.write(to: root.appendingPathComponent("torn.dmg"))
expect(install("torn.dmg", as: "2.0") == .signature, "an image with one byte of it changed is refused")
expect(version(at: installed) == "1.0" && UpdateInstaller.isSigned(installed, meeting: whole, flags: UpdateInstaller.thorough),
       "after all of which the copy in place is the one that was, untouched")
expect(attached() == 0, "and no image is left open")

// MARK: An image that cannot be put in place

// Everything about it in order, and no putting it where the old copy is.
var offered: [(new: URL, old: URL)] = []
let refused = install("good.dmg", as: "2.0", exchange: { new, old in
    offered.append((new, old))
    return .unchanged
})
expect(refused == .place, "an app that could not be put in place is said to be that: \(String(describing: refused))")
expect(offered.count == 1 && offered.first?.old == installed && offered.first.map { $0.new.lastPathComponent } == "Doc Lock.app",
       "having been offered once, checked, for the place of the copy that is there")
expect(offered.first.map { !FileManager.default.fileExists(atPath: $0.new.deletingLastPathComponent().path) } == true,
       "and what it was checked in is cleared away")
expect(version(at: installed) == "1.0", "the copy in place being the one that was")
// The old copy moved out of the way, the new one not put in, and the old
// one not put back: it is wherever it was moved to, and nowhere else.
var strandedAt: URL?
let stranded = install("good.dmg", as: "2.0", exchange: { new, old in
    var moves = 0
    return UpdateInstaller.exchange(new, with: old, swap: { _, _ in false }, move: { from, to in
        moves += 1
        guard moves == 1 else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.moveItem(at: from, to: to)
        strandedAt = to
    })
})
expect(stranded == .displaced, "an old copy that could not be put back is said to be astray: \(String(describing: stranded))")
expect(!FileManager.default.fileExists(atPath: installed.path), "it is not where it was")
expect(strandedAt.map { version(at: $0) } == "1.0", "and is kept where it was moved to, when everything else there would be cleared away")
if let strandedAt {
    // Put back by hand, as the person would have to, and the rest cleared away.
    try? FileManager.default.moveItem(at: strandedAt, to: installed)
    try? FileManager.default.removeItem(at: strandedAt.deletingLastPathComponent())
}
expect(version(at: installed) == "1.0" && UpdateInstaller.isSigned(installed, meeting: whole, flags: UpdateInstaller.thorough),
       "for the trial to go on from, whole")
expect(attached() == 0, "and no image is left open by either")

// MARK: An image that is taken

expect(install("good.dmg", as: "2.0") == nil && version(at: installed) == "2.0", "the right image is put in place")
expect(UpdateInstaller.isSigned(installed, meeting: whole, flags: UpdateInstaller.thorough), "with its signature whole")
let beside = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Applications").path)) ?? []
expect(beside == ["Doc Lock.app"], "nothing is left beside it: \(beside)")
expect(attached() == 0, "and no image is left open")
// An app for both kinds of Mac, as the ones given away are: all of it is
// looked at, and all of it is in order.
expect(install("universal.dmg", as: "2.1") == nil && version(at: installed) == "2.1", "an app for both kinds of Mac is put in place as well")
let kinds = Bundle(url: installed)?.executableArchitectures?.count ?? 0
expect(kinds == 2 && UpdateInstaller.runsHere(installed) && UpdateInstaller.isSigned(installed, meeting: whole, flags: UpdateInstaller.thorough),
       "whole, with the program for each: \(kinds)")
expect(quits == 0, "ending the copy that runs is not the installer's to decide while it installs")

// MARK: Changing places

if CommandLine.arguments.count > 2 {
    let disk = URL(fileURLWithPath: CommandLine.arguments[2])
    for name in ["old", "work/new"] {
        try? FileManager.default.createDirectory(at: disk.appendingPathComponent(name), withIntermediateDirectories: true)
        try? Data(name.utf8).write(to: disk.appendingPathComponent(name).appendingPathComponent("which.txt"))
    }
    let exchanged = UpdateInstaller.exchange(disk.appendingPathComponent("work/new"), with: disk.appendingPathComponent("old"))
    let inPlace = (try? String(contentsOf: disk.appendingPathComponent("old/which.txt"), encoding: .utf8)) ?? "nothing"
    expect(exchanged == .done && inPlace == "work/new", "on a disk that cannot exchange two things in one step, the new one still ends up in place: \(inPlace)")
    expect(!FileManager.default.fileExists(atPath: disk.appendingPathComponent("work/new").path), "and is where it came from no longer")
    expect(FileManager.default.fileExists(atPath: disk.appendingPathComponent("work/replaced/which.txt").path), "with the old one beside where it was")
    expect(UpdateInstaller.exchange(disk.appendingPathComponent("missing"), with: disk.appendingPathComponent("old")) == .unchanged
        && FileManager.default.fileExists(atPath: disk.appendingPathComponent("old/which.txt").path),
           "with nothing to put in its place, what is in place goes back there")
    expect(UpdateInstaller.exchange(disk.appendingPathComponent("work/new"), with: disk.appendingPathComponent("gone")) == .unchanged,
           "and with nothing in place to begin with, nothing is changed")
}
// Every step of that, when the one after it fails.
do {
    let files = FileManager.default
    let bench = root.appendingPathComponent("exchange")
    func lay() -> (new: URL, old: URL) {
        try? files.removeItem(at: bench)
        for name in ["old", "work/new"] {
            try? files.createDirectory(at: bench.appendingPathComponent(name), withIntermediateDirectories: true)
            try? Data(name.utf8).write(to: bench.appendingPathComponent(name).appendingPathComponent("which.txt"))
        }
        return (bench.appendingPathComponent("work/new"), bench.appendingPathComponent("old"))
    }
    func which(_ folder: String) -> String {
        (try? String(contentsOf: bench.appendingPathComponent(folder).appendingPathComponent("which.txt"), encoding: .utf8)) ?? "nothing"
    }
    /// Moves faithfully as often as `allowed`, and then not at all.
    func moving(_ allowed: Int) -> (URL, URL) throws -> Void {
        var moves = 0
        return { from, to in
            moves += 1
            guard moves <= allowed else { throw CocoaError(.fileWriteUnknown) }
            try files.moveItem(at: from, to: to)
        }
    }
    var pair = lay()
    expect(UpdateInstaller.exchange(pair.new, with: pair.old) == .done && which("old") == "work/new" && which("work/new") == "old",
           "on a disk that can, two things change places in one step")
    pair = lay()
    var swaps = 0
    expect(UpdateInstaller.exchange(pair.new, with: pair.old, swap: { _, _ in swaps += 1; return true }, move: moving(0)) == .done && swaps == 1,
           "and nothing is moved after a step that did it")
    expect(UpdateInstaller.exchange(pair.new, with: pair.old, swap: { _, _ in false }, move: moving(0)) == .unchanged
        && which("old") == "old" && which("work/new") == "work/new", "an old one that cannot be moved out of the way stays, and nothing is changed")
    expect(UpdateInstaller.exchange(pair.new, with: pair.old, swap: { _, _ in false }, move: moving(3)) == .done
        && which("old") == "work/new" && which("work/replaced") == "old", "moved out of the way, it makes room for the new one")
    pair = lay()
    var steps: [String] = []
    let back = UpdateInstaller.exchange(pair.new, with: pair.old, swap: { _, _ in false }, move: { from, to in
        steps.append("\(from.lastPathComponent) to \(to.lastPathComponent)")
        guard steps.count != 2 else { throw CocoaError(.fileWriteUnknown) }
        try files.moveItem(at: from, to: to)
    })
    expect(back == .unchanged && which("old") == "old" && which("work/new") == "work/new"
        && steps == ["old to replaced", "new to old", "replaced to old"], "a new one that cannot be put in has the old one put back: \(steps)")
    expect(UpdateInstaller.exchange(pair.new, with: pair.old, swap: { _, _ in false }, move: moving(1)) == .astray
        && which("work/replaced") == "old" && which("work/new") == "work/new" && !files.fileExists(atPath: pair.old.path),
           "and if that cannot be done either, the old one is astray, where it was moved to")
    try? files.removeItem(at: bench)
}

// MARK: Programs of macOS's that are asked for help

expect(UpdateInstaller.run("/usr/bin/true", []) && !UpdateInstaller.run("/usr/bin/false", []), "a program that is asked for help says how it ended")
expect(!UpdateInstaller.run(root.appendingPathComponent("no-such-program").path, []), "and one that is not there did not end well")
do {
    // What is not a disk image is opened by nothing, whichever is asked to.
    let mount = root.appendingPathComponent("nothing-mounted", isDirectory: true)
    try? FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
    expect(!UpdateInstaller.attach(root.appendingPathComponent("empty.swift"), at: mount), "what is no disk image is not opened as one")
    let inside = (try? FileManager.default.contentsOfDirectory(atPath: mount.path)) ?? ["unreadable"]
    expect(inside.isEmpty && attached() == 0, "and nothing is left open for it: \(inside)")
    expect(!UpdateInstaller.detach(mount), "nor is there anything there to close")
}

// MARK: Starting the copy that is in place

do {
    // An app that is not there, so that nothing is started: what waits for
    // this trial to end then finds nothing to open.
    let nowhere = root.appendingPathComponent("nowhere/Doc Lock.app")
    var ended = 0
    UpdateInstaller(bundle: nowhere, identifier: "com.example.trial", trust: TrialTrust(), quit: { ended += 1 }).restart()
    expect(ended == 1, "to start the copy in place, the one that runs is ended, once")
    expect(!FileManager.default.fileExists(atPath: nowhere.path), "and nothing is made where there was no copy")
}

print(failures == 0 ? "All \(checks) checks of the installer passed." : "\(failures) of \(checks) checks of the installer failed.")
exit(failures == 0 ? 0 : 1)
