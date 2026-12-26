import CryptoKit
import Foundation
import MothCore
import Network
import Testing
@testable import MothKit
@testable import MothWire

private func key(_ byte: UInt8 = 7) -> Data { Data(repeating: byte, count: 32) }
private let app = LinkApp(name: "delune", bundle: "com.pndaman.delune", version: "0.1.0", build: "57")
private let queue = DispatchQueue(label: "test")

@Suite struct HandshakeTests {
    @Test func proofsAreOneWay() throws {
        let a = Handshake.random(), b = Handshake.random()
        let hand = try #require(Handshake(key: key(), app: a, moth: b))
        #expect(hand.accepts(hand.proof(of: .moth), from: .moth))
        // Moth's own proof sent back to it, a proof for other randoms, and one with another key.
        #expect(!hand.accepts(hand.proof(of: .moth), from: .app))
        #expect(!hand.accepts(try #require(Handshake(key: key(), app: b, moth: a)).proof(of: .app), from: .app))
        #expect(!hand.accepts(try #require(Handshake(key: key(8), app: a, moth: b)).proof(of: .app), from: .app))
        #expect(!hand.accepts(Data(), from: .app))
        #expect(Handshake(key: key(), app: a, moth: a) == nil)
        #expect(Handshake(key: Data(), app: a, moth: b) == nil)
        #expect(Handshake(key: key(), app: Data(a.prefix(31)), moth: b) == nil)
    }

    @Test func framesOpenOnceAndInOrder() throws {
        let hand = try #require(Handshake(key: key(), app: Handshake.random(), moth: Handshake.random()))
        var out = hand.seal(from: .app)
        let first = try out.close(Data("one".utf8)), second = try out.close(Data("two".utf8))
        var good = hand.seal(from: .app)
        #expect(try good.open(first) == Data("one".utf8))
        #expect(throws: (any Error).self) { try good.open(first) }
        var skipped = hand.seal(from: .app)
        #expect(throws: (any Error).self) { try skipped.open(second) }
        var other = hand.seal(from: .moth)
        #expect(throws: (any Error).self) { try other.open(first) }
        var changed = first
        changed[0] ^= 1
        var fresh = hand.seal(from: .app)
        #expect(throws: (any Error).self) { try fresh.open(changed) }
        #expect(!first.contains(Data("one".utf8)))
    }
}

@Suite(.serialized) struct LinkTests {
    @Test func eventsArrive() async throws {
        let listener = LinkListener(key: key(), port: 0)
        let port = try await listener.start()
        let connection = LinkConnection(port: port)
        try await connection.open(on: queue)
        let sender = try await connection.greet(key: key())
        try await sender.send(.about(app))
        try await sender.send(.events([Event(at: 2, kind: .log, title: "b"), Event(at: 1, kind: .tap, title: "a")]))
        try await Task.sleep(for: .milliseconds(300))
        let told = await listener.stop()
        #expect(told.map(\.event.title) == ["a", "b"])
        #expect(told.first?.app == app)
    }

    /// An app that isn't his knows the port but not the key.
    @Test func strangersAreTurnedAway() async throws {
        let listener = LinkListener(key: key(), port: 0)
        let port = try await listener.start()
        let connection = LinkConnection(port: port)
        try await connection.open(on: queue)
        await #expect(throws: LinkError.self) { try await connection.greet(key: key(9)) }

        // One that speaks first and never proves itself.
        let liar = LinkConnection(port: port)
        try await liar.open(on: queue)
        try await liar.send(Handshake.random())
        _ = try await liar.receive()
        try await liar.send(Data(repeating: 1, count: 32))
        await #expect(throws: (any Error).self) { try await liar.receive() }
        #expect(await listener.stop().isEmpty)
    }

    /// Another app took the port and hopes for logs. It must hear 32 random bytes and nothing else.
    @Test(arguments: [Data(repeating: 0, count: 64), Data(repeating: 3, count: 10), Data(repeating: 5, count: 4000)])
    func impostorsHearNothing(_ answer: Data) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let fake = try NWListener(using: parameters)
        let heard = Heard()
        fake.newConnectionHandler = { raw in
            let connection = LinkConnection(raw)
            Task {
                try await connection.open(on: queue)
                await heard.add(try await connection.receive())
                try await connection.send(answer)
                while true { await heard.add(try await connection.receive()) }
            }
        }
        let once = Once<UInt16>()
        let port = try await withCheckedThrowingContinuation { continuation in
            once.set(continuation)
            fake.stateUpdateHandler = { if case .ready = $0 { once.finish(.success(fake.port?.rawValue ?? 0)) } }
            fake.start(queue: queue)
        }
        let connection = LinkConnection(port: port)
        try await connection.open(on: queue)
        await #expect(throws: (any Error).self) { try await connection.greet(key: key()) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(await heard.all.map(\.count) == [32])
        fake.cancel()
    }

    @Test func nobodyHome() async throws {
        let connection = LinkConnection(port: 1)
        await #expect(throws: (any Error).self) { try await connection.open(on: queue) }
    }

    @Test func batchesStaySmall() throws {
        let events = (0..<200).map { Event(at: Double($0), kind: .network, title: "/x", status: 500, detail: String(repeating: "\"", count: 16_000)) }
        let batches = Hub.batches(events)
        #expect(batches.flatMap { $0 } == events)
        for batch in batches { #expect(try JSONEncoder().encode(LinkMessage.events(batch)).count < LinkConnection.largest) }
        #expect(Hub.batches([]).isEmpty)
    }
}

private actor Heard {
    var all: [Data] = []
    func add(_ data: Data) { all.append(data) }
}
