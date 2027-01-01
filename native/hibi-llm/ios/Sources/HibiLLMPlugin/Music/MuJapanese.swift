import NaturalLanguage
import SwiftUI
#if canImport(Translation)
import Translation
#endif

/// 歌詞の日本語訳。訳すのは iPhone の中（Apple の「翻訳」）。歌詞をどこかへ送ることはない
/// 韓国語の行と英語の行がまざる曲が多いので、行ごとに言葉を見分けて、言葉ごとにまとめて訳す
enum MuTongue {
    struct Group: Equatable { var from: String; var lines: [String] }

    /// 訳がいる行を、言葉ごとに。日本語の行は入らない
    static func groups(_ lines: [MuLine]) -> [Group] {
        var texts: [String] = [], seen = Set<String>()
        for l in lines { let t = l.text.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty, seen.insert(t).inserted { texts.append(t) } }
        let kana = texts.contains(where: hasKana)
        var o: [Group] = [], latin: [String] = [], han: [String] = []
        func add(_ from: String, _ l: [String]) { if !l.isEmpty { o.append(.init(from: from, lines: l)) } }
        var hangul: [String] = []
        for t in texts where !hasKana(t) {
            let u = t.unicodeScalars
            if u.contains(where: { (0xAC00...0xD7A3).contains($0.value) }) { hangul.append(t) }
            else if u.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) { han.append(t) }
            else if t.filter(\.isLetter).count > 1 { latin.append(t) }
        }
        add("ko", hangul)
        if !kana { add(guess(han, among: [.simplifiedChinese, .traditionalChinese]) ?? "zh-Hans", han) } // かなのある曲の漢字だけの行は、日本語
        // 英語が少しまざるだけの日本語の曲でも、英語の行は訳す
        add(guess(latin, among: [.english, .spanish, .french, .italian, .german, .portuguese, .vietnamese, .indonesian]) ?? "en", latin)
        return o
    }
    private static func hasKana(_ s: String) -> Bool { s.unicodeScalars.contains { (0x3041...0x30FA).contains($0.value) } }
    private static func guess(_ lines: [String], among: [NLLanguage]) -> String? {
        guard !lines.isEmpty else { return nil }
        let r = NLLanguageRecognizer(); r.languageConstraints = among; r.processString(lines.joined(separator: "\n"))
        return r.dominantLanguage?.rawValue
    }
}

/// 訳をいつ頼むか：訳を出しているあいだ、まだ訳のない行があれば、言葉ごとに順番に
struct MuJapanese: ViewModifier {
    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(iOS 18.0, *) { content.modifier(MuTranslating()).modifier(MuThinking()) } else { content.modifier(MuThinking()) }
        #else
        content.modifier(MuThinking())
        #endif
    }
}

/// AI で訳すほう：8行ずつ。画面が裏にあるあいだは待つ（iPhone は、裏では AI の計算をさせてくれない）
private struct MuThinking: ViewModifier {
    @Environment(MuPlayer.self) private var player
    @Environment(\.scenePhase) private var phase
    @State private var task: Task<Void, Never>?
    private struct Need: Equatable { var song: String?, work: [MuTongue.Group], active: Bool }

    func body(content: Content) -> some View {
        content
            .onChange(of: Need(song: player.current?.id, work: player.japaneseWork, active: phase == .active), initial: true) { _, n in
                task?.cancel(); task = nil
                guard n.active, let song = n.song, let g = n.work.first, g.from == "ai" else { return }
                let some = Array(g.lines.prefix(8))
                task = Task { @MainActor in
                    do {
                        let r = try await Tongue.shared.lyrics(some)
                        // 途中で曲が変わっても、訳せたぶんは残す
                        player.gotJapanese(song, r, ai: true)
                    } catch { if !Task.isCancelled { player.noJapanese("AIで訳せませんでした。もう一度「訳」を押すと、やり直します") } }
                    Tongue.shared.rest()
                }
            }
            .onChange(of: Tongue.shared.stamp) { player.planJapanese() }
            .onDisappear { task?.cancel(); task = nil }
    }
}

#if canImport(Translation)
@available(iOS 18.0, *)
private struct MuTranslating: ViewModifier {
    @Environment(MuPlayer.self) private var player
    @State private var config: TranslationSession.Configuration?
    @State private var job: (song: String, group: MuTongue.Group)?

    func body(content: Content) -> some View {
        content
            .translationTask(config) { session in
                guard let job else { return }
                do {
                    // はじめての言葉なら、ここで iPhone が「言葉のデータを入れますか」と聞く
                    try await session.prepareTranslation()
                    let answers = try await session.translations(from: job.group.lines.map { .init(sourceText: $0) })
                    player.gotJapanese(job.song, Dictionary(answers.map { ($0.sourceText, $0.targetText) }, uniquingKeysWith: { a, _ in a }))
                    self.job = nil; next()
                } catch {
                    guard !Task.isCancelled else { return }
                    self.job = nil; player.noJapanese("いまは訳せませんでした。もう一度「訳」を押すと、やり直します")
                }
            }
            .onChange(of: player.japaneseWork, initial: true) { next() }
    }

    private func next() {
        guard let song = player.current?.id, let group = player.japaneseWork.first, group.from != "ai" else { return }
        if let job, job.song == song, job.group == group { return }
        job = (song, group)
        let from = Locale.Language(identifier: group.from)
        if config?.source == from { config?.invalidate() } else { config = .init(source: from, target: Locale.Language(identifier: "ja")) }
    }
}
#endif
