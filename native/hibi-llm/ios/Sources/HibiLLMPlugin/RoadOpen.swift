import MetalKit
import UIKit

/// 開くときに、画面いっぱいに流す動き（月：MoonOpen／道：RoadOpen）
@MainActor
protocol OpenShow: UIView {
    /// 残りをとばして、開ききる
    func skip()
}

/// michi を開くときの動き「道がのびる」。
/// アイコンの丸が広がって街の中に入り、オレンジの道が先へのびていく。道にそって家やビルが立ち上がり、アイコンの矢印がその上を走る。
/// 最後に空へ上がって、上から見た地図になり、本物の michi に入れかわる。
/// 街も道も、その場で計算して描く作りもの（本当の場所は使わない）。昼・夜は michi の見た目に合わせる。
@MainActor
final class RoadOpen: MTKView, MTKViewDelegate, OpenShow {
    /// 動きの長さ（秒）と、本物へ入れかわりはじめる時
    static let length: Float = 1.78
    private static let melt: Float = 1.46

    private struct Gear { let queue: MTLCommandQueue; let land, town, road, mark: MTLRenderPipelineState; let depth, top: MTLDepthStencilState }
    private static var gear: Gear?
    private static var asked = false

    /// 先に組み立てておく（開くときに待たせないため）
    static func prepare() {
        guard !asked else { return }
        asked = true
        DispatchQueue.global(qos: .userInitiated).async {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
                  let lib = try? device.makeLibrary(source: RoadOpen.shader, options: nil) else { return }
            func pipe(_ name: String) -> MTLRenderPipelineState? {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = lib.makeFunction(name: name + "V")
                d.fragmentFunction = lib.makeFunction(name: name + "F")
                d.colorAttachments[0].pixelFormat = .bgra8Unorm
                d.depthAttachmentPixelFormat = .depth32Float
                d.rasterSampleCount = 4
                return try? device.makeRenderPipelineState(descriptor: d)
            }
            let z = MTLDepthStencilDescriptor()
            z.depthCompareFunction = .less
            z.isDepthWriteEnabled = true
            guard let land = pipe("land"), let town = pipe("town"), let road = pipe("road"), let mark = pipe("mark"), let depth = device.makeDepthStencilState(descriptor: z) else { return }
            z.depthCompareFunction = .always // 矢印：建物にかくれない
            guard let top = device.makeDepthStencilState(descriptor: z) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { gear = Gear(queue: queue, land: land, town: town, road: road, mark: mark, depth: depth, top: top) } }
        }
    }

    /// 使えるか（「視差効果を減らす」のときは使わない）
    static var ready: Bool { gear != nil && !UIAccessibility.isReduceMotionEnabled }

    /// 街でおおわれた：本物の michi を下に出す
    private var onDark: (() -> Void)?
    private var onEnd: (() -> Void)?
    private let night: Bool
    private var time: Float = 0
    private var last: CFTimeInterval = 0
    private var held = true, hurry = false

    init?(frame: CGRect, icon: CGRect, night: Bool, onDark: @escaping () -> Void, onEnd: @escaping () -> Void) {
        guard let g = RoadOpen.gear else { return nil }
        self.night = night
        self.onDark = onDark
        self.onEnd = onEnd
        super.init(frame: frame, device: g.queue.device)
        colorPixelFormat = .bgra8Unorm
        depthStencilPixelFormat = .depth32Float
        sampleCount = 4
        clearColor = night ? MTLClearColor(red: 0.027, green: 0.031, blue: 0.039, alpha: 1) : MTLClearColor(red: 0.933, green: 0.941, blue: 0.949, alpha: 1)
        backgroundColor = UIColor(red: clearColor.red, green: clearColor.green, blue: clearColor.blue, alpha: 1)
        isOpaque = false
        preferredFramesPerSecond = 120
        contentScaleFactor = min(2, UIScreen.main.scale)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        accessibilityElementsHidden = true
        delegate = self
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(skip))) // 触ると、すぐ開く
        // アイコンの丸から広がる
        let c = CGPoint(x: icon.midX, y: icon.midY), far = hypot(max(c.x, frame.width - c.x), max(c.y, frame.height - c.y)) + 4, r = min(icon.width, icon.height) / 2
        let hole = CAShapeLayer()
        func ring(_ r: CGFloat) -> CGPath { UIBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)).cgPath }
        hole.path = ring(far)
        let grow = CABasicAnimation(keyPath: "path")
        grow.fromValue = ring(r)
        grow.duration = 0.5
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.15, 1)
        hole.add(grow, forKey: "grow")
        layer.mask = hole
    }

    required init(coder: NSCoder) { fatalError() }

    /// 中身を作っているあいだは、はじめの絵のまま待つ。作り終わったら走りだす
    func go() { held = false; last = 0; if hurry { skip() } }

    @objc func skip() {
        if held { hurry = true; return } // 中身ができてから
        guard let end = onEnd else { return }
        onEnd = nil; onDark = nil
        isPaused = true
        end()
        UIView.animate(withDuration: 0.12) { self.alpha = 0 } completion: { _ in self.removeFromSuperview() }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard onEnd != nil, let g = RoadOpen.gear else { return }
        let now = CACurrentMediaTime()
        if !held { time += last == 0 ? 0 : Float(min(1.0 / 30, now - last)) }
        last = now
        if time >= RoadOpen.length { return skip() }
        if time > 0.56, let f = onDark { onDark = nil; layer.mask = nil; f() }
        if time > RoadOpen.melt { let k = (time - RoadOpen.melt) / (RoadOpen.length - RoadOpen.melt); alpha = CGFloat(1 - k * k * (3 - 2 * k)) }
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable, let buf = g.queue.makeCommandBuffer(),
              let enc = buf.makeRenderCommandEncoder(descriptor: pass) else { return }
        var u: [Float] = [Float(drawableSize.width), Float(drawableSize.height), time, 0, 0, 0, night ? 1 : 0, 0]
        let size = MemoryLayout<Float>.stride * u.count
        enc.setDepthStencilState(g.depth)
        enc.setVertexBytes(&u, length: size, index: 0)
        enc.setFragmentBytes(&u, length: size, index: 0)
        enc.setRenderPipelineState(g.land); enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        enc.setRenderPipelineState(g.town); enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 30, instanceCount: 330)
        enc.setRenderPipelineState(g.road); enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 362)
        enc.setDepthStencilState(g.top)
        enc.setRenderPipelineState(g.mark); enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 2)
        enc.endEncoding()
        buf.present(drawable)
        buf.commit()
    }

    nonisolated static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    // u：画面の大きさ・時間・―・―・―・夜（1）か昼（0）・―
    static float mod(float a, float b) { return a - b * floor(a / b); }
    static float ee(float a, float b, float t) { t = clamp((t - a) / (b - a), 0., 1.); return t * t * t * (t * (t * 6. - 15.) + 10.); }
    static float ss(float a, float b, float t) { return smoothstep(a, b, t); }
    static float h1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
    static float way(float s) { return (sin(s * .13) * 4.6 + sin(s * .047) * 3.) * ss(1., 16., s); } // 道の曲がり（s：進んだ長さ）
    static float gone(float t) { return 41. * ee(-.25, 1.75, t) - 41. * ee(-.25, 1.75, 0.); } // 矢印のいるところ
    static float drawn(float t) { return gone(t) + 2. + 44. * ee(.02, 1.0, t); } // 道がのびた先
    static float over(float t) { return ee(.72, 1.62, t); } // 上から見おろす
    // 世界 → 画面
    static float4 cam(float3 p, float t, float asp) {
      float s = gone(t), o = over(t); float3 at = float3(mix(way(s + 3.), way(s), o), 0., s + mix(3.4, 2., o));
      float back = mix(mix(7.2, 6.2, ee(0., .5, t)), 3.2, o), up = mix(mix(4.3, 3.3, ee(0., .5, t)), 27., o);
      float yaw = (way(s + 2.) - way(s - 2.)) * .25 * (1. - o);
      float3 eye = float3(way(s) - yaw * back, up, s - back), f = normalize(at - eye), r = normalize(cross(float3(0., 1., 0.), f)), u = cross(f, r);
      float3 d = p - eye; float z = dot(d, f), k = mix(1.25, 1.55, o);
      return float4(dot(d, r) * k * 1.35, dot(d, u) * k * 1.35 * asp, z * 1.0 - .4, z);
    }
    static float3 fog(float3 c, float3 bg, float far, float o) { return mix(c, bg, ss(18., 50., far) * (1. - o * .8)); }

    struct Ink { float4 at [[position]]; float3 col; float3 w; float2 m; };
    vertex Ink landV(uint i [[vertex_id]], constant float *u [[buffer(0)]]) {
      float2 e = float2(i == 1 || i == 4 || i == 5 ? 1. : -1., i == 2 || i == 3 || i == 5 ? 1. : -1.);
      Ink o; o.w = float3(e.x * 70., 0., gone(u[2]) + 42. + e.y * 90.); o.at = cam(o.w, u[2], u[0] / u[1]); o.col = float3(0.); o.m = float2(0.); return o;
    }
    // 家やビル：1つ36点の箱
    vertex Ink townV(uint i [[vertex_id]], uint n [[instance_id]], constant float *u [[buffer(0)]]) {
      float T = u[2], q = float(n), side = h1(q + .7) < .5 ? -1. : 1., row = floor(h1(q + 3.) * 9.), s = floor(q / 9.) * 2.3 - 4.;
      float block = floor(s / 9.2), x = side * (3.2 + row * 2.05 + step(2., row) * 2.75);
      float a = .62 + h1(q + 5.) * .26, b = .72 + h1(q + 9.) * .3, tall = (.5 + pow(h1(q + 11.), 2.6) * 4.4) * (row < 1. ? .6 : 1.);
      float z = s + block * .0 + step(2., mod(floor(s / 2.3), 4.)) * .0;
      float far = drawn(T) - z - row * 1.1, g = clamp(far / 9., 0., 1.); float up = 1. - pow(1. - g, 3.); up += sin(g * 3.1416) * .10 * (1. - g); // のびて、少し行きすぎて止まる
      if (mod(floor(s / 2.3) + 400., 5.) < 1.) up = 0.; // 横の通り
      int f = int(i) / 6, c = int(i) % 6; float2 e = float2(c == 1 || c == 4 || c == 5 ? 1. : -1., c == 2 || c == 3 || c == 5 ? 1. : -1.);
      float3 v, nn;
      if (f == 0) { v = float3(e.x, 1., e.y); nn = float3(0., 1., 0.); }
      else if (f == 1) { v = float3(e.x, e.y * .5 + .5, -1.); nn = float3(0., 0., -1.); }
      else if (f == 2) { v = float3(-1., e.y * .5 + .5, e.x); nn = float3(-1., 0., 0.); }
      else if (f == 3) { v = float3(1., e.y * .5 + .5, e.x); nn = float3(1., 0., 0.); }
      else { v = float3(e.x, e.y * .5 + .5, 1.); nn = float3(0., 0., 1.); }
      Ink o; o.w = float3(way(z) + x + v.x * a, v.y * tall * up, z + v.z * b); o.at = cam(o.w, T, u[0] / u[1]); if (up < .01) o.at = float4(2., 2., 2., 1.);
      float lit = nn.y > .5 ? 1. : nn.z < -.5 ? .62 : .78, night = u[6];
      float3 day = mix(float3(.74, .77, .81), float3(1.), lit), dark = mix(float3(.045, .050, .060), float3(.165, .178, .205), lit * lit);
      o.col = mix(day, dark, night); o.m = float2(nn.y > .5 ? 0. : v.y * tall, 1.); return o;
    }
    // のびていく道（オレンジの線）
    vertex Ink roadV(uint i [[vertex_id]], constant float *u [[buffer(0)]]) {
      float T = u[2], k = float(i / 2) / 180., s = mix(-9., drawn(T), k), e = i % 2 == 0 ? -1. : 1., dx = (way(s + .1) - way(s - .1)) / .2; float2 h = normalize(float2(1., -dx));
      Ink o; o.w = float3(way(s) + h.x * e * .62, .03, s + h.y * e * .62); o.at = cam(o.w, T, u[0] / u[1]); o.col = float3(.92, .47, .25); o.m = float2(e, drawn(T) - s); return o;
    }
    // アイコンの矢印：まんなかで折れた2枚
    vertex Ink markV(uint i [[vertex_id]], uint n [[instance_id]], constant float *u [[buffer(0)]]) {
      float T = u[2], s = gone(T), big = mix(.9, 1.15, ee(0., .35, T)) * mix(1., 2.1, over(T)); float2 d = normalize(float2(way(s + .2) - way(s - .2), .4));
      float3 p = i == 0 || i == 3 ? float3(0., .10, 1.25) : i == 1 ? float3(-.82, 0., -.95) : i == 4 ? float3(.82, 0., -.95) : float3(0., .30, -.48);
      bool shade = n == 0; p *= shade ? 1.10 : 1.; if (shade) p.y = 0.;
      p *= big; Ink o; o.w = float3(way(s) + d.y * p.x + d.x * p.z, p.y + (shade ? .05 : .05 + .17 * (1. - over(T))), s - d.x * p.x + d.y * p.z); o.at = cam(o.w, T, u[0] / u[1]);
      o.col = shade ? mix(float3(.60, .27, .13), float3(.20, .08, .04), u[6]) : i < 3 ? float3(.97, .62, .44) : float3(1., .97, .94); o.m = float2(shade ? 1. : 0., 2.); return o;
    }
    fragment float4 landF(Ink o [[stage_in]], constant float *u [[buffer(0)]]) {
      float T = u[2], night = u[6], x = o.w.x - way(o.w.z), z = o.w.z, far = max(0., z - gone(T)); float3 bg = mix(float3(.933, .941, .949), float3(.027, .031, .039), night);
      float seen = ss(0., 7., drawn(T) + 3. - z - abs(x) * .55); // 道の進みにつれて、まわりの通りが見えてくる
      float a = abs(abs(x) - 7.75) , row = mod(z + 4. + 1.15 + 920., 11.5); float w = max(ss(1.05, .95, abs(x)), max(ss(.62, .5, abs(row - 1.15)), ss(.5, .4, a)));
      float3 g = mix(mix(float3(.90, .91, .925), float3(.050, .055, .066), night), mix(float3(1.), float3(.118, .129, .150), night), w);
      g = mix(bg, g, seen); g += float3(.9, .42, .2) * exp(-abs(x) * .8) * mix(.05, .16, night) * step(z, drawn(T)) * seen;
      return float4(fog(g, bg, far, over(T)), 1.);
    }
    fragment float4 townF(Ink o [[stage_in]], constant float *u [[buffer(0)]]) {
      float T = u[2], night = u[6], far = max(0., o.w.z - gone(T)), x = o.w.x - way(o.w.z); float3 bg = mix(float3(.933, .941, .949), float3(.027, .031, .039), night), c = o.col;
      c += float3(.95, .45, .22) * exp(-max(0., abs(x) - 1.7) * .9) * exp(-o.w.y * .8) * mix(.10, .32, night) * step(.001, o.m.x); // 道の光が壁にうつる
      float2 q = float2(floor((o.w.x + o.w.z) * 3.4), floor(o.w.y * 3.2)), f = fract(float2((o.w.x + o.w.z) * 3.4, o.w.y * 3.2)); // 夜の窓
      c += float3(.95, .72, .45) * night * step(.80, h1(q.x + q.y * 57.)) * step(.25, f.x) * step(f.x, .75) * step(.3, f.y) * step(f.y, .75) * step(.25, o.m.x) * .5;
      return float4(fog(c, bg, far, over(T)), 1.);
    }
    fragment float4 roadF(Ink o [[stage_in]], constant float *u [[buffer(0)]]) {
      float night = u[6], e = abs(o.m.x), far = max(0., o.w.z - gone(u[2])); float3 bg = mix(float3(.933, .941, .949), float3(.027, .031, .039), night);
      float3 c = mix(o.col, mix(float3(1.), float3(.30, .15, .09), night), ss(.74, .80, e)); c += float3(1., .75, .5) * exp(-o.m.y * .7) * .7; // 先っぽが光る
      return float4(fog(c, bg, far * .8, over(u[2])), 1.);
    }
    fragment float4 markF(Ink o [[stage_in]], constant float *u [[buffer(0)]]) { return float4(o.col, 1.); }
    """
}
