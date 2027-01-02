import AVFoundation
import Speech
import UIKit

/// 録音アプリ：録りながら、iPhone の中だけで文字にする。音も文字もこの iPhone に置き、どこへも送らない。
/// 録っているあいだは、途中でアプリが終わっても残る形（ADTS）で書き、止めたときに m4a へ包みなおす。
@MainActor
final class VoiceNotes {
    static let shared = VoiceNotes()
    /// 録音しているあいだ、ほかの所が音の設定を変えないように見る
    nonisolated(unsafe) private(set) static var busy = false

    struct Line: Codable { var t: Double; var e: Double; var s: String }
    struct Note: Codable {
        var id: String, title: String, at: Double, len: Double, file: String
        var lines: [Line], marks: [Double]
        /// ok：文字にし終えた・part：途中まで・none：文字にできない
        var text: String
        /// どれで聞き取ったか（haas・long・old）。よりよいものが入ったら、読みなおす
        var by: String?
    }

    var tell: (([String: Any]) -> Void)?
    private var note: Note?, live = "", paused = false, why = ""
    private var engine: AVAudioEngine?, sink: Sink?, ear: Ear?, timer: Timer?, saved = 0.0
    private var reading: Task<Void, Never>?, readingID = "", readingP = 0.0, wrapping = Set<String>(), tried = Set<String>()

