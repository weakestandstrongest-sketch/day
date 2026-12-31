import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 共有の一覧の「ひび手帳に保存」：リンクの題名と絵を調べて、ジャンル・タグ・メモをつけて、アプリに渡す
final class ShareController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.close = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        let h = UIHostingController(rootView: ShareSheet(model: model))
        addChild(h); view.addSubview(h.view); h.view.frame = view.bounds; h.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; h.didMove(toParent: self)
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        Task { await model.start(items) }
    }
}

@MainActor
final class ShareModel: ObservableObject {
    @Published var url: URL?
    @Published var title = ""
    @Published var image: UIImage?
    @Published var looking = true
    @Published var failed = false
    @Published var genre = ""
    @Published var tags: [String] = []
    @Published var memo = ""
    @Published var genres: [String] = []
    @Published var allTags: [String] = []
    var close: () -> Void = {}
    private let store = UserDefaults.standard
    var lastGenre: String { store.string(forKey: "g") ?? "" }
    var lastTags: [String] { store.stringArray(forKey: "k") ?? [] }
    var hasLast: Bool { !lastGenre.isEmpty || !lastTags.isEmpty }

    func start(_ items: [NSExtensionItem]) async {
        if let u = HibiGroup.newest(LinkBox.meta), let d = try? Data(contentsOf: u), let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            genres = m["g"] as? [String] ?? []; allTags = m["k"] as? [String] ?? []
        }
        for i in items { if let u = await Self.link(i) { url = u; title = Self.words(i); break } }
        guard let url else { looking = false; failed = true; return }
        let f = await LinkFetch.look(url)
        if !f.title.isEmpty { title = f.title }
        image = f.image; looking = false
    }

    func again() { genre = lastGenre; tags = lastTags; save() }

    func save() {
        guard let url else { return }
        var m: [String: Any] = ["u": url.absoluteString, "t": title, "g": genre, "k": tags, "m": memo.trimmingCharacters(in: .whitespacesAndNewlines), "at": Int(Date().timeIntervalSince1970 * 1000)]
        if let image, let (d, w, h) = LinkFetch.jpeg(image) { m["img"] = d.base64EncodedString(); m["w"] = w; m["h"] = h }
        guard LinkBox.put(m) else { failed = true; return }
        store.set(genre, forKey: "g"); store.set(tags, forKey: "k")
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        close()
    }

    private static func words(_ i: NSExtensionItem) -> String {
        let t = (i.attributedTitle?.string ?? i.attributedContentText?.string ?? "")
        return String(t.replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
    }

    /// リンクそのものか、文の中のリンク
    private static func link(_ i: NSExtensionItem) async -> URL? {
        let a = i.attachments ?? []
        for p in a where p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let u = await load(p, UTType.url.identifier).flatMap({ URL(string: $0) }), ["http", "https"].contains(u.scheme?.lowercased() ?? "") { return u }
        }
        var texts: [String] = []
        for p in a where p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) { if let t = await load(p, UTType.plainText.identifier) { texts.append(t) } }
        if let t = i.attributedContentText?.string { texts.append(t) }
        let find = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        for t in texts {
            for r in find?.matches(in: t, range: NSRange(t.startIndex..., in: t)) ?? [] { if let u = r.url, ["http", "https"].contains(u.scheme?.lowercased() ?? "") { return u } }
        }
        return nil
    }

    private static func load(_ p: NSItemProvider, _ type: String) async -> String? {
        await withCheckedContinuation { c in
            p.loadItem(forTypeIdentifier: type, options: nil) { v, _ in
                if let u = v as? URL { c.resume(returning: u.absoluteString) } else if let s = v as? String { c.resume(returning: s) } else if let d = v as? Data { c.resume(returning: String(data: d, encoding: .utf8)) } else { c.resume(returning: nil) }
            }
        }
    }
}

struct ShareSheet: View {
    @ObservedObject var model: ShareModel
    @State private var asking = ""
    @State private var word = ""
    @State private var ask = false
    @FocusState private var typing: Bool

