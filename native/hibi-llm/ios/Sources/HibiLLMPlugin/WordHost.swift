import AVFoundation
import NaturalLanguage
import Speech
import SwiftUI
import UIKit
import Vision
#if canImport(Translation)
import Translation
#endif

/// 翻訳アプリ kotozute（words/）の iPhone 側：Apple の「翻訳」・声を聞く・読み上げる・写真の字を読む。どれも iPhone の中だけ
@MainActor
final class WordHost: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = WordHost()
    var tell: (([String: Any]) -> Void)?

    func run(_ m: [String: Any]) async -> [String: Any] {
        let text = m["text"] as? String ?? "", from = m["from"] as? String ?? "", to = m["to"] as? String ?? "", lang = m["lang"] as? String ?? ""
        switch m["do"] as? String ?? "" {
        case "can":
            #if canImport(Translation)
            if #available(iOS 18.0, *) { return ["apple": "ok"] }
            #endif
            return ["apple": "old"]
        case "guess":
            let r = NLLanguageRecognizer(); r.processString(text)
            guard let l = r.dominantLanguage else { return [:] }
            return ["lang": l == .simplifiedChinese ? "zh" : l.rawValue]
        case "apple", "data":
            #if canImport(Translation)
            if #available(iOS 18.0, *) { return await AppleTongue.shared.ask(text, Self.id(from), Self.id(to), data: m["do"] as? String == "data") }
            #endif
            return ["err": "iPhoneの翻訳は、iOS 18から使えます"]
        case "say": return say(text, lang)
        case "hush": synth.stopSpeaking(at: .immediate); return [:]
        case "hear": return await hear(lang)
        case "deaf": deaf(); return [:]
        case "read": return await Self.read(m["img"] as? String ?? "", lang)
        default: return [:]
        }
    }
    private static func id(_ s: String) -> String { s == "zh" ? "zh-Hans" : s }

    // MARK: - 読み上げ
    private lazy var synth: AVSpeechSynthesizer = { let s = AVSpeechSynthesizer(); s.delegate = self; return s }()
    private static let place = ["ja": "ja-JP", "en": "en-US", "ko": "ko-KR", "zh": "zh-CN", "zh-Hant": "zh-TW", "fr": "fr-FR", "es": "es-ES", "de": "de-DE", "it": "it-IT", "pt": "pt-BR", "ru": "ru-RU", "th": "th-TH", "vi": "vi-VN", "id": "id-ID", "ar": "ar-SA", "hi": "hi-IN", "tr": "tr-TR", "uk": "uk-UA", "pl": "pl-PL", "nl": "nl-NL"]
    private func say(_ t: String, _ lang: String) -> [String: Any] {
        let code = Self.place[lang] ?? lang
        let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == code && !$0.voiceTraits.contains(.isNoveltyVoice) }
        guard let v = all.max(by: { $0.quality.rawValue < $1.quality.rawValue }) ?? AVSpeechSynthesisVoice(language: code) else { return ["err": "この言葉の声が、iPhoneに入っていません"] }
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: t); u.voice = v; synth.speak(u); return [:]
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in if !self.synth.isSpeaking { self.tell?(["k": "said"]) } } }

    // MARK: - 聞く
    private var mic: AVAudioEngine?, ear: Ear?, was: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?, turn = 0
    private func hear(_ lang: String) async -> [String: Any] {
        deaf(); turn += 1; let me = turn
        guard !VoiceNotes.busy else { return ["err": "tsumugiで録音しているあいだは、話して入れられません"] }
        guard await AVAudioApplication.requestRecordPermission() else { return ["err": "マイクを使えません。iPhoneの設定で「ひび手帳」のマイクをオンにしてください"] }
        let code = Self.place[lang] ?? lang
        let e = await Ear.tongue(code) { [weak self] l, done in
            guard let self, self.turn == me else { return }
            self.tell?(["k": "heard", "text": l.map(\.s).joined(separator: ["ja", "zh", "zh-Hant", "th"].contains(lang) ? "" : " "), "done": done])
        }
        guard turn == me else { e?.cancel(); return [:] }
        guard let e else { return ["err": "この言葉の聞き取りは、このiPhoneの中だけではできません。iPhoneの設定 →「一般」→「キーボード」→「音声入力」で、この言葉を足すと使えることがあります"] }
        let s = AVAudioSession.sharedInstance(); was = (s.category, s.mode, s.categoryOptions)
        do {
            try s.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .defaultToSpeaker, .mixWithOthers]); try s.setActive(true)
            let g = AVAudioEngine(), i = g.inputNode, f = i.outputFormat(forBus: 0)
            guard f.sampleRate > 0, f.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
            let tap = Tap(e) { v in Task { @MainActor in guard WordHost.shared.turn == me else { return }; WordHost.shared.tell?(["k": "level", "v": v]) } }
            i.installTap(onBus: 0, bufferSize: 2048, format: f) { b, _ in tap.take(b) }
            g.prepare(); try g.start(); mic = g; ear = e
        } catch { e.cancel(); back(); return ["err": "マイクを始められませんでした"] }
        return [:]
    }
    private func deaf() {
        turn += 1
        if let g = mic { g.inputNode.removeTap(onBus: 0); g.stop(); mic = nil; back() }
        ear?.cancel(); ear = nil
    }
    private func back() { guard let w = was else { return }; was = nil; try? AVAudioSession.sharedInstance().setCategory(w.0, mode: w.1, options: w.2) }
    private final class Tap: @unchecked Sendable {
        let e: Ear, up: (Double) -> Void; var n = 0
        init(_ e: Ear, _ up: @escaping (Double) -> Void) { self.e = e; self.up = up }
        func take(_ b: AVAudioPCMBuffer) {
            e.feed(b); n += 1; guard n % 2 == 0, let p = b.floatChannelData?[0], b.frameLength > 0 else { return }
            var s: Float = 0; for i in 0..<Int(b.frameLength) { s += p[i] * p[i] }
            up(min(1, Double(sqrt(s / Float(b.frameLength))) * 9))
        }
    }

    // MARK: - 写真の字
    nonisolated private static func read(_ b64: String, _ lang: String) async -> [String: Any] {
        guard let d = Data(base64Encoded: b64), let im = UIImage(data: d)?.cgImage else { return ["text": ""] }
        return await Task.detached(priority: .userInitiated) {
            let q = VNRecognizeTextRequest(); q.recognitionLevel = .accurate; q.usesLanguageCorrection = true
            let can = (try? q.supportedRecognitionLanguages()) ?? [], code = lang.isEmpty ? nil : can.first { $0.hasPrefix(lang == "zh" ? "zh-Hans" : lang) }
            if let code { q.recognitionLanguages = [code, "en-US"].filter(can.contains) } else { q.automaticallyDetectsLanguage = true; q.recognitionLanguages = ["ja-JP", "ko-KR", "en-US", "zh-Hans"].filter(can.contains) }
            try? VNImageRequestHandler(cgImage: im).perform([q])
            // 上から順に。すぐ下に続く行は、ひとつの文としてつなぐ
            var out = "", last: CGRect?
            for o in q.results ?? [] {
                guard let s = o.topCandidates(1).first?.string, !s.isEmpty else { continue }
                let r = o.boundingBox
                if let l = last {
                    let near = l.minY - r.maxY < r.height * 0.8 && l.minY > r.minY && abs(l.minX - r.minX) < 0.06 && min(l.height, r.height) / max(l.height, r.height) > 0.7
                    let tight = out.last.map { $0.unicodeScalars.contains { (0x3040...0x9FFF).contains($0.value) } } ?? false
                    out += near ? (tight ? "" : " ") : "\n"
                }
                out += s; last = r
            }
            return ["text": out]
        }.value
    }
}

