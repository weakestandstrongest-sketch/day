import SwiftUI
import WebKit
func note(_ s: String) {
    let u = URL(fileURLWithPath: "/tmp/mu/log.txt"), l = s.replacingOccurrences(of: "\n", with: " ") + "\n"
    if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(l.data(using: .utf8)!); try? h.close() } else { try? l.write(to: u, atomically: true, encoding: .utf8) }
}
@main struct Host: App { var body: some Scene { WindowGroup { Page().ignoresSafeArea() } } }
@MainActor final class Box { static let keeper = MediaKeeper() }
struct Page: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let a = CommandLine.arguments, mode = a[1], type = a[2]
        func file(_ n: String, _ e: String) -> Data { try! Data(contentsOf: Bundle.main.url(forResource: n, withExtension: e)!) }
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true; c.allowsPictureInPictureMediaPlayback = true; c.mediaTypesRequiringUserActionForPlayback = []
        c.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        let k = c.userContentController
        if mode.contains("copy") || mode == "real" { k.addUserScript(WKUserScript(source: String(decoding: file("tap", "js"), as: UTF8.self), injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)) }
        MediaKeeper.install(on: k); k.add(Box.keeper, contentWorld: .defaultClient, name: "orbitMedia")
        let v = WKWebView(frame: .zero, configuration: c)
        if mode.hasPrefix("real") {
            v.load(URLRequest(url: URL(string: "https://music.youtube.com/watch?v=" + type)!))
        } else {
            let html = String(decoding: file("page", "html"), as: UTF8.self).replacingOccurrences(of: "%MODE%", with: mode)
                .replacingOccurrences(of: "%DATA%", with: file("a", type).base64EncodedString()).replacingOccurrences(of: "%MIME%", with: type == "mp4" ? "audio/mp4; codecs=\"mp4a.40.2\"" : "audio/webm; codecs=\"opus\"")
            v.loadHTMLString(html, baseURL: URL(string: "https://music.youtube.com/")!)
        }
        Task {
            var n = 0
            while true {
                try? await Task.sleep(for: .seconds(1)); n += 1
                let s = UIApplication.shared.applicationState == .background ? "BG" : "fg"
                let js = mode.hasPrefix("real") ? "(function(){var T=window.__tap||{},v=document.querySelector('video'),p=document.getElementById('movie_player');var E=T.env||{},c=Math.round((v?v.currentTime:0)*50),have=0,shape='';for(var i=0;i<250;i++)if(E[c+i]!==undefined)have++;for(i=0;i<40;i++){var e=E[c+i*2];shape+=e===undefined?'-':Math.min(9,Math.round(e*20))}return JSON.stringify({kinds:(T.kinds||[]).length,ready5s:have/250,shape:shape,appends:T.appends,hooked:T.hooked,msPerSec:T.secs?T.ms/T.secs:null,src:T.src,segs:T.segs,fail:T.fail,err:T.err,secs:T.secs,t:v&&+v.currentTime.toFixed(1),paused:v&&v.paused,state:p&&p.getPlayerState&&p.getPlayerState(),mms:!!window.ManagedMediaSource,why:(document.querySelector('.ytp-error,yt-playability-error-supported-renderers')||{}).innerText})})()" : "window.sample?sample():'-'"
                if !mode.hasPrefix("real") || n % 5 == 0 { note("\(mode)/\(type) \(n) \(s) \((try? await v.evaluateJavaScript(js)) as? String ?? "?")") }
                if !mode.hasPrefix("real"), n % 12 == 0 { note("\(mode)/\(type) REPORT \((try? await v.evaluateJavaScript("report()")) as? String ?? "?")") }
            }
        }
        return v
    }
    func updateUIView(_ v: WKWebView, context: Context) {}
}
