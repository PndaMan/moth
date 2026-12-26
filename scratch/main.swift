import Foundation
import ObjectiveC
func say(_ s: String) { print(s); fflush(stdout) }
let session = URLSession(configuration: .ephemeral)
var c: AnyClass? = object_getClass(session)
typealias Four = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?) -> AnyObject?
typealias Five = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?, AnyObject?) -> AnyObject?
typealias Six = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?, AnyObject?, AnyObject?) -> AnyObject?
while let k = c {
    var n: UInt32 = 0
    if let list = class_copyMethodList(k, &n) {
        for i in 0..<Int(n) {
            let m = list[i], sel = method_getName(m), name = NSStringFromSelector(sel)
            guard name.contains("ompletionHandler:"), name.lowercased().contains("task") else { continue }
            say("\(NSStringFromClass(k)) \(name) \(String(cString: method_getTypeEncoding(m)!))")
            guard name.lowercased().contains("datatask") else { continue }
            let imp = method_getImplementation(m)
            switch method_getNumberOfArguments(m) {
            case 4:
                let o = unsafeBitCast(imp, to: Four.self)
                let b: @convention(block) (AnyObject, AnyObject?, AnyObject?) -> AnyObject? = { s, a, b in say("HIT \(name) handler \(b != nil)"); return o(s, sel, a, b) }
                method_setImplementation(m, imp_implementationWithBlock(b))
            case 5:
                let o = unsafeBitCast(imp, to: Five.self)
                let b: @convention(block) (AnyObject, AnyObject?, AnyObject?, AnyObject?) -> AnyObject? = { s, a, b, d in say("HIT \(name) handler \(d != nil)"); return o(s, sel, a, b, d) }
                method_setImplementation(m, imp_implementationWithBlock(b))
            case 6:
                let o = unsafeBitCast(imp, to: Six.self)
                let b: @convention(block) (AnyObject, AnyObject?, AnyObject?, AnyObject?, AnyObject?) -> AnyObject? = { s, a, b, d, e in say("HIT \(name) handler \(e != nil)"); return o(s, sel, a, b, d, e) }
                method_setImplementation(m, imp_implementationWithBlock(b))
            default: say("  args \(method_getNumberOfArguments(m))")
            }
        }
        free(list)
    }
    c = class_getSuperclass(k)
}
let url = URL(string: "http://127.0.0.1:8123/x")!
say("-- shared.data(from:)"); _ = try? await URLSession.shared.data(from: url)
say("-- shared.data(for:)"); _ = try? await URLSession.shared.data(for: URLRequest(url: url))
say("-- own.data(for:)"); _ = try? await session.data(for: URLRequest(url: url))
say("-- upload"); _ = try? await session.upload(for: { var r = URLRequest(url: url); r.httpMethod = "POST"; return r }(), from: Data("x".utf8))
say("-- url handler"); await withCheckedContinuation { (d: CheckedContinuation<Void, Never>) in session.dataTask(with: url) { _, _, _ in d.resume() }.resume() }
say("-- request handler"); await withCheckedContinuation { (d: CheckedContinuation<Void, Never>) in session.dataTask(with: URLRequest(url: url)) { _, _, _ in d.resume() }.resume() }
say("-- bytes"); _ = try? await session.bytes(from: url)
exit(0)
