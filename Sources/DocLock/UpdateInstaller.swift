// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Security

/// What a disk image, and the app in it, are held to before the app is put
/// in the place of the one that is running.
protocol UpdateTrust {
    /// What the disk image's signature has to be, in the language of code
    /// signing.
    var imageRequirement: String { get }
    /// And the signature of the app in it.
    var appRequirement: String { get }
    /// Whether macOS itself would let the person open the disk image.
    func accepts(image: URL) -> Bool
}

/// The trust Doc Lock goes by: an update has to be signed with the Developer
/// ID of the team that signed the copy that is running, and to have been
/// notarized by Apple.
struct DeveloperTrust: UpdateTrust {
    /// A file nobody signed, which every Mac has and which does not change.
    /// Gatekeeper is asked about it to learn whether it refuses anything.
    static let unsigned = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")

    let imageRequirement: String
    let appRequirement: String
    /// Whether macOS itself would let the person open a file. Only ever
    /// something else than Gatekeeper where this trust is itself tried.
    var assess: (URL) -> Bool = DeveloperTrust.gatekeeper

    /// What an update of the copy that is running is held to. Nil if that
    /// copy is not itself signed with a certificate Apple issued to a team,
    /// as one signed with no identity is not: there is then no developer to
    /// tell a genuine update by. A certificate for development will do for
    /// the copy that asks. Nothing but a Developer ID will for the update.
    static func ofRunningCopy(identifier: String?) -> DeveloperTrust? {
        var running: SecCode?
        var signed: SecStaticCode?
        var facts: CFDictionary?
        guard let identifier, SecCodeCopySelf([], &running) == errSecSuccess, let running,
              SecCodeCopyStaticCode(running, [], &signed) == errSecSuccess, let signed,
              SecCodeCopySigningInformation(signed, SecCSFlags(rawValue: kSecCSSigningInformation), &facts) == errSecSuccess,
              let team = (facts as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
              let image = Signing.requirement(team: team),
              let app = Signing.requirement(team: team, identifier: identifier),
              // The team is this copy's own word for it. It counts only if
              // the signature that says so is whole, and a certificate of
              // Apple's for that team is behind it.
              let own = Signing.byTeam(team, identifier: identifier).flatMap(UpdateInstaller.requirement),
              SecCodeCheckValidity(running, [], own) == errSecSuccess else { return nil }
        return DeveloperTrust(imageRequirement: image, appRequirement: app)
    }

    /// Gatekeeper's verdict, which for a disk image off the internet means
    /// that Apple has notarized it and has not taken that back. build.sh
    /// asks the same of an image before it calls it ready to give away.
    ///
    /// Its yes says that much only while it refuses anything at all. Turned
    /// off, it has no objection to whatever it is shown. The image then has
    /// to be notarized by what its own signature and macOS's record of
    /// Apple's tickets say, which is asked without Gatekeeper.
    func accepts(image: URL) -> Bool {
        guard assess(image) else { return false }
        return !assess(Self.unsigned) || UpdateInstaller.isSigned(image, meeting: "notarized", flags: UpdateInstaller.thorough)
    }

    /// What Gatekeeper says to opening `file`.
    static func gatekeeper(_ file: URL) -> Bool {
        UpdateInstaller.run("/usr/sbin/spctl", ["--assess", "--type", "open", "--context", "context:primary-signature", file.path])
    }
}

/// Puts a newer Doc Lock in the place of the one that is running. When, and
/// with which disk image, is decided in Updater.swift.
///
/// Nothing in the image is opened until the image is known to be signed by
/// this copy's developer and accepted by macOS. The app in it is then held
/// to the same, has to be the version that was asked for and one this Mac
/// can run, and is checked once more as the copy that is about to be put in
/// place. The old copy stays where it is until the new one changes places
/// with it, in one step where the disk can do that.
final class UpdateInstaller: UpdateInstalling {
    /// How putting a new app in the place of the old one came out.
    enum Exchange: Equatable {
        /// The new one is in place.
        case done
        /// The old one is, as it was.
        case unchanged
        /// Neither is. The old one was moved aside, the new one could not
        /// take its place, and the old one could not be put back: it is
        /// still where it was moved to.
        case astray
    }

    /// What the app is called on the disk image. build.sh puts it there.
    static let appName = "Doc Lock.app"
    /// How long a program of macOS's that is asked for help may take, in
    /// seconds.
    static let patience: TimeInterval = 120
    /// Every part of the app, for every kind of Mac, and nothing in it that
    /// a signature does not cover.
    static let thorough = kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate
    /// Waits for the copy that is running to end, for half a minute at most,
    /// and starts the one that is in its place. Until the old one has gone,
    /// macOS would only bring it forward.
    static let waitThenOpen = "n=0; while /bin/kill -0 \"$1\" 2>/dev/null && [ \"$n\" -lt 150 ]; do /bin/sleep 0.2; n=$((n+1)); done; "
        + "exec /usr/bin/open \"$2\""

