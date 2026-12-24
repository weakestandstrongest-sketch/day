import CoreLocation
import SwiftUI
import WebKit
import AVFoundation

func say(_ s: String) {
    let u = URL(fileURLWithPath: "/tmp/pl/log.txt"), d = "\(Int(Date().timeIntervalSince1970) % 100000) \(s)\n".data(using: .utf8)!
    if let h = try? FileHandle(forWritingTo: u) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() } else { try? d.write(to: u) }
}

@main struct T: App {
    @UIApplicationDelegateAdaptor(D.self) var d
    var body: some Scene { WindowGroup { Text("place") } }
}

final class D: NSObject, UIApplicationDelegate {
    var web: [WKWebView] = []
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let P = PlaceRecorder.shared
        P.restAfter = 40; P.enabled = true
        say("launch auth=\(P.authName()) bg=\(o?[.location] != nil)")
        P.start()
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let n = (try? String(contentsOf: base.appendingPathComponent("hibi-trail.csv"), encoding: .utf8))?.split(separator: "\n").count ?? 0
            let j = (try? String(contentsOf: base.appendingPathComponent("hibi-bgloc.json"), encoding: .utf8)) ?? ""
            say("state=\(UIApplication.shared.applicationState.rawValue) trailing=\(P.trailing) trail=\(n) points=\(j)")
        }
        PlaceNow.get(maxAge: 0, fine: true) { l, why in say("now \(l.map { "\($0.coordinate.latitude),\($0.coordinate.longitude)" } ?? why)") }
        Task { @MainActor in await self.media() }
        return true
    }

    /// 閉じたページの音が止まるか（前のやり方と、いまのやり方）
    @MainActor func media() async {
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        for way in ["stopLoading", "silence"] {
            let c = WKWebViewConfiguration(); c.allowsInlineMediaPlayback = true; c.mediaTypesRequiringUserActionForPlayback = []
            let bridge = Hear(); bridge.name = way; c.userContentController.add(bridge, name: "h")
            let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 300, height: 200), configuration: c); web.append(w)
            (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.addSubview(w)
            let html = "<audio id=a loop></audio><script>var n=160000,b=new ArrayBuffer(44+n*2),v=new DataView(b),s=function(o,t){for(var i=0;i<t.length;i++)v.setUint8(o+i,t.charCodeAt(i))};s(0,'RIFF');v.setUint32(4,36+n*2,true);s(8,'WAVEfmt ');v.setUint32(16,16,true);v.setUint16(20,1,true);v.setUint16(22,1,true);v.setUint32(24,8000,true);v.setUint32(28,16000,true);v.setUint16(32,2,true);v.setUint16(34,16,true);s(36,'data');v.setUint32(40,n*2,true);for(var i=0;i<n;i++)v.setInt16(44+i*2,3000*Math.sin(i*0.345),true);var a=document.getElementById('a');a.src=URL.createObjectURL(new Blob([b],{type:'audio/wav'}));a.play().catch(function(e){webkit.messageHandlers.h.postMessage('err '+e)});setInterval(function(){webkit.messageHandlers.h.postMessage((a.paused?'paused ':'playing ')+a.currentTime.toFixed(1))},1000)</script>"
            w.loadHTMLString(html, baseURL: URL(string: "https://example.com"))
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            say("media \(way) == 閉じる")
            if way == "silence" { w.silenceForGood() } else { w.stopLoading() }
            w.removeFromSuperview()
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            say("media \(way) == 終わり"); w.silenceForGood()
        }
    }
}

final class Hear: NSObject, WKScriptMessageHandler {
    var name = ""
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { say("media \(name) \(m.body)") }
}
