// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for what can be tried of the layer that talks to macOS without
// touching anything of the person's: the fetcher of updates, with made-up
// answers in place of the network, and what the event tap makes of an event,
// with made-up events that are never posted.
//
// No connection is made, no tap is installed, nothing is posted and the
// pointer is not moved. What is decided about an answer or an event is tested
// elsewhere, as logic. This is about whether the fetcher and the tap do as
// was decided. Scripts/mutate.py leaves this file out, like the view tests.

import ApplicationServices
import CoreGraphics
import Foundation

/// Answers in place of the network. Whatever a session that is given this
/// asks for is answered here, as the script says, and goes no further.
final class MadeUpAnswers: URLProtocol {
    enum Answer {
        /// Sent on to another address.
        case sentOn(String)
        /// An answer with this status, saying it is `length` bytes long if
        /// that is given, that comes in these pieces.
        case said(status: Int, length: Int?, pieces: [Data])
        /// The connection is lost.
        case lost
        /// Nothing ever comes.
        case silence
    }

    private static let lock = NSLock()
    private static var answers: [String: Answer] = [:]
    private static var requests: [URLRequest] = []

    /// What each address answers from now on. Any other loses the
    /// connection. Forgets what was asked before.
    static func script(_ answers: [String: Answer]) {
        lock.lock()
        defer { lock.unlock() }
        self.answers = answers
        requests = []
    }

    /// What has been asked since, in order.
    static var asked: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        Self.lock.lock()
        Self.requests.append(request)
        let answer = Self.answers[url.absoluteString] ?? .lost
        Self.lock.unlock()
        switch answer {
        case .sentOn(let address):
            guard let next = URL(string: address),
                  let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": address])
            else { return }
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: next), redirectResponse: response)
            // Followed or not, that is all there is of this answer: one
            // that is not followed ends with nothing having been said.
            client?.urlProtocolDidFinishLoading(self)
        case .said(let status, let length, let pieces):
            let fields = length.map { ["Content-Length": String($0)] }
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: fields) else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            for piece in pieces { client?.urlProtocol(self, didLoad: piece) }
            client?.urlProtocolDidFinishLoading(self)
        case .lost:
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
        case .silence:
            break
        }
    }
}

/// Lets the main thread get on with what is waiting for it until `done`, or
/// for a few seconds at most.
private func wait(until done: () -> Bool) {
    let deadline = Date().addingTimeInterval(10)
    while !done(), Date() < deadline {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.002))
    }
}

func runSystemTests() {
    runFetcherTests()
    runTapEventTests()
}

// MARK: - The fetcher of updates

