import sys,re
f=sys.argv[1]; s=open(f).read()
s=re.sub(r'https://(m\.youtube|www\.instagram|www\.threads|www\.tiktok|x)\.com','https://example.invalid',s)
s+='''
extension WaModel {
    func testWatch(_ id: String) { var i = WaItem(); i.id = id; i.title = "見本の動画"; i.by = "見本"; current = i; loaded = id; wide = true; duration = 600; markedAt = .distantPast }
    func testBeat(t: Double, on: Bool, pip: Bool) { loaded = current?.id; heard(["name": "time", "id": loaded ?? "", "want": loaded ?? "", "t": t, "d": 600.0, "on": on, "wait": false, "ad": false, "pip": pip]) }
    func testEnd() { heard(["name": "ended", "want": loaded ?? ""]) }
    func testOld(hours: Double) { save(WaNow(item: current!, t: 50, d: 600, wide: true, at: Date().addingTimeInterval(-hours * 3600)), "wa.now") }
}
'''
open(f,'w').write(s)
