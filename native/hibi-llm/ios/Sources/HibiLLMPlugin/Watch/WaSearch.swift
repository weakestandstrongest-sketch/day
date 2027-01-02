import SwiftUI

/// 虫眼鏡：YouTube を探す。同じ言葉で X・Threads・Instagram も探せる
struct WaSearch: View {
    @Environment(WaModel.self) private var model
    @State private var text = ""
    @State private var asked = ""
    @State private var hints: [String] = []
    @State private var login = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("検索", text: $text).focused($focused).submitLabel(.search).autocorrectionDisabled().onSubmit { go(text) }
                    if !text.isEmpty { Button { text = ""; asked = ""; focused = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 30, height: 40).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("消す") }
                }
                .padding(.leading, 16).padding(.trailing, 8).frame(height: 50).glass(Capsule(), interactive: true)
                MuCircle(symbol: model.signedIn ? "person.crop.circle.fill" : "person.crop.circle", label: "アカウントと設定", size: 50) { login = true }
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            ScrollView {
                if focused, !text.isEmpty, text != asked { suggest } else if !asked.isEmpty { results } else { start }
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
        }
        .task(id: text) {
            guard focused, !text.isEmpty, text != asked else { hints = []; return }
            try? await Task.sleep(for: .milliseconds(180)); guard !Task.isCancelled else { return }
            let got = await WaModel.suggest(text); if !Task.isCancelled { hints = got }
        }
        .sheet(isPresented: $login) { WaAccount().environment(model) }
    }

    private func go(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines); guard !q.isEmpty else { return }
        text = q; asked = q; focused = false; model.remember(q)
    }

    private func line(_ q: String, _ symbol: String) -> some View {
        Button { Haptic.tick(); go(q) } label: { HStack(spacing: 14) { Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 22); Text(q).lineLimit(1); Spacer(minLength: 0) }.frame(height: 46).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    private var suggest: some View { LazyVStack(spacing: 0) { ForEach(hints, id: \.self) { line($0, "magnifyingglass") } }.padding(.horizontal, MuLook.edge).padding(.bottom, 40) }

    private var start: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !model.searches.isEmpty {
                HStack { Text("最近探したもの").font(.title3.bold()); Spacer(); Button("消す") { withAnimation { model.forget(nil) } }.font(.subheadline).foregroundStyle(.secondary) }
                LazyVStack(spacing: 0) { ForEach(model.searches, id: \.self) { q in line(q, "clock").contextMenu { Button("消す", systemImage: "trash", role: .destructive) { model.forget(q) } } } }
            }
            Text("ジャンル").font(.title3.bold()).padding(.top, 6)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(Array(model.genres.dropFirst().enumerated()), id: \.element.id) { i, g in
                    Button { Haptic.tap(); go(g.title) } label: {
                        ZStack(alignment: .bottomLeading) {
                            if let v = model.rows[g.id]?.videos.first { WaArt(item: v); LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom) } else { Color(hue: Double(i % 9) / 9, saturation: 0.45, brightness: 0.42) }
                            Text(g.title).font(.headline).lineLimit(1).padding(14)
                        }
                        .frame(height: 100).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(MuPress())
                }
            }
        }
        .padding(.horizontal, MuLook.edge).padding(.top, 10).padding(.bottom, 170)
    }

    private var results: some View {
        let page = model.rows["?" + asked]
        return LazyVStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                ForEach([WaPlace.x, .threads, .instagram], id: \.self) { p in
                    Button { Haptic.tap(); model.look(asked, on: p) } label: { HStack(spacing: 5) { Text(p.label); Image(systemName: "arrow.up.right").font(.caption2.bold()).foregroundStyle(.secondary) }.font(.subheadline.weight(.semibold)).padding(.horizontal, 15).frame(height: 40).background(.white.opacity(0.12), in: Capsule()) }.buttonStyle(MuPress()).accessibilityLabel("\(p.label) で探す")
                }
            }
            .padding(.horizontal, MuLook.edge)
            if let page {
                // ショートは上に横1列で。下は、ふつうの動画
                let (shorts, items) = model.sorted(asked)
                if shorts?.isEmpty != true {
                    VStack(alignment: .leading, spacing: 0) {
                        WaTitle(text: "ショート").padding(.top, -22)
                        if let shorts { WaStrip(items: shorts, cont: model.rows["?s|" + asked]?.cont ?? "") { await model.more("?s|" + asked) } } else { WaStripWait() }
                    }
                }
                if items.isEmpty, shorts?.isEmpty == true { WaTrouble(text: "見つかりませんでした", retry: nil) }
                LazyVStack(spacing: 16) {
                    ForEach(items) { i in WaLine(item: i) }
                    if !page.cont.isEmpty, !page.items.isEmpty { WaMore(id: page.cont) { await model.more("?" + asked) } }
                }
                .padding(.horizontal, MuLook.edge)
            } else { ProgressView().controlSize(.large).tint(.white).padding(.top, 100).frame(maxWidth: .infinity) }
        }
        .padding(.top, 10).padding(.bottom, 170)
        .task(id: asked) { await model.results(asked) }.task(id: asked) { await model.resultShorts(asked) }
    }
}

/// YouTube のログイン（yoi・ミュージックと同じ場所に覚える）
struct WaAccount: View {
    @Environment(WaModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var web = false
    var body: some View {
        NavigationStack {
            Group {
                if web { MuLogin(to: "https://m.youtube.com/") } else {
                    ScrollView { VStack(spacing: 18) {
                        Image(systemName: "person.crop.circle.fill").font(.system(size: 76)).foregroundStyle(.secondary)
                        Text(model.signedIn ? "ログインしています" : "ログインしていません").font(.title2.bold())
                        Text(model.signedIn ? "ジャンルとおすすめは、この YouTube のアカウントに合わせたものです。" : "ログインすると、YouTube があなたに合わせて選んだジャンルとおすすめが出ます。yoi かミュージックで済んでいれば、そのまま使えます。").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        if !model.signedIn { Button("YouTube にログイン") { web = true }.buttonStyle(.borderedProminent).tint(MuLook.accent).controlSize(.large).buttonBorderShape(.capsule) }
                        Button("読み込み直す") { dismiss(); Task { await model.loadHome(force: true) } }.foregroundStyle(.secondary)
                        settings
                    }
                    .padding(28) }
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了") { let again = web; dismiss(); if again { Task { await model.loadHome(force: true) } } } } }
            .toolbarTitleDisplayMode(.inline)
        }
        .presentationDetents([.large]).preferredColorScheme(.dark)
    }

    private var settings: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: $model.hideShorts) { row("ショートを隠す", "動画の画面と検索から消します。短い動画の画面は、TikTok とリールだけになります。") }
            Divider()
            Toggle(isOn: $model.showDislikes) { row("低評価の数を出す", "YouTube は数を出していないので、有志が集めたデータからの、およその数です。見ている動画の番号だけを送って調べます。") }
            Link(destination: URL(string: "https://returnyoutubedislike.com/")!) { Label("データ：Return YouTube Dislike", systemImage: "arrow.up.right.square").font(.footnote) }
        }
        .tint(MuLook.accent).padding(18).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous)).padding(.top, 14)
    }
    private func row(_ title: String, _ note: String) -> some View { VStack(alignment: .leading, spacing: 3) { Text(title); Text(note).font(.footnote).foregroundStyle(.secondary) } }
}
