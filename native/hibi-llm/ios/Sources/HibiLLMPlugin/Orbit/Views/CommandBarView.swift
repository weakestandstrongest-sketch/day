import SwiftUI
import UIKit

/// 統合コマンドバー。入力欄は親指の届く下にあり、候補はその上に積み上がる。
/// URL・検索・AI への質問・Web 調べもの・ブラウザ操作・スキル・タブ・履歴を1か所で。
struct CommandBarView: View {
    @Environment(AppModel.self) private var app
    @State private var text = ""
    @FocusState private var focused: Bool
    /// 開いた直後だけ、入っている URL をまるごと選んでおく（そのまま打てば置きかわる）
    @State private var selectsURL = false
    /// 欄に実際に入力できるようになった
    @State private var began = false
    @State private var urlField: UITextField?
    /// まるごと選ばれた文字に、もう一度触った（1回目はコピーなどのメニューを出すので、選択は外さない）
    @State private var tappedOnce = false
    @State private var copied = false

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isCurrentURL: Bool { app.tabs.current?.url?.absoluteString == trimmed || (!trimmed.isEmpty && URLParser.searchWords(app.tabs.current?.url) == trimmed) }

    private func close() {
        focused = false
        app.showCommandBar = false
    }

    var body: some View {
        let space = app.tabs.currentSpace
        ZStack(alignment: .bottom) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 10) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        let tabs = matchingTabs
                        if !tabs.isEmpty {
                            section("開いているタブ") {
                                ForEach(tabs.prefix(5)) { tab in
                                    row("square.on.square", tab.displayTitle, URLParser.displayHost(tab.url)) {
                                        app.tabs.select(tab)
                                        close()
                                    }
                                }
                            }
                        }
                        let historyHits = (isSkillCommand || isCurrentURL) ? [] : app.history.search(trimmed, limit: 4)
                        if !historyHits.isEmpty {
                            section("履歴") {
                                ForEach(historyHits) { entry in
                                    row("clock.arrow.circlepath", entry.title.isEmpty ? entry.host : entry.title, entry.url) {
                                        if let url = URL(string: entry.url) { app.tabs.open(url) }
                                        close()
                                    }
                                }
                            }
                        }
                        let skills = matchingSkills
                        if !skills.isEmpty {
                            section("スキル") {
                                ForEach(skills) { skill in
                                    row(skill.icon, "/" + skill.name, skill.prompt) {
                                        app.run(skill, extra: skillExtra)
                                    }
                                }
                            }
                        }
                        if !trimmed.isEmpty && !isCurrentURL && !isSkillCommand {
                            section(nil) {
                                row("wand.and.stars", "AIに実行させる", "ブラウザを操作して代わりにやる") {
                                    app.ask(trimmed, mode: .agent)
                                }
                                row("globe", "Webでまとめて調べる", "AIが複数のページを読んで答える") {
                                    app.ask(trimmed, mode: .web)
                                }
                                row("sparkles", "AIに質問", trimmed) {
                                    app.ask(trimmed, mode: .chat)
                                }
                                row("magnifyingglass", "\(app.settings.searchEngine.name)で検索", trimmed) {
                                    app.search(trimmed)
                                    close()
                                }
                                if let url = URLParser.url(from: trimmed) {
                                    row("arrow.up.right", "開く", url.absoluteString) {
                                        app.tabs.open(url)
                                        close()
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                }
                .defaultScrollAnchor(.bottom)
                .scrollIndicators(.hidden)
                // 上へ流れた分は、時計の下へもぐらせず、手前で消す
                .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 12); Color.black } }

