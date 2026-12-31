import Foundation
import Observation

/// 翻訳用のAI（Hy-MT3 1.8B）。kotozute とミュージックの「訳」で、同じデータと同じモデルを使う
@Observable
final class Tongue: @unchecked Sendable {
    static let shared = Tongue()
    static let file = "Hy-MT3-1.8B-Q4_K_M.gguf"
    static let link = URL(string: "https://huggingface.co/tencent/Hy-MT3-1.8B-GGUF/resolve/main/Hy-MT3-1.8B-Q4_K_M.gguf")!
    /// 入れている途中なら 0〜1
    private(set) var progress: Double?
    /// 入れ終わる・消すたびに変わる
    private(set) var stamp = 0
    @ObservationIgnored let engine = LlamaEngine()
    /// 会話（Noct）のモデル。2つ同時にはメモリに置かない
    @ObservationIgnored weak var talk: LlamaEngine?
    @ObservationIgnored private var tidy: DispatchWorkItem?

    static var place: URL? { try? HibiLLMPlugin.fileURL(file) }
    var ready: Bool { _ = stamp; return Self.place.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
    func changed() { DispatchQueue.main.async { self.stamp += 1 } }
    func moved(_ p: Double?) { DispatchQueue.main.async { self.progress = p } }

    /// モデルを読む（もう読んであれば、すぐ返る）
    func load(_ done: @escaping (Result<[String: Any], Error>) -> Void) {
        guard let u = Self.place, FileManager.default.fileExists(atPath: u.path) else { return done(.failure(NSError(domain: "Tongue", code: 1, userInfo: [NSLocalizedDescriptionKey: "AIのデータが、まだ入っていません"]))) }
        DispatchQueue.main.async { self.tidy?.cancel(); self.tidy = nil }
        let go = { self.engine.load(url: u, nCtx: 4096, done) }
        if let talk { talk.rest(go) } else { go() }
    }
    static let options = LlamaEngine.Options(maxTokens: 1500, temperature: 0.3, topP: 0.8, renderSpecial: false, seed: 7)
    /// しばらく使わなければ、メモリを空ける
    func rest(_ after: Double = 60) {
        DispatchQueue.main.async {
            self.tidy?.cancel(); let w = DispatchWorkItem { self.engine.unload {} }; self.tidy = w
            DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: w)
        }
    }

    private func ask(_ order: String, _ text: String) async throws -> String {
        let clean = text.replacingOccurrences(of: "<｜", with: "<")
        let prompt = "<｜hy_begin▁of▁sentence｜><｜hy_User｜>\(order)\n\n\(clean)<｜hy_Assistant｜>"
        for _ in 0..<3 {
            _ = try await withCheckedThrowingContinuation { c in load { c.resume(with: $0) } }
            let box = Box()
            let r = try await withCheckedThrowingContinuation { c in engine.generate(prompt: prompt, opts: Self.options, onText: { box.add($0) }) { c.resume(with: $0) } }
            switch r["finish"] as? String {
            case "stop": return box.text.trimmingCharacters(in: .whitespacesAndNewlines)
            case "abort": try await Task.sleep(for: .milliseconds(400)) // kotozute が止めた。もう一度
            default: throw NSError(domain: "Tongue", code: 2, userInfo: [NSLocalizedDescriptionKey: "AIで訳せませんでした"])
            }
        }
        throw NSError(domain: "Tongue", code: 3, userInfo: [NSLocalizedDescriptionKey: "AIで訳せませんでした"])
    }
    private final class Box: @unchecked Sendable { private let l = NSLock(); private var s = ""; func add(_ t: String) { l.withLock { s += t } }; var text: String { l.withLock { s } } }

    /// 歌詞：前後の行も見ながら訳す。行の数がそろわなければ、1行ずつ
    func lyrics(_ lines: [String]) async throws -> [String: String] {
        let got = try await ask("Please translate the following song lyrics into Japanese. Translate line by line, keep exactly the same number of lines, and output only the translation. Make it natural and poetic Japanese:", lines.joined(separator: "\n"))
        let l = got.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if l.count == lines.count { return Dictionary(zip(lines, l), uniquingKeysWith: { a, _ in a }) }
        var o: [String: String] = [:]
        for x in lines { try Task.checkCancellation(); o[x] = try await ask("Translate the following text into Japanese. Note that you should only output the translated result without any additional explanation:", x).replacingOccurrences(of: "\n", with: " ") }
        return o
    }
}
