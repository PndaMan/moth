import Foundation
import ObjectiveC
import OSLog

func say(_ s: String) { print(s); fflush(stdout) }
typealias Resume = @convention(c) (AnyObject, Selector) -> Void
nonisolated(unsafe) var watches: [NSKeyValueObservation] = []

func chain(_ type: AnyClass, _ name: String) {
    var c: AnyClass? = type
    let sel = NSSelectorFromString(name)
    while let k = c {
        var n: UInt32 = 0
        let list = class_copyMethodList(k, &n)
        var own = false
        if let list { for i in 0..<Int(n) where method_getName(list[i]) == sel { own = true }; free(list) }
        say("  \(NSStringFromClass(k)) own \(name): \(own)")
        c = class_getSuperclass(k)
    }
}

let session = URLSession(configuration: .ephemeral)
let sample = session.dataTask(with: URL(string: "https://localhost")!)
say("type(of:) \(type(of: sample)) object_getClass \(object_getClass(sample)!)")
chain(object_getClass(sample)!, "resume")
chain(object_getClass(sample)!, "state")
chain(object_getClass(session)!, "dataTaskWithRequest:completionHandler:")

let sel = #selector(URLSessionTask.resume)
var owner: AnyClass = object_getClass(sample)!
let method = class_getInstanceMethod(owner, sel)!
while let p = class_getSuperclass(owner), let above = class_getInstanceMethod(p, sel), above == method { owner = p }
say("owner \(owner)")
let original = unsafeBitCast(method_getImplementation(method), to: Resume.self)
let block: @convention(block) (AnyObject) -> Void = { object in
    let t = object as? URLSessionTask
    say("RESUME \(t?.originalRequest?.url?.path ?? "?") isTask \(t != nil) state \(t?.state.rawValue ?? -1)")
    if let t {
        watches.append(t.observe(\.state) { t, _ in say("KVO \(t.originalRequest?.url?.path ?? "?") state \(t.state.rawValue)") })
    }
    original(object, sel)
}
method_setImplementation(method, imp_implementationWithBlock(block))

func clock(_ name: String, _ work: () -> Int) {
    let a = Date(); let n = work(); say("\(name): \(n) in \(Int(Date().timeIntervalSince(a) * 1000)) ms")
}

for path in ["async", "async2"] {
    do { let (_, r) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8123/\(path)")!); say("got \((r as! HTTPURLResponse).statusCode)") } catch { say("err \(error)") }
}
await withCheckedContinuation { (d: CheckedContinuation<Void, Never>) in
    URLSession(configuration: .ephemeral).dataTask(with: URL(string: "http://127.0.0.1:8123/handler")!) { _, r, _ in say("handler \((r as? HTTPURLResponse)?.statusCode ?? 0)"); d.resume() }.resume()
}
try? await Task.sleep(for: .seconds(1))
let log = Logger(subsystem: "com.pndaman.test", category: "page")
log.error("Track list failed to load")
log.info("just info")
try? await Task.sleep(for: .milliseconds(300))
for round in 0..<3 {
    clock("open \(round)") { (try? OSLogStore(scope: .currentProcessIdentifier)) == nil ? 0 : 1 }
    guard let store = try? OSLogStore(scope: .currentProcessIdentifier) else { continue }
    let since = Date.now.addingTimeInterval(-3)
    clock("plain") { ((try? store.getEntries(at: store.position(date: since)))?.reduce(0) { n, _ in n + 1 }) ?? -1 }
    clock("no position") { ((try? store.getEntries())?.reduce(0) { n, _ in n + 1 }) ?? -1 }
    let p = NSPredicate(format: "NOT (subsystem BEGINSWITH 'com.apple.')")
    clock("predicate") { ((try? store.getEntries(at: store.position(date: since), matching: p))?.reduce(0) { n, e in n + (e.composedMessage.contains("Track") || e.composedMessage.contains("just") ? 1 : 0) }) ?? -1 }
    let q = NSPredicate(format: "NOT (subsystem BEGINSWITH 'com.apple.') AND date >= %@", since as NSDate)
    clock("predicate date") { ((try? store.getEntries(matching: q))?.reduce(0) { n, e in n + (e.composedMessage.contains("Track") || e.composedMessage.contains("just") ? 1 : 0) }) ?? -1 }
}
exit(0)