    /// Where the copy that is running is.
    private let bundle: URL
    private let identifier: String?
    /// What an update is held to. Nil if this copy cannot tell a genuine
    /// one. Found out once: it does not change while Doc Lock runs.
    private let trust: UpdateTrust?
    /// Ends this copy.
    private let quit: () -> Void
    /// Copies the app from the disk image to where it is checked a last
    /// time.
    private let copy: (URL, URL) throws -> Void
    /// Puts the copy that was checked in the place of the one that is
    /// running.
    private let exchange: (URL, URL) -> Exchange
    private let queue = DispatchQueue(label: "com.bytealliance.DocLock.update", qos: .userInitiated)

    /// - Parameters:
    ///   - copy: Copies an app from one place to another. Only ever
    ///     something else than the default where the installer itself is
    ///     tried, to see what it makes of a copy that went wrong.
    ///   - exchange: Puts a new app in the place of an old one. Likewise
    ///     only ever something else where the installer is tried, to see
    ///     what it makes of an app that could not be put in place.
    init(bundle: URL, identifier: String?, trust: UpdateTrust?, quit: @escaping () -> Void,
         copy: @escaping (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) },
         exchange: @escaping (URL, URL) -> Exchange = { UpdateInstaller.exchange($0, with: $1) }) {
        self.bundle = bundle
        self.identifier = identifier
        self.trust = trust
        self.quit = quit
        self.copy = copy
        self.exchange = exchange
    }

    var obstacle: UpdateObstacle? {
        let files = FileManager.default
        let folder = bundle.deletingLastPathComponent().path
        // To change places with another, an app has to be something this
        // person may take out of its folder, and may write to itself.
        return UpdateObstacle.found(signed: trust != nil,
                                    writable: files.isWritableFile(atPath: folder) && files.isDeletableFile(atPath: bundle.path)
                                        && files.isWritableFile(atPath: bundle.path))
    }

    func install(_ image: Data, version: Version, completion: @escaping (UpdateFailure?) -> Void) {
        queue.async { [self] in
            let failure = place(image, version: version)
            DispatchQueue.main.async { completion(failure) }
        }
    }

    func restart() {
        let waiter = Process()
        waiter.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The path is handed over as it is, and is not read as part of what
        // the shell is to do.
        waiter.arguments = ["-c", Self.waitThenOpen, "sh", String(ProcessInfo.processInfo.processIdentifier), bundle.path]
        waiter.environment = Self.environment
        waiter.standardInput = FileHandle.nullDevice
        waiter.standardOutput = FileHandle.nullDevice
        waiter.standardError = FileHandle.nullDevice
        try? waiter.run()
        quit()
    }

    /// Checks the disk image and what is in it, and puts that in place.
    /// Says what went wrong, or nil. Takes a few seconds, and is not for
    /// the main thread.
    private func place(_ image: Data, version: Version) -> UpdateFailure? {
        guard let trust, let identifier else { return .signature }
        let files = FileManager.default
        // A folder of this person's own, on the disk the app is on, so
        // that the new copy can change places with the old one.
        guard let work = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundle, create: true)
        else { return .place }
        // Cleared away afterwards, unless the old copy has ended up in it.
        var holdsOldCopy = false
        defer { if !holdsOldCopy { try? files.removeItem(at: work) } }
        let file = work.appendingPathComponent("DocLock.dmg")
        let mount = work.appendingPathComponent("image", isDirectory: true)
        let staged = work.appendingPathComponent(Self.appName, isDirectory: true)
        do {
            try image.write(to: file, options: .withoutOverwriting)
            try files.createDirectory(at: mount, withIntermediateDirectories: false)
        } catch {
            return .place
        }

        // The image first. Nothing in it is opened until it is known to be
        // the developer's, and macOS would open it too. All of the file has
        // to be what was signed: one that begins as a signed program and
        // ends as a disk image is the first to whoever reads its signature
        // and the second to whoever opens it.
        guard Self.isSigned(file, meeting: trust.imageRequirement, flags: Self.thorough), trust.accepts(image: file) else { return .signature }
        guard Self.attach(file, at: mount) else { return .place }
        defer { Self.detach(mount) }

