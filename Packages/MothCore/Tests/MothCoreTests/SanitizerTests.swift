import Foundation
import Testing
@testable import MothCore

/// Every test tries to get a secret through.
@Suite struct SanitizerTests {
    /// Fake, but shaped like the real thing. Joined at run time so no scanner takes them for live keys.
    static let github = "ghp" + "_16C7e42F292c6912E7710c838347Ae178B4a"
    static let jwt = "eyJhbGciOiJIUzI1NiJ9" + ".eyJzdWIiOiIxMjM0NTY3ODkwIn0" + ".dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U"
    static let random = "q8Zt2LxV9bNc4KpWm7Rj"

    static let smuggled: [(String, String)] = [
        ("Authorization: Bearer abc.def.ghi", "abc.def.ghi"),
        ("authorization = Basic dXNlcjpodW50ZXIy", "dXNlcjpodW50ZXIy"),
        ("sent bearer \(random) to server", random),
        ("curl -H 'Authorization: token \(github)'", github),
        ("Cookie: a=1; theme=dark; sid=short", "short"),
        ("Set-Cookie: s=tiny; Path=/", "tiny"),
        ("password=hunter2", "hunter2"),
        ("Password : hunter2", "hunter2"),
        ("PASSWORD=>hunter2", "hunter2"),
        ("password is hunter2", "hunter2"),
        ("pass_word: hunter2", "hunter2"),
        ("userPassword=hunter2&x=1", "hunter2"),
        ("new-password: correct horse battery staple", "horse"),
        ("error: login failed: password=hunter2", "hunter2"),
        (#"{"user":{"password":"hunter2"}}"#, "hunter2"),
        (#"body = "{\"password\":\"hunter2\"}""#, "hunter2"),
        (#"body = "{\\\"password\\\":\\\"hunter2\\\"}""#, "hunter2"),
        (#"{"password":"hun\"ter2","a":1}"#, "ter2"),
        (#"{"password":"hunter2"#, "hunter2"),
        (#"{'password': 'hunter2'}"#, "hunter2"),
        (#"{"pin": 4821}"#, "4821"),
        ("[\"token\": \"abc\", \"n\": 1]", "abc"),
        ("Optional(\"token\"): \"tk1\"", "tk1"),
        ("api_key=abc123", "abc123"),
        ("X-Api-Key: abc123", "abc123"),
        ("code=483920", "483920"),
        ("client_secret: s3", "s3"),
        ("mail aidan@example.com now", "aidan@example.com"),
        ("mail aidan@example.com now", "example.com"),
        ("mail aidan%40example.com now", "aidan"),
        ("mail aidan%2540example.com now", "aidan"),
        ("mail aidan (at) example.com", "example.com"),
        ("mail aidan\u{200B}@example\u{200B}.com", "example"),
        ("mail ａｉｄａｎ＠example.com", "example.com"),
        ("pass\u{200D}word=hunter2", "hunter2"),
        ("p\u{00AD}assword=hunter2", "hunter2"),
        ("key \(github)", github),
        ("jwt \(jwt)", "dozjgNryP4J3jVmNHl0w5N"),
        ("jwt \(jwt)", "eyJzdWIi"),
        ("aws " + "AKIA" + "IOSFODNN7EXAMPLE", "IOSFODNN7"),
        ("sentry " + "sntrys_" + "eyJpYXQiOjE3", "eyJpYXQ"),
        ("plain \(random)", random),
        ("short groups AB12-CD34-EF56-GH78", "CD34"),
        ("letters xKqWzRtYpLmNbVcXzQwT", "xKqWzRtYpLmNbVcXzQwT"),
        ("hex 9f86d081884c7d65", "9f86d081884c7d65"),
        ("base64 c2VjcmV0LXZhbHVl+3Jk/2Zh==", "c2VjcmV0"),
        ("id 550e8400-e29b-41d4-a716-446655440000", "550e8400"),
        ("card 4111 1111 1111 1111", "1111 1111"),
        ("card 4111-1111-1111-1111", "1111-1111"),
        ("call +27 82 123 4567 8", "123 4567"),
        ("GET https://aidan:hunter2@api.example.com/x", "hunter2"),
        ("GET https://api.example.com/x?access=tk1&page=2", "tk1"),
        ("GET https://api.example.com/reset/tk1", "tk1"),
        ("GET https://api.example.com/x#tk1", "tk1"),
        ("next=https%3A%2F%2Fa.example%2Fcb%3Ftoken%3Dtk1", "tk1"),
        ("moth://pair?code=tk1", "tk1"),
        ("-----BEGIN PRIVATE KEY-----\nMIIEvQ\nabc\n-----END PRIVATE KEY-----", "MIIEvQ"),
        ("-----BEGIN PRIVATE KEY-----\nMIIEvQ\nabc", "abc"),
        ("&quot;password&quot;:&quot;hunter2&quot;", "hunter2"),
        ("session: abc", "abc"),
        (String(repeating: "a", count: 90) + "password=hunter2", "hunter2"),
        ("<Password>hunter2</Password>", "hunter2"),
    ]

    @Test(arguments: smuggled) func hides(_ text: String, secret: String) {
        let clean = Sanitizer.text(text)
        #expect(!clean.contains(secret), "\(text) became \(clean)")
        #expect(clean != text)
        #expect(Sanitizer.text(clean) == clean, "A second pass changed \(clean)")
    }

    @Test(arguments: smuggled) func hidesInsideJSON(_ text: String, secret: String) throws {
        let data = try JSONSerialization.data(withJSONObject: ["message": text, "deep": [["note": text]]])
        let clean = Sanitizer.body(data, contentType: "application/json")
        #expect(!clean.contains(secret), "\(clean)")
    }

    @Test(arguments: [
        "Track list failed to load", "Opened Low Tide", "AlbumDetailViewController appeared", "GET /albums/{id} 500",
        "com.pndaman.delune.library.AlbumPage", "Loaded 48 albums in 320 ms", "status code: 404", "Code=-1009 offline",
        "The request timed out.", "2026-12-26 20:05:33 done", "iPhone18,2", "build 0.1.0 (57)",
        "basic functionality works", "password is wrong", "session expired", "applicationDidFinishLaunchingWithOptions",
        "https://api.example.com/albums", "code: TRACKS_EMPTY",
        #"{"error" : "track list is empty"}"#, "the list is empty, try again", "the page is wrong now",
    ]) func keepsWhatHelps(_ text: String) {
        #expect(Sanitizer.text(text) == text)
    }

    @Test func jsonByName() throws {
        let body = #"{"error":"track list is empty","token":"a","nested":{"Refresh_Token":["a","b"],"ok":true,"count":3},"code":500}"#
        let clean = Sanitizer.body(Data(body.utf8), contentType: "application/json")
        let object = try #require(JSONSerialization.jsonObject(with: Data(clean.utf8)) as? [String: Any])
        #expect(object["error"] as? String == "track list is empty")
        #expect(object["token"] as? String == "hidden")
        #expect(object["code"] as? Int == 500)
        let nested = try #require(object["nested"] as? [String: Any])
        #expect(nested["Refresh_Token"] as? String == "hidden")
        #expect(nested["ok"] as? Bool == true)
        #expect(nested["count"] as? Int == 3)
        // Moth looks over it once more before it's sent.
        #expect(Sanitizer.text(clean) == clean)
    }

    @Test(arguments: [
        #"{"name":"password","value":"hunter2"}"#, #"[["Authorization","hunter2"]]"#,
        #"{"data":"{\"password\":\"hunter2\"}"}"#, #"{"a":{"b":{"c":{"Set-Cookie":"hunter2"}}}}"#,
        #"{"password":{"new":"hunter2"}}"#, #"{"otp":"hunter2"}"#, "\u{FEFF}{\"password\":\"hunter2\"}",
        #"{"password":"hunter2",}"#, "password=hunter2&user=x", "<password>hunter2</password>",
        "<input name=\"password\" value=\"hunter2\">",
    ]) func jsonTricks(_ body: String) {
        for type in ["application/json", "text/html", nil] {
            let clean = Sanitizer.body(Data(body.utf8), contentType: type)
            #expect(!clean.contains("hunter2"), "\(clean)")
        }
    }

    @Test func numbersInJSON() {
        let clean = Sanitizer.body(Data(#"{"row":4111111111111111,"n":12}"#.utf8), contentType: "application/json")
        #expect(!clean.contains("4111"))
        #expect(clean.contains("12"))
    }

    @Test func forms() {
        let clean = Sanitizer.body(Data("q=blue&note=mine".utf8), contentType: "application/x-www-form-urlencoded")
        #expect(clean == "q=hidden&note=hidden")
        let parts = Sanitizer.body(Data("--x\r\nname=\"password\"\r\n\r\nhunter2\r\n--x--".utf8), contentType: "multipart/form-data; boundary=x")
        #expect(!parts.contains("hunter2"))
    }

    @Test func binaryIsOnlyCounted() {
        #expect(Sanitizer.body(Data(repeating: 0xFF, count: 40), contentType: nil) == "40 bytes")
        #expect(Sanitizer.body(Data("abc".utf8), contentType: "image/png") == "3 bytes")
    }

    @Test func staysUnderTheLimit() throws {
        let rows = (0..<4000).map { ["title": "Søng \($0) 🎵", "password": "hunter2"] }
        let clean = Sanitizer.body(try JSONSerialization.data(withJSONObject: rows), contentType: "application/json")
        #expect(clean.utf8.count <= Sanitizer.maxDetail)
        #expect(clean.hasSuffix("…"))
        #expect(!clean.contains("hunter2"))
        #expect(!clean.contains("\u{FFFD}"))
        for pad in 0..<8 {
            #expect(!Sanitizer.cap(String(repeating: "a", count: pad) + String(repeating: "🎵", count: 9000)).contains("\u{FFFD}"))
        }
    }

    /// A secret that sits right on the cut must not come out as a harmless-looking half.
    @Test func secretsOnTheCut() {
        for offset in stride(from: -60, through: 10, by: 5) {
            let padding = String(repeating: "word ", count: (Sanitizer.maxDetail + offset) / 5)
            let clean = Sanitizer.body(Data((padding + "password=hunter2hunter2").utf8), contentType: "text/plain")
            #expect(!clean.contains("hunt"))
            let big = String(repeating: "word ", count: (Sanitizer.maxInput + offset) / 5)
            #expect(!Sanitizer.body(Data((big + "password=hunter2hunter2").utf8), contentType: "text/plain").contains("hunt"))
        }
    }

    @Test(.timeLimit(.minutes(1))) func hugeInputIsFast() {
        for piece in ["a", "aA1", "a@", "key:", "\"k\":\"", "\\\"", "1 ", "a.", "https://"] {
            let took = ContinuousClock().measure {
                _ = Sanitizer.body(Data(String(repeating: piece, count: 200_000 / piece.count).utf8), contentType: "text/plain")
            }
            #expect(took < .seconds(3), "\(piece) took \(took)")
        }
    }

    @Test func deepJSON() {
        let deep = String(repeating: #"{"a":"#, count: 300) + #"{"b":"hunter2"}"# + String(repeating: "}", count: 300)
        #expect(!Sanitizer.body(Data(deep.utf8), contentType: "application/json").contains("hunter2"))
    }

    @Test(arguments: [
        ("https://x.example/albums/8123", "/albums/{id}"), ("https://x.example/albums/8123/tracks?page=2&q=blue", "/albums/{id}/tracks?page&q"),
        ("https://x.example/", "/"), ("https://x.example", "/"), ("https://x.example/api/v1/me", "/api/v1/me"),
        ("https://x.example/users/aidan", "/users/{id}"), ("https://x.example/users/me", "/users/me"),
        ("https://x.example/covers/al-8f3k2", "/covers/{id}"), ("https://x.example/covers/0f3c9a", "/covers/{id}"),
        ("https://x.example/f/550e8400-e29b-41d4-a716-446655440000", "/f/{id}"), ("https://x.example/reset/abc", "/reset/{id}"),
        ("https://x.example/find/my%20secret%20words", "/find/{id}"), ("https://x.example/a;jsessionid=abc", "/{id}"),
        ("https://x.example/mail/a%40b.co", "/mail/{id}"), ("https://x.example/x?\(github)=1", "/x?hidden"),
        ("https://x.example/token/abc", "/token/{id}"), ("https://u:p@x.example/albums#tk1", "/albums"),
        ("https://x.example/assets/app.js", "/assets/app.js"),
    ]) func paths(_ address: String, expected: String) throws {
        #expect(Sanitizer.path(try #require(URL(string: address))) == expected)
    }

    @Test func headersByAllowlist() {
        let clean = Sanitizer.headers([
            "Authorization": "Bearer x", "Cookie": "a", "X-Custom": "hunter2", "Content-Type": "application/json",
            "X-Amz-Security-Token": "x", "Retry-After": "3", "Server": "nginx\r\nSet-Cookie: a=b",
        ])
        #expect(clean == ["content-type": "application/json", "retry-after": "3", "server": "nginx"])
    }

    @Test func events() {
        let good = Event(at: 1, kind: .network, title: "/albums", status: 200, ms: 3, detail: "contents")
        #expect(Sanitizer.event(good).detail == nil)
        let bad = Event(at: 1, kind: .network, title: "/albums", status: 500, ms: 3, detail: "password=hunter2")
        #expect(Sanitizer.event(bad).detail == "password=hidden")
        #expect(Sanitizer.event(Event(at: 1, kind: .log, title: "x", level: "hunter2")).level == nil)
    }

    @Test func wholeRecording() throws {
        var recording = Samples.recording
        recording.bug.quote = "My password is hunter2"
        recording.events.append(Event(at: 2, kind: .log, title: "token=\(Self.random)", level: "error"))
        let json = String(decoding: try MothJSON.encode(Sanitizer.recording(recording)), as: UTF8.self)
        #expect(!json.contains("hunter2"))
        #expect(!json.contains(Self.random))
    }
}
