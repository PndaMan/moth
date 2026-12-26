import Foundation
import MothCore
import MothWire
import ObjectiveC

/// Sees every `URLSession` call this app makes: address, status and time. What was in it only if it failed.
///
/// Two kinds of method get a detour: `resume`, where every call starts, and those that take a completion handler, where
/// the answer can be read without changing it. The call itself, its delegate and its order of events stay as they were.
/// A detour costs one check when nothing is recorded.
enum NetworkWatch {
    private static let state = State()

    @MainActor static func install() {
        guard state.claim() else { return }
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: URL(string: "https://localhost")!)
        detourResume(type(of: task))
        detourCompletion(type(of: session))
        task.cancel()
        session.invalidateAndCancel()
    }

    // MARK: resume

    private typealias Resume = @convention(c) (AnyObject, Selector) -> Void

    /// Tasks are of a private class, and which one of its ancestors has `resume` differs per iOS version.
    private static func detourResume(_ type: AnyClass) {
        let selector = #selector(URLSessionTask.resume)
        guard let owner = owner(of: selector, from: type), let method = class_getInstanceMethod(owner, selector) else { return }
        let original = unsafeBitCast(method_getImplementation(method), to: Resume.self)
        let block: @convention(block) (AnyObject) -> Void = { object in
            if Hub.shared.isOn, let task = object as? URLSessionTask { follow(task) }
            original(object, selector)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    /// The class in the chain that has its own version of a method, rather than its parent's.
    private static func owner(of selector: Selector, from type: AnyClass) -> AnyClass? {
        guard let method = class_getInstanceMethod(type, selector) else { return nil }
        var owner: AnyClass = type
        while let parent = class_getSuperclass(owner), let above = class_getInstanceMethod(parent, selector), above == method { owner = parent }
        return owner
    }

    private static func follow(_ task: URLSessionTask) {
        guard let scheme = task.originalRequest?.url?.scheme?.lowercased(), scheme == "http" || scheme == "https", state.begin(task) else { return }
        let start = LinkPlace.hostTime
        // `state` is documented as observable. It says completed after the last byte, whoever the delegate is.
        let watch = task.observe(\.state) { task, _ in
            guard task.state == .completed, state.end(task) else { return }
            let end = LinkPlace.hostTime
            nonisolated(unsafe) let task = task
            // The completion handler, and with it the contents, can come a moment later.
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) { record(task, start: start, end: end) }
        }
        state.keep(watch, for: task)
    }

    private static func record(_ task: URLSessionTask, start: TimeInterval, end: TimeInterval) {
        guard let request = task.originalRequest, let url = request.url else { return }
        let response = task.response as? HTTPURLResponse
        let data = state.take(task, response)
        let error = task.error as NSError?
        // He left the screen, so the app dropped the call. That's no failure.
        if error?.code == NSURLErrorCancelled, response == nil { return }
        let status = error == nil ? response?.statusCode : (response?.statusCode).map { $0 >= 400 ? $0 : 0 } ?? 0
        let method = request.httpMethod ?? "GET"
        var event = Event(
            at: start, kind: .network, title: (method == "GET" ? "" : method + " ") + Sanitizer.path(url),
            status: status, ms: Int(((end - start) * 1000).rounded())
        )
        if event.isFailure {
            event.detail = detail(request, response, data ?? Data(), error)
        }
        // It started while he was recording, so it still counts if he stopped a moment ago.
        Hub.shared.add(event, late: true)
    }

    static func detail(_ request: URLRequest, _ response: HTTPURLResponse?, _ data: Data, _ error: NSError?) -> String {
        var parts: [String] = []
        if let error { parts.append("\(error.localizedDescription) (\(error.domain) \(error.code))") }
        let answer = Sanitizer.body(data, contentType: response?.value(forHTTPHeaderField: "Content-Type"))
        if !answer.isEmpty { parts.append(answer) }
        let headers = Sanitizer.headers((response?.allHeaderFields ?? [:]).reduce(into: [:]) { result, field in
            if let name = field.key as? String, let value = field.value as? String { result[name] = value }
        })
        if !headers.isEmpty { parts.append("Headers\n" + headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n")) }
        if let body = request.httpBody, !body.isEmpty {
            let sent = Sanitizer.body(body, contentType: request.value(forHTTPHeaderField: "Content-Type"))
            parts.append("Sent\n" + String(sent.prefix(4000)))
        }
        return parts.joined(separator: "\n\n")
    }

    // MARK: Contents

    private typealias Completion = @convention(block) (Data?, URLResponse?, (any Error)?) -> Void
    private typealias One = @convention(c) (AnyObject, Selector, AnyObject?, Completion?) -> AnyObject?
    private typealias Two = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?, Completion?) -> AnyObject?
    private typealias Three = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?, AnyObject?, Completion?) -> AnyObject?

    /// Every way to start a data or upload task with a handler. `data(for:)` and `upload(for:)` go through variants of
    /// their own, so the list comes from the class instead of from here.
    private static func detourCompletion(_ type: AnyClass) {
        var next: AnyClass? = type
        while let owner = next {
            next = class_getSuperclass(owner)
            var count: UInt32 = 0
            guard let methods = class_copyMethodList(owner, &count) else { continue }
            defer { free(methods) }
            for method in UnsafeBufferPointer(start: methods, count: Int(count)) {
                let name = NSStringFromSelector(method_getName(method)).lowercased()
                guard name.hasSuffix(":completionhandler:"), name.contains("datataskwith") || name.contains("uploadtaskwith"),
                      takesObjects(method) else { continue }
                detour(method); print("PROBE \(name)")
            }
        }
    }

    /// Returns an object, takes objects and a block last. Anything else is left alone.
    private static func takesObjects(_ method: Method) -> Bool {
        let last = Int(method_getNumberOfArguments(method)) - 1
        guard last >= 3, returnsObject(method) else { return false }
        return (2...last).allSatisfy { index in
            guard let kind = method_copyArgumentType(method, UInt32(index)) else { return false }
            defer { free(kind) }
            return String(cString: kind).hasPrefix(index == last ? "@?" : "@")
        }
    }

    private static func returnsObject(_ method: Method) -> Bool {
        let kind = method_copyReturnType(method)
        defer { free(kind) }
        return kind.pointee == UInt8(ascii: "@")
    }

    private static func detour(_ method: Method) {
        let selector = method_getName(method), original = method_getImplementation(method)
        switch method_getNumberOfArguments(method) {
        case 4:
            let call = unsafeBitCast(original, to: One.self)
            let block: @convention(block) (AnyObject, AnyObject?, Completion?) -> AnyObject? = { call($0, selector, $1, listening($2)) }
            method_setImplementation(method, imp_implementationWithBlock(block))
        case 5:
            let call = unsafeBitCast(original, to: Two.self)
            let block: @convention(block) (AnyObject, AnyObject?, AnyObject?, Completion?) -> AnyObject? = { call($0, selector, $1, $2, listening($3)) }
            method_setImplementation(method, imp_implementationWithBlock(block))
        case 6:
            let call = unsafeBitCast(original, to: Three.self)
            let block: @convention(block) (AnyObject, AnyObject?, AnyObject?, AnyObject?, Completion?) -> AnyObject? = { call($0, selector, $1, $2, $3, listening($4)) }
            method_setImplementation(method, imp_implementationWithBlock(block))
        default: break
        }
    }

    private static func listening(_ completion: Completion?) -> Completion? {
        guard Hub.shared.isOn, let completion else { return completion }
        return { data, response, error in
            print("PROBE got \(data?.count ?? -1) \((response as? HTTPURLResponse)?.statusCode ?? -1)")
            if let data { MothKit.contents(data, of: response) }
            completion(data, response, error)
        }
    }

    static func keep(_ data: Data, for response: HTTPURLResponse) { state.keep(data, for: response) }

    /// What's under way. A task and a response are only used as keys while they're alive in here.
    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false
        private var watches: [ObjectIdentifier: NSKeyValueObservation?] = [:]
        private var contents: [(response: HTTPURLResponse, data: Data)] = []

        func claim() -> Bool {
            lock.withLock {
                defer { claimed = true }
                return !claimed
            }
        }

        /// False if it's followed already: a paused call resumes more than once.
        func begin(_ task: URLSessionTask) -> Bool {
            lock.withLock {
                guard watches[ObjectIdentifier(task)] == nil, task.state != .completed else { return false }
                watches[ObjectIdentifier(task)] = .some(nil)
                return true
            }
        }

        func keep(_ watch: NSKeyValueObservation, for task: URLSessionTask) {
            lock.withLock { if watches[ObjectIdentifier(task)] != nil { watches[ObjectIdentifier(task)] = watch } }
        }

        func end(_ task: URLSessionTask) -> Bool { lock.withLock { watches.removeValue(forKey: ObjectIdentifier(task)) != nil } }

        func keep(_ data: Data, for response: HTTPURLResponse) {
            // Enough to read a whole JSON answer; the sanitizer cuts it down afterwards.
            guard data.count <= 256 * 1024 else { return }
            lock.withLock {
                contents.append((response, data))
                if contents.count > 40 { contents.removeFirst() }
            }
        }

        func take(_ task: URLSessionTask, _ response: HTTPURLResponse?) -> Data? {
            guard let response else { return nil }
            return lock.withLock {
                print("PROBE take \(contents.count) \(response.url as Any) \(contents.map { $0.response.url as Any })")
                let index = contents.lastIndex { $0.response === response }
                    ?? contents.lastIndex { $0.response.url == response.url && $0.response.statusCode == response.statusCode }
                return index.map { contents.remove(at: $0).data }
            }
        }
    }
}
