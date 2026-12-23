import SwiftUI

@main
struct UITestHost: App {
    @State private var model: AppModel = {
        OrbitEmbed.embedded = true
        let m = AppModel()
        for (t, u) in [("Wikipedia", "https://ja.wikipedia.org/"), ("GitHub", "https://github.com/"), ("Apple", "https://www.apple.com/jp/")] { m.history.addToSpeedDial(title: t, url: URL(string: u)!) }
        if !CommandLine.arguments.contains("intro") {
        m.tabs.open(URL(string: "https://ja.wikipedia.org/wiki/%E9%B4%A8%E5%B7%9D_(%E6%B7%80%E5%B7%9D%E6%B0%B4%E7%B3%BB)")!)
        m.tabs.newTab(url: URL(string: "https://www.apple.com/jp/")!)
        }
        if CommandLine.arguments.contains("intro") { m.tabs.newTab() } else { m.introCover = false }
        return m
    }()
    var body: some Scene {
        WindowGroup {
            BrowserView().environment(model).tint(Theme.accent).preferredColorScheme(CommandLine.arguments.contains("light") ? .light : .dark)
                .onAppear { if CommandLine.arguments.contains("intro") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { model.startIntro() } } }
        }
    }
}