    static let folder: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Voice", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return u
    }()

    private init() {
        let c = NotificationCenter.default
        c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let begun = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) == .began
            MainActor.assumeIsolated { if begun { self?.hold("電話やほかの音で、録音を一時停止しました") } }
        }
        c.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] n in
            let o = n.object as AnyObject?
            MainActor.assumeIsolated { guard let self, let e = self.engine, o === e, !self.paused else { return }; self.reconnect() }
        }
    }

    // MARK: - 呼び出し口

    func run(_ m: [String: Any]) async -> [String: Any] {
        let id = (m["id"] as? String) ?? ""
        switch (m["do"] as? String) ?? "" {
        case "start": return await start(title: (m["title"] as? String) ?? "")
        case "pause": hold("")
        case "resume": resume()
        case "stop": return ["note": await stop().map(Self.dict) ?? NSNull()]
        case "mark": mark()
        case "state": return state()
        case "list": wake(); rescue(); better(); return ["list": all().map(Self.dict), "state": state()]
        case "dataGet": wake(); HaasStore.shared.get()
        case "dataCut": HaasStore.shared.remove()
        case "patch":
            if var n = read(id) { if let t = m["title"] as? String { n.title = String(t.prefix(80)) }; write(n) }
            if note?.id == id, let t = m["title"] as? String { note?.title = String(t.prefix(80)) }
        case "delete":
            guard note?.id != id, let n = read(id) else { return [:] }
            if readingID == id { reading?.cancel(); readingID = "" }
            for f in [n.file, id + ".json"] { try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(f)) }
        case "url": if let n = read(id) { return ["path": Self.folder.appendingPathComponent(n.file).absoluteString] }
        case "read": if let n = read(id), note == nil { tried.remove(id); again(n) }
        case "share": share(id, audio: (m["audio"] as? NSNumber)?.boolValue ?? false)
        default: break
        }
        return state()
    }

    private func state() -> [String: Any] {
        guard let n = note else { return ["on": false, "reading": readingID, "readingP": readingP, "data": HaasStore.shared.state()] }
        return ["on": true, "paused": paused, "note": Self.dict(n), "live": live, "why": why, "data": HaasStore.shared.state(), "sec": sink?.seconds ?? n.len]
    }

    /// 聞き取りの準備：受け取りの続きと、Apple の新しい聞き取りを入れておくこと
    private var woke = false
    private func wake() {
        let s = HaasStore.shared
        s.changed = { [weak self] in
            guard let self else { return }
            self.tell?(["k": "data", "data": s.state()])
            if s.step == "ready" { self.tried = []; self.better() }
        }
        if woke { return }
        woke = true
        s.wake()
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !HaasStore.ready { Task { if await LongEar.ready(), self.note == nil { self.better() } } }
        #endif
    }

    /// 前の聞き取りで文字にしたものを、いま使えるいちばんよいもので読みなおす。新しいものから1つずつ
    private func better() {
        guard note == nil, readingID.isEmpty else { return }
        Task {
            let k = await Ear.best()
            guard note == nil, readingID.isEmpty, let n = all().first(where: { $0.file.hasSuffix(".m4a") && !tried.contains($0.id) && (Self.rank($0.by) < Self.rank(k) || $0.text == "part") }) else { return }
            again(n)
        }
    }
    private static func rank(_ s: String?) -> Int { s == "haas" ? 3 : s == "long" ? 2 : s == "old" ? 1 : s == nil ? 1 : 0 }

    // MARK: - 録る

    private func start(title: String) async -> [String: Any] {
        if note != nil { return state() }
        guard await AVAudioApplication.requestRecordPermission() else { return ["err": "mic"] }
        reading?.cancel(); readingID = ""
        let now = Date(), f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"
        let id = f.string(from: now) + "-" + String(UUID().uuidString.prefix(4)).lowercased()
        var n = Note(id: id, title: title, at: now.timeIntervalSince1970 * 1000, len: 0, file: id + ".aac", lines: [], marks: [], text: "part")
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .defaultToSpeaker])
            try s.setActive(true)
            let e = AVAudioEngine(), form = e.inputNode.outputFormat(forBus: 0)
            guard form.sampleRate > 0, form.channelCount > 0 else { throw NSError(domain: "voice", code: 1) }
            let k = try Sink(Self.folder.appendingPathComponent(n.file))
            let ear = await Ear.open { [weak self] line, final in self?.heard(line, final) }
            if ear == nil { n.text = "none" }
            n.by = ear?.name
            k.ear = ear
            sink = k; self.ear = ear; engine = e; note = n; paused = false; live = ""; why = ""; saved = 0
            Self.busy = true
            try tap(e)
            write(n)
        } catch {
            engine?.stop(); engine = nil; sink = nil; ear?.cancel(); ear = nil; note = nil; Self.busy = false
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(n.file))
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return ["err": "start"]
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.beat() } }
        return state()
    }

    private func tap(_ e: AVAudioEngine) throws {
        guard let k = sink else { return }
        let i = e.inputNode
        i.removeTap(onBus: 0)
        i.installTap(onBus: 0, bufferSize: 2048, format: i.outputFormat(forBus: 0)) { b, _ in k.take(b) }
        e.prepare()
        try e.start()
    }

    /// イヤホンの抜き差しなどで、マイクが替わったとき
    private func reconnect() {
        guard let e = engine else { return }
        do { try tap(e) } catch { hold("マイクが替わったので、録音を一時停止しました") }
    }

    private func beat() {
        guard var n = note, let k = sink else { return }
        n.len = k.seconds
        note = n
        if n.len - saved > 10 { saved = n.len; write(n) }
        if UIApplication.shared.applicationState != .background { tell?(["k": "level", "v": paused ? 0 : k.level(), "sec": n.len]) }
        if k.broken { hold("空き容量が足りないようです。録音を止めてください"); k.broken = false }
    }

    private func heard(_ line: [Line], _ final: Bool) {
        guard note != nil else { return }
        if final { note?.lines.append(contentsOf: line); live = "" } else { live = line.map(\.s).joined() }
        tell?(["k": "text", "live": live, "add": final ? line.map { ["t": $0.t, "e": $0.e, "s": $0.s] } : []])
    }

    private func hold(_ reason: String) {
        guard note != nil, !paused else { return }
        paused = true; why = reason
        engine?.pause()
        if let n = note { write(n) }
        tell?(["k": "state", "state": state()])
    }

    private func resume() {
        guard note != nil, paused, let e = engine else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            try tap(e)
            paused = false; why = ""
        } catch { why = "録音を続けられませんでした。ほかのアプリがマイクを使っているかもしれません" }
        tell?(["k": "state", "state": state()])
    }

    private func mark() {
        guard var n = note, let k = sink else { return }
        n.marks.append(k.seconds); note = n; write(n)
    }

    private func stop() async -> Note? {
        guard note != nil, let k = sink else { return nil }
        timer?.invalidate(); timer = nil
        engine?.inputNode.removeTap(onBus: 0); engine?.stop(); engine = nil
        k.close()
        note?.len = k.seconds
        await ear?.finish()
        guard var n = note else { return nil }
        // Haas は、録り終えてから頭から読みなおす（つづきの文がわかるぶん、録りながらより正しい）
        if ear != nil { n.text = ear?.failed == true || ear is FineEar ? "part" : "ok" }
        ear = nil; sink = nil; note = nil; live = ""; paused = false
        Self.busy = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        write(n)
        n = await wrap(n)
        if n.text == "part" { again(n) }
        return n
    }

    /// ADTS → m4a（音はそのまま、入れものだけ替える）。できないときは、もとのまま使う
    private func wrap(_ n: Note) async -> Note {
        guard n.file.hasSuffix(".aac"), wrapping.insert(n.id).inserted else { return n }
        defer { wrapping.remove(n.id) }
        let from = Self.folder.appendingPathComponent(n.file), to = Self.folder.appendingPathComponent(n.id + ".m4a"), a = AVURLAsset(url: from, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        try? FileManager.default.removeItem(at: to)
        guard let x = AVAssetExportSession(asset: a, presetName: AVAssetExportPresetPassthrough) else { return n }
        x.outputURL = to; x.outputFileType = .m4a
        await x.export()
        guard x.status == .completed, let f = try? AVAudioFile(forReading: to), f.length > 0 else { try? FileManager.default.removeItem(at: to); return n }
        var m = read(n.id) ?? n
        m.file = to.lastPathComponent
        m.len = Double(f.length) / f.processingFormat.sampleRate
        write(m)
        try? FileManager.default.removeItem(at: from)
        return m
    }

    /// 途中で終わってしまった録音を、使える形にする
    private func rescue() {
        guard note == nil else { return }
        for n in all() where n.file.hasSuffix(".aac") && !wrapping.contains(n.id) {
            Task { let m = await wrap(n); if m.text == "part", readingID.isEmpty { again(m) }; tell?(["k": "list"]) }
        }
    }

    /// 録り終えた音から、文字にしなおす（画面を消しているあいだに止まったときなど）
    private func again(_ n: Note) {
        reading?.cancel(); readingID = n.id; readingP = 0; tried.insert(n.id)
        reading = Task { [weak self] in
            var bg = UIBackgroundTaskIdentifier.invalid
            bg = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(bg); bg = .invalid }
            let u = Self.folder.appendingPathComponent(n.file)
            var got: ([Line], String)?
            if HaasStore.ready {
                let r = try? await Haas.whole(u) { p in self?.passed(n.id, p) }
                if let r { got = (r, "haas") }
            }
            if got == nil, !Task.isCancelled { got = await Ear.whole(u) }
            if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) }
            guard let self else { return }
            if !Task.isCancelled, var m = self.read(n.id) {
                if let got { m.lines = got.0; m.by = got.1; m.text = "ok" } else { m.text = m.lines.isEmpty ? "none" : "part" }
                self.write(m)
            }
            if self.readingID == n.id, !Task.isCancelled { self.readingID = ""; self.better() }
            self.tell?(["k": "list"])
        }
        tell?(["k": "list"])
    }
    private func passed(_ id: String, _ p: Double) {
        guard readingID == id else { return }
        readingP = p
        tell?(["k": "read", "id": id, "p": p])
    }

    // MARK: - しまう

    private func read(_ id: String) -> Note? {
        guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }), let d = try? Data(contentsOf: Self.folder.appendingPathComponent(id + ".json")) else { return nil }
        return try? JSONDecoder().decode(Note.self, from: d)
    }
    private func write(_ n: Note) { if let d = try? JSONEncoder().encode(n) { try? d.write(to: Self.folder.appendingPathComponent(n.id + ".json"), options: .atomic) } }
    private func all() -> [Note] {
        ((try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path)) ?? []).filter { $0.hasSuffix(".json") }.compactMap { read(String($0.dropLast(5))) }.filter { $0.id != note?.id }.sorted { $0.at > $1.at }
    }
    private static func dict(_ n: Note) -> [String: Any] {
        ["id": n.id, "title": n.title, "at": n.at, "len": n.len, "marks": n.marks, "text": n.text, "lines": n.lines.map { ["t": $0.t, "e": $0.e, "s": $0.s] as [String: Any] }]
    }

    private func share(_ id: String, audio: Bool) {
        guard let n = read(id) else { return }
        let name = (n.title.isEmpty ? "録音" : n.title).components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: " ")
        var items: [Any] = [n.lines.map(\.s).joined(separator: "\n")]
        if audio {
            let to = FileManager.default.temporaryDirectory.appendingPathComponent(name + "." + (n.file as NSString).pathExtension)
            try? FileManager.default.removeItem(at: to)
            guard (try? FileManager.default.copyItem(at: Self.folder.appendingPathComponent(n.file), to: to)) != nil else { return }
            items = [to]
        }
        let v = UIActivityViewController(activityItems: items, applicationActivities: nil)
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let p = top?.presentedViewController { top = p }
        if let q = v.popoverPresentationController, let w = top?.view { q.sourceView = w; q.sourceRect = CGRect(x: w.bounds.midX, y: w.bounds.maxY - 60, width: 1, height: 1) }
        top?.present(v, animated: true)
    }

    // MARK: - マイクから来た音（音の専用の列で動く）

    final class Sink: @unchecked Sendable {
        private let q = DispatchQueue(label: "hibi.voice.sink"), lock = NSLock()
        private var file: AVAudioFile?, conv: AVAudioConverter?, from: AVAudioFormat?
        private let form: AVAudioFormat
        private var n: Double = 0, top: Float = 0
        var ear: Ear?, broken = false

        init(_ u: URL) throws {
            file = try AVAudioFile(forWriting: u, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000], commonFormat: .pcmFormatFloat32, interleaved: false)
            form = file!.processingFormat
        }
        var seconds: Double { lock.lock(); defer { lock.unlock() }; return n / form.sampleRate }
        func level() -> Double { lock.lock(); defer { top *= 0.6; lock.unlock() }; let db = 20 * log10(max(top, 0.00001)); return Double(min(1, max(0, (db + 50) / 38))) }

        func take(_ b: AVAudioPCMBuffer) {
            guard let c = Self.copy(b) else { return }
            q.async { self.put(c) }
        }
        private func put(_ b: AVAudioPCMBuffer) {
            guard file != nil, let o = turn(b), o.frameLength > 0 else { return }
            do { try file?.write(from: o) } catch { broken = true; return }
            var s: Float = 0
            if let p = o.floatChannelData?[0] { for i in 0..<Int(o.frameLength) { s += p[i] * p[i] } }
            lock.lock(); n += Double(o.frameLength); top = max(top, (s / Float(o.frameLength)).squareRoot()); lock.unlock()
            ear?.feed(o)
        }
        private func turn(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
            if b.format == form { return b }
            if from != b.format { from = b.format; conv = AVAudioConverter(from: b.format, to: form) }
            return VoiceNotes.convert(b, conv, form)
        }
        func close() { q.sync { file = nil } }

        private static func copy(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
            guard let c = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength) else { return nil }
            c.frameLength = b.frameLength
            let x = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: b.audioBufferList)), y = UnsafeMutableAudioBufferListPointer(c.mutableAudioBufferList)
            for (i, j) in zip(x, y) { if let s = i.mData, let d = j.mData { memcpy(d, s, Int(min(i.mDataByteSize, j.mDataByteSize))) } }
            return c
        }
    }

    nonisolated static func convert(_ b: AVAudioPCMBuffer, _ c: AVAudioConverter?, _ to: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let c, let o = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * to.sampleRate / b.format.sampleRate) + 64) else { return nil }
        var given = false, e: NSError?
        c.convert(to: o, error: &e) { _, s in
            if given { s.pointee = .noDataNow; return nil }
            given = true; s.pointee = .haveData; return b
        }
        return e == nil ? o : nil
    }
}