private func runFetcherTests() {
    let fetcher = UpdateFetcher(protocols: [MadeUpAnswers.self])
    let question = "https://api.example.com/releases/latest"
    let file = "https://example.com/releases/download/v2.0/DocLock-2.0.dmg"
    let host = "https://files.example.com/"
    let words = Data("{\"tag_name\": \"v2.0\"}".utf8)
    /// Every answer handed over, in order, and whether on the main thread.
    var handed: [Data?] = []
    var offMain = 0
    func hand(_ data: Data?) {
        handed.append(data)
        if !Thread.isMainThread { offMain += 1 }
    }
    /// Asks a question and waits for what is handed over.
    func answer(to address: String) -> Data? {
        let before = handed.count
        fetcher.fetch(URL(string: address)!, completion: hand)
        expect(handed.count == before, "nothing is handed over before the one who asked has been let go: \(address)")
        wait { handed.count > before }
        expect(handed.count == before + 1, "an answer is handed over, once: \(address)")
        return handed.count > before ? handed[before] : nil
    }
    /// Fetches a file and waits for what is handed over.
    func download(_ address: String, bytes: Int, mayFollow: @escaping (URL) -> Bool = { $0.host == "files.example.com" }) -> Data? {
        let before = handed.count
        _ = fetcher.download(URL(string: address)!, bytes: bytes, mayFollow: mayFollow, completion: hand)
        wait { handed.count > before }
        expect(handed.count == before + 1, "a file is handed over, once: \(address)")
        return handed.count > before ? handed[before] : nil
    }
    func asked() -> [String] { MadeUpAnswers.asked.compactMap { $0.url?.absoluteString } }

    // A question.
    MadeUpAnswers.script([question: .said(status: 200, length: words.count, pieces: [words])])
    expect(answer(to: question) == words, "an answer that comes is handed over")
    expect(asked() == [question], "having been asked for, once: \(asked())")
    if let request = MadeUpAnswers.asked.first {
        expect(request.value(forHTTPHeaderField: "Cookie") == nil && request.value(forHTTPHeaderField: "Authorization") == nil,
               "with no cookie and nothing to sign in with")
        expect(request.httpMethod == "GET" && request.httpBody == nil && request.httpBodyStream == nil, "and nothing sent along")
    }
    MadeUpAnswers.script([question: .said(status: 200, length: nil, pieces: [words.prefix(5), words.dropFirst(5)])])
    expect(answer(to: question) == words, "one that comes in pieces is put together")
    MadeUpAnswers.script([question: .said(status: 200, length: 0, pieces: [])])
    expect(answer(to: question) == Data(), "one with nothing in it is still an answer")
    for status in [204, 301, 403, 404, 500] {
        MadeUpAnswers.script([question: .said(status: status, length: words.count, pieces: [words])])
        expect(answer(to: question) == nil, "anything but a plain success is no answer: \(status)")
    }
    MadeUpAnswers.script([question: .lost])
    expect(answer(to: question) == nil, "nor is a connection that is lost")
    MadeUpAnswers.script([question: .said(status: 200, length: UpdateCheck.longestAnswer + 1, pieces: [words])])
    expect(answer(to: question) == nil, "nor an answer that says it is longer than is read")
    MadeUpAnswers.script([question: .said(status: 200, length: nil, pieces: [Data(count: UpdateCheck.longestAnswer), Data(count: 1)])])
    expect(answer(to: question) == nil, "nor one that turns out to be")
    MadeUpAnswers.script([question: .said(status: 200, length: nil, pieces: [Data(count: UpdateCheck.longestAnswer)])])
    expect(answer(to: question)?.count == UpdateCheck.longestAnswer, "one as long as is read, and no longer, is read")
    // A question is not followed anywhere, wherever a file might go.
    MadeUpAnswers.script([question: .sentOn(host + "latest"), host + "latest": .said(status: 200, length: nil, pieces: [words])])
    expect(answer(to: question) == nil && asked() == [question], "a question sent on to another address is not followed there: \(asked())")
    MadeUpAnswers.script([:])
    expect(answer(to: "http://api.example.com/releases/latest") == nil && answer(to: "ftp://api.example.com/latest") == nil
        && answer(to: "file:///etc/hosts") == nil, "what is not a secure address is not asked at all")
    expect(asked().isEmpty, "not even of something that would answer: \(asked())")

    // A file.
    let image = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0) })
    let pieces = stride(from: 0, to: image.count, by: 1000).map { image.subdata(in: $0..<min($0 + 1000, image.count)) }
    MadeUpAnswers.script([file: .sentOn(host + "a"), host + "a": .said(status: 200, length: image.count, pieces: pieces)])
    expect(download(file, bytes: image.count) == image, "a file is followed where it is sent on to, and comes whole")
    expect(asked() == [file, host + "a"], "from there: \(asked())")
    MadeUpAnswers.script([file: .said(status: 200, length: nil, pieces: pieces)])
    expect(download(file, bytes: image.count) == image, "or comes from where it was asked for")
    MadeUpAnswers.script([file: .said(status: 200, length: nil, pieces: pieces)])
    expect(download(file, bytes: image.count - 1) == nil, "one byte more than was to come, and it is not handed over")
    MadeUpAnswers.script([file: .said(status: 200, length: image.count, pieces: pieces)])
    expect(download(file, bytes: image.count - 1) == nil, "nor is it begun on if it says so itself")
    MadeUpAnswers.script([file: .sentOn("https://evil.example.com/a"), "https://evil.example.com/a": .said(status: 200, length: nil, pieces: pieces)])
    expect(download(file, bytes: image.count) == nil && asked() == [file], "a file is not followed where it may not go: \(asked())")
    MadeUpAnswers.script([file: .sentOn(host + "a"), host + "a": .said(status: 200, length: nil, pieces: pieces)])
    expect(download(file, bytes: image.count, mayFollow: { _ in false }) == nil && asked() == [file],
           "which is for whoever asks for it to say: \(asked())")
    // Sent on and on.
    MadeUpAnswers.script([file: .sentOn(host + "a"), host + "a": .sentOn(host + "b"), host + "b": .sentOn(host + "c"),
                          host + "c": .said(status: 200, length: nil, pieces: pieces)])
    expect(download(file, bytes: image.count) == image && asked() == [file, host + "a", host + "b", host + "c"],
           "a file is followed as often as it may be: \(asked())")
    MadeUpAnswers.script([file: .sentOn(host + "a"), host + "a": .sentOn(host + "b"), host + "b": .sentOn(host + "c"),
                          host + "c": .sentOn(host + "d"), host + "d": .said(status: 200, length: nil, pieces: pieces)])
    expect(download(file, bytes: image.count) == nil && asked() == [file, host + "a", host + "b", host + "c"],
           "and no further: \(asked())")
    MadeUpAnswers.script([file: .sentOn(host + "a"), host + "a": .lost])
    expect(download(file, bytes: image.count) == nil, "a file that is lost on the way does not come")
    MadeUpAnswers.script([file: .sentOn(host + "a"), host + "a": .said(status: 404, length: nil, pieces: pieces)])
    expect(download(file, bytes: image.count) == nil, "nor one that is not where it was sent on to")
    MadeUpAnswers.script([:])
    expect(download("http://example.com/DocLock-2.0.dmg", bytes: image.count) == nil && asked().isEmpty,
           "and what is not a secure address is not asked for one either")

    // Given up on.
    do {
        MadeUpAnswers.script([file: .silence])
        let before = handed.count
        let giveUp = fetcher.download(URL(string: file)!, bytes: image.count, mayFollow: { _ in true }, completion: hand)
        wait { !asked().isEmpty }
        expect(handed.count == before && asked() == [file], "a file that is slow in coming is waited for")
        giveUp()
        wait { handed.count > before }
        expect(handed.count == before + 1 && handed.last == .some(nil), "given up on, it is handed over as one that did not come")
        giveUp()
        let insecure = fetcher.download(URL(string: "http://example.com/x")!, bytes: 1, mayFollow: { _ in true }, completion: hand)
        insecure()
        wait { handed.count > before + 1 }
        expect(handed.count == before + 2, "giving up on what was never asked for, or is over, does nothing")
    }

    // Nobody is asked for a password, and none is given.
    do {
        final class Nobody: NSObject, URLAuthenticationChallengeSender {
            func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
            func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
            func cancel(_ challenge: URLAuthenticationChallenge) {}
        }
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: URL(string: question)!)
        func verdict(on method: String) -> (URLSession.AuthChallengeDisposition, URLCredential?)? {
            let space = URLProtectionSpace(host: "api.example.com", port: 443, protocol: "https", realm: nil, authenticationMethod: method)
            let challenge = URLAuthenticationChallenge(protectionSpace: space, proposedCredential: URLCredential(user: "u", password: "p", persistence: .none),
                                                       previousFailureCount: 0, failureResponse: nil, error: nil, sender: Nobody())
            var verdict: (URLSession.AuthChallengeDisposition, URLCredential?)?
            fetcher.urlSession(session, task: task, didReceive: challenge) { verdict = ($0, $1) }
            return verdict
        }
        for method in [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest, NSURLAuthenticationMethodNTLM,
                       NSURLAuthenticationMethodClientCertificate, NSURLAuthenticationMethodDefault] {
            let said = verdict(on: method)
            expect(said?.0 == .cancelAuthenticationChallenge && said?.1 == nil, "asked to sign in, the fetcher gives up and gives nothing: \(method)")
        }
        let trust = verdict(on: NSURLAuthenticationMethodServerTrust)
        expect(trust?.0 == .performDefaultHandling && trust?.1 == nil, "whether a server is who it says is left to macOS to judge")
        task.cancel()
        session.invalidateAndCancel()
    }

    // Word of something nobody is fetching, as of a connection of another's.
    do {
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: URL(string: question)!)
        let before = handed.count
        var followed: URLRequest?? = .none
        let response = HTTPURLResponse(url: URL(string: question)!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        fetcher.urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: URLRequest(url: URL(string: host)!)) { followed = .some($0) }
        var disposition: URLSession.ResponseDisposition?
        fetcher.urlSession(session, dataTask: task, didReceive: response) { disposition = $0 }
        fetcher.urlSession(session, dataTask: task, didReceive: words)
        fetcher.urlSession(session, task: task, didCompleteWithError: nil)
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
        expect(followed == .some(nil) && disposition == .cancel && handed.count == before,
               "what nobody is fetching is followed nowhere, not read, and handed to nobody")
        task.cancel()
        session.invalidateAndCancel()
    }

    // All that was handed over was handed over once, where it is expected.
    let total = handed.count
    RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
    expect(handed.count == total && offMain == 0, "nothing is handed over twice, or anywhere but on the main thread")
}

