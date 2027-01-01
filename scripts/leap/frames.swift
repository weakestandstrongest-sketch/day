import AVFoundation
import AppKit
let a = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1])), g = AVAssetImageGenerator(asset: a); g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30); g.appliesPreferredTrackTransform = true
let d = CMTimeGetSeconds(a.duration); print("TEST seconds", d); var t = max(0, d - 4.2), ims: [CGImage] = []
while t < d, ims.count < 42 { if let i = try? g.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) { let h = i.width * 236 / 420; if let c = i.cropping(to: CGRect(x: 0, y: (i.height - h) / 2, width: i.width, height: h)) { ims.append(c) } }; t += 0.1 }
let w = 240, h = 135, n = 6, c = CGContext(data: nil, width: w * n, height: h * 7, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
for (k, i) in ims.enumerated() { c.draw(i, in: CGRect(x: k % n * w, y: (6 - k / n) * h, width: w - 2, height: h - 2)) }
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.7])!.write(to: URL(fileURLWithPath: "/tmp/leap.jpg"))