/// 音を文字にする。iOS 26 からの長い話むけのもの。使えないときは、前からある音声認識を iPhone の中だけで使う
class Ear: @unchecked Sendable {
    typealias Got = @MainActor ([VoiceNotes.Line], Bool) -> Void
    var failed = false
    var name: String { self is FineEar ? "haas" : self is OldEar ? "old" : "long" }
    /// いま使えるいちばんよいもの
    static func best() async -> String {
        if HaasStore.ready { return "haas" }
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), await LongEar.here() { return "long" }
        #endif
        return "old"
    }
    func feed(_ b: AVAudioPCMBuffer) {}
    func finish() async {}
    func cancel() {}

    static func open(_ got: @escaping Got, plain: Bool = false) async -> Ear? {
        if !plain, HaasStore.ready { return FineEar(got) }
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), let e = await LongEar.make("ja-JP", got) { return e }
        #endif
        return await OldEar.make("ja-JP", got)
    }
    /// 翻訳アプリ：決まった言葉で聞く
    static func tongue(_ lang: String, _ got: @escaping Got) async -> Ear? {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), let e = await LongEar.make(lang, got) { return e }
        #endif
        return await OldEar.make(lang, got)
    }

    /// ファイルを頭から読んで、ぜんぶ文字にする
    static func whole(_ u: URL) async -> ([VoiceNotes.Line], String)? {
        let box = await MainActor.run { Box() }
        guard let f = try? AVAudioFile(forReading: u), let e = await open({ l, final in if final { box.lines += l } }, plain: true) else { return nil }
        while f.framePosition < f.length, !Task.isCancelled {
            guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 16384), (try? f.read(into: b)) != nil, b.frameLength > 0 else { break }
            e.feed(b)
            try? await Task.sleep(nanoseconds: 4_000_000)
        }
        if Task.isCancelled { e.cancel(); return nil }
        await e.finish()
        return await MainActor.run { e.failed && box.lines.isEmpty ? nil : (box.lines, e.name) }
    }
    @MainActor final class Box { var lines: [VoiceNotes.Line] = [] }

    /// 「。」「？」で文に分ける。at：それぞれの文字の時刻
    static func split(_ s: [(Character, Double)], end: Double) -> [VoiceNotes.Line] {
        var out: [VoiceNotes.Line] = [], cur = "", t = s.first?.1 ?? 0
        for (i, c) in s.enumerated() {
            if cur.isEmpty { t = c.1 }
            cur.append(c.0)
            let next = i + 1 < s.count ? s[i + 1].1 : end
            if "。？！?!".contains(c.0) { let x = cur.trimmingCharacters(in: .whitespacesAndNewlines); if !x.isEmpty { out.append(.init(t: t, e: next, s: x)) }; cur = "" }
        }
        let x = cur.trimmingCharacters(in: .whitespacesAndNewlines)
        if !x.isEmpty { out.append(.init(t: t, e: end, s: x)) }
        return out
    }
}

