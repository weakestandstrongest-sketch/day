import SwiftUI
import WebKit

/// 裏の YouTube Music を動かせるかの実験
@main struct Probe: App { var body: some Scene { WindowGroup { V() } } }
@MainActor final class Box: NSObject, WKNavigationDelegate {
    static let shared = Box(); let v: WKWebView
    override init() {
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true; c.mediaTypesRequiringUserActionForPlayback = []
        let ua = CommandLine.arguments.contains("desktop")
        if !ua { c.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1" }
        MediaKeeper.install(on: c.userContentController); YouTubeAds.install(on: c.userContentController)
        v = WKWebView(frame: CGRect(x: 0, y: 0, width: ua ? 1100 : 390, height: 700), configuration: c)
        if ua { v.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15" }
        super.init()
    }
}
struct W: UIViewRepresentable { func makeUIView(context: Context) -> WKWebView { Box.shared.v }; func updateUIView(_ v: WKWebView, context: Context) {} }
struct V: View { var body: some View { W().ignoresSafeArea().task { await run() } } }
func log(_ s: String) {
    let u = URL(fileURLWithPath: "/tmp/probe.txt"), l = (CommandLine.arguments.contains("desktop") ? "D " : "M ") + s.prefix(3500).replacingOccurrences(of: "\n", with: " ") + "\n"
    if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(l.data(using: .utf8)!); try? h.close() } else { try? l.write(to: u, atomically: true, encoding: .utf8) }
}
@MainActor func js(_ name: String, _ s: String) async {
    do { let r = try await Box.shared.v.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page); log("\(name): \(r ?? "nil")") } catch { log("\(name) ERR \((error as NSError).userInfo)") }
}
@MainActor func run() async {
    Box.shared.v.load(URLRequest(url: URL(string: "https://music.youtube.com/")!))
    try? await Task.sleep(for: .seconds(14))
    await js("page", "return JSON.stringify({u:location.href,t:document.title,ytcfg:typeof ytcfg,app:!!document.querySelector('ytmusic-app'),mp:!!document.getElementById('movie_player'),client:window.ytcfg&&ytcfg.get('INNERTUBE_CLIENT_NAME')+' '+ytcfg.get('INNERTUBE_CLIENT_VERSION'),login:window.ytcfg&&ytcfg.get('LOGGED_IN'),gl:window.ytcfg&&ytcfg.get('GL'),body:document.body.innerText.slice(0,200),policy:!!window.trustedTypes})")
    let api = "const c=JSON.parse(JSON.stringify(ytcfg.get('INNERTUBE_CONTEXT')));c.client.hl='ja';c.client.gl='JP';const call=async(e,b)=>{const r=await fetch('/youtubei/v1/'+e+'?prettyPrint=false',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(Object.assign({context:c},b))});const t=await r.text();return [r.status,t]};"
    await js("home", api + "const [s,t]=await call('browse',{browseId:'FEmusic_home'});const j=JSON.parse(t);const l=j.contents?.singleColumnBrowseResultsRenderer?.tabs?.[0]?.tabRenderer?.content?.sectionListRenderer?.contents||[];return s+' len '+t.length+' keys '+Object.keys(j)+' '+l.map(x=>Object.keys(x)[0]+':'+(x.musicCarouselShelfRenderer?.header?.musicCarouselShelfBasicHeaderRenderer?.title?.runs?.[0]?.text)+':'+Object.keys(x.musicCarouselShelfRenderer?.contents?.[0]||{})).join(' | ')")
    await js("search", api + "const [s,t]=await call('search',{query:'indigo la End'});const j=JSON.parse(t);window.__s=j;const l=j.contents.tabbedSearchResultsRenderer.tabs[0].tabRenderer.content.sectionListRenderer.contents;return s+' '+l.map(x=>Object.keys(x)[0]+':'+(x.musicShelfRenderer?.title?.runs?.[0]?.text)+':'+(x.musicShelfRenderer?.contents?.length)).join(' | ')+' CHIPS '+JSON.stringify((j.contents.tabbedSearchResultsRenderer.tabs[0].tabRenderer.content.sectionListRenderer.header?.chipCloudRenderer?.chips||[]).map(c=>[c.chipCloudChipRenderer.text?.runs?.[0]?.text,c.chipCloudChipRenderer.navigationEndpoint?.searchEndpoint?.params]))")
    await js("songs", api + "const [s,t]=await call('search',{query:'indigo la End',params:'EgWKAQIIAWoKEAkQBRAKEAMQBA=='});const l=JSON.parse(t).contents.tabbedSearchResultsRenderer.tabs[0].tabRenderer.content.sectionListRenderer.contents;const sh=l.find(x=>x.musicShelfRenderer).musicShelfRenderer;window.__ids=[...new Set(JSON.stringify(sh.contents).match(/\"videoId\":\"[^\"]+/g).map(x=>x.slice(11)))];return s+' ids '+window.__ids.slice(0,6)+' ONE '+JSON.stringify(sh.contents[0]).slice(0,2600)")
    await js("next", api + "const [s,t]=await call('next',{videoId:__ids[0],playlistId:'RDAMVM'+__ids[0],isAudioOnly:true});const j=JSON.parse(t);const tb=j.contents.singleColumnMusicWatchNextResultsRenderer.tabbedRenderer.watchNextTabbedResultsRenderer.tabs;return s+' tabs '+tb.map(x=>x.tabRenderer.title+':'+(x.tabRenderer.endpoint?.browseEndpoint?.browseId))+' q '+(tb[0].tabRenderer.content?.musicQueueRenderer?.content?.playlistPanelRenderer?.contents?.length)")
    await js("lrclib", "try{const r=await fetch('https://lrclib.net/api/search?q=indigo%20la%20End');return r.status+' '+(await r.text()).slice(0,300)}catch(e){return 'ERR '+e}")
    await js("autocomplete", api + "const [s,t]=await call('music/get_search_suggestions',{input:'indigo'});return s+' '+t.slice(0,300)")
    // 再生：プレーヤーがなければ watch を開く
    await js("mp", "const p=document.getElementById('movie_player');return p?Object.keys(Object.getPrototypeOf(p)).length+' '+['loadVideoById','cueVideoById','playVideo','seekTo','getPlayerState','getVideoData','setVolume'].map(k=>k+':'+typeof p[k]):'none'")
    await js("load", "const p=document.getElementById('movie_player');if(!p||!p.loadVideoById)return 'no';p.loadVideoById(__ids[0]);return 'ok'")
    for i in 0..<5 { try? await Task.sleep(for: .seconds(3)); await js("st\(i)", state) }
    let id = (try? await Box.shared.v.callAsyncJavaScript("return window.__ids[0]", arguments: [:], in: nil, contentWorld: .page)) as? String ?? "TqfxtSZrEfc"
    Box.shared.v.load(URLRequest(url: URL(string: "https://music.youtube.com/watch?v=\(id)")!))
    for i in 0..<6 { try? await Task.sleep(for: .seconds(4)); await js("watch\(i)", state) }
    await js("mp2", "const p=document.getElementById('movie_player');if(!p)return 'none';window.__t=[];const v=document.querySelector('video');['ended','playing','pause','loadedmetadata','error'].forEach(n=>addEventListener(n,e=>{if(e.target.tagName==='VIDEO')__t.push(n+'@'+Math.round(e.target.currentTime))},true));p.loadVideoById&&p.loadVideoById('4fndeDfaWCg');return ['loadVideoById','playVideo','seekTo','getPlayerState','getVideoData','getDuration','getAvailableQualityLevels'].map(k=>k+':'+typeof p[k])+''")
    for i in 0..<4 { try? await Task.sleep(for: .seconds(3)); await js("second\(i)", state) }
    await js("seek", "const p=document.getElementById('movie_player');p&&p.seekTo&&p.seekTo(100,true);return 'k'")
    try? await Task.sleep(for: .seconds(4)); await js("afterseek", state)
    await js("toend", "const p=document.getElementById('movie_player');p&&p.seekTo&&p.seekTo(p.getDuration()-3,true);return 'k'")
    try? await Task.sleep(for: .seconds(9)); await js("afterend", state + "")
    await js("events", "return JSON.stringify(window.__t)")
    log("DONE")
}
let state = "const p=document.getElementById('movie_player'),v=document.querySelector('video');return JSON.stringify({u:location.pathname+location.search,v:v&&{t:v.currentTime,d:v.duration,p:v.paused,m:v.muted,src:(v.currentSrc||'').slice(0,40),err:v.error&&v.error.code},st:p&&p.getPlayerState&&p.getPlayerState(),vd:p&&p.getVideoData&&p.getVideoData(),play:p&&p.getPlayerResponse&&(p.getPlayerResponse()||{}).playabilityStatus,ms:navigator.mediaSession.metadata&&navigator.mediaSession.metadata.title,body:document.body.innerText.slice(0,120)})"