        /// What is wrong with the app at `app`, if it is not the
        /// developer's, not the version that was asked for, or nothing
        /// this Mac can run.
        func fault(of app: URL) -> UpdateFailure? {
            guard Self.isSigned(app, meeting: trust.appRequirement, flags: Self.thorough) else { return .signature }
            let described = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
            guard UpdateCheck.holds(described, version: version, identifier: identifier) else { return .contents }
            // Put in place, one that cannot run here would be the end of
            // Doc Lock on this Mac: the old copy gone, the new one refused.
            return Self.system.map { UpdateCheck.runs(described, on: $0) } == true && Self.runsHere(app) ? nil : .unfit
        }

        // The app itself, and not something that points somewhere else.
        let found = mount.appendingPathComponent(Self.appName, isDirectory: true)
        guard let kind = try? found.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              kind.isDirectory == true, kind.isSymbolicLink == false else { return .contents }
        if let fault = fault(of: found) { return fault }

        do {
            try copy(found, staged)
        } catch {
            return .place
        }
        // What is put in place is what was checked: the copy, checked again
        // in full.
        if let fault = fault(of: staged) { return fault }
        switch exchange(staged, bundle) {
        case .done:
            return nil
        case .unchanged:
            return .place
        case .astray:
            // The only copy there is left is in the folder that would be
            // cleared away now.
            holdsOldCopy = true
            return .displaced
        }
    }

    // MARK: - This Mac

    /// The macOS that is running, as a version number.
    static var system: Version? {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return Version("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)")
    }

    /// The kind of processor this copy was built for and is running as.
    #if arch(arm64)
    static let architecture = NSBundleExecutableArchitectureARM64
    #else
    static let architecture = NSBundleExecutableArchitectureX86_64
    #endif

    /// Whether the app at `app` has a program in it for this kind of Mac.
    static func runsHere(_ app: URL) -> Bool {
        Bundle(url: app)?.executableArchitectures?.contains { $0.intValue == architecture } == true
    }

    // MARK: - Signatures

    /// A requirement as macOS takes it, or nil if it cannot be read as one.
    static func requirement(_ text: String) -> SecRequirement? {
        var requirement: SecRequirement?
        return SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess ? requirement : nil
    }

    /// Whether what is at `url`, an app or a disk image, has a signature
    /// that holds for all of it and meets the requirement `text`.
    static func isSigned(_ url: URL, meeting text: String, flags: UInt32) -> Bool {
        var code: SecStaticCode?
        guard let requirement = requirement(text),
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidityWithErrors(code, SecCSFlags(rawValue: flags), requirement, nil) == errSecSuccess
    }

    // MARK: - Disk images

    /// Opens a disk image at `mount`, to be read only and out of the
    /// person's sight.
    static func attach(_ image: URL, at mount: URL) -> Bool {
        // hdiutil is on every macOS Doc Lock runs on, and on its way out of
        // the newest, which has diskutil do this.
        run("/usr/bin/hdiutil", ["attach", image.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path])
            || run("/usr/sbin/diskutil", ["image", "attach", "--mountOptions", "nobrowse", "--readOnly", "--mountPoint", mount.path,
                                          image.path])
    }

    @discardableResult
    static func detach(_ mount: URL) -> Bool {
        run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) || run("/usr/sbin/diskutil", ["eject", mount.path])
    }

    // MARK: - Files

    /// Puts `new` where `old` is and `old` where `new` was, in one step if
    /// the disk can do that. If not, the old one is moved out of the way,
    /// next to the new one, and the new one in, and the old one back should
    /// that fail.
    ///
    /// - Parameters:
    ///   - swap: Has two things change places in one step, and says
    ///     whether they did.
    ///   - move: Moves something from one place to another. Like `swap`,
    ///     only ever something else than the default where this is itself
    ///     tried, to see what comes of a step that fails.
    static func exchange(_ new: URL, with old: URL,
                         swap: (URL, URL) -> Bool = { renamex_np($0.path, $1.path, UInt32(RENAME_SWAP)) == 0 },
                         move: (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }) -> Exchange {
        if swap(new, old) { return .done }
        let aside = new.deletingLastPathComponent().appendingPathComponent("replaced", isDirectory: true)
        do {
            try move(old, aside)
        } catch {
            return .unchanged
        }
        do {
            try move(new, old)
            return .done
        } catch {
            do {
                try move(aside, old)
                return .unchanged
            } catch {
                return .astray
            }
        }
    }

    // MARK: - Programs

    /// All that a program that is asked for help is told of its
    /// surroundings.
    static let environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]

    /// Runs a program of macOS's own and says whether it ended well. What
    /// it prints goes nowhere. One that takes too long is stopped.
    static func run(_ program: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        let watchdog = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + patience, execute: watchdog)
        process.waitUntilExit()
        watchdog.cancel()
        return process.terminationReason == .exit && process.terminationStatus == 0
    }
}
