import Foundation
import MothCore
import Network

/// Moth's end: listens on this phone while a recording runs and keeps what his apps send.
public actor LinkListener {
    /// Enough for a long recording; past it, only failures are kept.
    static let most = 20_000
    static let mostCallers = 8

    private let key: Data
    private let port: UInt16
    private let queue = DispatchQueue(label: "com.pndaman.moth.link")
    private var listener: NWListener?
    private var callers: [UUID: LinkReceiver] = [:]
    private var waiting = 0
    private var events: [(app: LinkApp, event: Event)] = []

    public init(key: Data, port: UInt16 = LinkPlace.port) {
        self.key = key
        self.port = port
    }

    /// Returns the port once it listens.
    @discardableResult
    public func start() async throws -> UInt16 {
        let parameters = NWParameters.tcp
        // Only this phone can knock, on Wi-Fi nobody sees the port.
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any)
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            Task { await self.answer(LinkConnection(connection)) }
        }
        let once = Once<UInt16>()
        return try await withCheckedThrowingContinuation { continuation in
            once.set(continuation)
            listener.stateUpdateHandler = { [weak listener] state in
                switch state {
                case .ready: once.finish(.success(listener?.port?.rawValue ?? 0))
                case .failed, .cancelled, .waiting: once.finish(.failure(LinkError.closed))
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    /// What came in so far.
    public var heard: [Event] { events.map(\.event) }

    /// Stops listening and hands over everything, in order.
    public func stop() async -> [(app: LinkApp, event: Event)] {
        listener?.cancel()
        listener = nil
        for caller in callers.values { await caller.close() }
        callers = [:]
        defer { events = [] }
        return events.sorted { $0.event.at < $1.event.at }
    }

    private func answer(_ connection: LinkConnection) async {
        guard listener != nil, waiting + callers.count < Self.mostCallers else { return connection.close() }
        waiting += 1
        let caller: LinkReceiver
        do {
            try await connection.open(on: queue)
            caller = try await connection.welcome(key: key)
            waiting -= 1
        } catch {
            waiting -= 1
            return connection.close()
        }
        guard listener != nil else { return await caller.close() }
        let id = UUID()
        callers[id] = caller
        var app: LinkApp?
        while let message = try? await caller.next() {
            switch message {
            case .about(let about): app = about
            case .events(let batch): if let app { keep(batch, from: app) }
            }
        }
        await caller.close()
        callers[id] = nil
    }

    private func keep(_ batch: [Event], from app: LinkApp) {
        for event in batch where events.count < Self.most || event.isFailure && events.count < Self.most * 2 {
            events.append((app, event))
        }
    }
}
