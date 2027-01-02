# 検索の結果を、作りもののデータにする
import sys
f=sys.argv[1]; s=open(f).read()
a='await row("?" + q) { try await self.search(q) }'; assert s.count(a)==1
s=s.replace(a,'await row("?" + q) { try? await Task.sleep(for: .seconds(1)); return fakePage(false) }')
a='try await self.desk.ask(WaPage.self, "return await __wa.search(q, \'EgIQCQ==\')", ["q": q])'; assert s.count(a)==1
s=s.replace(a,'try await { try await Task.sleep(for: .seconds(4)); return fakePage(true) }()')
s+='''
func fakePage(_ tall: Bool) -> WaPage {
    func one(_ i: Int, _ kind: String, _ tall: Bool?) -> WaItem { try! JSONDecoder().decode(WaItem.self, from: JSONSerialization.data(withJSONObject: ["kind": kind, "id": "x\\(kind)\\(i)\\(tall == true)", "title": (kind == "short" ? "ショート" : tall == true ? "たて長" : "よこの動画") + " \\(i)", "by": "見本", "byId": "", "byArt": "", "art": "", "dur": kind == "short" ? "" : "3:2\\(i % 10)", "views": "1万 回", "when": "1 日前", "live": false].merging(tall == nil ? [:] : ["tall": tall!]) { $1 })) }
    var p = WaPage()
    p.items = tall ? (0..<16).map { one($0, "short", nil) } : (0..<12).map { $0 % 3 == 1 ? one($0, "short", nil) : $0 % 5 == 2 ? one($0, "video", true) : one($0, "video", nil) }
    p.cont = tall ? "x" : ""; return p
}
'''
open(f,'w').write(s)
