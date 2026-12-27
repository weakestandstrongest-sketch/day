import AVFoundation
import AppKit
let a = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1])), g = AVAssetImageGenerator(asset: a)
g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero; g.maximumSize = CGSize(width: 300, height: 700)
let len = CMTimeGetSeconds(a.duration); print("TEST video", len)
var n = 0, part = 0, t = 0.0, row: [CGImage] = []
func flush() {
    guard let f = row.first else { return }
    let c = CGContext(data: nil, width: f.width / 2 * 12, height: f.height / 2 * 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    for (i, x) in row.enumerated() { c.draw(x, in: CGRect(x: i % 12 * f.width / 2, y: (3 - i / 12) * f.height / 2, width: f.width / 2, height: f.height / 2)) }
    let d = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.6])!
    try? d.write(to: URL(fileURLWithPath: "/tmp/moon/sheet\(part).jpg")); part += 1; row = []
}
while t < len { if let i = try? g.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) { row.append(i); if row.count == 48 { flush() } }; t += 0.12; n += 1 }
flush()
