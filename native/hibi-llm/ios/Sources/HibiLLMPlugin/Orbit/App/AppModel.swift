import Foundation
import UIKit
import Observation
import WebKit

struct NowPlaying {
    weak var tab: BrowserTab?
    var title: String
    var by: String
    var playing: Bool
}

@MainActor
@Observable
final class AppModel {
    let settings: AppSettings
    let tabs: TabStore
    let skills: SkillStore
    let history: HistoryStore
    let localAI: LocalAI
    let assistant: AssistantEngine
    let extensions: ExtensionStore

    var showAssistant = false
    var showCommandBar = false
    /// 左端からのスワイプで出るサイドバー
    var showSidebar = false
    /// AI を全画面に広げているか（false ならページと上下に並ぶ）
    var assistantExpanded = false
    var showSettings = false
    var showSkills = false
    var showModels = false
    /// Comet 風の「…」メニュー
    var showPageMenu = false
    /// タブのカードの一覧
    var showDeck = false
    /// ブックマーク（最後のタブの先）
    var showShelf = false
    var showArchive = false
    /// ブックマークの並べ替え（Bing のトップページの「下の4つをえらぶ」から）
    var showFavorites = false
    var showDownloads = false
    /// リーダーで開いている本文
    var reader: ReaderArticle?
    /// 鳴っている動画・音楽（ミニプレーヤー）
    var media: NowPlaying?
    /// 画面の下に一瞬出す知らせ
    var toast: String?
    /// 知らせの絵（SF Symbols）。nil なら星（お気に入り）
    var toastIcon: String?

    /// 開いたときのアニメーション（LaunchIntroView）の黒い幕を出している
    var introCover = true
    /// アニメーションを始める（ひび手帳の中では yoi が出きってから。単独のアプリでは画面が出たらすぐ）
    var introGo = false
    /// 下のバー（FloatingBar）を下にしまっている（ひび手帳の中で、出入りするとき。ひび手帳のバーと入れかわる）
    var barTucked = false
    /// 下のバーのガラスの形の位置（画面全体の座標）と角の丸み。しまうときに、この形だけを写真にして下へ動かす
    var barFrame: CGRect = .zero
    var barCorner: CGFloat = 34

    /// 開いたときのアニメーションを始める（1回だけ。2回目からは何もしない）
    func startIntro() { if introCover { introGo = true } }
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    init() {
        let settings = AppSettings()
        let tabs = TabStore()
        let localAI = LocalAI()
        let history = HistoryStore()
        self.settings = settings
        self.tabs = tabs
        self.localAI = localAI
        self.history = history
        self.skills = SkillStore()
        let extensions = ExtensionStore()
        self.extensions = extensions
        tabs.extensions = extensions
        extensions.attach(to: tabs.configuration, tabs: tabs)
        if extensions.hasEnabled { tabs.holdLoads() }
        self.assistant = AssistantEngine(settings: settings, tabs: tabs, localAI: localAI)
        tabs.onPageVisited = { [weak history] url, title in history?.record(url: url, title: title) }
        tabs.adBlockLevel = settings.adBlockLevel // 前回のページを開き直す前に、広告を消すスクリプトを入れておく
        tabs.restoreSession()
        Task { await tabs.setAdBlock(settings.adBlockLevel) }
        Task {
            await extensions.start()
            tabs.releaseLoads()
            await extensions.updateIfStale()
        }
        Task { await DangerousSites.load() }
        tabs.downloads.onNotice = { [weak self] text, icon in self?.showToast(text, icon: icon, seconds: 2.4) }
        tabs.onTabClosed = { [weak self] tab in if self?.media?.tab === tab { self?.media = nil } }
        tabs.configuration.mediaKeeper.onChange = { [weak self] webView, on, title, by in self?.mediaChanged(webView, on, title, by) }
        tabs.configuration.bingBridge.app = self
        tabs.onSecurityNotice = { [weak self] text in self?.showToast(text, icon: "exclamationmark.shield.fill", seconds: 4) }
    }

    /// アプリが前面に来たとき：しばらく見ていないタブをしまい、モデルの状態を確かめる。
    func becameActive() {
        tabs.archiveStale(after: settings.autoArchive.interval)
        localAI.refresh()
        Task { await extensions.updateIfStale() }
        Task { await DangerousSites.load() } // 1日に1回、危険なサイトの一覧を新しくする
    }

    // MARK: Omnibox actions

    func openOrSearch(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let url = URLParser.url(from: text) {
            tabs.open(url)
        } else if let url = URLParser.searchURL(for: text, engine: settings.searchEngine) {
            tabs.open(url)
        }
    }

    func search(_ query: String) {
        guard let url = URLParser.searchURL(for: query, engine: settings.searchEngine) else { return }
        tabs.open(url)
    }

