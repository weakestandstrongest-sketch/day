import SwiftUI
import AVFoundation
import Speech

func say(_ s: String) { let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("log.txt"); let o = (try? String(contentsOf: u, encoding: .utf8)) ?? ""; try? (o + s + "\n").write(to: u, atomically: true, encoding: .utf8) }
@main struct A: App { var body: some Scene { WindowGroup { Text("voice").task { await go() } } } }
func join(_ l: [VoiceNotes.Line]) -> String { l.map { String(format: "%.1f-%.1f ", $0.t, $0.e) + $0.s }.joined(separator: " | ") }
@MainActor func go() async {
    let v = VoiceNotes.shared, store = HaasStore.shared
    var steps = [String]()
    v.tell = { d in if d["k"] as? String == "data", let s = d["data"] as? [String: Any], let q = s["step"] as? String, steps.last != q { steps.append(q); say("data \(q) \(s["err"] ?? "")") } }
    v.testLeft(Bundle.main.url(forResource: "talk1", withExtension: "wav")!)
    _ = await v.run(["do": "list"])
    say("best before \(await Ear.best())")
    let t0 = Date(); _ = await v.run(["do": "dataGet"])
    for _ in 0..<300 where store.step == "get" || store.step == "make" { try? await Task.sleep(for: .seconds(2)) }
    say("store \(store.step) \(store.err) \(Int(Date().timeIntervalSince(t0)))s best \(await Ear.best())")
    guard store.step == "ready" else { say("DONE"); return }
    for i in 1...4 {
        let u = Bundle.main.url(forResource: "talk\(i)", withExtension: "wav")!, a = Date()
        do { let l = try await Haas.whole(u) { _ in }; say("whole\(i) \(String(format: "%.1f", Date().timeIntervalSince(a)))s " + join(l)) } catch { say("whole\(i) error \(error)") }
    }
    // 録りながらと同じ速さで流す
    for i in [1, 4] {
        var fin = [VoiceNotes.Line](), last = "", seen = 0
        let e = FineEar { l, f in if f { fin += l } else { last = l.first?.s ?? ""; seen += 1 } }
        let f = try! AVAudioFile(forReading: Bundle.main.url(forResource: "talk\(i)", withExtension: "wav")!)
        while f.framePosition < f.length, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 4800), (try? f.read(into: b)) != nil { e.feed(b); try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .seconds(4)); await e.finish()
        say("live\(i) drafts \(seen) failed \(e.failed) fin " + join(fin) + " || rest " + last)
    }
    for _ in 0..<30 { let q = await v.run(["do": "list"]); if let n = (q["list"] as? [[String: Any]])?.first, n["text"] as? String == "ok" { say("left note ok: \(((n["lines"] as? [[String: Any]]) ?? []).compactMap { $0["s"] as? String })"); break }; try? await Task.sleep(for: .seconds(1)) }
    let s = await v.run(["do": "start"]); say("start on \(s["on"] ?? "-") err \(s["err"] ?? "-")")
    if s["on"] as? Bool == true { try? await Task.sleep(for: .seconds(4)); let e = await v.run(["do": "stop"]), n = e["note"] as? [String: Any]; say("stop len \(n?["len"] ?? "-") text \(n?["text"] ?? "-")"); try? await Task.sleep(for: .seconds(5)); let q = await v.run(["do": "list"]); say("after \(((q["list"] as? [[String: Any]])?.first?["text"]) ?? "-") reading \((q["state"] as? [String: Any])?["reading"] ?? "-")") }
    let c = await v.run(["do": "dataCut"]); say("cut \((c["data"] as? [String: Any])?["step"] ?? "-") left \((try? FileManager.default.contentsOfDirectory(atPath: HaasStore.folder.path)) ?? [])")
    say("DONE")
}