#if compiler(>=6.2)
@available(iOS 26.0, *)
final class LongEar: Ear, @unchecked Sendable {
    private let analyzer: SpeechAnalyzer, form: AVAudioFormat, go: AsyncStream<AnalyzerInput>.Continuation
    private var task: Task<Void, Never>?, conv: AVAudioConverter?, from: AVAudioFormat?

    private static func module() async -> SpeechTranscriber? {
        guard SpeechTranscriber.isAvailable, let loc = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "ja-JP")) else { return nil }
        return SpeechTranscriber(locale: loc, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange])
    }
    static func here() async -> Bool { guard let t = await module() else { return false }; return await AssetInventory.status(forModules: [t]) == .installed }
    /// 日本語の聞き取りに使うものを、録音より前に Apple から入れておく
    static func ready() async -> Bool {
        guard let t = await module() else { return false }
        if await AssetInventory.status(forModules: [t]) == .installed { return true }
        guard let r = try? await AssetInventory.assetInstallationRequest(supporting: [t]) else { return false }
        return (try? await r.downloadAndInstall()) != nil
    }

    static func make(_ lang: String = "ja-JP", _ got: @escaping Got) async -> Ear? {
        guard SpeechTranscriber.isAvailable, let loc = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: lang)) else { return nil }
        let t = SpeechTranscriber(locale: loc, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange])
        // まだ入っていないときは、前からある聞き取りを使う（入れるのは ready()）
        guard await AssetInventory.status(forModules: [t]) == .installed else { return nil }
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { return nil }
        let (s, c) = AsyncStream<AnalyzerInput>.makeStream(), a = SpeechAnalyzer(modules: [t]), e = LongEar(a, f, c)
        e.task = Task {
            do {
                for try await r in t.results {
                    let end = r.range.end.seconds
                    if r.isFinal {
                        var l: [(Character, Double)] = [], last = r.range.start.seconds
                        for u in r.text.runs {
                            if let q = u.audioTimeRange { last = q.start.seconds }
                            for ch in r.text[u.range].characters { l.append((ch, last)) }
                        }
                        let lines = Ear.split(l, end: end.isFinite ? end : last)
                        await got(lines, true)
                    } else { await got([.init(t: 0, e: 0, s: String(r.text.characters))], false) }
                }
            } catch { e.failed = true }
        }
        do { try await a.start(inputSequence: s) } catch { e.cancel(); return nil }
        return e
    }
    private init(_ a: SpeechAnalyzer, _ f: AVAudioFormat, _ c: AsyncStream<AnalyzerInput>.Continuation) { analyzer = a; form = f; go = c }

    override func feed(_ b: AVAudioPCMBuffer) {
        if from != b.format { from = b.format; conv = b.format == form ? nil : AVAudioConverter(from: b.format, to: form) }
        guard let o = b.format == form ? b : VoiceNotes.convert(b, conv, form), o.frameLength > 0 else { return }
        go.yield(AnalyzerInput(buffer: o))
    }
    override func finish() async {
        go.finish()
        do { try await analyzer.finalizeAndFinishThroughEndOfInput() } catch { failed = true; task?.cancel() }
        await task?.value
    }
    override func cancel() { go.finish(); task?.cancel(); let a = analyzer; Task { await a.cancelAndFinishNow() } }
}
#endif

