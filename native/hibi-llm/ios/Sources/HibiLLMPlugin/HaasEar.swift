import Accelerate
import AVFoundation
import CoreML
import CryptoKit
import UIKit

/// 日本語だけのための聞き取り（Third Intelligence の Haas-ja v1.5。Core ML 版は okayuji さん、Apache-2.0）。
/// 使うデータは、はじめに一度だけ Hugging Face から受け取る。聞き取りは iPhone の中だけで行い、音も文字もどこへも送らない。
actor Haas {
    static let shared = Haas()

    struct Word { var s: String; var t: Double; var e: Double }

    private struct Parts { var enc, dec, jenc, joint: MLModel; var pieces: [String]; var window, mel: [Float] }
    private var p: Parts?, used = Date.distantPast, sweeping = false
    private let fft = vDSP_create_fftsetup(9, FFTRadix(kFFTRadix2))!

    static let hz = 16000.0, step = 1504, blank: Int32 = 3072

    /// 使える形にして、頭に入れておく（はじめの1回は、この iPhone に合わせる準備で時間がかかる）
    func load() throws {
        used = Date()
        if p != nil { return }
        let d = HaasStore.folder
        func model(_ n: String, _ u: MLComputeUnits) throws -> MLModel {
            let c = MLModelConfiguration(); c.computeUnits = u
            return try MLModel(contentsOf: d.appendingPathComponent(n + ".mlmodelc"), configuration: c)
        }
        func floats(_ n: String, _ count: Int) throws -> [Float] {
            let b = try Data(contentsOf: d.appendingPathComponent(n))
            guard b.count == count * 4 else { throw CocoaError(.fileReadCorruptFile) }
            return [Float](unsafeUninitializedCapacity: count) { q, n in _ = b.copyBytes(to: q); n = count }
        }
        let pieces = try JSONDecoder().decode([String].self, from: Data(contentsOf: d.appendingPathComponent("vocab.json")))
        guard pieces.count == Int(Self.blank) else { throw CocoaError(.fileReadCorruptFile) }
        p = Parts(enc: try model("encoder", .cpuAndNeuralEngine), dec: try model("decoder", .cpuOnly), jenc: try model("joint_enc", .cpuOnly), joint: try model("joint", .cpuOnly), pieces: pieces, window: try floats("window.f32", 400), mel: try floats("mel_filter.f32", 128 * 257))
        if !sweeping { sweeping = true; Task { await self.sweep() } }
    }

    /// しばらく使わなければ、場所をあける
    private func sweep() async {
        while p != nil {
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            if Date().timeIntervalSince(used) > 60 { p = nil }
        }
        sweeping = false
    }
    func drop() { p = nil }

    // MARK: - 聞き取る

    /// 16kHz・モノラルの音を文字にする。t・e は、この音の頭からの秒
    func hear(_ x: [Float]) throws -> [Word] {
        let L = x.count / 160
        guard L > 16 else { return [] }
        try load()
        guard let p else { return [] }
        let mel = spectrum(x, L, p)
        // 15秒ずつ、前後を2秒ほど重ねて読む
        var f = [Float](), keep = 0
        f.reserveCapacity((L / 8 + 2) * 640)
        while keep < L {
            try Task.checkCancellation()
            var start = 0, to = L
            if L > Self.step {
                let last = (L - Self.step + 7) / 8 * 8
                start = max(0, min(keep - 208, last))
                to = start >= last ? L : start + Self.step - 208
            }
            f += try window(mel, L, start, (keep - start) / 8, (to - start + 7) / 8, p)
            keep = to
        }
        used = Date()
        return words(try greedy(f, f.count / 640, p), p)
    }

    /// 声の高さごとの強さ [L × 128]
    private func spectrum(_ x: [Float], _ L: Int, _ p: Parts) -> [Float] {
        var y = [Float](repeating: 0, count: x.count + 720)       // 前に 200、後ろに 520 の余白
        y[200] = x[0]
        for i in 1..<x.count { y[200 + i] = x[i] - 0.97 * x[i - 1] }
        var pw = [Float](repeating: 0, count: L * 257), buf = [Float](repeating: 0, count: 512), re = [Float](repeating: 0, count: 256), im = re
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { m in
            var z = DSPSplitComplex(realp: r.baseAddress!, imagp: m.baseAddress!)
            for t in 0..<L {
                y.withUnsafeBufferPointer { vDSP_vmul($0.baseAddress! + t * 160, 1, p.window, 1, &buf, 1, 400) }
                buf.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &z, 1, 256) }
                vDSP_fft_zrip(fft, &z, 1, 9, FFTDirection(FFT_FORWARD))
                pw.withUnsafeMutableBufferPointer { o in
                    let q = o.baseAddress! + t * 257
                    q[0] = r[0] * r[0] / 4; q[256] = m[0] * m[0] / 4
                    for k in 1..<256 { q[k] = (r[k] * r[k] + m[k] * m[k]) / 4 }
                }
            }
        } }
        var bank = [Float](repeating: 0, count: 257 * 128), out = [Float](repeating: 0, count: L * 128)
        vDSP_mtrans(p.mel, 1, &bank, 1, 257, 128)
        vDSP_mmul(pw, 1, bank, 1, &out, 1, vDSP_Length(L), 128, 257)
        var g: Float = 5.960464477539063e-08, n = Int32(L * 128)
        out.withUnsafeMutableBufferPointer { o in
            let a = o.baseAddress!
            vDSP_vsadd(a, 1, &g, a, 1, vDSP_Length(L * 128))
            vvlogf(a, a, &n)
            for b in 0..<128 {
                let c = o.baseAddress! + b
                var mean: Float = 0, sq: Float = 0
                vDSP_meanv(c, 128, &mean, vDSP_Length(L))
                var neg = -mean
                vDSP_vsadd(c, 128, &neg, c, 128, vDSP_Length(L))
                vDSP_svesq(c, 128, &sq, vDSP_Length(L))
                var sd = (sq / Float(L - 1)).squareRoot() + 1e-5
                vDSP_vsdiv(c, 128, &sd, c, 128, vDSP_Length(L))
            }
        }
        return out
    }

    private func window(_ mel: [Float], _ L: Int, _ start: Int, _ a: Int, _ b: Int, _ p: Parts) throws -> [Float] {
        let n = min(Self.step, L - start), x = try MLMultiArray(shape: [1, 128, 1504], dataType: .float32), len = try MLMultiArray(shape: [1], dataType: .int32)
        let q = x.dataPointer.assumingMemoryBound(to: Float.self), s = x.strides[1].intValue
        memset(x.dataPointer, 0, 128 * s * 4)
        mel.withUnsafeBufferPointer { m in for c in 0..<128 { for t in 0..<n { q[c * s + t] = m[(start + t) * 128 + c] } } }
        len[0] = NSNumber(value: n)
        return try autoreleasepool {
            guard let e = try p.enc.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio_signal": x, "length": len])).featureValue(for: "encoded")?.multiArrayValue,
                  let f = try p.jenc.prediction(from: MLDictionaryFeatureProvider(dictionary: ["encoded": e])).featureValue(for: "f")?.multiArrayValue else { throw CocoaError(.featureUnsupported) }
            let row = f.strides[1].intValue, from = f.dataPointer.assumingMemoryBound(to: Float.self)
            var o = [Float](); o.reserveCapacity((b - a) * 640)
            for t in a..<min(b, 188) { o.append(contentsOf: UnsafeBufferPointer(start: from + t * row, count: 640)) }
            return o
        }
    }

    /// 音の並びから、いちばんありそうな文字を順に選ぶ
    private func greedy(_ f: [Float], _ T: Int, _ p: Parts) throws -> [(Int, Double, Double)] {
        let tok = try MLMultiArray(shape: [1], dataType: .int32), fa = try MLMultiArray(shape: [1, 640], dataType: .float32)
        var rec = try MLMultiArray(shape: [2, 1, 20480], dataType: .float32), conv = try MLMultiArray(shape: [2, 1, 20480], dataType: .float32), g = fa
        memset(rec.dataPointer, 0, 2 * 20480 * 4); memset(conv.dataPointer, 0, 2 * 20480 * 4)
        func next(_ k: Int32) throws {
            tok[0] = NSNumber(value: k)
            let o = try p.dec.prediction(from: MLDictionaryFeatureProvider(dictionary: ["token": tok, "rec": rec, "conv": conv]))
            guard let a = o.featureValue(for: "g")?.multiArrayValue, let b = o.featureValue(for: "rec_out")?.multiArrayValue, let c = o.featureValue(for: "conv_out")?.multiArrayValue else { throw CocoaError(.featureUnsupported) }
            g = a; rec = b; conv = c
        }
        try next(Self.blank)
        var out = [(Int, Double, Double)](), t = 0, lastT = -1, run = 0
        while t < T {
            var k: Int32 = Self.blank, at = t
            repeat {
                try autoreleasepool {
                    f.withUnsafeBufferPointer { _ = memcpy(fa.dataPointer, $0.baseAddress! + t * 640, 640 * 4) }
                    let o = try p.joint.prediction(from: MLDictionaryFeatureProvider(dictionary: ["f": fa, "g": g]))
                    guard let a = o.featureValue(for: "token_id")?.multiArrayValue, let b = o.featureValue(for: "duration_id")?.multiArrayValue else { throw CocoaError(.featureUnsupported) }
                    k = a[0].int32Value
                    var d = b[0].intValue
                    if k == Self.blank, d == 0 { d = 1 }
                    at = t; t += d
                }
            } while k == Self.blank && t < T
            if k == Self.blank { break }
            out.append((Int(k), Double(at) * 0.08, Double(max(t, at + 1)) * 0.08))
            run = at == lastT ? run + 1 : 1
            lastT = at
            try autoreleasepool { try next(k) }
            if run >= 10, lastT == t { t += 1 }
        }
        return out
    }

    private func words(_ l: [(Int, Double, Double)], _ p: Parts) -> [Word] {
        var out = [Word](), raw = [UInt8](), from = 0.0, to = 0.0
        func flush() { if !raw.isEmpty { out.append(Word(s: String(decoding: raw, as: UTF8.self), t: from, e: to)); raw = [] } }
        for (k, t, e) in l {
            if (1...256).contains(k) { if raw.isEmpty { from = t }; raw.append(UInt8(k - 1)); to = e; continue }
            flush()
            if k != 0 { out.append(Word(s: p.pieces[k].replacingOccurrences(of: "\u{2581}", with: " "), t: t, e: e)) }
        }
        flush()
        return out
    }

    /// ファイルを頭から読んで、ぜんぶ文字にする。1分くらいずつ、静かなところで区切る
    static func whole(_ u: URL, _ tell: @escaping @MainActor (Double) -> Void) async throws -> [VoiceNotes.Line] {
        let f = try AVAudioFile(forReading: u), to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: hz, channels: 1, interleaved: false)!, conv = AVAudioConverter(from: f.processingFormat, to: to)
        var x = [Float](), t0 = 0.0, l = [Word]()
        let full = Int(60 * hz)
        while true {
            try Task.checkCancellation()
            var end = false
            while x.count < full {
                guard f.framePosition < f.length, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 32768) else { end = true; break }
                try f.read(into: b)
                if b.frameLength == 0 { end = true; break }
                if let o = VoiceNotes.convert(b, conv, to), let q = o.floatChannelData?[0] { x.append(contentsOf: UnsafeBufferPointer(start: q, count: Int(o.frameLength))) }
            }
            let n = end ? x.count : quiet(x, from: full - Int(20 * hz))
            for w in try await shared.hear(Array(x[0..<n])) { l.append(Word(s: w.s, t: w.t + t0, e: w.e + t0)) }
            x.removeFirst(n); t0 += Double(n) / hz
            await tell(Double(f.framePosition) / Double(max(1, f.length)))
            if end { return lines(l) }
        }
    }

    /// いちばん静かなところ（0.3秒の幅）のまんなか
    private static func quiet(_ x: [Float], from: Int) -> Int {
        var best = x.count, low = Float.infinity
        let w = 4800
        for i in stride(from: from, to: x.count - w, by: 800) {
            var s: Float = 0
            x.withUnsafeBufferPointer { vDSP_svesq($0.baseAddress! + i, 1, &s, vDSP_Length(w)) }
            if s < low { low = s; best = i + w / 2 }
        }
        return best
    }

    static func lines(_ w: [Word]) -> [VoiceNotes.Line] {
        var l = [(Character, Double)]()
        for q in w { for c in q.s { l.append((c, q.t)) } }
        return Ear.split(l, end: w.last?.e ?? 0)
    }
}

