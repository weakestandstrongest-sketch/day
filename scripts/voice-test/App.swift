import SwiftUI
import AVFoundation
import Speech

func say(_ s: String) { print("TEST " + s); let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("log.txt"); let o = (try? String(contentsOf: u, encoding: .utf8)) ?? ""; try? (o + s + "\n").write(to: u, atomically: true, encoding: .utf8) }
@main struct A: App { var body: some Scene { WindowGroup { Text("voice").task { await go() } } } }
@MainActor func go() async {
    let v = VoiceNotes.shared
    var lists = 0, levels = 0, texts = 0
    v.tell = { d in switch d["k"] as? String { case "list": lists += 1; case "level": levels += 1; case "text": texts += 1; default: break } }
    if #available(iOS 26.0, *) { say("long available \(SpeechTranscriber.isAvailable) installed \(await SpeechTranscriber.installedLocales.map(\.identifier))") }
    say("old on-device \(SFSpeechRecognizer(locale: Locale(identifier: "ja-JP"))?.supportsOnDeviceRecognition as Any)")
    // 途中で終わった録音を、使える形に戻せるか
    let src = Bundle.main.url(forResource: "talk", withExtension: "wav")!
    v.testLeft(src)
    say("files \(v.testFiles())")
    let a = await v.run(["do": "list"]); say("list \((a["list"] as? [[String: Any]])?.count ?? -1)")
    try? await Task.sleep(for: .seconds(8))
    let b = await v.run(["do": "list"])
    for n in (b["list"] as? [[String: Any]]) ?? [] { say("rescued len \(n["len"] ?? 0) text \(n["text"] ?? "") lines \((n["lines"] as? [Any])?.count ?? 0)") }
    say("files \(v.testFiles()) lists \(lists)")
    // 文の区切り
    let l = Ear.split(Array("はい。そうです？では").enumerated().map { ($1, Double($0)) }, end: 12); say("split \(l.map { "\($0.t)-\($0.e) \($0.s)" })")
    // マイクから
    let s = await v.run(["do": "start"]); say("start on \(s["on"] ?? "-") err \(s["err"] ?? "-")")
    guard s["on"] as? Bool == true else { say("DONE"); return }
    try? await Task.sleep(for: .seconds(4)); _ = await v.run(["do": "mark"]); _ = await v.run(["do": "pause"])
    let p = (await v.run(["do": "state"]))["sec"] as? Double ?? -1; try? await Task.sleep(for: .seconds(2)); let q = (await v.run(["do": "state"]))["sec"] as? Double ?? -1; say("paused \(p) -> \(q)")
    _ = await v.run(["do": "resume"]); try? await Task.sleep(for: .seconds(3))
    let e = await v.run(["do": "stop"]); let n = e["note"] as? [String: Any]; say("stop len \(n?["len"] ?? "-") marks \(n?["marks"] ?? "-") text \(n?["text"] ?? "-") levels \(levels) busy \(VoiceNotes.busy)")
    let id = n?["id"] as? String ?? ""; let u = await v.run(["do": "url", "id": id]); say("url \(((u["path"] as? String) ?? "-").suffix(12))")
    if let x = (u["path"] as? String).flatMap(URL.init), let pl = try? AVAudioPlayer(contentsOf: x) { say("plays \(pl.duration)") }
    _ = await v.run(["do": "patch", "id": id, "title": "名前"]); _ = await v.run(["do": "delete", "id": id]); say("files \(v.testFiles())"); say("DONE")
}
