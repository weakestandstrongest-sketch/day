import SwiftUI

/// 曲を、自分で作った YouTube Music のプレイリストに入れる・外す画面
struct MuAddSheet: View {
    @Environment(MuPlayer.self) private var player
    @Environment(\.dismiss) private var dismiss
    let song: MuItem
    let login: () -> Void
    private enum Phase { case loading, ready, login, failed }
    @State private var phase = Phase.loading
    @State private var lists: [MuPick] = []
    @State private var busy: String?
    @State private var problem: String?
    @State private var leaving: MuPick?
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .loading: ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
                case .ready: list
                case .login: message("プレイリストに入れるには、YouTube へのログインが必要です", "ログインする") { login(); dismiss() }
                case .failed: message("プレイリストを読み込めませんでした", "もう一度") { phase = .loading; Task { await load() } }
                }
            }
            .navigationTitle("プレイリストに追加").toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task { await load() }
        .alert("新しいプレイリスト", isPresented: $naming) {
            TextField("名前", text: $name)
            Button("キャンセル", role: .cancel) {}
            Button("作って追加") { create() }
        } message: { Text("自分だけが見られるプレイリストを作って、この曲を入れます") }
        .alert("「\(leaving?.title ?? "")」から、この曲を外しますか？", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), presenting: leaving) { pick in
            Button("キャンセル", role: .cancel) {}
            Button("外す", role: .destructive) { remove(pick) }
        }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                row(id: "new", title: "新しいプレイリスト", sub: "") {
                    Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(MuLook.accent).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.1))
                } action: { name = ""; naming = true }
                ForEach(lists) { pick in
                    row(id: pick.id, title: pick.title, sub: pick.has ? "追加済み（押すと外せます）" : pick.sub, has: pick.has) { MuArt(url: MuItem.art(pick.art, 160)) } action: { if pick.has { leaving = pick } else { add(pick) } }
                }
            }
            .padding(.horizontal, MuLook.edge).padding(.bottom, 30)
        }
    }

    private func row(id: String, title: String, sub: String, has: Bool = false, @ViewBuilder art: () -> some View, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: {
            HStack(spacing: 14) {
                art().frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).lineLimit(1)
                    if !sub.isEmpty { Text(sub).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if busy == id { ProgressView() } else if has { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(MuLook.accent) }
            }
            .frame(minHeight: 66).contentShape(Rectangle())
        }
        .buttonStyle(MuPress()).disabled(busy != nil)
    }

    private func message(_ text: String, _ button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 18) {
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button(button, action: action).buttonStyle(.borderedProminent).tint(MuLook.accent).foregroundStyle(MuLook.ink).controlSize(.large).buttonBorderShape(.capsule)
        }
        .padding(30).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func load() async {
        do {
            try await player.engine.open()
            guard player.engine.signedIn else { phase = .login; return }
            lists = try await player.ownLists(for: song)
            phase = .ready
        } catch { if !Task.isCancelled { phase = .failed } }
    }

    private func add(_ pick: MuPick) {
        busy = pick.id
        Task {
            let why = await player.add(song, to: pick)
            busy = nil
            // もう入っていたとき：印を付けて、外せるようにする
            if let why { problem = why; if why.contains("もう入って"), let i = lists.firstIndex(where: { $0.id == pick.id }) { lists[i].has = true } } else { dismiss(); player.say("「\(pick.title)」に追加しました") }
        }
    }

    private func remove(_ pick: MuPick) {
        busy = pick.id
        Task {
            let why = await player.remove(song, from: pick.id)
            busy = nil
            if let why { problem = why } else { dismiss(); player.say("「\(pick.title)」から外しました") }
        }
    }

    private func create() {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        busy = "new"
        Task {
            let why = await player.createList(title, with: song)
            busy = nil
            if let why { problem = why } else { dismiss(); player.say("「\(title)」を作って追加しました") }
        }
    }
}