#if canImport(Translation)
/// Apple の「翻訳」は SwiftUI の画面からしか頼めないので、見えない小さな画面を1つ置いて、そこから頼む
@available(iOS 18.0, *)
@MainActor
final class AppleTongue: ObservableObject {
    static let shared = AppleTongue()
    struct Job { var n: Int; var text: String; var from: String; var to: String; var data: Bool; var done: ([String: Any]) -> Void }
    @Published var config: TranslationSession.Configuration?
    private(set) var job: Job?
    private var n = 0, host: UIViewController?

    func ask(_ text: String, _ from: String, _ to: String, data: Bool) async -> [String: Any] {
        let a = Locale.Language(identifier: from), b = Locale.Language(identifier: to)
        switch await LanguageAvailability().status(from: a, to: b) {
        case .installed: if data { return ["ok": true] }
        case .supported: if !data { return ["need": true] } // 勝手に「入れますか」を出さない
        default: return ["err": "iPhoneの翻訳は、この組み合わせに対応していません"]
        }
        guard show() else { return ["err": "いまは訳せませんでした"] }
        return await withCheckedContinuation { c in
            finish(["err": "stale"]) // 前の頼みは、もういらない
            n += 1; var used = false
            job = Job(n: n, text: text, from: from, to: to, data: data) { r in if !used { used = true; c.resume(returning: r) } }
            if var k = config, k.source == a, k.target == b { k.invalidate(); config = k } else { config = .init(source: a, target: b) }
            let me = n
            if !data { Task { try? await Task.sleep(for: .seconds(25)); if self.job?.n == me { self.finish(["err": "時間がかかりすぎたので、やめました"]) } } }
        }
    }
    func finish(_ r: [String: Any], _ k: Int? = nil) { guard let j = job, k == nil || j.n == k else { return }; job = nil; j.done(r) }

    func work(_ s: TranslationSession) async {
        guard let j = job else { return }
        do {
            if j.data { try await s.prepareTranslation(); finish(["ok": true], j.n) }
            else { let r = try await s.translate(j.text); finish(["text": r.targetText], j.n) }
        } catch { finish(j.data ? ["ok": false] : ["err": "いまは訳せませんでした。もう一度ためしてください"], j.n) }
    }
    private func show() -> Bool {
        if let h = host, h.view.window != nil { return true }
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let top = (w.first(where: \.isKeyWindow) ?? w.first)?.rootViewController else { return false }
        let h = UIHostingController(rootView: Hidden(t: self))
        h.view.frame = CGRect(x: 0, y: 0, width: 1, height: 1); h.view.backgroundColor = .clear; h.view.isUserInteractionEnabled = false
        top.addChild(h); top.view.addSubview(h.view); h.didMove(toParent: top); host = h
        return true
    }
    private struct Hidden: View { @ObservedObject var t: AppleTongue; var body: some View { Color.clear.translationTask(t.config) { s in await t.work(s) } } }
}
#endif
