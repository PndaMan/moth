import Foundation
import MothCore
import MothWire
import Network
import OSLog
import Testing
@testable import MothKit

/// The whole way: an app with MothKit makes real calls to a small server and Moth's listener hears about them.
@Suite(.serialized) @MainActor struct WatchTests {
    @Test func callsArriveCleaned() async throws {
        let server = try await TinyServer.start()
        let key = Data(repeating: 4, count: 32)
        let listener = LinkListener(key: key, port: 0)
        let port = try await listener.start()
        MothKit.begin(key: key, app: LinkApp(name: "delune", bundle: "b", version: "1", build: "2"), skipping: ["calls"], port: port, watching: false)
        Hub.shared.turn(on: true)
        try await Task.sleep(for: .milliseconds(300))

        let base = "http://127.0.0.1:\(server.port)"
        var request = URLRequest(url: URL(string: "\(base)/albums/8123?secret=tk1")!)
        request.setValue("Bearer hunter2", forHTTPHeaderField: "Authorization")
        _ = try await URLSession.shared.data(for: request)
        _ = try await URLSession.shared.data(from: URL(string: "\(base)/fail/async")!)
        await withCheckedContinuation { done in
            URLSession(configuration: .ephemeral).dataTask(with: URL(string: "\(base)/fail/handler")!) { _, _, _ in done.resume() }.resume()
        }
        var save = URLRequest(url: URL(string: "\(base)/fail/save")!)
        save.httpMethod = "POST"
        _ = try await URLSession.shared.upload(for: save, from: Data(#"{"name":"x"}"#.utf8))
        _ = try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:1/nobody")!)
        MothKit.log("token=hunter2", level: .warn)
        MothKit.screen("Albums")
        Logger(subsystem: "com.pndaman.test", category: "page").error("Track list failed to load")
        Logger(subsystem: "com.pndaman.test", category: "calls").error("GET /albums")
        // The last call is written down a quarter of a second after it ended.
        try await Task.sleep(for: .milliseconds(1000))
        Hub.shared.turn(on: false)
        MothKit.log("after")
        // A simulator's log can take seconds to read.
        for _ in 0..<60 {
            let heard = await listener.heard
            if heard.contains(where: { $0.title == "Track list failed to load" }) { break }
            try await Task.sleep(for: .milliseconds(250))
        }
        let events = await listener.stop().map(\.event)
        let calls = events.filter { $0.kind == .network }
        #expect(!events.contains { $0.title == "after" })
        #expect(!"\(events)".contains("hunter2") && !"\(events)".contains("tk1"), "\(events)")

        let good = try #require(calls.first { $0.title == "/albums/{id}?secret" }, "\(events.map(\.title))")
        #expect(good.status == 200 && good.detail == nil && (good.ms ?? -1) >= 0)
        let handler = try #require(calls.first { $0.title == "/fail/handler" })
        #expect(handler.status == 500 && handler.detail?.contains("track list is empty") == true)
        let modern = try #require(calls.first { $0.title == "/fail/async" })
        #expect(modern.status == 500)
        #expect(modern.detail?.contains("track list is empty") == true, "async calls: \(modern.detail ?? "nothing")")
        let saved = try #require(calls.first { $0.title == "POST /fail/save" })
        #expect(saved.detail?.contains("track list is empty") == true)
        let nobody = try #require(calls.first { $0.title == "/nobody" })
        #expect(nobody.isFailure)
        #expect(events.contains { $0.kind == .screen && $0.title == "Albums" })
        #expect(events.contains { $0.title == "token=hidden" && $0.level == "warn" })
        #expect(events.contains { $0.kind == .log && $0.title == "Track list failed to load" && $0.level == "error" })
        #expect(!events.contains { $0.title == "GET /albums" })
        #expect(calls.count == 5, "\(calls.map(\.title))")
    }
}

/// Answers 500 to /fail and 200 to the rest.
private struct TinyServer {
    var port: UInt16
    var listener: NWListener

    static func start() async throws -> TinyServer {
        let listener = try NWListener(using: .tcp)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                let fails = request.hasPrefix("GET /fail") || request.hasPrefix("POST /fail")
                let body = fails ? #"{"error":"track list is empty","token":"hunter2"}"# : #"{"ok":true}"#
                let answer = "HTTP/1.1 \(fails ? "500 Oops" : "200 OK")\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                connection.send(content: Data(answer.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: .global())
        for _ in 0..<50 where listener.port == nil || listener.port?.rawValue == 0 { try await Task.sleep(for: .milliseconds(50)) }
        return TinyServer(port: listener.port?.rawValue ?? 0, listener: listener)
    }
}
