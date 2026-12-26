import Foundation
import MothCore
import Network

/// What a recorded app tells Moth. In `events`, `at` is a time on the phone's host clock; Moth moves it onto the video.
public enum LinkMessage: Codable, Sendable, Hashable {
    case about(LinkApp)
    case events([Event])
}

public struct LinkApp: Codable, Sendable, Hashable {
    /// "delune", as it goes on the bug.
    public var name: String
    public var bundle, version, build: String

    public init(name: String, bundle: String, version: String, build: String) {
        self.name = name
        self.bundle = bundle
        self.version = version
        self.build = build
    }
}

public enum LinkPlace {
    /// Moth listens here, on this phone only, and only while it records.
    public static let port: UInt16 = 47_119

    /// The clock video frames carry, the same in every app.
    public static var hostTime: TimeInterval {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(mach_absolute_time()) * Double(base.numer) / Double(base.denom) / 1e9
    }
}

/// One conversation: frames of a four-byte length and that many bytes.
public final class LinkConnection: Sendable {
    /// Roomy for a batch of events, small enough that a stranger can't fill the memory.
    static let largest = 1 << 20
    /// Before the hand-shake a frame is a random or a proof.
    static let largestGreeting = 64

    private let connection: NWConnection

    /// Takes over a connection that came in, or opens one to Moth.
    public init(_ connection: NWConnection) {
        self.connection = connection
    }

    public convenience init(port: UInt16 = LinkPlace.port) {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        self.init(NWConnection(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!, using: parameters))
    }

    public func close() { connection.cancel() }

    public func open(on queue: DispatchQueue) async throws {
        let once = Once<Void>()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                once.set(continuation)
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready: once.finish(.success(()))
                    // On this phone nobody is just slow to answer: waiting means nobody listens.
                    case .waiting, .failed, .cancelled: once.finish(.failure(LinkError.closed))
                    default: break
                    }
                }
                connection.start(queue: queue)
            }
        } onCancel: {
            connection.cancel()
        }
    }

    func send(_ data: Data) async throws {
        guard data.count <= Self.largest else { throw LinkError.tooBig }
        let frame = withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) } + data
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.send(content: frame, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    func receive(atMost limit: Int = largest) async throws -> Data {
        let head = try await bytes(4)
        let length = head.reduce(0) { $0 << 8 | Int($1) }
        guard length > 0 else { throw LinkError.broken }
        guard length <= limit else { throw LinkError.tooBig }
        return try await bytes(length)
    }

    private func bytes(_ count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let data, data.count == count { continuation.resume(returning: data) }
                else { continuation.resume(throwing: error ?? LinkError.closed) }
            }
        }
    }

    // MARK: Greeting

    /// The recorded app's side. Throws `stranger` if whoever listens isn't Moth.
    public func greet(key: Data) async throws -> LinkSender {
        try await within(.seconds(3)) { [self] in
            let mine = Handshake.random()
            try await send(mine)
            let answer = try await receive(atMost: Self.largestGreeting)
            guard answer.count == 64, let hand = Handshake(key: key, app: mine, moth: Data(answer.prefix(32))),
                  hand.accepts(Data(answer.suffix(32)), from: .moth) else { throw LinkError.stranger }
            try await send(hand.proof(of: .app))
            return LinkSender(self, hand.seal(from: .app))
        }
    }

    /// Moth's side. Throws `stranger` if the caller doesn't hold the key.
    public func welcome(key: Data) async throws -> LinkReceiver {
        try await within(.seconds(3)) { [self] in
            let theirs = try await receive(atMost: Self.largestGreeting)
            let mine = Handshake.random()
            guard let hand = Handshake(key: key, app: theirs, moth: mine) else { throw LinkError.stranger }
            try await send(mine + hand.proof(of: .moth))
            guard hand.accepts(try await receive(atMost: Self.largestGreeting), from: .app) else { throw LinkError.stranger }
            return LinkReceiver(self, hand.seal(from: .app))
        }
    }

    /// Gives up after a while, which also ends whatever read was waiting.
    private func within<T: Sendable>(_ time: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let alarm = Task { [connection] in
            try await Task.sleep(for: time)
            connection.cancel()
        }
        defer { alarm.cancel() }
        do { return try await work() } catch {
            connection.cancel()
            throw error
        }
    }
}

public actor LinkSender {
    private let connection: LinkConnection
    private var seal: Seal

    init(_ connection: LinkConnection, _ seal: Seal) {
        self.connection = connection
        self.seal = seal
    }

    public func send(_ message: LinkMessage) async throws {
        // Sealing happens before the first await, so frames leave in the order they were numbered.
        let frame = try seal.close(JSONEncoder().encode(message))
        try await connection.send(frame)
    }

    public func close() { connection.close() }
}

public actor LinkReceiver {
    private let connection: LinkConnection
    private var seal: Seal

    init(_ connection: LinkConnection, _ seal: Seal) {
        self.connection = connection
        self.seal = seal
    }

    /// Waits for the next message. Throws when the other side is gone or anything about the frame is off.
    public func next() async throws -> LinkMessage {
        let frame = try await connection.receive()
        let data = try seal.open(frame)
        return try JSONDecoder().decode(LinkMessage.self, from: data)
    }

    public func close() { connection.close() }
}

/// Resumes a continuation the first time only.
final class Once<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, any Error>?

    func set(_ continuation: CheckedContinuation<T, any Error>) { lock.withLock { self.continuation = continuation } }

    func finish(_ result: Result<T, any Error>) {
        let waiting = lock.withLock { () -> CheckedContinuation<T, any Error>? in
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(with: result)
    }
}
