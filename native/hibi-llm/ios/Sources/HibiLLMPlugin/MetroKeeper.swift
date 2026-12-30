import AVFoundation
import MediaPlayer
import UIKit

/// チューナーのメトロノームを、画面を閉じても・ほかのアプリを開いても鳴らし続ける。
/// ページが同じ音で作った1小節ぶんを預かり、裏へ回ったときに続きの位置から繰り返す。前に戻ったらページに返す。
final class MetroKeeper {
    static let shared = MetroKeeper()
    private var buffer: AVAudioPCMBuffer?
    private var began = Date(), title = "", sig = ""
    private var engine: AVAudioEngine?, node: AVAudioPlayerNode?
    private(set) var stopped = false
    private var targets: [(MPRemoteCommand, Any)] = []

    private init() {
        let c = NotificationCenter.default
        c.addObserver(self, selector: #selector(leaving), name: UIApplication.didEnterBackgroundNotification, object: nil)
        c.addObserver(self, selector: #selector(returned), name: UIApplication.willEnterForegroundNotification, object: nil)
        c.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
    }

    /// pcm：16ビット・モノラル。began：いまの小節が始まった時刻
    func arm(pcm: Data, rate: Double, began: Date, title: String, sig: String) -> Bool {
        let n = pcm.count / 2
        guard n > 0, rate > 0, let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n)), let out = b.floatChannelData?[0] else { return false }
        b.frameLength = AVAudioFrameCount(n)
        pcm.withUnsafeBytes { raw in
            for i in 0..<n { out[i] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768 }
        }
        buffer = b; self.began = began; self.title = title; self.sig = sig; stopped = false
        return true
    }

    func disarm() { buffer = nil; halt() }

    @objc private func leaving() {
        guard let b = buffer, engine == nil, !VoiceNotes.busy else { return }
        stopped = false
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        guard (try? s.setActive(true)) != nil else { return }
        play(b)
        // ロック画面に「止める」を出す（音楽などと一緒に鳴らしているときは、そちらが出る）
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: title, MPMediaItemPropertyArtist: "メトロノーム \(sig)", MPNowPlayingInfoPropertyIsLiveStream: true, MPNowPlayingInfoPropertyPlaybackRate: 1.0]
        let r = MPRemoteCommandCenter.shared()
        for c in [r.pauseCommand, r.stopCommand, r.togglePlayPauseCommand] {
            targets.append((c, c.addTarget { [weak self] _ in self?.stopped = true; self?.halt(); return .success }))
        }
    }

    private func play(_ b: AVAudioPCMBuffer) {
        let e = AVAudioEngine(), p = AVAudioPlayerNode()
        e.attach(p); e.connect(p, to: e.mainMixerNode, format: b.format)
        guard (try? e.start()) != nil else { return }
        // 小節の途中から：残りを鳴らしてから、はじめに戻って繰り返す
        let n = Int(b.frameLength), rate = b.format.sampleRate
        let gone = Date().timeIntervalSince(began) + AVAudioSession.sharedInstance().outputLatency
        let at = Int((gone * rate).truncatingRemainder(dividingBy: Double(n)))
        let from = at < 0 ? at + n : at
        if from > 0, let rest = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: AVAudioFrameCount(n - from)), let src = b.floatChannelData?[0], let dst = rest.floatChannelData?[0] {
            rest.frameLength = AVAudioFrameCount(n - from)
            dst.update(from: src + from, count: n - from)
            p.scheduleBuffer(rest, completionHandler: nil)
        }
        p.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
        p.play()
        engine = e; node = p
    }

    /// 電話などで止まったあと
    @objc private func interrupted(_ n: Notification) {
        guard engine != nil, let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let b = self.buffer else { return }
            self.node?.stop(); self.engine?.stop(); self.engine = nil
            try? AVAudioSession.sharedInstance().setActive(true)
            self.play(b)
        }
    }

    @objc private func returned() { halt() }

    private func halt() {
        guard engine != nil || !targets.isEmpty else { return }
        node?.stop(); engine?.stop(); node = nil; engine = nil
        for (c, t) in targets { c.removeTarget(t) }
        targets = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}