/// 録りながらの聞き取り。文が終わったところで決めて、残りは次へ回す
final class FineEar: Ear, @unchecked Sendable {
    private let lock = NSLock(), got: Got, to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Haas.hz, channels: 1, interleaved: false)!
    private var x = [Float](), head = 0.0          // x の頭が、録音の何秒めか
    private var base = 0.0                         // ここまでは決めた
    private var conv: AVAudioConverter?, from: AVAudioFormat?, over = false, task: Task<Void, Never>?

    init(_ g: @escaping Got) {
        got = g
        super.init()
        task = Task.detached(priority: .userInitiated) { [weak self] in await self?.loop() }
    }

    override func feed(_ b: AVAudioPCMBuffer) {
        if from != b.format { from = b.format; conv = AVAudioConverter(from: b.format, to: to) }
        guard let o = VoiceNotes.convert(b, conv, to), let q = o.floatChannelData?[0] else { return }
        lock.withLock { x.append(contentsOf: UnsafeBufferPointer(start: q, count: Int(o.frameLength))) }
    }
    /// 録り終えたら、頭からもう一度ていねいに読むので、ここでは待たない
    override func finish() async { cancel() }
    override func cancel() { lock.withLock { over = true }; task?.cancel() }

    private func loop() async {
        var heard = 0.0
        do { try await Haas.shared.load() } catch { failed = true; return }
        while !lock.withLock({ over }) {
            let (now, open) = lock.withLock { (head + Double(x.count) / Haas.hz, base) }
            let away = await MainActor.run { UIApplication.shared.applicationState == .background }
            // 画面を見ていないあいだは、たまったぶんだけ読む（電池のため）
            guard now - heard > (away ? 9 : 0.9), now - open > 0.6 else { try? await Task.sleep(nanoseconds: 120_000_000); continue }
            heard = now
            let t = Date()
            do { try await read() } catch { if lock.withLock({ over }) { return }; failed = true; try? await Task.sleep(nanoseconds: 2_000_000_000) }
            // 重いときは、間をあける
            try? await Task.sleep(nanoseconds: UInt64(min(6, Date().timeIntervalSince(t) * 4) * 1e9))
        }
    }

    private func say(_ l: [VoiceNotes.Line], _ final: Bool) async { if !lock.withLock({ over }) { await got(l, final) } }

    private func read() async throws {
        // 決めたところの2秒前から、15秒ぶんまで
        let (part, t0, open, more): ([Float], Double, Double, Bool) = lock.withLock {
            let a = max(0, Int((base - head - 2) * Haas.hz)), n = min(x.count - a, 15 * 16000)
            return (Array(x[a..<(a + n)]), head + Double(a) / Haas.hz, base, a + n < x.count)
        }
        let end = t0 + Double(part.count) / Haas.hz
        let w = try await Haas.shared.hear(part).map { Haas.Word(s: $0.s, t: $0.t + t0, e: $0.e + t0) }.filter { $0.t >= open - 0.01 }
        guard !w.isEmpty else { if end - open > 3 { settle([], end - 1) } else { await say([], false) }; return }
        // 文の終わりで、そのあとに音が続いているか、少し間があいたもの
        var cut = -1
        for (i, q) in w.enumerated() where q.s.contains(where: { "。？！?!".contains($0) }) && (i + 1 < w.count ? w[i + 1].t : end) - q.t > 0.3 && end - q.t > 1.2 { cut = i }
        // 切れめのない長い話は、いちばん間のあいたところで
        if cut < 0, more || end - open > 11 {
            var wide = -1.0
            for i in 0..<max(0, w.count - 1) where w[i].e < end - 1.5 { let gap = w[i + 1].t - w[i].t; if gap >= wide { wide = gap; cut = i } }
            if cut < 0 { cut = w.count - 1 }
        }
        if cut >= 0 {
            let done = Array(w[0...cut]), next = cut + 1 < w.count ? w[cut + 1].t : end - 0.5
            settle(done, max(done[cut].t + 0.04, min(next - 0.04, (done[cut].e + next) / 2)))
            await say(Haas.lines(done), true)
        }
        let rest = w[(cut + 1)...].map(\.s).joined().trimmingCharacters(in: .whitespaces)
        await say([.init(t: 0, e: 0, s: rest)], false)
    }

    private func settle(_ w: [Haas.Word], _ t: Double) {
        lock.withLock {
            base = max(base, t)
            let n = min(x.count, Int((base - 3 - head) * Haas.hz))
            if n > 0 { x.removeFirst(n); head += Double(n) / Haas.hz }
        }
    }
}

