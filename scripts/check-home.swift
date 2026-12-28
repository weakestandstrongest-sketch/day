// HomeLook.swift の中のシェーダー（yoi のホーム画面の絵）を組み立て、5種類を暗い・明るいで描いて PNG にする（Mac の上で動かす）
import CoreGraphics
import Foundation
import ImageIO
import Metal

let src = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).components(separatedBy: "\"\"\"")[1]
let out = CommandLine.arguments[2]
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
guard let device = MTLCreateSystemDefaultDevice() else {
    try "no gpu".write(toFile: out + "/no-gpu.txt", atomically: true, encoding: .utf8); print("HOME no gpu: not checked"); exit(0)
}
let lib = try device.makeLibrary(source: src, options: nil) // 書き方のまちがいは、ここで止まる
let d = MTLRenderPipelineDescriptor()
d.vertexFunction = lib.makeFunction(name: "homeV"); d.fragmentFunction = lib.makeFunction(name: "homeF")
d.colorAttachments[0].pixelFormat = .bgra8Unorm
let pipe = try device.makeRenderPipelineState(descriptor: d)
let w = 420, h = 912, queue = device.makeCommandQueue()!
for n in 0..<10 {
    let kind = n % 5, center: [Float] = [0, 0.36, 0.40, 0.34, 0.42]
    let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
    td.usage = [.renderTarget]; td.storageMode = .shared
    let tex = device.makeTexture(descriptor: td)!
    let p = MTLRenderPassDescriptor()
    p.colorAttachments[0].texture = tex; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].storeAction = .store
    p.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    let b = queue.makeCommandBuffer()!, e = b.makeRenderCommandEncoder(descriptor: p)!
    var u: [Float] = [Float(w), Float(h), 1.3, Float(kind), n < 5 ? 0 : 1, Float(h) * center[kind], 0.425, 300, 500, kind == 1 ? 0.6 : -1]
    e.setRenderPipelineState(pipe); e.setFragmentBytes(&u, length: 4 * u.count, index: 0)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding(); b.commit(); b.waitUntilCompleted()
    var px = [UInt8](repeating: 0, count: w * h * 4)
    tex.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
    let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: info),
                      provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(out)/\(n).png") as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, img, nil); CGImageDestinationFinalize(dst)
    print("HOME", n, "ms", (b.gpuEndTime - b.gpuStartTime) * 1000)
}
