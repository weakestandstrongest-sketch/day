import MetalKit
import UIKit

/// yoi を開くときの動き「ひとつの夜明け」。
/// アイコンから三日月と星が浮かび、星が月へ落ち、波紋が広がり、下から朝の光が上がる。月が満ちて丸い窓になり、その窓がひらいて yoi が出る。
///
/// この画面は、空・月・星・波紋だけを描いて、窓の中は透明にする。窓の中に見えるのは、下に置いた本物の yoi
/// （onStep で、いまの大きさを渡す）。影の計算（シェーダー）は初めて使うときまでに裏で組み立てる。
@MainActor
final class MoonOpen: MTKView, MTKViewDelegate {
    /// 動きの長さ（秒）
    static let length: Float = 1.6
    /// 月が止まるところ（画面の高さに対して）
    static let level: CGFloat = 0.44

    private struct Gear { let queue: MTLCommandQueue; let pipe: MTLRenderPipelineState }
    private static var gear: Gear?
    private static var asked = false

    /// 先に組み立てておく（開くときに待たせないため）
    static func prepare() {
        guard !asked else { return }
        asked = true
        DispatchQueue.global(qos: .utility).async {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
                  let lib = try? device.makeLibrary(source: MoonOpen.shader, options: nil) else { return }
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "moonV")
            d.fragmentFunction = lib.makeFunction(name: "moonF")
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            guard let pipe = try? device.makeRenderPipelineState(descriptor: d) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { gear = Gear(queue: queue, pipe: pipe) } }
        }
    }

    /// 使えるか（「視差効果を減らす」のときは使わない）
    static var ready: Bool { gear != nil && !UIAccessibility.isReduceMotionEnabled }

    /// 1こまごと：yoi の大きさ（1 でいっぱい）と、もう出してよいか（まわりが空でおおわれたか）
    private var onStep: ((CGFloat, Bool) -> Void)?
    private var onEnd: (() -> Void)?
    private var time: Float = 0
    private var last: CFTimeInterval = 0
    private let icon: CGRect

    init?(frame: CGRect, icon: CGRect, onStep: @escaping (CGFloat, Bool) -> Void, onEnd: @escaping () -> Void) {
        guard let g = MoonOpen.gear else { return nil }
        self.icon = icon
        self.onStep = onStep
        self.onEnd = onEnd
        super.init(frame: frame, device: g.queue.device)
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
        onEnd = nil; onStep = nil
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
        if time >= MoonOpen.length { return skip() }
        onStep?(CGFloat(1 / MoonOpen.zoom(time)), time > 0.5)
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable, let buf = g.queue.makeCommandBuffer(),
              let enc = buf.makeRenderCommandEncoder(descriptor: pass) else { return }
        let k = 420 / Float(max(1, bounds.width))
        var u: [Float] = [Float(drawableSize.width), Float(drawableSize.height), time, Float(bounds.height) * k * Float(MoonOpen.level),
                          Float(icon.midX) * k, Float(icon.midY) * k, max(8, Float(icon.width) * k * 0.25), 0]
        enc.setRenderPipelineState(g.pipe)
        enc.setFragmentBytes(&u, length: MemoryLayout<Float>.stride * u.count, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        buf.present(drawable)
        buf.commit()
    }

    /// 窓の中の yoi を、どれだけ引いて見せるか（3 → 1）
    private static func zoom(_ t: Float) -> Float {
        func part(_ a: Float, _ b: Float) -> Float { min(1, max(0, (t - a) / (b - a))) }
        let o = 1 - pow(1 - part(0.8, 1.5), 4), x = part(0.95, 1.2), e = x * x * x * (x * (x * 6 - 15) + 10)
        let s = 3 - 2 * o
        return s + (1 - s) * e
    }

    /// 長さは横幅 420 の画面として計算する。u：画面の大きさ・時間・月の高さ／アイコンの場所と月の半径
    nonisolated static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Out { float4 at [[position]]; };
    vertex Out moonV(uint i [[vertex_id]]) { Out o; o.at = float4(i == 1 ? 3. : -1., i == 2 ? 3. : -1., 0., 1.); return o; }
    //BODY
    static float ee(float a, float b, float t) { t = clamp((t - a) / (b - a), 0., 1.); return t * t * t * (t * (t * 6. - 15.) + 10.); }
    static float oo(float a, float b, float t) { t = clamp((t - a) / (b - a), 0., 1.); return 1. - pow(1. - t, 4.); }
    static float cover(float d) { return 1. - smoothstep(-.8, .8, d); }
    static float moon(float2 q, float2 c, float r, float s) { return max(length(q - c) - r, r * .816 - length(q - c - float2(9.15, -4.63) * r / 38. * s)); }
    static float seg(float2 q, float2 a, float2 b) { float2 v = b - a; return length(q - a - v * clamp(dot(q - a, v) / max(dot(v, v), .001), 0., 1.)); }
    static float2 fly(float u, float2 A, float2 B, float2 D, float2 E) { float w = 1. - u; return w * w * w * A + 3. * w * w * u * B + 3. * w * u * u * D + u * u * u * E; }
    static float4 scene(float2 q, float T, float2 C, float2 I, float r0) {
      float g = oo(0., .5, T), hit = .66, f = (T - hit) * 900., win = ee(.82, 1.55, T), op = ee(.8, 1., T), H = C.y / 400.;
      float2 m = mix(I, C, g);
      float r = mix(r0, 50., g) + 5. * sin(clamp((T - hit) / .24, 0., 1.) * 3.1416) + pow(win, 1.7) * 900.;
      float2 v = q - C; float d = length(v); float2 dir = v / max(d, 1.);
      float w = T > hit ? exp(-pow(abs(d - f) / 64., 2.)) * ee(hit, hit + .1, T) * (1. - ee(1.1, 1.6, T) * .8) : 0.;
      float ph = (d - f) / 8.5; float2 z = q + dir * w * sin(ph) * 11.;
      float sky = ee(.02, .42, T), y = z.y / H;
      float3 n = mix(float3(.012, .013, .02), float3(.045, .055, .12), smoothstep(250., 912., y));
      float2 cell = floor(z / 23.), sp = fract(z / 23.) - .5; float st = fract(sin(dot(cell, float2(12.9, 78.2))) * 43758.5);
      n += step(.93, st) * (1. - smoothstep(0., .09, length(sp))) * .7 * (1. - smoothstep(300., 720., y));
      float k = y - mix(1250., 640., ee(.2, 1.25, T)) + 20. * cos((z.x - 210.) / 150.);
      float3 a = mix(float3(.09, .09, .22), float3(.58, .33, .42), smoothstep(-300., -90., k));
      a = mix(a, float3(1., .70, .50), smoothstep(-120., 90., k)); a = mix(a, float3(1., .93, .82), smoothstep(60., 300., k));
      n = mix(n, a, smoothstep(-380., -40., k));
      float4 c = float4(n * sky, sky);
      float3 l = exp(-max(length(q - m) - r, 0.) / 30.) * mix(float3(.12), float3(.34, .24, .18), ee(hit, .95, T)) * g;
      c += float4(l, 0.);
      float dm = moon(q, m, r, 1. + ee(hit, .84, T) * 7.);
      float rim = smoothstep(r - 150., r, d) * win * (1. - ee(1.3, 1.6, T));
      c = mix(c, float4(float3(.98) * (1. - op) + rim * float3(.30, .19, .12), 1. - op), cover(dm));
      c += float4((1. - smoothstep(0., 2.6, abs(dm))) * float3(1., .86, .72) * .7 * op * (1. - ee(1.3, 1.55, T)), 0.);
      float lt = dot(dir, normalize(float2(-.5, -1.)));
      c += float4(float3(max(0., cos(ph) * lt) * w * .30), max(0., -cos(ph) * lt) * w * .10);
      if (T < hit + .1) {
        float2 A = I + float2(9., -7.), B = float2(20., 250. * H), D = float2(400., 90. * H), E = C + float2(16., -8.);
        float kk = ee(0., hit, T), tr = 0.; float2 h0 = fly(kk, A, B, D, E), pr = h0;
        for (int i = 1; i < 16; i++) {
          float j = float(i); float2 nn = fly(max(kk - j * .018, 0.), A, B, D, E); float s = seg(q, pr, nn);
          tr = max(tr, (1. - j / 16.) * exp(-s * s / (2. + 6. * (1. - j / 16.)))); pr = nn;
        }
        float sd = length(q - h0);
        c += float4((tr * .85 + exp(-sd / 5.) * 1.2 + exp(-sd / 34.) * .22) * float3(1., .95, .88) * (1. - ee(hit - .02, hit + .1, T)), 0.);
      }
      c += float4(exp(-d / 70.) * float3(1., .85, .7) * .5 * ee(hit - .04, hit + .02, T) * (1. - ee(hit + .02, hit + .3, T)), 0.);
      return clamp(c * (1. - ee(1.5, 1.6, T)), 0., 1.);
    }
    //END
    fragment float4 moonF(Out o [[stage_in]], constant float *u [[buffer(0)]]) {
      return scene(o.at.xy * 420. / u[0], u[2], float2(210., u[3]), float2(u[4], u[5]), u[6]);
    }
    """
}
