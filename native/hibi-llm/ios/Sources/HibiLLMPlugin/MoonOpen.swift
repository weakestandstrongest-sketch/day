import MetalKit
import UIKit
import WebKit

/// yoi・ミュージック・Fire・tadori を開くときの動き「ほどけて、組み上がる」。
/// いま見えている画面（ひび手帳のホーム画面など）がアイコンから外へ光の粒にほどけ、アプリごとの形になる。
/// yoi は回る月の球（このファイルの下のシェーダー）。ミュージック・Fire・tadori は GrainShapes のレコードと銀河・線香花火・方位磁石。
/// 形がはじけると、粒が、開いたアプリの画面の文字やボタンの場所へ降りて、画面を組み上げる。
///
/// 粒の出発点と行き先は、その時の画面を写した絵の明るいところ（白い画面では、ものの輪郭）から決める。絵はその場で使うだけで、どこにも残さない。
/// この画面は夜空と粒だけを描く。組み上がったら空を透かして、下に置いた本物の画面を見せる。
@MainActor
final class MoonOpen: MTKView, MTKViewDelegate, OpenShow {
    /// 粒の形（GrainShapes の番号と同じ）
    enum Kind: Int { case moon, music, fire, tadori }
    private let kind: Kind
    /// 動きの長さ（秒）
    static func length(_ k: Kind) -> Float { k == .moon ? 1.98 : k == .music ? 2.88 : 2.16 }
    /// この時には、まわりが夜でおおわれている（下に本物の画面を出してよい）
    private static let dark: Float = 0.52
    /// 組み上げる画面を写す時（ウェブの画面は、地図などが出るのを少し待つ）
    private var look: Float { web != nil ? 0.86 : kind == .music ? 1.2 : 0.64 }
    /// 粒が画面へ降りはじめる時。このあとに行き先を替えると、とんで見える
    private var fixedAt: Float { switch kind { case .moon: 1.1; case .music: 2.1; case .fire: 1.32; case .tadori: 1.18 } }
    nonisolated static let count = 15000

    private struct Gear { let queue: MTLCommandQueue; let moon: (sky: MTLRenderPipelineState, dots: MTLRenderPipelineState), shapes: (sky: MTLRenderPipelineState, dots: MTLRenderPipelineState); let fixed: MTLBuffer }
    private static var gear: Gear?
    private static var asked = false