/// 聞き取りに使うデータを受け取って、使える形にする。ひび手帳を閉じても、受け取りは続く
@MainActor
final class HaasStore: NSObject, URLSessionDownloadDelegate {
    static let shared = HaasStore()
    nonisolated private static let rev = "6d7f42d3c945e0bd2b7e492c67ef3807381bd32d"
    private static let id = "hibi.voice.data", want = "hibi.voice.want"
    /// 名前・大きさ・中身の確かめ
    nonisolated private static let files: [(String, Int64, String)] = [
        ("encoder.mlpackage/Data/com.apple.CoreML/weights/weight.bin", 594211328, "88560049b0e2d334a9f7d283c59065c405dd784a210276ab024418c7f7cca232"),
        ("encoder.mlpackage/Data/com.apple.CoreML/model.mlmodel", 736259, "7963012b27b84d0e6ad16b14bf5ec9dec6b42322223f13d9c1f958c8f945c9fc"),
        ("encoder.mlpackage/Manifest.json", 617, ""),
        ("decoder.mlpackage/Data/com.apple.CoreML/weights/weight.bin", 17196224, "7da5628c650a422cb364574d636bc0b78f1c831d94ce20d394de5d76afd180f2"),
        ("decoder.mlpackage/Data/com.apple.CoreML/model.mlmodel", 53391, "a52d8e92b5a2ed9c12192bfc789dc2bc690e737752f4ef0ce359d3469754e016"),
        ("decoder.mlpackage/Manifest.json", 617, ""),
        ("joint.mlpackage/Data/com.apple.CoreML/weights/weight.bin", 7892224, "5cb5c38a82ff64eb4f743a6951b84f94d602b924781e30664f7a7525270a5f4c"),
        ("joint.mlpackage/Data/com.apple.CoreML/model.mlmodel", 3407, "5f18f53816ec6bbd9536a7edc83d97c6df8e93e613acaaf79adc021c6ab2be4e"),
        ("joint.mlpackage/Manifest.json", 617, ""),
        ("joint_enc.mlpackage/Data/com.apple.CoreML/weights/weight.bin", 2624192, "6b8c358d43be6150db7b1a2b2f2beec60f42ef2d3407c066c453a73ae09e694a"),
        ("joint_enc.mlpackage/Data/com.apple.CoreML/model.mlmodel", 1293, "654348497b50a76c3fdcc38a31088abf3768e0cde2b4ac98d594f9d63a791452"),
        ("joint_enc.mlpackage/Manifest.json", 617, ""),
        ("mel_filter.f32", 131584, "eb5cf9eb93b8038062ebc849b14ec85098abe1c915bc22262be8ad336bcf563a"),
        ("window.f32", 1600, ""),
        ("vocab.json", 23660, ""),
    ]
    nonisolated static let folder: URL = {
        var u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("VoiceData", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        return u
    }()
    nonisolated static var ready: Bool { (try? String(contentsOf: folder.appendingPathComponent("ready"), encoding: .utf8)) == rev }

    /// none・get・make・ready
    private(set) var step = "none", err = ""
    var changed: (() -> Void)?
    private var session: URLSession?, rest = [String: Data](), part = [String: Int64](), left = Set<String>(), told = Date.distantPast
    /// plain: 裏での受け取りが使えないときの、ふつうの受け取り。tries: 続けて切れた回数
    private var plain = false, tries = 0, again = false

    private override init() { super.init(); step = Self.ready ? "ready" : "none" }

    func state() -> [String: Any] {
        let all = Self.files.reduce(0) { $0 + $1.1 }, now = Self.files.reduce(Int64(0)) { $0 + (left.contains($1.0) ? part[$1.0] ?? 0 : $1.1) }
        return ["step": step, "err": err, "p": step == "get" ? Double(now) / Double(all) : 0, "mb": Int(all / 1_000_000)]
    }

    /// 途中だったものの続き
    func wake() { if step == "none", err.isEmpty, UserDefaults.standard.bool(forKey: Self.want) { get() } }

    func get() {
        guard step == "none" else { return }
        err = ""
        let free = (try? Self.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
        guard free > 1_600_000_000 else { err = "iPhoneの空き容量が足りません。1.6GBほど空けてから、もう一度押してください"; changed?(); return }
        UserDefaults.standard.set(true, forKey: Self.want)
        step = "get"
        left = Set(Self.files.filter { (try? FileManager.default.attributesOfItem(atPath: Self.folder.appendingPathComponent($0.0).path)[.size] as? Int64) != $0.1 }.map(\.0))
        changed?()
        guard !left.isEmpty else { make(); return }
        tries = 0; again = false; plain = false
        load()
    }

    private func load() {
        if session == nil {
            let c = plain ? URLSessionConfiguration.default : .background(withIdentifier: Self.id)
            if !plain { c.isDiscretionary = false; c.sessionSendsLaunchEvents = false }
            c.timeoutIntervalForResource = 24 * 3600
            session = URLSession(configuration: c, delegate: self, delegateQueue: .main)
        }
        session?.getAllTasks { l in
            let going = Set(l.compactMap(\.taskDescription))
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard self.step == "get" else { return }
                for f in self.left where !going.contains(f) {
                    guard let s = self.session, let u = URL(string: "https://huggingface.co/okayuji/Haas-ja-v1.5-CoreML-INT8/resolve/\(Self.rev)/\(f)") else { continue }
                    let t = self.rest.removeValue(forKey: f).map { s.downloadTask(withResumeData: $0) } ?? s.downloadTask(with: u)
                    t.taskDescription = f
                    t.resume()
                }
            } }
        }
    }