    /// Ask the assistant from anywhere (omnibox, start page). Attaches the current page if there is one.
    func ask(_ text: String, mode: SendMode = .auto) {
        let attach = mode == .web ? [] : currentPageAttachment()
        presentAssistant {
            self.assistant.send(text, attaching: attach, mode: mode)
        }
    }

    func run(_ skill: Skill, extra: String = "") {
        let attach: [BrowserTab]
        switch skill.scope {
        case .currentTab: attach = currentPageAttachment()
        case .allTabs: attach = tabs.currentSpaceTabs.filter { !$0.isBlank }
        case .none: attach = []
        }
        let extraTrimmed = extra.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = extraTrimmed.isEmpty ? skill.prompt : skill.prompt + "\n\n追加の指示: " + extraTrimmed
        let display = "/" + skill.name + (extraTrimmed.isEmpty ? "" : " " + extraTrimmed)
        presentAssistant {
            self.assistant.send(prompt, attaching: attach, displayText: display, mode: skill.usesAgent ? .agent : .chat)
        }
    }

    func showToast(_ text: String, icon: String? = nil, seconds: Double = 1.8) {
        toast = text
        toastIcon = icon
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self.toast = nil
        }
    }

    /// 表示中のページをお気に入りに登録する／外す（Safari の「お気に入りに追加」）。
    func toggleFavoriteForCurrentPage() {
        guard let tab = tabs.current, let url = tab.url else { return }
        let added = history.toggleFavorite(title: tab.displayTitle, url: url)
        Haptic.tap()
        showToast(added ? "ブックマークに入れました" : "ブックマークから外しました", icon: added ? "bookmark.fill" : "bookmark.slash")
    }

    // MARK: タブ・ブックマーク・リーダー

    func openBlankTab() {
        showDeck = false
        showShelf = false
        // 空のタブがあれば、増やさずにそこへ
        if let blank = tabs.currentSpaceTabs.first(where: \.isBlank) { tabs.select(blank) } else { tabs.newTab() }
    }

    /// ブックマークから開く：空のタブならそこで、そうでなければ新しいタブで
    func openFromShelf(_ url: URL) {
        if tabs.current?.isBlank ?? true { tabs.open(url) } else { tabs.newTab(url: url) }
        showShelf = false
    }

    func openReader() {
        guard let tab = tabs.current else { return }
        Task {
            if let article = await ReaderArticle.load(from: tab) {
                reader = article
            } else {
                showToast("このページには、読める本文が見つかりませんでした", icon: "doc.plaintext", seconds: 2.4)
            }
        }
    }

    // MARK: ミニプレーヤー

    /// 隠したタブ（そのタブで次の曲になっても、また出てこないように）
    var hiddenPlayerTab: UUID?

    /// ミニプレーヤーを出すか
    var showsPlayer: Bool {
        guard let tab = media?.tab, tab.id != hiddenPlayerTab else { return false }
        switch settings.miniPlayer {
        case .always: return true
        case .never: return false
        // 鳴っているページそのものを見ているときは、ページの操作ボタンと重なるので出さない
        case .elsewhere: return tab.id != tabs.current?.id
        }
    }

    /// 画面の下に出ているか（下の文字や知らせをよける）
    var playerAtBottom: Bool { showsPlayer && !settings.playerOnTop }

    private func mediaChanged(_ webView: WKWebView, _ on: Bool, _ title: String, _ by: String) {
        guard let tab = tabs.tabs.first(where: { $0.webView === webView }) else { return }
        if on {
            media = NowPlaying(tab: tab, title: title.isEmpty ? tab.displayTitle : title, by: by, playing: true)
        } else if media?.tab === tab {
            media?.playing = false
        }
    }

    func toggleMedia() {
        guard let tab = media?.tab else { return }
        Task {
            guard let result = try? await tab.runJS(MediaKeeper.toggle) else { return }
            if result == "none" { media = nil } else { media?.playing = result == "on" }
        }
    }

    /// 隠すだけ（再生は続く）
    func hidePlayer() {
        guard let media, let tab = media.tab else { return }
        hiddenPlayerTab = tab.id
        if media.playing { showToast("隠しました。再生は続いています", icon: "music.note", seconds: 2) }
    }

    func currentPageAttachment() -> [BrowserTab] {
        guard let current = tabs.current, !current.isBlank else { return [] }
        return [current]
    }

    private func presentAssistant(then action: @escaping @MainActor () -> Void) {
        let needsDelay = showSkills || showPageMenu
        showPageMenu = false
        showCommandBar = false
        showSidebar = false
        showSkills = false
        Task { @MainActor in
            if needsDelay { try? await Task.sleep(nanoseconds: 450_000_000) }
            self.showAssistant = true
            action()
        }
    }
}