// MARK: - What the tap makes of an event

private func runTapEventTests() {
    guard CGSessionCopyCurrentDictionary() != nil else { return }
    let tap = EventTap()
    expect(!tap.isEnabled, "a tap that was never installed is not on")
    tap.remove()
    expect(!tap.isEnabled, "and taking it away changes nothing")

    var seen: [(event: TapEvent, synthetic: Bool)] = []
    var verdict = TapVerdict.deliver
    tap.handler = { event, synthetic in
        seen.append((event, synthetic))
        return verdict
    }
    func mouse(_ type: CGEventType, at point: CGPoint, button: CGMouseButton = .left) -> CGEvent? {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
    }
    /// What the tap says of an event, and what it hands back.
    func shown(_ type: CGEventType, _ event: CGEvent?) -> (said: TapEvent?, back: CGEvent?) {
        guard let event else {
            expect(false, "an event of type \(type.rawValue) could not be made up")
            return (nil, nil)
        }
        seen = []
        let back = tap.handle(type: type, event: event)?.takeUnretainedValue()
        expect(seen.count == 1 && seen.first?.synthetic == false, "the handler is asked once about each event, which is not Doc Lock's own")
        return (seen.first?.event, back)
    }
    let here = CGPoint(x: 120, y: 80)

    // What it tells the handler.
    expect(shown(.mouseMoved, mouse(.mouseMoved, at: here)).said == .moved(to: here), "a move, and where to")
    let presses: [(CGEventType, CGEventType, CGEventType, CGMouseButton, Int64)] = [
        (.leftMouseDown, .leftMouseUp, .leftMouseDragged, .left, 0), (.rightMouseDown, .rightMouseUp, .rightMouseDragged, .right, 1),
        (.otherMouseDown, .otherMouseUp, .otherMouseDragged, .center, 2),
    ]
    for (down, up, dragged, button, number) in presses {
        expect(shown(down, mouse(down, at: here, button: button)).said == .buttonDown(number), "a press, and of which button: \(number)")
        expect(shown(up, mouse(up, at: here, button: button)).said == .buttonUp(number), "its release")
        expect(shown(dragged, mouse(dragged, at: here, button: button)).said == .dragged(to: here, button: number), "and a drag with it, and where to")
    }
    let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0)
    scroll?.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(CGScrollPhase.began.rawValue))
    expect(shown(.scrollWheel, scroll).said == .scrolled(phase: Int64(CGScrollPhase.began.rawValue), momentumPhase: 0), "a scroll, and how far along it is")
    scroll?.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
    scroll?.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
    expect(shown(.scrollWheel, scroll).said == .scrolled(phase: 0, momentumPhase: 2), "or the momentum after it")
    expect(shown(.flagsChanged, mouse(.mouseMoved, at: here)).said == .other, "anything else is something else, of which nothing is read")

    // What becomes of the event.
    let moved = mouse(.mouseMoved, at: here)
    verdict = .deliver
    expect(shown(.mouseMoved, moved).back === moved && moved?.location == here, "an event to be delivered is handed back as it came")
    verdict = .withhold
    expect(shown(.mouseMoved, moved).back == nil, "one to be withheld is not handed back")
    let there = CGPoint(x: 300, y: 40)
    verdict = .deliverAt(there)
    expect(shown(.leftMouseDragged, moved).back === moved && moved?.location == there, "and one to be delivered elsewhere says it is there")
    verdict = .deliver

    // Doc Lock's own.
    let own = SystemPointer().move(to: here, by: PointerDelta(x: 4, y: -3))
    if let own {
        seen = []
        verdict = .withhold
        _ = tap.handle(type: .mouseMoved, event: own)
        verdict = .deliver
        expect(seen.count == 1 && seen.first?.synthetic == true && seen.first?.event == .moved(to: here),
               "a move Doc Lock reports itself is known to the tap for its own")
        expect(own.type == .mouseMoved && own.location == here && own.getIntegerValueField(.mouseEventDeltaX) == 4
            && own.getIntegerValueField(.mouseEventDeltaY) == -3, "and says where to, and how far it came")
        expect(own.getIntegerValueField(.eventSourceUserData) != 0, "by a mark that an event of anything else's does not carry")
    } else {
        expect(false, "a move of Doc Lock's own could not be made up")
    }
    let forged = mouse(.mouseMoved, at: here)
    forged?.setIntegerValueField(.eventSourceUserData, value: 1)
    expect(shown(.mouseMoved, forged).said == .moved(to: here), "a mark made up by something else is not that mark")

    // Notices that the tap was switched off are no events.
    for notice in [CGEventType.tapDisabledByTimeout, .tapDisabledByUserInput] {
        seen = []
        verdict = .withhold
        let back = moved.flatMap { tap.handle(type: notice, event: $0)?.takeUnretainedValue() }
        verdict = .deliver
        expect(seen.count == 1 && seen.first?.event == .tapDisabled && seen.first?.synthetic == false && back === moved,
               "word that the tap was switched off is passed on, and nothing is withheld for it")
    }
    expect(!tap.isEnabled, "none of which installs a tap")
}