    /// 先に組み立てておく（開くときに待たせないため）
    static func prepare() {
        guard !asked else { return }
        asked = true
        DispatchQueue.global(qos: .userInitiated).async {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
                  let moon = try? device.makeLibrary(source: MoonOpen.shader, options: nil), let shapes = try? device.makeLibrary(source: GrainShapes.shader, options: nil) else { return }
            func pipe(_ lib: MTLLibrary, _ v: String, _ f: String, add: Bool) -> MTLRenderPipelineState? {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = lib.makeFunction(name: v)
                d.fragmentFunction = lib.makeFunction(name: f)
                let c = d.colorAttachments[0]!
                c.pixelFormat = .bgra8Unorm
                if add { // 光を足す
                    c.isBlendingEnabled = true
                    c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one
                    c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .one
                }
                return try? device.makeRenderPipelineState(descriptor: d)
            }
            let ball = MoonOpen.ball()
            guard let sky = pipe(moon, "skyV", "skyF", add: false), let dots = pipe(moon, "dotV", "dotF", add: true),
                  let sky2 = pipe(shapes, "skyV", "skyF", add: false), let dots2 = pipe(shapes, "dotV", "dotF", add: true),
                  let fixed = device.makeBuffer(bytes: ball, length: ball.count * 4, options: .storageModeShared) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { gear = Gear(queue: queue, moon: (sky, dots), shapes: (sky2, dots2), fixed: fixed) } }
        }
    }

    /// 使えるか（「視差効果を減らす」のときは使わない）
    static var ready: Bool { gear != nil && !UIAccessibility.isReduceMotionEnabled }

    /// まわりが夜でおおわれた：本物の画面を下に出す
    private var onDark: (() -> Void)?
    private var onEnd: (() -> Void)?
    var done: Bool { onEnd == nil }
    /// 組み上げる画面
    private weak var page: UIView?
    /// 組み上げる画面が、ひび手帳のページの中のもの（tadori）：ページだけを写す（上に重ねたこの空は入らない）
    private weak var web: WKWebView?
    private let foot: CGFloat
    private var time: Float = 0
    private var last: CFTimeInterval = 0
    private let icon: CGRect
    private var from: MTLBuffer?
    private var goal: MTLBuffer?
    private var looked = false

    /// home：いま見えている画面の絵 ／ page：組み上げる画面 ／ foot：下の3つのボタンの高さ（動かないので、粒にしない）
    init?(_ kind: Kind, frame: CGRect, icon: CGRect, home: Shot?, page: UIView?, web: WKWebView? = nil, foot: CGFloat, onDark: @escaping () -> Void, onEnd: @escaping () -> Void) {
        guard let g = MoonOpen.gear else { return nil }
        self.kind = kind
        self.icon = icon
        self.page = page
        self.web = web
        self.foot = foot
        self.onDark = onDark
        self.onEnd = onEnd
        super.init(frame: frame, device: g.queue.device)
        let tall = Float(420 * frame.height / max(1, frame.width))
        let a = home?.spots() ?? MoonOpen.anywhere(tall), b = MoonOpen.anywhere(tall)
        from = g.queue.device.makeBuffer(bytes: a, length: a.count * 4, options: .storageModeShared)
        goal = g.queue.device.makeBuffer(bytes: b, length: b.count * 4, options: .storageModeShared)
        guard from != nil, goal != nil else { return nil }
        isOpaque = false
        backgroundColor = .clear
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        colorPixelFormat = .bgra8Unorm
        preferredFramesPerSecond = 120
        contentScaleFactor = min(2, UIScreen.main.scale)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        accessibilityElementsHidden = true
        delegate = self
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(skip))) // 触ると、すぐ開く
    }

    required init(coder: NSCoder) { fatalError() }

    /// 残りをとばして、開ききる
    @objc func skip() {
        guard let end = onEnd else { return }
        onEnd = nil; onDark = nil
        isPaused = true
        end()
        UIView.animate(withDuration: 0.12) { self.alpha = 0 } completion: { _ in self.removeFromSuperview() }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard onEnd != nil, let g = MoonOpen.gear else { return }
        // 画面を作っていて少し止まっても、動きがとばないよう、1こまで進む時間に上限をつける
        let now = CACurrentMediaTime()
        time += last == 0 ? 0 : Float(min(1.0 / 30, now - last))
        last = now
        if time >= MoonOpen.length(kind) { return skip() }
        if time > MoonOpen.dark, let f = onDark { onDark = nil; f() }
        if time > look, !looked { looked = true; lookAtPage(g.queue.device) }
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable, let buf = g.queue.makeCommandBuffer(),
              let enc = buf.makeRenderCommandEncoder(descriptor: pass) else { return }
        let k = 420 / Float(max(1, bounds.width)), tall = Float(bounds.height) * k
        var u: [Float] = [Float(drawableSize.width), Float(drawableSize.height), time, tall, Float(icon.midX) * k, Float(icon.midY) * k, tall * 0.44, Float(kind.rawValue)]
        let pair = kind == .moon ? g.moon : g.shapes, size = MemoryLayout<Float>.stride * u.count
        enc.setRenderPipelineState(pair.sky)
        enc.setFragmentBytes(&u, length: size, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.setRenderPipelineState(pair.dots)
        enc.setVertexBytes(&u, length: size, index: 0)
        enc.setVertexBuffer(g.fixed, offset: 0, index: 1)
        enc.setVertexBuffer(from, offset: 0, index: 2)
        enc.setVertexBuffer(goal, offset: 0, index: 3)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: MoonOpen.count)
        enc.endEncoding()
        buf.present(drawable)
        buf.commit()
    }

    /// 下に出した本物の yoi を写し、粒の行き先を決める（計算は裏で。形がはじける前に終わる）
    private func lookAtPage(_ device: MTLDevice) {
        if let web {
            let foot = foot, b = web.bounds
            web.takeSnapshot(with: nil) { [weak self] img, _ in MainActor.assumeIsolated { if let img, let shot = Shot(size: b.size, foot: foot, draw: { img.draw(in: $0); return true }) { self?.aim(shot, device) } } }
        } else if let page, let shot = Shot(page, foot: foot) { aim(shot, device) }
    }
    private func aim(_ shot: Shot, _ device: MTLDevice) {
        DispatchQueue.global(qos: .userInteractive).async {
            let b = shot.spots()
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.time < self.fixedAt else { return }
                    if let x = device.makeBuffer(bytes: b, length: b.count * 4, options: .storageModeShared) { self.goal = x }
                }
            }
        }
    }

    // MARK: 粒のもと

    /// 画面を小さく（横 420）写した絵
    struct Shot: @unchecked Sendable {
        let w = 420, h: Int
        private let px: [UInt8]
        private let end: Int

        @MainActor
        init?(_ v: UIView, foot: CGFloat) { self.init(size: v.bounds.size, foot: foot) { v.drawHierarchy(in: $0, afterScreenUpdates: false) } }

        @MainActor
        init?(size b: CGSize, foot: CGFloat, draw: (CGRect) -> Bool) {
            guard b.width > 0, b.height > 0 else { return nil }
            let k = 420 / b.width
            let tall = Int(b.height * k)
            let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; f.preferredRange = .standard
            var ok = false
            let img = UIGraphicsImageRenderer(size: CGSize(width: 420, height: tall), format: f).image { _ in
                ok = draw(CGRect(x: 0, y: 0, width: 420, height: tall))
            }
            guard ok, let cg = img.cgImage else { return nil }
            var bytes = [UInt8](repeating: 0, count: 420 * tall * 4)
            let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
                guard let c = CGContext(data: raw.baseAddress, width: 420, height: tall, bitsPerComponent: 8, bytesPerRow: 420 * 4, space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                c.draw(cg, in: CGRect(x: 0, y: 0, width: 420, height: tall))
                return true
            }
            guard drawn else { return nil }
            h = tall
            end = min(tall, max(2, Int((b.height - foot) * k)))
            px = bytes
        }

        /// 明るいところほど多く、場所をえらぶ → x・y・明るさ の並び。白い画面では、文字や写真の輪郭に集める
        func spots() -> [Float] {
            let n = w * end
            var light = [Float](repeating: 0, count: n), mean: Float = 0
            for i in 0..<n { let l = (Float(px[i * 4]) + Float(px[i * 4 + 1]) + Float(px[i * 4 + 2])) / 765; light[i] = l; mean += l }
            mean /= Float(n)
            let white = min(1, max(0, (mean - 0.3) / 0.25))
            var sum = [Float](repeating: 0, count: n), t: Float = 0
            for i in 0..<n {
                let l = light[i], a = i % w < w - 1 ? abs(light[i + 1] - l) : 0, b = i + w < n ? abs(light[i + w] - l) : 0
                let edge = max(0, a + b - 0.04)
                let p = (1 - white) * max(0, l - 0.13) + (0.8 + 1.15 * white) * edge
                light[i] = min(1, 0.25 + (1 - white) * l + white * min(0.75, edge * 2))
                t += p * 0.01; sum[i] = t
            }
            guard t > 0.2 else { return MoonOpen.anywhere(Float(h)) } // まだ何も出ていない画面
            var r = Dice(3), out = [Float](); out.reserveCapacity(MoonOpen.count * 3)
            for _ in 0..<MoonOpen.count {
                let want = r.next() * t
                var a = 0, b = n - 1
                while a < b { let m = (a + b) >> 1; if sum[m] < want { a = m + 1 } else { b = m } }
                out.append(Float(a % w) + r.next()); out.append(Float(a / w) + r.next()); out.append(light[a])
            }
            return out
        }
    }

    /// 決まった順に出る乱数
    private struct Dice {
        var s: UInt64
        init(_ n: UInt64) { s = n &* 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> Float { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Float(s >> 40) / 16_777_216 }
    }

    /// 絵がないとき：画面ぜんたいに、うすく
    nonisolated private static func anywhere(_ tall: Float) -> [Float] {
        var r = Dice(9), out = [Float](); out.reserveCapacity(count * 3)
        for _ in 0..<count { out.append(r.next() * 420); out.append(r.next() * tall); out.append(0.12) }
        return out
    }

    /// 粒ごとの、ばらつき4つと、月の球の上の向き・明るさ（海とクレーター）
    nonisolated private static func ball() -> [Float] {
        var r = Dice(5), out = [Float](); out.reserveCapacity(count * 8)
        var pits: [(SIMD3<Float>, Float)] = []
        for _ in 0..<240 {
            let z = 1 - 2 * r.next(), a = r.next() * 6.2832, q = (1 - z * z).squareRoot()
            pits.append((SIMD3(cos(a) * q, z, sin(a) * q), min(0.30, 0.045 * pow(r.next() + 0.004, -0.42))))
        }
        for i in 0..<count {
            let z = 1 - 2 * (Float(i) + 0.5) / Float(count), f = Float(i) * 2.399963, q = (1 - z * z).squareRoot()
            let v = SIMD3<Float>(cos(f) * q, z, sin(f) * q)
            let sea = sin(v.x * 3.1 + 1.2 + sin(v.y * 2.7) * 1.3) + sin(v.y * 3.7 + v.z * 2.3 + 0.4) + 0.5 * sin(v.z * 6.1 + v.x * 4.3)
            var l: Float = 0.74 - 0.30 * min(1, max(0, (sea - 0.1) / 0.9))
            for (c, s) in pits {
                let d3 = v - c, d = (d3.x * d3.x + d3.y * d3.y + d3.z * d3.z).squareRoot() / s
                if d > 1.5 { continue }
                let side = (-d3.x * 0.75 + d3.y * 0.45) / s // 光のくる側
                l += d < 1 ? -0.34 * side * d : 0.30 * side * (1.5 - d) / max(0.5, d) + 0.07
            }
            out.append(contentsOf: [r.next(), r.next(), r.next(), r.next(), v.x, v.y, v.z, min(1, max(0, l))])
        }
        return out
    }

    /// 長さは横幅 420 の画面として計算する。
    /// u：画面の大きさ（点）・時間・画面の高さ／アイコンの場所・月の高さ。粒は、少し前の場所からの短い線として描く（速いほど伸び、近いほど大きくぼける）
    nonisolated static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Sky { float4 at [[position]]; };
    vertex Sky skyV(uint i [[vertex_id]]) { Sky o; o.at = float4(i == 1 ? 3. : -1., i == 2 ? 3. : -1., 0., 1.); return o; }
    static float ee(float a, float b, float t) { t = clamp((t - a) / (b - a), 0., 1.); return t * t * t * (t * (t * 6. - 15.) + 10.); }
    static float ss(float a, float b, float t) { return smoothstep(a, b, t); }
    static float h1(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
    static float no(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(h1(i), h1(i + float2(1., 0.)), f.x), mix(h1(i + float2(0., 1.)), h1(i + 1.), f.x), f.y); }
    constant float K = 1.12; // 月がはじける時

    static float stars(float2 q, float zoom) {
      float s = 0.;
      for (int i = 0; i < 3; i++) {
        float j = float(i), g = 17. + j * 13.; float2 v = (q - float2(210., 400.)) / (1. + zoom * (.3 + j * .5)) + j * 91.;
        float2 c = floor(v / g), f = fract(v / g) - .5; float k = h1(c + j * 7.); float2 o = (float2(h1(c + 3.1), h1(c + 8.7)) - .5) * .7;
        s += step(.86, k) * exp(-dot(f - o, f - o) * g * g / (.35 + j * .25)) * (.35 + .65 * h1(c + 1.3));
      }
      return s;
    }
    fragment float4 skyF(Sky o [[stage_in]], constant float *u [[buffer(0)]]) {
      float2 q = o.at.xy * 420. / u[0], C = float2(210., u[6]), I = float2(u[4], u[5]); float T = u[2], d = length(q - C);
      float w = length(q - I) + (no(q / 13.) - .5) * 60., f = ee(0., .5, T) * 1120. - 40., sky = T > .5 ? 1. : 1. - ss(f - 50., f, w); // アイコンから外へ、ほどけていく
      float go = max(T - K, 0.);
      float3 n = float3(.004, .005, .009) + float3(.012, .014, .024) * exp(-d / 300.) + stars(q, go * go) * .55;
      n += float3(.92, .9, .84) * exp(-d / 105.) * .14 * ee(.35, .8, T) * (1. - ee(K + .05, K + .4, T));
      n += float3(1., .94, .84) * (exp(-d / 60.) * .8 + exp(-d / 190.) * .22) * ee(K - .1, K, T) * (1. - ee(K, K + .34, T)); // はじける瞬間
      float r = pow(go, .8) * 900., a = (d - r) / (10. + r * .05); n += float3(.95, .95, 1.) * exp(-a * a) * .20 * step(K, T) * exp(-go * 4.); // 広がる輪
      float al = 1. - ee(1.5, 1.95, T);
      n += (h1(o.at.xy + T) - .5) / 200.; // 暗いところの縞を消す
      return float4(clamp(n, 0., 1.) * al * sky, al * sky);
    }

    struct Ball { float4 s; float4 m; };
    struct Dot { float4 at [[position]]; float3 col; float2 u; float soft; };
    static float2 rot(float2 v, float a) { float c = cos(a), n = sin(a); return float2(v.x * c - v.y * n, v.x * n + v.y * c); }
    // xyz：まんなかからの場所（z は手前）、w：明るさ
    static float4 place(float t, float4 s, float4 m, float3 h, float3 g, float2 C, float2 I) {
      float3 v = m.xyz; v.xz = rot(v.xz, -.9 + t * 1.15); v.yz = rot(v.yz, .22); // 月の球：回りながら、光のあたる向きが変わる
      float a = mix(2.25, 1.0, ee(.45, 1.1, t)); float3 L = float3(normalize(float2(-.72, .42)) * sin(a), cos(a));
      float lum = ss(-.05, .5, dot(v, L)) * ss(-.15, .2, v.z) * (.25 + 1.5 * m.w * m.w) + .035;
      float3 S = v * 122., A = float3(h.xy - C, 0.);
      float d = length(h.xy - I) / 1080. * .34 + s.x * .10, k = ee(d, d + .62, t);
      float3 p = mix(A, S, k); p.xy = rot(p.xy, (1. - k) * k * 2.6 * (.6 + s.y * .6)); p.z += sin(3.1416 * k) * (s.w - .35) * 430.;
      float bright = mix(h.z * .8, lum, ss(.55, 1., k)) * ss(d, d + .05, t);
      // はじけて、開く画面の中の自分の場所へ
      float b = max(0., t - K - s.z * .04), j = ee(K + s.x * .16, K + .50 + s.x * .22, t), o = 1. - exp(-b * 9.);
      float3 x = p * (1. + o * (.8 + s.y * 2.2)); x.z += o * (s.w - .1) * 300.;
      p = mix(x, float3(g.xy - C, 0.), j); p.xy = rot(p.xy, sin(3.1416 * j) * .35 * (1. - j));
      bright = mix(mix(bright, .34 + .6 * step(.95, s.x), o), g.z * .5, ss(.5, 1., j)) * (1. - ee(1.66, 1.98, t));
      return float4(p, bright);
    }
    vertex Dot dotV(uint i [[vertex_id]], uint n [[instance_id]], constant float *u [[buffer(0)]], const device Ball *ball [[buffer(1)]], const device packed_float3 *from [[buffer(2)]], const device packed_float3 *goal [[buffer(3)]]) {
      const float F = 620.; float2 C = float2(210., u[6]), I = float2(u[4], u[5]); float T = u[2]; float4 s = ball[n].s;
      float4 was = place(T - .014, s, ball[n].m, float3(from[n]), float3(goal[n]), C, I), now = place(T, s, ball[n].m, float3(from[n]), float3(goal[n]), C, I);
      float z = min(now.z, F * .93), a = F / (F - z); float2 P = C + now.xy * a, d = P - (C + was.xy * F / (F - min(was.z, F * .93)));
      float l = length(d), L = min(l, 90.); d = l > .01 ? d / l : float2(1., 0.);
      float blur = max(0., abs(z) - 130.) / 150., r = (.44 + s.y * s.y * .62) * mix(1., a, .8) * (1. + blur);
      float2 e = float2(i == 1 || i == 4 || i == 5 ? 1. : -1., i == 2 || i == 3 || i == 5 ? 1. : -1.);
      float2 p = mix(P - d * L, P, e.x * .5 + .5) + d * e.x * r * 1.7 + float2(-d.y, d.x) * e.y * r * 1.7;
      float power = now.w * (.55 + .7 * s.z) / (1. + L / (r * 7.)) / (1. + blur * blur * 1.3); if (z > F * .9) power = 0.;
      Dot o; o.at = float4(p.x / 210. - 1., 1. - p.y / (u[3] * .5), 0., 1.); o.u = e; o.soft = clamp(blur * .6, 0., 1.);
      o.col = mix(float3(1., .90, .74), float3(.86, .92, 1.), ss(.25, .9, s.w)) * power * 1.5; return o;
    }
    fragment float4 dotF(Dot o [[stage_in]]) {
      float y = o.u.y * o.u.y, x = o.u.x * o.u.x, d = exp(-y * 3.) * (1. - x * x), b = (1. - smoothstep(.7, 1., x + y)) * .55;
      return float4(o.col * mix(d, b, o.soft), 0.);
    }
    """
}

/// ひび手帳のページの中のアプリ（tadori）を、MoonOpen で開く
@MainActor
enum PageRise {
    private static weak var now: MoonOpen?
    private static var ends: [() -> Void] = []

    /// dark：夜空でおおわれた（true）／動きは使えない（false）
    static func open(_ web: WKWebView, in root: UIView, from: CGRect?, dark: @escaping (Bool) -> Void) {
        let b = root.bounds, icon = from ?? CGRect(x: b.midX - 30, y: b.height * 0.86, width: 60, height: 60), foot = HibiNav.shared.tall
        var told = false
        let tell: (Bool) -> Void = { if !told { told = true; dark($0) } }
        guard now == nil, MoonOpen.ready, EdgeAppHost.top == nil,
              let sky = MoonOpen(.tadori, frame: b, icon: icon, home: MoonOpen.Shot(root, foot: foot), page: nil, web: web, foot: foot, onDark: { tell(true) }, onEnd: {
                  tell(true) // 触ってとばしたとき
                  let e = ends; ends = []
                  e.forEach { $0() }
              }) else { return tell(false) }
        root.addSubview(sky)
        now = sky
        HibiNav.shared.front()
    }

    static func skip() { now?.skip() }

    /// 組み上がったら呼ぶ
    static func after(_ f: @escaping () -> Void) {
        if let m = now, !m.done { ends.append(f) } else { f() }
    }
}
