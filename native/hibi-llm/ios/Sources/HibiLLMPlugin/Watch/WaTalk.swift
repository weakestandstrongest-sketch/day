import SwiftUI

/// 「1:50」のような時刻を探す・チャプターを読み取る
enum WaTime {
    static let blue = Color(red: 0.36, green: 0.67, blue: 1)
    private static let shape = try! NSRegularExpression(pattern: #"(?<![\d:：.])(?:(\d{1,2})[:：])?(\d{1,3})[:：]([0-5]\d)(?![\d:：])"#)

    private static func hits(_ text: String) -> [(NSRange, Double)] {
        let s = text as NSString
        return shape.matches(in: text, range: NSRange(location: 0, length: s.length)).map { m in
            let n = (1...3).map { m.range(at: $0).location == NSNotFound ? 0 : Double(s.substring(with: m.range(at: $0))) ?? 0 }
            return (m.range, n[0] * 3600 + n[1] * 60 + n[2])
        }
    }

    /// 時刻のところだけ、押せる印をつけた文。動画より長い時刻は、時刻とはみなさない（「22:30 に集合」など）
    static func linked(_ text: String, upTo end: Double) -> AttributedString {
        let s = text as NSString
        var out = AttributedString(), at = 0
        for (range, t) in hits(text) where end <= 0 || t <= end {
            out += AttributedString(s.substring(with: NSRange(location: at, length: range.location - at)))
            var part = AttributedString(s.substring(with: range))
            part.link = URL(string: "hibi-time:\(Int(t))")
            out += part
            at = range.location + range.length
        }
        out += AttributedString(s.substring(from: at))
        return out
    }

    /// YouTube がくれた一覧。なければ、説明に並んだ時刻（0:00 から始まり、3つ以上、だんだん進む）から
    static func chapters(_ d: WaDetail?) -> [WaChapter] {
        guard let d else { return [] }
        if let l = d.chapters, l.count > 1 { return l }
        var out: [WaChapter] = []
        for line in d.desc.components(separatedBy: .newlines) {
            guard let (range, t) = hits(line).first, range.location < 6 else { continue }
            let junk = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–—~〜:：・|｜()（）[]【】▶►"))
            let title = (line as NSString).substring(from: range.location + range.length).trimmingCharacters(in: junk)
            if title.isEmpty { continue }
            if let last = out.last, t <= last.t { return [] }
            out.append(WaChapter(t: t, title: title))
        }
        return out.count >= 3 && out[0].t == 0 ? out : []
    }
}

/// 時刻を押すと、その場面へ飛ぶ文
struct WaTimed: View {
    @Environment(WaModel.self) private var model
    let text: String
    var body: some View {
        Text(WaTime.linked(text, upTo: model.duration)).font(.subheadline).tint(WaTime.blue)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "hibi-time", let t = Double(url.absoluteString.dropFirst("hibi-time:".count)) else { return .systemAction }
                model.jump(t); return .handled
            })
    }
}

/// 映像のすぐ下までの高さのシート
private struct WaLow: ViewModifier {
    let tall: CGFloat
    /// 高さの指定には、画面のいちばん下のあき（iPhone のバーのところ）を含めない
    private var foot: CGFloat { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom }.first ?? 0 }
    func body(content: Content) -> some View {
        content.presentationDetents(tall > 260 ? [.height(tall - foot)] : [.medium, .large]).presentationBackgroundInteraction(tall > 260 ? .enabled : .automatic)
            .presentationDragIndicator(.visible).preferredColorScheme(.dark)
    }
}

/// コメント
struct WaCommentSheet: View {
    @Environment(WaModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let token: String
    /// 画面の下からの高さ（映像が隠れない、いちばん高いところ）
    var tall: CGFloat = 0
    @State private var list: [WaComment] = []
    @State private var cont = ""
    @State private var state = "読み込んでいます"
    var body: some View {
        NavigationStack {
            ScrollView {
                if list.isEmpty { Text(state).foregroundStyle(.secondary).padding(.top, 80).frame(maxWidth: .infinity) }
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(list) { c in WaTalkRow(c: c, deep: 0) { dismiss() } }
                    if !list.isEmpty, !cont.isEmpty { WaMore(id: cont) { await load(cont) } }
                }
                .padding(MuLook.edge)
            }
            .navigationTitle("コメント").toolbarTitleDisplayMode(.inline)
        }
        .modifier(WaLow(tall: tall))
        .task { if list.isEmpty { await load(token) } }
    }
    private func load(_ t: String) async {
        guard !t.isEmpty else { state = "コメントはありません"; return }
        guard let got = try? await model.comments(t) else { if !Task.isCancelled { cont = ""; state = "コメントを読み込めませんでした" }; return }
        let have = Set(list.map(\.id)); list += got.items.filter { !have.contains($0.id) }; cont = got.items.isEmpty ? "" : got.cont
        if list.isEmpty { state = "コメントはありません" }
    }
}

