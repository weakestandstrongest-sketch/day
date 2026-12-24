import SwiftUI
import WebKit

func flagged(_ f: String) -> Bool { CommandLine.arguments.contains(f) }
func note(_ s: String) {
    let u = URL(fileURLWithPath: "/tmp/mu/log.txt"), l = s.replacingOccurrences(of: "\n", with: " ") + "\n"
    if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(l.data(using: .utf8)!); try? h.close() } else { try? l.write(to: u, atomically: true, encoding: .utf8) }
}

/// YouTube がテスト用サーバーでは音を出させないので、音だけ偽物のプレーヤーにする（曲の情報や一覧は本物）
let mock = #"""
(function(){ if (window.top !== window) return; var LEN = 14;
function wav(){ var r=8000,n=r*LEN,b=new ArrayBuffer(44+n*2),d=new DataView(b),s=function(o,t){for(var i=0;i<t.length;i++)d.setUint8(o+i,t.charCodeAt(i))};
 s(0,'RIFF');d.setUint32(4,36+n*2,true);s(8,'WAVEfmt ');d.setUint32(16,16,true);d.setUint16(20,1,true);d.setUint16(22,1,true);d.setUint32(24,r,true);d.setUint32(28,r*2,true);d.setUint16(32,2,true);d.setUint16(34,16,true);s(36,'data');d.setUint32(40,n*2,true);
 for(var i=0;i<n;i++)d.setInt16(44+i*2,Math.sin(i/r*440*6.283)*3000,true); return URL.createObjectURL(new Blob([b],{type:'audio/wav'})); }
var p=document.createElement('div'),v=document.createElement('video'),id=''; p.id='movie_player'; v.playsInline=true; p.appendChild(v); p.style.cssText='position:fixed;top:0;left:0;width:9px;height:9px';
var url=wav(); window.__loads=[];
p.loadVideoById=function(x,t){id=x;__loads.push(x);v.src=url;v.currentTime=t||0;}; p.playVideo=function(){var q=v.play();q&&q.catch(function(e){window.__playErr=String(e)})}; p.unMute=function(){}; p.getVideoData=function(){return{video_id:id}}; p.seekTo=function(t){v.currentTime=t}; p.getPlayerResponse=function(){return{playabilityStatus:{status:'OK'}}};
document.documentElement.insertBefore(p,document.documentElement.firstChild);
})();
"""#

@main struct Host: App { var body: some Scene { WindowGroup { Shell() } } }
struct Shell: View {
    @State private var player: MuPlayer?
    var body: some View {
        ZStack { Color.black.ignoresSafeArea(); if let player, !flagged("dump") { MuRoot(player: player) } }
            .task {
                guard player == nil else { return }
                OrbitEmbed.embedded = true
                if !flagged("keep") { for k in ["mu.queue", "mu.history", "mu.favorites", "mu.searches", "mu.autoplay"] { OrbitEmbed.defaults.removeObject(forKey: k) } }
                let p = MuPlayer()
                if flagged("mock") { p.engine.webView.configuration.userContentController.addUserScript(WKUserScript(source: mock, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .page)) }
                player = p
                if flagged("dump") { await dump(p) }
                if flagged("mock") { while true { try? await Task.sleep(for: .seconds(1)); try? String("\(p.current?.title ?? "-")|\(p.playing)|\(p.waiting)|\(Int(p.position))|\(Int(p.duration))|\(p.index)|\(p.queue.count)|\(p.lyrics.count)|\(p.lyricsState)|\(p.toast ?? "")").write(toFile: "/tmp/mu/state.txt", atomically: true, encoding: .utf8) } }
            }
    }
    func show(_ name: String, _ page: MuPage) {
        note("\(name): title=\(page.title) by=\(page.by) sub=\(page.sub) sub2=\(page.sub2) art=\(page.art.prefix(60)) list=\(page.playlist) radio=\(page.radio) desc=\(page.desc.count) cont=\(page.cont.prefix(8)) chips=\(page.chips.map(\.title).prefix(8))")
        for s in page.shelves.prefix(12) { note("   [\(s.style)] \(s.title) (\(s.items.count)) more=\(s.more?.id ?? "-") cont=\((s.cont ?? "").prefix(6)) " + s.items.prefix(3).map { "{\($0.kind) \($0.id.prefix(14)) 「\($0.title.prefix(24))」 by=\($0.artist.prefix(20)) sub=\($0.sub.prefix(36)) al=\($0.album?.id.prefix(8) ?? "-") d=\(Int($0.dur)) e=\($0.explicit) p=\($0.playlist.prefix(10)) art=\($0.art.isEmpty ? "NO" : "ok") w=\($0.wide)}" }.joined(separator: " ")) }
    }
    func dump(_ p: MuPlayer) async {
        func go(_ name: String, _ get: () async throws -> MuPage) async -> MuPage? { do { let r = try await get(); show(name, r); return r } catch { note("\(name) ERROR \(error) \((error as NSError).userInfo)"); return nil } }
        let home = await go("home") { try await p.page("FEmusic_home") }
        if let c = home?.cont, !c.isEmpty { _ = await go("home2") { try await p.more(c) } }
        let ex = await go("explore") { try await p.page("FEmusic_explore") }
        if let m = ex?.shelves.first(where: { $0.style == "moods" })?.items.first { _ = await go("mood \(m.title)") { try await p.page(m.id, m.params) } }
        if let m = ex?.shelves.first(where: { $0.more != nil })?.more { _ = await go("exmore") { try await p.page(m.id, m.params) } }
        let s = await go("search") { try await p.search("indigo la End") }
        for c in (s?.chips ?? []).prefix(5) { let r = await go("search:\(c.title)") { try await p.search("indigo la End", c.params) }
            if let one = r?.shelves.flatMap(\.items).first, one.kind != "song" { _ = await go("open \(one.kind)") { try await p.page(one.id, one.params) } }
            if let cc = r?.shelves.last?.cont, !cc.isEmpty { _ = await go("more:\(c.title)") { try await p.more(cc, search: true) } } }
        note("suggest \(await p.suggest("indigo"))")
        if let song = s?.shelves.flatMap(\.items).first(where: { $0.kind == "song" }) {
            let q = try? await p.engine.ask(MuQueuePage.self, "return await __mu.queue(v, l, '')", ["v": song.id, "l": "RDAMVM" + song.id]); note("queue \(q?.title ?? "-") \(q?.items.count ?? -1) lyrics=\(q?.lyrics ?? "") cont=\(q?.cont.prefix(6) ?? "") \(q?.items.prefix(3).map { "\($0.title)/\($0.artist)/\($0.album?.name ?? "-")/\($0.dur)" } ?? [])")
        }
        note("DONE")
    }
}
