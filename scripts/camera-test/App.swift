import CoreImage
import UIKit
import WebKit

func say(_ s: String) {
    let u = URL(fileURLWithPath: "/tmp/cam/log.txt"), d = "\(s)\n".data(using: .utf8)!
    if let h = try? FileHandle(forWritingTo: u) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() } else { try? d.write(to: u) }
}

@main final class D: UIResponder, UIApplicationDelegate, WKURLSchemeHandler, WKScriptMessageHandlerWithReply {
    var window: UIWindow?, web: WKWebView!
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let c = WKWebViewConfiguration(); c.setURLSchemeHandler(self, forURLScheme: "app"); c.allowsInlineMediaPlayback = true
        c.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "n")
        c.userContentController.addUserScript(WKUserScript(source: """
        const dev={takeIntent:async()=>({intent:''}),addListener:()=>({remove(){}}),saveMedia:async()=>({ok:true})};
        for(const k of ['camStart','camStop','camSet','camStill','camShoot','camThrough'])dev[k]=a=>webkit.messageHandlers.n.postMessage({k,a:a||{}});
        const px=t=>new Proxy(t,{get:(o,k)=>k in o?o[k]:k==='then'?undefined:async()=>({})});
        window.Capacitor={isNativePlatform:()=>true,getPlatform:()=>'ios',Plugins:new Proxy({HibiDevice:px(dev)},{get:(o,k)=>o[k]||(o[k]=px({addListener:()=>({remove(){}})}))}),registerPlugin:n=>window.Capacitor.Plugins[n]};
        addEventListener('error',e=>webkit.messageHandlers.n.postMessage({k:'log',a:{t:'ERR '+e.message}}));
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let vc = UIViewController(); web = WKWebView(frame: UIScreen.main.bounds, configuration: c); vc.view = web; web.scrollView.contentInsetAdjustmentBehavior = .never
        window = UIWindow(frame: UIScreen.main.bounds); window!.rootViewController = vc; window!.overrideUserInterfaceStyle = .dark; window!.makeKeyAndVisible()
        web.navigationDelegate = self
        web.load(URLRequest(url: URL(string: "app://localhost/index.html")!))
        Task { @MainActor in await self.go(); say("DONE") }
        return true
    }
    func webView(_ w: WKWebView, start t: WKURLSchemeTask) {
        let u = t.request.url!, path = u.path.hasPrefix("/_f") ? String(u.path.dropFirst(3)) : Bundle.main.bundlePath + "/www" + (u.path.hasSuffix("/") ? u.path + "index.html" : u.path)
        var d = FileManager.default.contents(atPath: path)
        if u.path == "/index.html", let s = d.flatMap({ String(data: $0, encoding: .utf8) }), let r = s.range(of: "})();\n</script>", options: .backwards) { d = (s[..<r.lowerBound] + "\nwindow.__ev = c => eval(c);\n" + s[r.lowerBound...]).data(using: .utf8) }
        let m = ["html": "text/html", "js": "text/javascript", "css": "text/css", "png": "image/png", "jpg": "image/jpeg", "webp": "image/webp", "json": "application/json"][(path as NSString).pathExtension] ?? "application/octet-stream"
        if u.path == "/index.html" { say("serve \(path) \(d?.count ?? -1)") }
        t.didReceive(HTTPURLResponse(url: u, statusCode: d == nil ? 404 : 200, httpVersion: nil, headerFields: ["Content-Type": m])!); t.didReceive(d ?? Data()); t.didFinish()
    }
    func webView(_ w: WKWebView, stop t: WKURLSchemeTask) {}

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage, replyHandler r: @escaping (Any?, String?) -> Void) {
        let b = m.body as! [String: Any], k = b["k"] as! String, a = b["a"] as! [String: Any], C = SilentCamera.shared
        func n(_ o: Any?) -> Double? { (o as? NSNumber)?.doubleValue }
        func place() { if let o = a["rect"] as? [String: Any], let x = n(o["x"]), let y = n(o["y"]), let w = n(o["w"]), let h = n(o["h"]) { C.view?.place(CGRect(x: x, y: y, width: w, height: h), radius: n(o["r"]) ?? 0, dur: n(a["dur"]) ?? 0) } }
        switch k {
        case "log": say("\(a["t"] ?? "")"); r(nil, nil)
        case "camStart":
            let t = Date()
            C.start(front: a["front"] as? Bool ?? false, under: web) { x in
                if case .success(let i) = x { say("start \(i.w)x\(i.h) \(Int(Date().timeIntervalSince(t) * 1000))ms"); r(["w": i.w, "h": i.h, "zoomMin": 1, "zoomMax": 10, "torch": true, "front": i.front], nil) } else { r(nil, "failed") }
            }
            place()
        case "camStop": web.isOpaque = true; C.stop(); r([:], nil)
        case "camSet": C.set(zoom: n(a["zoom"]), torch: nil, film: (a["film"] as? [String: Any]).map { Film($0) }, focus: nil, ev: nil); place(); r([:], nil)
        case "camStill": C.still { r(["data": $0?.base64EncodedString() ?? ""], nil) }
        case "camShoot": let t = Date(); C.shoot { u, w, h, f in say("shoot \(w)x\(h) frames=\(f) \(Int(Date().timeIntervalSince(t) * 1000))ms"); u == nil ? r(nil, "no") : r(["url": "/_f" + u!.path, "w": w, "h": h], nil) }
        case "camThrough": let on = a["on"] as? Bool ?? false; say("through \(on)"); web.isOpaque = !on; web.backgroundColor = on ? .clear : .black; web.scrollView.backgroundColor = on ? .clear : .black; r([:], nil)
        default: r(nil, "?")
        }
    }

    /// 重ね合わせで、もとの景色にどれだけ近づくか（動く丸のある帯はべつに見る）
    nonisolated func quality() {
        let ci = CIContext(options: [.workingColorSpace: SilentCamera.space, .workingFormat: CIFormat.RGBAh])
        let box = CGRect(x: 0, y: 0, width: 1512, height: 2016)
        func bytes(_ i: CIImage) -> [UInt8] { var o = [UInt8](repeating: 0, count: 1512 * 2016 * 4); ci.render(i, toBitmap: &o, rowBytes: 1512 * 4, bounds: box, format: .RGBA8, colorSpace: SilentCamera.space); return o }
        func bake(_ i: CIImage) -> CIImage { CIImage(cgImage: ci.createCGImage(i, from: box)!) }
        func psnr(_ a: [UInt8], _ b: [UInt8], _ rows: Range<Int>) -> String { var s = 0.0, n = 0.0; for y in rows { for x in 80..<1432 { let p = (y * 1512 + x) * 4; for k in 0..<3 { let d = Double(a[p + k]) - Double(b[p + k]); s += d * d; n += 1 } } }; return String(format: "%.1fdB", 10 * log10(255 * 255 / (s / n))) }
        for noise in [0.1, 0.25] {
            // もとの1こまと同じ位置の、きれいな景色とくらべる
            let truth = bytes(bake(SilentCamera.scene(3, noise: 0)))
            let f = (3..<11).map { bake(SilentCamera.scene($0, noise: noise)) }
            var line = "noise \(noise): 1=\(psnr(bytes(f[0]), truth, 100..<700))/\(psnr(bytes(f[0]), truth, 700..<900))"
            for n in [3, 5, 8] { let t = Date(), m = Stack.merge(Array(f.prefix(n)), ci: ci)!, o = bytes(m); line += " \(n)=\(psnr(o, truth, 100..<700))/\(psnr(o, truth, 700..<900)) \(Int(Date().timeIntervalSince(t) * 1000))ms"; if n == 8 { try? ci.writeJPEGRepresentation(of: m, to: URL(fileURLWithPath: "/tmp/cam/merge\(noise).jpg"), colorSpace: SilentCamera.space); try? ci.writeJPEGRepresentation(of: f[0], to: URL(fileURLWithPath: "/tmp/cam/one\(noise).jpg"), colorSpace: SilentCamera.space) } }
            say(line)
        }
    }

    @MainActor func js(_ s: String) async -> String { do { return "\(try await web.evaluateJavaScript(s) ?? "nil")" } catch { return "JSERR \(error)" } }
    @MainActor func nap(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    @MainActor func shot(_ n: String) async {
        say("SHOT \(n)")
        for _ in 0..<240 { if FileManager.default.fileExists(atPath: "/tmp/cam/ok-\(n)") { return }; await nap(0.25) }
        say("no picture for \(n)")
    }
    @MainActor func go() async {
        for _ in 0..<90 { if await js("typeof window.__ev") == "function" { break }; await nap(1) }; await nap(4); say("page " + (await js("document.title+' '+document.readyState+' '+typeof window.__ev"))); let f = "document.querySelector('#camApp iframe').contentWindow.eval"
        say("open " + (await js("__ev('kmSettle(true)');1"))); await nap(9)
        say("state " + (await js("\(f)(\"document.body.className+' | '+els.statusText.textContent+' | '+els.message.hidden\")+' '+document.documentElement.className")))
        await shot("open")
        _ = await js("\(f)(\"natFocus(150,300)\");1"); await nap(0.8); await shot("focus")
        for c in ["nega", "haze", "kage", "soda"] { _ = await js("\(f)(\"setLook('\(c)')\");1"); await nap(1); await shot(c) }
        _ = await js("\(f)(\"openPicker()\");1"); await nap(0.2); await shot("picking"); await nap(1.2); await shot("picker")
        _ = await js("\(f)(\"document.querySelector('.cam[data-id=chrome]').click()\");1"); await nap(1.6); await shot("picked")
        say("rect " + (await js("\(f)(\"JSON.stringify(natRect())+' '+JSON.stringify(els.frame.getBoundingClientRect())\")"))); say("native \(SilentCamera.shared.view?.subviews.first?.frame ?? .zero)")
        _ = await js("\(f)(\"closePicker()\");1"); await nap(1); await shot("back")
        _ = await js("\(f)(\"openDial('temp');dialSet(.6)\");1"); await nap(0.8); await shot("temp"); _ = await js("\(f)(\"dialSet(0);closeDial();toggleMore()\");1"); await nap(0.8); await shot("more"); _ = await js("\(f)(\"closeMore()\");1")
        for c in ["nega", "haze", "soda", "instant"] {
            _ = await js("\(f)(\"setLook('\(c)');window.__n=items.length;window.__t=performance.now();window.__d=0;onShutter()\");1")
            for _ in 0..<80 { if await js("\(f)(\"items.length>window.__n?1:0\")") == "1" { break }; await nap(0.25) }
            say("photo " + (await js("\(f)(\"items.length+' '+(items[0]&&items[0].width+'x'+items[0].height+' '+items[0].look+' '+items[0].blob.size)+' '+Math.round(performance.now()-window.__t)+'ms gl='+!!stillFilm\")")))
        }
        _ = await js("\(f)(\"openGallery();openViewer(3)\");1"); await nap(1.2); await shot("photo-nega"); _ = await js("\(f)(\"openViewer(1)\");1"); await nap(1.2); await shot("photo-soda"); _ = await js("\(f)(\"openViewer(0)\");1"); await nap(1.2); await shot("photo-instant")
        _ = await js("\(f)(\"closeViewer();closeGallery();flipCamera()\");1"); await nap(4); await shot("front")
        _ = await js("__ev('kmSettle(false)');1"); await nap(1.5); await shot("closed"); say("sub \(web.subviews.map { String(describing: type(of: $0)) })")
    }
}
extension D: WKNavigationDelegate {
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { say("nav ok \(w.url?.absoluteString ?? "")") }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { say("nav fail \(e)") }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { say("nav pfail \(e)") }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { say("web process died"); w.reload() }
}
