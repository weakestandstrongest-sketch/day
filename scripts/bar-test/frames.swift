// 動画から 1/12 秒ごとのコマを取り出す
import AVFoundation
import AppKit
let a = CommandLine.arguments, asset = AVURLAsset(url: URL(fileURLWithPath: a[1])), g = AVAssetImageGenerator(asset: asset)
g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero; g.maximumSize = CGSize(width: 630, height: 1400)
let end = asset.duration.seconds; var t = 0.0, n = 0
while t < end {
    if let c = try? g.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil), let d = NSBitmapImageRep(cgImage: c).representation(using: .jpeg, properties: [.compressionFactor: 0.8]) { try? d.write(to: URL(fileURLWithPath: String(format: "%@/f%05d.jpg", a[2], n))) }
    t += 1.0 / 30; n += 1
}
print("frames", n, end)