    init(model: ShareModel) { self.model = model }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("やめる") { model.close() }.buttonStyle(Pill())
                Spacer()
                Button("保存") { model.save() }.buttonStyle(Pill(on: true)).disabled(model.url == nil).opacity(model.url == nil ? 0.35 : 1)
            }
            .overlay { Text("保存").font(.system(size: 17, weight: .semibold)) }
            .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    head
                    if model.hasLast, model.url != nil {
                        Button { model.again() } label: {
                            HStack(spacing: 13) {
                                Image(systemName: "arrow.counterclockwise").font(.system(size: 17, weight: .medium))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("前と同じところへ").font(.system(size: 15, weight: .semibold))
                                    Text(([model.lastGenre] + model.lastTags.map { "# " + $0 }).filter { !$0.isEmpty }.joined(separator: "　")).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 13).background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain).padding(.top, 18)
                    }
                    label("ジャンル")
                    Flow {
                        ForEach(model.genres, id: \.self) { g in Button(g) { model.genre = model.genre == g ? "" : g }.buttonStyle(Chip(on: model.genre == g)) }
                        Button { open("ジャンル") } label: { Image(systemName: "plus") }.buttonStyle(Chip(on: false)).accessibilityLabel("ジャンルを足す")
                    }
                    label("タグ")
                    Flow {
                        ForEach(model.allTags, id: \.self) { k in
                            Button("# " + k) { if let i = model.tags.firstIndex(of: k) { model.tags.remove(at: i) } else { model.tags.append(k) } }.buttonStyle(Chip(on: model.tags.contains(k), line: true))
                        }
                        Button { open("タグ") } label: { Image(systemName: "plus") }.buttonStyle(Chip(on: false, line: true)).accessibilityLabel("タグを足す")
                    }
                    label("メモ")
                    TextField("気づいたこと", text: $model.memo, axis: .vertical).lineLimit(2...6).font(.system(size: 16)).focused($typing)
                        .padding(14).background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .tint(.primary)
        .background(Color(.systemBackground))
        .alert(asking + "を足す", isPresented: $ask) {
            TextField("名前", text: $word)
            Button("足す") { add() }
            Button("やめる", role: .cancel) {}
        }
    }

    private var head: some View {
        HStack(spacing: 14) {
            ZStack {
                Color(.secondarySystemFill)
                if let i = model.image { Image(uiImage: i).resizable().scaledToFill() } else if model.looking { ProgressView() } else { Image(systemName: "link").foregroundStyle(.secondary) }
            }
            .frame(width: 80, height: 80).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(model.failed ? "リンクが見つかりませんでした" : model.title.isEmpty ? (model.looking ? "調べています" : model.url?.host() ?? "") : model.title).font(.system(size: 16, weight: .semibold)).lineLimit(3)
                Text(model.url?.host()?.replacingOccurrences(of: "www.", with: "") ?? "").font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
    }

    private func label(_ t: String) -> some View { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 20).padding(.bottom, 9) }
    private func open(_ k: String) { asking = k; word = ""; ask = true }
    private func add() {
        let w = String(word.trimmingCharacters(in: CharacterSet(charactersIn: " 　#＃\n")).prefix(20)); guard !w.isEmpty else { return }
        if asking == "タグ" { if !model.allTags.contains(w) { model.allTags.append(w) }; if !model.tags.contains(w) { model.tags.append(w) } } else { if !model.genres.contains(w) { model.genres.append(w) }; model.genre = w }
    }
}

private struct Pill: ButtonStyle {
    var on = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 16, weight: .semibold)).foregroundStyle(on ? Color(.systemBackground) : .primary).padding(.horizontal, 19).frame(height: 44)
            .background(on ? Color.primary : Color(.secondarySystemFill), in: Capsule()).opacity(c.isPressed ? 0.6 : 1)
    }
}

private struct Chip: ButtonStyle {
    var on: Bool, line = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 15, weight: .semibold)).foregroundStyle(on ? Color(.systemBackground) : .primary).padding(.horizontal, 16).frame(height: 40)
            .background(on ? Color.primary : line ? .clear : Color(.secondarySystemFill), in: Capsule())
            .overlay { if line && !on { Capsule().strokeBorder(Color(.separator)) } }.opacity(c.isPressed ? 0.6 : 1)
    }
}

/// 左から順に並べて、入らなければ次の行へ
private struct Flow: Layout {
    var gap: CGFloat = 8
    private func spots(_ w: CGFloat, _ s: Subviews) -> ([CGPoint], CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0, out: [CGPoint] = []
        for v in s { let z = v.sizeThatFits(.unspecified); if x > 0, x + z.width > w { x = 0; y += h + gap; h = 0 }; out.append(CGPoint(x: x, y: y)); x += z.width + gap; h = max(h, z.height) }
        return (out, y + h)
    }
    func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { let w = p.width ?? 320; return CGSize(width: w, height: spots(w, subviews).1) }
    func placeSubviews(in b: CGRect, proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, q) in zip(subviews, spots(b.width, subviews).0) { v.place(at: CGPoint(x: b.minX + q.x, y: b.minY + q.y), anchor: .topLeading, proposal: ProposedViewSize(width: min(b.width, v.sizeThatFits(.unspecified).width), height: nil)) }
    }
}
