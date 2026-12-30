
extension VoiceNotes {
    func testFiles() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path)) ?? []).sorted() }
    func testLeft(_ u: URL) {
        let id = "20260101-000000-test"
        guard let k = try? Sink(Self.folder.appendingPathComponent(id + ".aac")), let f = try? AVAudioFile(forReading: u) else { say("no sink"); return }
        while f.framePosition < f.length, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 4800), (try? f.read(into: b)) != nil { k.take(b) }
        k.close(); say("wav \(Double(f.length) / f.processingFormat.sampleRate) sink \(k.seconds) broken \(k.broken)")
        write(Note(id: id, title: "", at: 0, len: 1, file: id + ".aac", lines: [], marks: [], text: "part"))
    }
}
