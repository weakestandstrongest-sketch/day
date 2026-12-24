import SwiftUI
import UIKit

/// 「…」のメニュー：上にアドレス、よく使う4つ、ページ・AI・ブラウザの順に並ぶ
struct PageMenuSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var zoom = 1.0

    var body: some View {
        let tab = app.tabs.current
        let hasPage = !(tab?.isBlank ?? true)
        ScrollView {
            VStack(spacing: 12) {
                addressRow(tab, hasPage)
                tiles(tab, hasPage)
                if hasPage { pageCard(tab) }
                card {
                    row("text.alignleft", "要約する", "ページの短いまとめ", enabled: hasPage) { if let skill = app.skills.skill(named: "要約") ?? app.skills.skills.first { app.run(skill) } }
                    row("character.bubble", "ページを翻訳", enabled: hasPage) { if let skill = app.skills.skill(named: "翻訳") { app.run(skill) } }
                    row("sparkles", "AI に聞く", hasPage ? "このページについて、または何でも" : "何でも") { close { app.showAssistant = true } }
                    row("wand.and.stars", "スキル", "よく使う頼みごと") { close { app.showSkills = true } }
                }
                extensions(hasPage)
                card {
                    row("arrow.down.circle", "ダウンロード", value: app.tabs.downloads.items.isEmpty ? nil : "\(app.tabs.downloads.items.count)") { close { app.showDownloads = true } }
                    row("eyeglasses", "プライベートタブ") { close { app.tabs.newTab(in: BrowserSpace.privateID) } }
                    row("gearshape", "設定") { close { app.showSettings = true } }
                }
            }
            .padding(14)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        .onAppear { zoom = tab?.zoom ?? 1 }
    }

    /// 閉じきってから次の画面を出す
    private func close(_ then: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42, execute: then)
    }

    private func addressRow(_ tab: BrowserTab?, _ hasPage: Bool) -> some View {
        HStack(spacing: 0) {
            icon("chevron.backward", "戻る", tab?.canGoBack ?? false) { tab?.goBack(); dismiss() }
            icon("chevron.forward", "進む", tab?.canGoForward ?? false) { tab?.goForward(); dismiss() }
            Button { close { app.showCommandBar = true } } label: {
                HStack(spacing: 6) {
                    if hasPage { Image(systemName: tab?.url?.scheme == "https" ? "lock.fill" : "lock.open.fill").font(.caption).foregroundStyle(tab?.url?.scheme == "https" ? Color.secondary : Color.orange) }
                    Text(hasPage ? URLParser.displayHost(tab?.url) : "検索・アドレス").lineLimit(1)
                }
                .frame(maxWidth: .infinity).frame(height: 50).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            icon("link", "URL をコピー", hasPage) { UIPasteboard.general.url = tab?.url; dismiss(); app.showToast("URL をコピーしました", icon: "link") }
            icon((tab?.isLoading ?? false) ? "xmark" : "arrow.clockwise", "再読み込み", hasPage) { if let tab { tab.isLoading ? tab.stopLoading() : tab.reload() }; dismiss() }
        }
        .background(Color.primary.opacity(0.08), in: Capsule())
    }

    private func icon(_ symbol: String, _ label: String, _ enabled: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: { Image(systemName: symbol).font(.system(size: 17, weight: .medium)).frame(width: 44, height: 50).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.3).accessibilityLabel(label)
    }

    private func tiles(_ tab: BrowserTab?, _ hasPage: Bool) -> some View {
        let saved = app.history.isFavorite(tab?.url), pinned = tab?.isPinned ?? false
        return HStack(spacing: 9) {
            if let url = tab?.url {
                ShareLink(item: url) { tile("square.and.arrow.up", "共有") }.buttonStyle(.plain)
            } else {
                tile("square.and.arrow.up", "共有").opacity(0.35)
            }
            Button { if let tab { app.tabs.togglePin(tab) }; Haptic.tap(); dismiss() } label: { tile(pinned ? "pin.fill" : "pin", pinned ? "外す" : "ピン留め") }
                .buttonStyle(.plain).disabled(!hasPage).opacity(hasPage ? 1 : 0.35)
            Button { dismiss(); app.toggleFavoriteForCurrentPage() } label: { tile(saved ? "bookmark.fill" : "bookmark", saved ? "外す" : "ブックマーク") }
                .buttonStyle(.plain).disabled(!hasPage).opacity(hasPage ? 1 : 0.35)
            Button { close { tab?.findInPage() } } label: { tile("text.magnifyingglass", "ページ内") }
                .buttonStyle(.plain).disabled(!hasPage).opacity(hasPage ? 1 : 0.35)
        }
    }

    private func tile(_ symbol: String, _ title: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 21)).frame(height: 24)
            Text(title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 78)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
    }

    private func pageCard(_ tab: BrowserTab?) -> some View {
        card {
            row("doc.plaintext", "リーダーで読む", "本文だけの読みやすい表示") { dismiss(); app.openReader() }
            row("pip.enter", "動画を小窓で見る") {
                dismiss()
                Task { if let problem = await tab?.togglePictureInPicture() { app.showToast(problem, icon: "pip") } }
            }
            if app.hiddenPlayerTab != nil, app.media?.tab?.id == app.hiddenPlayerTab, app.settings.miniPlayer != .never {
                row("music.note", "ミニプレーヤーをまた出す") { app.hiddenPlayerTab = nil; dismiss() }
            }
            HStack(spacing: 14) {
                Image(systemName: "textformat.size").font(.system(size: 18)).frame(width: 28)
                Text("表示の大きさ")
                Spacer(minLength: 0)
                step("minus", "小さく") { zoom = (tab?.zoom ?? 1) - 0.1 }
                Text("\(Int((zoom * 100).rounded()))%").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 48)
                step("plus", "大きく") { zoom = (tab?.zoom ?? 1) + 0.1 }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 54)
            .overlay(alignment: .bottom) { line }
            .onChange(of: zoom) { tab?.setZoom(zoom); zoom = tab?.zoom ?? 1 }
            row("eye.slash", "要素を隠す", app.tabs.hiddenCountForCurrent > 0 ? "\(app.tabs.hiddenCountForCurrent) 件を隠しています" : nil) { close { app.tabs.startPicking() } }
            if app.tabs.hiddenCountForCurrent > 0 {
                row("eye", "隠した要素を元に戻す") { app.tabs.resetHidden(); dismiss() }
            }
            row("desktopcomputer", (tab?.desktopMode ?? false) ? "スマホ用の表示に戻す" : "パソコン用の表示") { dismiss(); tab?.toggleDesktopMode() }
        }
    }

    @ViewBuilder
    private func extensions(_ hasPage: Bool) -> some View {
        let list = app.extensions.items.filter { app.extensions.running.contains($0.id) }
        card {
            ForEach(list) { item in
                row("puzzlepiece.extension", item.name, "このページでの動き", enabled: hasPage) { close { app.extensions.pressButton(item.id) } }
            }
            Menu {
                Picker("広告ブロック", selection: Binding(get: { app.settings.adBlockLevel }, set: { level in
                    app.settings.adBlockLevel = level
                    Task { await app.tabs.setAdBlock(level); app.tabs.current?.reload() }
                })) { ForEach(AdBlockLevel.allCases) { Text($0.label).tag($0) } }
            } label: { rowLabel("shield.lefthalf.filled", "yoi の広告ブロック", nil, app.settings.adBlockLevel.label, true) }
                .tint(.primary)
        }
    }

    private func step(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button { Haptic.tick(); action() } label: { Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40).background(Color.primary.opacity(0.1), in: Circle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func row(_ symbol: String, _ title: String, _ sub: String? = nil, value: String? = nil, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: { rowLabel(symbol, title, sub, value, enabled) }
            .buttonStyle(.plain)
            .disabled(!enabled)
    }

    private func rowLabel(_ symbol: String, _ title: String, _ sub: String?, _ value: String?, _ enabled: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18)).frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let sub { Text(sub).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            if let value { Text(value).font(.subheadline).foregroundStyle(.secondary) }
        }
        .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.5))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { line }
    }

    private var line: some View { Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1).padding(.leading, 58) }
}