/// 前からある音声認識。iPhone の中だけで聞き取れるときだけ使う。長いと止まるので、しばらくごとに区切る
final class OldEar: Ear, @unchecked Sendable {
    private let r: SFSpeechRecognizer, got: Got, lock = NSLock()
    private var req: SFSpeechAudioBufferRecognitionRequest?, base = 0.0, fed = 0.0, quiet = 0.0, open = 0

    static func make(_ lang: String = "ja-JP", _ got: @escaping Got) async -> Ear? {
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: lang)), r.supportsOnDeviceRecognition else { return nil }
        let ok = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
        guard ok, r.isAvailable else { return nil }
        let e = OldEar(r, got)
        e.begin()
        return e
    }
    private init(_ r: SFSpeechRecognizer, _ g: @escaping Got) { self.r = r; got = g }

    private func begin() {
        let q = SFSpeechAudioBufferRecognitionRequest(), t0 = fed
        q.requiresOnDeviceRecognition = true
        q.shouldReportPartialResults = true
        q.addsPunctuation = true
        req = q; base = t0; open += 1
        var done = false, last: SFTranscription?
        r.recognitionTask(with: q) { [weak self] res, err in
            guard let self, !done else { return }
            if let res { last = res.bestTranscription }
            guard res?.isFinal == true || err != nil else {
                if let s = last?.formattedString { let g = self.got; Task { @MainActor in g([.init(t: 0, e: 0, s: s)], false) } }
                return
            }
            done = true
            var l: [(Character, Double)] = [], end = t0
            for s in last?.segments ?? [] { for c in s.substring { l.append((c, t0 + s.timestamp)) }; end = t0 + s.timestamp + s.duration }
            let lines = Ear.split(l, end: end), g = self.got
            Task { @MainActor in if !lines.isEmpty { g(lines, true) }; self.lock.withLock { self.open -= 1 } }
        }
    }
    override func feed(_ b: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        var s: Float = 0
        if let p = b.floatChannelData?[0] { for i in 0..<Int(b.frameLength) { s += abs(p[i]) } }
        let d = Double(b.frameLength) / b.format.sampleRate
        quiet = s / Float(max(1, b.frameLength)) < 0.004 ? quiet + d : 0
        fed += d
        req?.append(b)
        if fed - base > 25 && quiet > 0.5 || fed - base > 50 { req?.endAudio(); begin() }
    }
    override func finish() async {
        lock.withLock { req?.endAudio(); req = nil }
        for _ in 0..<80 { if lock.withLock({ open }) <= 0 { return }; try? await Task.sleep(nanoseconds: 100_000_000) }
    }
    override func cancel() { lock.withLock { req?.endAudio(); req = nil } }
}
