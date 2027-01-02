// MoonOpen.swift と GrainShapes.swift の中のシェーダーを組み立て、何こまか描いて PNG にする（Mac の上で動かす）
import CoreGraphics
import Foundation
import ImageIO
import Metal

func shader(_ path: String) throws -> String { try String(contentsOfFile: path, encoding: .utf8).components(separatedBy: "\"\"\"")[1] }
let src = try shader(CommandLine.arguments[1])
let out = CommandLine.arguments[2]
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
guard let device = MTLCreateSystemDefaultDevice() else {
    try "no gpu".write(toFile: out + "/no-gpu.txt", atomically: true, encoding: .utf8); print("MOON no gpu: not checked"); exit(0)
}
let lib = try device.makeLibrary(source: src, options: nil) // 書き方のまちがいは、ここで止まる
if CommandLine.arguments.count > 3 { // michi の道（RoadOpen.swift）も、組み立てられるかだけ見る
    let road = try device.makeLibrary(source: shader(CommandLine.arguments[3]), options: nil)
    let want = ["landV", "landF", "townV", "townF", "roadV", "roadF", "markV", "markF"]
    guard want.allSatisfy({ road.functionNames.contains($0) }) else { print("ROAD functions missing", road.functionNames); exit(1) }
    print("ROAD ok")
}
func pipe(_ lib: MTLLibrary, _ v: String, _ f: String, _ add: Bool) throws -> MTLRenderPipelineState {
    let d = MTLRenderPipelineDescriptor()
    d.vertexFunction = lib.makeFunction(name: v); d.fragmentFunction = lib.makeFunction(name: f)
    let c = d.colorAttachments[0]!; c.pixelFormat = .bgra8Unorm
    if add { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .one }
    return try device.makeRenderPipelineState(descriptor: d)
}
var pairs = [(try pipe(lib, "skyV", "skyF", false), try pipe(lib, "dotV", "dotF", true))]
if CommandLine.arguments.count > 4 { let l = try device.makeLibrary(source: shader(CommandLine.arguments[4]), options: nil); pairs.append((try pipe(l, "skyV", "skyF", false), try pipe(l, "dotV", "dotF", true))) }
let n = 15000
func r() -> Float { Float.random(in: 0..<1) }
var ball: [Float] = [], from: [Float] = [], goal: [Float] = []
for i in 0..<n {
    let z = 1 - 2 * (Float(i) + 0.5) / Float(n), f = Float(i) * 2.399963, q = (1 - z * z).squareRoot()
    ball += [r(), r(), r(), r(), cos(f) * q, z, sin(f) * q, 0.6]
    from += [Float(Int(r() * 4)) * 96 + 40 + r() * 52, Float(Int(r() * 9)) * 90 + 60 + r() * 52, 0.8]
    goal += [20 + r() * 380, [120, 700, 810][Int(r() * 3)] + r() * 44, 0.8]
}
func buf(_ a: [Float]) -> MTLBuffer { device.makeBuffer(bytes: a, length: a.count * 4, options: .storageModeShared)! }
let b1 = buf(ball), b2 = buf(from), b3 = buf(goal), w = 840, h = 1824, queue = device.makeCommandQueue()!
let times: [[Float]] = [[0.15, 0.3, 0.5, 0.75, 1.0, 1.2, 1.4, 1.6, 1.8], [0.3, 0.5, 0.65, 0.8, 1.0, 1.2, 1.4, 1.6, 1.8, 1.9, 2.0, 2.1, 2.3, 2.5, 2.7], [0.3, 0.5, 0.65, 0.8, 0.95, 1.1, 1.25, 1.35, 1.5, 1.7], [0.3, 0.5, 0.6, 0.7, 0.9, 1.1, 1.3, 1.5, 1.7]]
for kind in 0..<(pairs.count > 1 ? 4 : 1) { for t in times[kind] {
    let (sky, dots) = pairs[min(1, kind)]
    let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
    td.usage = [.renderTarget]; td.storageMode = .shared
    let tex = device.makeTexture(descriptor: td)!
    let p = MTLRenderPassDescriptor()
    p.colorAttachments[0].texture = tex; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].storeAction = .store
    p.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    let b = queue.makeCommandBuffer()!, e = b.makeRenderCommandEncoder(descriptor: p)!
    var u: [Float] = [Float(w), Float(h), t, 912, 68, 816, 401, Float(kind)]
    e.setRenderPipelineState(sky); e.setFragmentBytes(&u, length: 4 * u.count, index: 0)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    e.setRenderPipelineState(dots); e.setVertexBytes(&u, length: 4 * u.count, index: 0)
    for (i, x) in [b1, b2, b3].enumerated() { e.setVertexBuffer(x, offset: 0, index: i + 1) }
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: n); e.endEncoding(); b.commit(); b.waitUntilCompleted()
    var px = [UInt8](repeating: 0, count: w * h * 4)
    tex.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
    for i in 0..<(w * h) { px[i * 4 + 3] = 255 } // 黒の上に置いた見た目で
    let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: info),
                      provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(out)/\(["", "music-", "fire-", "tadori-"][kind])\(Int((t * 100).rounded())).png") as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, img, nil); CGImageDestinationFinalize(dst)
    print("MOON", kind, t, "ms", (b.gpuEndTime - b.gpuStartTime) * 1000)
} }
