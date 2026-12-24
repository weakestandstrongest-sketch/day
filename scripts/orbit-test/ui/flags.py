# テスト用の写しだけに、部品を外せる印をつける
import sys
root = sys.argv[1]
def sub(path, pairs):
    s = open(root + path).read()
    for a, b in pairs:
        assert s.count(a) == 1, (path, a, s.count(a))
        s = s.replace(a, b)
    open(root + path, "w").write(s)
sub("/Views/BrowserView.swift", [
    ("                        edgeStrips(side)\n", "                        if !flagged(\"noedge\") { edgeStrips(side) }\n"),
    ("including: app.settings.tabGestures && app.tabs.pickingTabID == nil", "including: !flagged(\"nodrag\") && app.settings.tabGestures && app.tabs.pickingTabID == nil"),
    ("                    .mask { RoundedRectangle(cornerRadius: corner(progress, k), style: .continuous).ignoresSafeArea() }\n", "                    .modifier(TestMask(r: corner(progress, k)))\n"),
])
s = open(root + "/Views/BrowserView.swift").read()
s += '''
func flagged(_ f: String) -> Bool { CommandLine.arguments.contains(f) }
struct TestMask: ViewModifier {
    let r: CGFloat
    func body(content: Content) -> some View {
        if flagged("nomask") { content } else { content.mask { RoundedRectangle(cornerRadius: r, style: .continuous).ignoresSafeArea() } }
    }
}
'''
open(root + "/Views/BrowserView.swift", "w").write(s)
sub("/Browser/BrowserTab.swift", [("        coordinator.installRefreshControl(on: webView)\n", "        if !flagged(\"norefresh\") { coordinator.installRefreshControl(on: webView) }\n")])
sub("/Views/Theme.swift", [("static let duration = 1.9", "static let duration = flagged(\"slowripple\") ? 14.0 : 1.9")])