                engines
                HStack(spacing: 10) {
                    YoiMark(size: 22)
                    TextField("検索、URL、AIへの質問、/スキル", text: $text)
                        .focused($focused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.webSearch)
                        .submitLabel(.go)
                        .onSubmit(submit)
                        // まるごと選ばれているとき：1回目は選択を残したまま、標準のメニュー（コピー・ペースト）にまかせる。2回目は選択を外して、触った所にカーソルを置く
                        .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                            guard let field = urlField, let range = field.selectedTextRange, !range.isEmpty,
                                  range.start == field.beginningOfDocument, range.end == field.endOfDocument else { tappedOnce = false; return }
                            guard tappedOnce else { tappedOnce = true; return }
                            tappedOnce = false
                            guard let spot = field.closestPosition(to: tap.location) else { return }
                            DispatchQueue.main.async { field.selectedTextRange = field.textRange(from: spot, to: spot) }
                        })
                        .onChange(of: text) { tappedOnce = false; copied = false }
                    if !text.isEmpty {
                        Button {
                            text = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }
                        .accessibilityLabel("消去")
                    }
                    Button("閉じる") { close() }
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 16)
                .frame(height: 54)
                .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }
        }
        .task {
            // 出たとたんの focused = true は、画面が重いと効かないことがある。キーボードが出ていなければ、もう一度
            for _ in 0..<4 {
                try? await Task.sleep(for: .milliseconds(350))
                if Task.isCancelled || began { return }
                focused = false
                await Task.yield()
                focused = true
            }
        }
        .onAppear {
            if let url = app.tabs.current?.url { text = URLParser.searchWords(url) ?? url.absoluteString; selectsURL = true }
            focused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            began = true
            guard let field = note.object as? UITextField else { return }
            urlField = field
            guard selectsURL else { return }
            selectsURL = false
            // 始まった瞬間はカーソルが末尾に置き直されるので、そのあとで選ぶ
            DispatchQueue.main.async { field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument) }
        }
    }

    // MARK: Matching

    private var isSkillCommand: Bool { trimmed.hasPrefix("/") }

    private var skillQuery: String {
        guard isSkillCommand else { return "" }
        return String(trimmed.dropFirst()).components(separatedBy: " ").first ?? ""
    }

    private var skillExtra: String {
        guard isSkillCommand, let space = trimmed.firstIndex(of: " ") else { return "" }
        return String(trimmed[space...])
    }

    private var matchingSkills: [Skill] {
        if isSkillCommand {
            let q = skillQuery
            return app.skills.skills.filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }
        }
        return (trimmed.isEmpty || isCurrentURL) ? app.skills.skills : []
    }

    private var matchingTabs: [BrowserTab] {
        if isSkillCommand { return [] }
        let all = app.tabs.tabs.filter { !$0.isBlank && !$0.isPrivate && $0.id != app.tabs.current?.id }
        guard !trimmed.isEmpty, !isCurrentURL else { return all }
        return all.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(trimmed) ||
            ($0.url?.absoluteString.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    private func submit() {
        guard !trimmed.isEmpty else { return }
        if isSkillCommand, let skill = app.skills.skills.first(where: { $0.name == skillQuery }) ?? matchingSkills.first {
            app.run(skill, extra: skillExtra)
            return
        }
        if URLParser.url(from: trimmed) != nil || app.settings.omniboxDefault == .search {
            app.openOrSearch(trimmed)
            close()
        } else {
            app.ask(trimmed, mode: .auto)
        }
    }

    // MARK: Pieces

    /// 検索エンジンの切り替え。検索の結果を見ているときは、同じ言葉でそのまま検索し直す
    private var engines: some View {
        let now = app.settings.searchEngine
        return HStack(spacing: 4) {
            ForEach(now == .duckDuckGo ? [.google, .bing, .duckDuckGo] : [SearchEngine.google, .bing]) { engine in
                Button {
                    guard engine != now else { return }
                    app.settings.searchEngine = engine
                    if isCurrentURL, let words = URLParser.searchWords(app.tabs.current?.url) { app.search(words); close() }
                } label: {
                    Text(engine.name)
                        .font(.subheadline.weight(engine == now ? .semibold : .regular))
                        .foregroundStyle(engine == now ? Color.primary : Color.secondary)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background { if engine == now { Capsule().fill(Color.primary.opacity(0.14)).padding(.vertical, 4) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(engine.name)で検索する")
                .accessibilityAddTraits(engine == now ? .isSelected : [])
            }
            Spacer(minLength: 0)
            clips
        }
        .padding(.horizontal, 14)
        .animation(.snappy(duration: 0.25), value: now)
    }

    /// コピーとペースト。一部だけ選んでいればそこだけ、選んでいなければ全部をコピーする
    @ViewBuilder private var clips: some View {
        if !text.isEmpty {
            Button {
                var words = text
                if let field = urlField, let range = field.selectedTextRange, !range.isEmpty, let part = field.text(in: range), !part.isEmpty { words = part }
                UIPasteboard.general.string = words
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                copied = true
                Task { try? await Task.sleep(for: .seconds(1.6)); copied = false }
            } label: {
                Label(copied ? "完了" : "コピー", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("yoi.copy")
        }
        // 標準のペーストボタン：「ペーストを許可しますか」と毎回聞かれない
        PasteButton(payloadType: String.self) { items in
            guard let first = items.first else { return }
            let words = first.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
            Task { @MainActor in
                guard !words.isEmpty else { return }
                if let field = urlField, field.isFirstResponder { field.insertText(words) } else { text = words; focused = true }
            }
        }
        .labelStyle(.titleAndIcon)
        .buttonBorderShape(.capsule)
        .tint(Color(.systemGray3))
        .accessibilityIdentifier("yoi.paste")
    }

    private func section<Content: View>(_ title: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 8)
            }
            VStack(spacing: 0) {
                content()
            }
            .padding(.vertical, 4)
            .glass(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func row(_ icon: String, _ title: String, _ subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 32, height: 32)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
