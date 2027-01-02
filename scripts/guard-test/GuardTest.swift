import Foundation
import UIKit
import WebKit
import Capacitor

@objc(GuardTestPlugin)
public class GuardTestPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "GuardTestPlugin", jsName = "GuardTest"
    public let pluginMethods: [CAPPluginMethod] = [CAPPluginMethod(name: "ping", returnType: CAPPluginReturnPromise)]
    static func log(_ s: String) { let h = FileHandle(forWritingAtPath: "/tmp/key/log.txt"); h?.seekToEndOfFile(); h?.write((s + "\n").data(using: .utf8)!); try? h?.close() }
    override public func load() {
        let on = !ProcessInfo.processInfo.arguments.contains("-noguard")
        MainActor.assumeIsolated { if on { HibiGuard.install(bridge?.webView) }; HibiCover.start(); HibiCover.on = true }
        Self.log("LOAD guard=\(on) ui=\(type(of: bridge?.webView?.uiDelegate as Any)) \(String(describing: bridge?.webView?.uiDelegate))")
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { self.run() }
    }
    @objc func ping(_ call: CAPPluginCall) { Self.log("PING \(call.getString("who") ?? "?")"); call.resolve(["ok": true]) }
    private func run() {
        guard let w = bridge?.webView, let js = try? String(contentsOfFile: "/tmp/key/run.js", encoding: .utf8) else { return Self.log("NO JS") }
        w.callAsyncJavaScript(js, arguments: ["guard": !ProcessInfo.processInfo.arguments.contains("-noguard")], in: nil, in: .page) { r in
            Self.log("DONE \(r)"); let n: Int = MainActor.assumeIsolated { HibiGuard.refused }; Self.log("REFUSED \(n)")
            Task { do { let t = try await HibiSongs.get("https://example.org/x"); Self.log("SONG BAD \(t.count)") } catch { Self.log("SONG refused other host") } }
        }
    }
}
