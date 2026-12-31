// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Asks one address for what is there, and nothing more. What is asked,
/// when, and what is made of the answer is decided in Updates.swift and
/// Updater.swift.
///
/// It sends no cookies and keeps none, keeps no cache and no credentials,
/// and says nothing of itself beyond the name Doc Lock: not the version, not
/// the Mac, not the language it is set to. Only a secure connection is ever
/// made, App Transport Security seeing to that. An answer that is too long
/// or too slow is given up on. A question is not followed to another
/// address. A file is, where the one who asks for it says it may be.
final class UpdateFetcher: NSObject, URLSessionDataDelegate {
    /// How long an answer may take, in seconds.
    static let patience: TimeInterval = 20
    /// How long a file may take, in seconds, and how long nothing of it may
    /// come.
    static let filePatience: TimeInterval = 10 * 60
    static let fileStillness: TimeInterval = 30
    /// How many times a file may be sent on to another address. GitHub
    /// does that once.
    static let mostHops = 3

    /// Something that is being fetched.
    private struct Fetch {
        var data = Data()
        /// The most bytes of it that are taken.
        let limit: Int
        /// Whether it is followed to an address it is sent on to.
        let mayFollow: (URL) -> Bool
        /// How often it has been.
        var hops = 0
        let completion: (Data?) -> Void
    }

    /// For questions, which are answered at once or not at all, and for
    /// files, which take as long as they take.
    private var questions: URLSession!
    private var files: URLSession!
    /// What is being fetched, by its task. Only touched on the main queue,
    /// where the sessions call back.
    private var fetches: [ObjectIdentifier: Fetch] = [:]

    override init() {
        super.init()
        questions = session(patience: Self.patience, stillness: Self.patience, accepting: "application/vnd.github+json")
        files = session(patience: Self.filePatience, stillness: Self.fileStillness, accepting: "application/octet-stream")
    }

    private func session(patience: TimeInterval, stillness: TimeInterval, accepting kind: String) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = stillness
        configuration.timeoutIntervalForResource = patience
        configuration.waitsForConnectivity = false
        // Each of these stands in for something the system would say by
        // itself: which version of what is asking, and in which languages
        // the person reads.
        configuration.httpAdditionalHeaders = ["User-Agent": "Doc Lock", "Accept": kind, "Accept-Language": "en"]
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }

    /// Has a block run on the main thread, once whatever is running there
    /// now is over. Through the run loop itself, and not the main dispatch
    /// queue: what is made of an answer may be an alert that waits for the
    /// person, and a block on that queue would hold up every other block
    /// sent there for as long. Windows are put in their zones by such
    /// blocks, and that is how a push of the Dock says it is over.
    private static func later(_ block: @escaping () -> Void) {
        RunLoop.main.perform(inModes: [.common], block: block)
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    /// Hands `completion` the answer, or nil if none came that can be used.
    /// Always on the main thread, and always once.
    func fetch(_ url: URL, completion: @escaping (Data?) -> Void) {
        begin(url, in: questions, Fetch(limit: UpdateCheck.longestAnswer, mayFollow: { _ in false }, completion: completion))
    }

    /// Hands `completion` the file at an address, or nil if it did not come
    /// or is more than `bytes` long. Always on the main thread, and always
    /// once.
    ///
    /// - Parameter mayFollow: Whether the file is followed to an address it
    ///   is sent on to.
    /// - Returns: Gives up on the file if it is still on its way, which is
    ///   then handed over as one that did not come.
    func download(_ url: URL, bytes: Int, mayFollow: @escaping (URL) -> Bool, completion: @escaping (Data?) -> Void) -> () -> Void {
        let task = begin(url, in: files, Fetch(limit: bytes, mayFollow: mayFollow, completion: completion))
        return { task?.cancel() }
    }

    @discardableResult
    private func begin(_ url: URL, in session: URLSession, _ fetch: Fetch) -> URLSessionTask? {
        guard url.scheme == "https" else {
            Self.later { fetch.completion(nil) }
            return nil
        }
        let task = session.dataTask(with: url)
        fetches[ObjectIdentifier(task)] = fetch
        task.resume()
        return task
    }

    /// Being sent elsewhere is not an answer. A file goes where it is sent
    /// if that is somewhere it may go, a few times at most.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let key = ObjectIdentifier(task)
        guard var fetch = fetches[key], fetch.hops < Self.mostHops, let url = request.url, fetch.mayFollow(url) else {
            completionHandler(nil)
            return
        }
        fetch.hops += 1
        fetches[key] = fetch
        completionHandler(request)
    }

    /// Nor is anything but a plain success, or more than is wanted.
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let limit = fetches[ObjectIdentifier(dataTask)]?.limit ?? 0
        let wanted = (response as? HTTPURLResponse)?.statusCode == 200 && response.expectedContentLength <= Int64(limit)
        completionHandler(wanted ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let key = ObjectIdentifier(dataTask)
        guard var fetch = fetches[key] else { return }
        fetch.data.append(data)
        fetches[key] = fetch
        // More than is ever read: not worth waiting for the rest.
        if fetch.data.count > fetch.limit { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let fetch = fetches.removeValue(forKey: ObjectIdentifier(task)) else { return }
        // Handed over once this call has returned. What is made of an answer
        // may take as long as a person takes over an alert, and the session
        // tells of nothing else until it has been let go.
        let data = error == nil ? fetch.data : nil
        Self.later { fetch.completion(data) }
    }

    /// Nobody is asked for a password, and none is given.
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let isServerTrust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(isServerTrust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}