/// コメント1つと、その返信
private struct WaTalkRow: View {
    @Environment(WaModel.self) private var model
    let c: WaComment
    /// 何段目の返信か（字下げは2段目まで）
    let deep: Int
    let leave: () -> Void
    @State private var open = false
    @State private var busy = false
    @State private var failed = false
    @State private var list: [WaComment] = []
    @State private var cont = ""

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { if let id = c.byId, !id.isEmpty { Haptic.tap(); leave(); model.channel(id, c.by, c.art) } } label: { WaFace(url: c.art, size: deep == 0 ? 36 : 28) }
                .buttonStyle(MuPress()).disabled((c.byId ?? "").isEmpty).accessibilityLabel("\(c.by) のチャンネル")
            VStack(alignment: .leading, spacing: 4) {
                Text(c.by + (c.when.isEmpty ? "" : "・" + c.when)).font(.footnote).foregroundStyle(.secondary)
                WaTimed(text: c.text).contextMenu { Button("コピー", systemImage: "doc.on.doc") { UIPasteboard.general.string = c.text } }
                if !c.likes.isEmpty { Label(c.likes, systemImage: "hand.thumbsup").font(.caption).foregroundStyle(.secondary).padding(.top, 2) }
                if let more = c.more, !more.isEmpty { button(more) } else if !c.replies.isEmpty { Label(c.replies, systemImage: "bubble.left").font(.caption).foregroundStyle(.secondary) }
                if deep >= 2 { replies }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if deep < 2, open { replies.padding(.leading, deep == 0 ? 48 : 40) }
    }

    private func button(_ token: String) -> some View {
        Button { Haptic.tap(); withAnimation(MuLook.spring) { open.toggle() }; if open, list.isEmpty { Task { await load(token) } } } label: {
            HStack(spacing: 6) {
                Text(open ? "返信を閉じる" : c.replies.isEmpty ? "返信を見る" : c.replies.last?.isNumber == true || c.replies.hasSuffix("万") ? "\(c.replies) 件の返信" : c.replies)
                if busy { ProgressView().controlSize(.mini).tint(WaTime.blue) } else { Image(systemName: "chevron.down").font(.caption.bold()).rotationEffect(.degrees(open ? 180 : 0)) }
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(WaTime.blue).frame(minHeight: 40).contentShape(Rectangle())
        }
        .buttonStyle(MuPress())
    }

    @ViewBuilder private var replies: some View {
        if open {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(list) { r in WaTalkRow(c: r, deep: deep + 1, leave: leave) }
                if failed { Text("返信を読み込めませんでした").font(.footnote).foregroundStyle(.secondary) }
                if !cont.isEmpty, !list.isEmpty {
                    Button { Haptic.tap(); Task { await load(cont) } } label: { HStack(spacing: 6) { Text("ほかの返信を見る"); if busy { ProgressView().controlSize(.mini).tint(WaTime.blue) } }.font(.subheadline.weight(.semibold)).foregroundStyle(WaTime.blue).frame(minHeight: 40).contentShape(Rectangle()) }.buttonStyle(MuPress())
                }
            }
        }
    }

    private func load(_ t: String) async {
        guard !busy else { return }
        busy = true; failed = false; defer { busy = false }
        guard let got = try? await model.comments(t), !got.items.isEmpty else { if list.isEmpty { failed = true } else { cont = "" }; return }
        let have = Set(list.map(\.id))
        withAnimation(.easeOut(duration: 0.2)) { list += got.items.filter { !have.contains($0.id) }; cont = got.cont }
    }
}

/// 絵（アドレスだけのもの）
struct WaPic: View {
    let url: String
    @State private var image: UIImage?
    var body: some View {
        Color.white.opacity(0.07).overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }.clipped()
            .task(id: url) {
                guard let u = URL(string: url) else { return }
                if let hit = MuImages.shared.ready(u) { image = hit; return }
                if let got = await MuImages.shared.load(u), !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { image = got } }
            }
            .accessibilityHidden(true)
    }
}

/// チャプターの一覧。いまのところが明るく、押すとその場面へ
struct WaChapterSheet: View {
    @Environment(WaModel.self) private var model
    let item: WaItem
    var tall: CGFloat = 0
    /// 動画に合わせて一覧を送る（自分で動かしたら止める）
    @State private var follow = true

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 0.5)) { time in
                let now = model.chapter(at: model.time(at: time.date))?.t
                ScrollViewReader { list in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(model.chapters) { c in
                                Button { follow = true; model.jump(c.t) } label: { row(c, on: c.t == now) }.buttonStyle(MuPress()).id(c.t).accessibilityAddTraits(c.t == now ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in if follow { withAnimation(MuLook.spring) { follow = false } } })
                    .onChange(of: now, initial: true) { if follow, let now { withAnimation(MuLook.spring) { list.scrollTo(now, anchor: .center) } } }
                    .overlay(alignment: .bottom) {
                        if !follow {
                            Button { Haptic.tap(); withAnimation(MuLook.spring) { follow = true; if let now { list.scrollTo(now, anchor: .center) } } } label: { Text("動画に合わせる").font(.subheadline.weight(.semibold)).padding(.horizontal, 20).frame(height: 44).contentShape(Capsule()) }
                                .buttonStyle(.plain).glass(Capsule(), interactive: true).padding(.bottom, 18).transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                    }
                }
            }
            .navigationTitle("チャプター").toolbarTitleDisplayMode(.inline)
        }
        .modifier(WaLow(tall: tall))
    }

    private func row(_ c: WaChapter, on: Bool) -> some View {
        HStack(spacing: 14) {
            Group { if c.art.isEmpty { WaArt(item: item, small: true) } else { WaPic(url: c.art) } }.frame(width: 128, height: 72).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(c.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Text(c.t.clock).font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(WaTime.blue).padding(.horizontal, 8).padding(.vertical, 3).background(WaTime.blue.opacity(0.18), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, MuLook.edge).padding(.vertical, 10).background(.white.opacity(on ? 0.1 : 0)).contentShape(Rectangle())
    }
}