    func remove() {
        guard step != "make" else { return }
        UserDefaults.standard.set(false, forKey: Self.want)
        session?.invalidateAndCancel(); session = nil
        step = "none"; err = ""; part = [:]; left = []
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent("ready"))
        for f in (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: f) }
        Task { await Haas.shared.drop() }
        changed?()
    }

    private func fail(_ s: String) {
        guard step != "none" else { return }
        UserDefaults.standard.set(false, forKey: Self.want)
        step = "none"; err = s
        session?.invalidateAndCancel(); session = nil
        changed?()
    }

    /// 中身を確かめて、この iPhone で使える形にする
    private func make() {
        step = "make"; changed?()
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(bg); bg = .invalid }
        Task {
            let bad: String? = await Task.detached(priority: .userInitiated) {
                let d = Self.folder, fm = FileManager.default
                do {
                    for (f, _, h) in Self.files where !h.isEmpty {
                        guard try Self.sum(d.appendingPathComponent(f)) == h else { try? fm.removeItem(at: d.appendingPathComponent(f)); return "受け取ったデータが壊れていました。もう一度押してください" }
                    }
                    for n in ["encoder", "decoder", "joint", "joint_enc"] {
                        let c = try await MLModel.compileModel(at: d.appendingPathComponent(n + ".mlpackage")), o = d.appendingPathComponent(n + ".mlmodelc")
                        try? fm.removeItem(at: o)
                        try fm.moveItem(at: c, to: o)
                    }
                    try await Haas.shared.load()
                    _ = try await Haas.shared.hear([Float](repeating: 0, count: 16000))
                    try Self.rev.write(to: d.appendingPathComponent("ready"), atomically: true, encoding: .utf8)
                    for n in ["encoder", "decoder", "joint", "joint_enc"] { try? fm.removeItem(at: d.appendingPathComponent(n + ".mlpackage")) }
                    return nil
                } catch { return "使える形にできませんでした。もう一度押してください（\((error as NSError).domain) \((error as NSError).code)）" }
            }.value
            if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid }
            if let bad { fail(bad); return }
            session?.finishTasksAndInvalidate(); session = nil
            step = "ready"; err = ""
            changed?()
        }
    }

    nonisolated private static func sum(_ u: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: u)
        defer { try? h.close() }
        var s = SHA256()
        while let d = try autoreleasepool(invoking: { try h.read(upToCount: 4 << 20) }), !d.isEmpty { s.update(data: d) }
        return s.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten n: Int64, totalBytesExpectedToWrite: Int64) {
        guard let f = t.taskDescription else { return }
        MainActor.assumeIsolated {
            part[f] = n
            if Date().timeIntervalSince(told) > 0.4 { told = Date(); changed?() }
        }
    }
    nonisolated func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo u: URL) {
        guard let f = t.taskDescription, let k = Self.files.first(where: { $0.0 == f }) else { return }
        let fm = FileManager.default, to = Self.folder.appendingPathComponent(f), code = (t.response as? HTTPURLResponse)?.statusCode ?? 0
        let ok = code == 200 || code == 206, size = (try? fm.attributesOfItem(atPath: u.path)[.size] as? Int64) ?? 0
        var moved = false
        if ok, size == k.1 {
            try? fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: to)
            moved = (try? fm.moveItem(at: u, to: to)) != nil
        }
        MainActor.assumeIsolated {
            guard step == "get" else { return }
            guard moved else { fail(ok ? "データをしまえませんでした。空き容量を確かめて、もう一度押してください" : "データを受け取れませんでした（\(code)）。時間をおいて、もう一度押してください"); return }
            left.remove(f); tries = 0; changed?()
            if left.isEmpty { make() }
        }
    }
    nonisolated func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
        guard let e = e as NSError?, e.code != NSURLErrorCancelled else { return }
        let f = task.taskDescription, d = e.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, net = e.domain == NSURLErrorDomain && e.code != NSURLErrorUnknown, code = e.code
        MainActor.assumeIsolated {
            guard s === session, step == "get" else { return }
            if let f, let d { rest[f] = d }
            guard !again else { return }
            tries += 1
            guard tries < 7 else { fail("通信が切れました。もう一度押すと、続きから受け取ります（\(code)）"); return }
            again = true
            if !plain, !net || tries > 2 {
                NSLog("hibi voice data: background download unavailable %d", code)
                plain = true; rest = [:]; session?.invalidateAndCancel(); session = nil }
            let wait = Double(tries) * 1.5
            Task { try? await Task.sleep(for: .seconds(wait)); again = false; if step == "get" { load() } }
        }
    }
}
