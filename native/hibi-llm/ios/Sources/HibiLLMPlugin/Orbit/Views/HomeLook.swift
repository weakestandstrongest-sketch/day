import MetalKit
import SwiftUI

/// ホーム画面（新しいタブ）の絵。設定の「ホーム画面」で選ぶ。
enum HomeLook: String, CaseIterable, Identifiable {
    case silk, water, dial, flutes, line, dots
    var id: String { rawValue }
    var label: String {
        switch self {
        case .silk: return "黒い絹"
        case .water: return "水面"
        case .dial: return "文字盤"
        case .flutes: return "縦溝のガラス"
        case .line: return "ひとすじの光"
        case .dots: return "点（これまで）"
        }
    }
    fileprivate var number: Float { Float(HomeLook.allCases.firstIndex(of: self) ?? 0) }
}

/// ホームに置くものの場所。画面全体（時計の下やホームバーの上も含む）の座標
struct HomeLayout {
    static let bar: CGFloat = 50, tile: CGFloat = 62, row: CGFloat = 88

    let size: CGSize
    let top: CGFloat
    /// お気に入りの列の上の端
    let rowTop: CGFloat
    /// AI と並べているときなど、せまいところでは絵だけにする
    let roomy: Bool
    /// 絵の中心の高さと、文字盤の半径
    let center: CGFloat
    let radius: CGFloat

    init(look: HomeLook, size: CGSize, insets: EdgeInsets, lift: CGFloat = 0) {
        self.size = size
        top = insets.top + 24
        roomy = size.height > 520
        let bar = insets.bottom + (insets.bottom > 0 ? 0 : 10) + Self.bar
        rowTop = size.height - bar - 34 - Self.row - lift
        let end = roomy ? rowTop - 30 : size.height
        let room = max(80, end - top)
        // 文字盤の下には、日付の分（84）をあける
        radius = min(size.width * 0.425, (room - (roomy ? 84 : 0)) / 2)
        switch look {
        case .dial: center = top + (room - (roomy ? 84 : 0)) / 2
        case .water: center = top + room * 0.4
        case .flutes: center = top + room * 0.36
        default: center = top + room * 0.5
        }
    }
}

// MARK: - 絵（Metal）

/// 絵を描くしくみ。シェーダーは、裏で一度だけ組み立てる
@MainActor
enum HomePaint {
    fileprivate struct Gear { let queue: MTLCommandQueue; let pipe: MTLRenderPipelineState }
    fileprivate static var gear: Gear?
    private static var asked = false
    private static let born = CACurrentMediaTime()

    static func prepare() {
        guard !asked else { return }
        asked = true
        DispatchQueue.global(qos: .userInitiated).async {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
                  let lib = try? device.makeLibrary(source: HomePaint.shader, options: nil) else { return }
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "homeV")
            d.fragmentFunction = lib.makeFunction(name: "homeF")
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            guard let pipe = try? device.makeRenderPipelineState(descriptor: d) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { gear = Gear(queue: queue, pipe: pipe) } }
        }
    }

    /// 絵の中の時間（ゆっくり進む）
    static var clock: Float { Float((CACurrentMediaTime() - born) / 9) + 1.3 }

    /// 描くのに渡す数：大きさ・時間・種類・明るさ・中心・半径・触ったところと、そこからの秒数
    fileprivate static func numbers(_ look: HomeLook, _ layout: HomeLayout, dark: Bool, pixels: CGSize, tap: CGPoint = .zero, age: Double = -1) -> [Float] {
        let k = pixels.width / max(1, layout.size.width)
        return [Float(pixels.width), Float(pixels.height), clock, look.number, dark ? 0 : 1, Float(layout.center * k), Float(layout.radius / max(1, layout.size.width)),
                Float(tap.x * k), Float(tap.y * k), Float(age)]
    }

    fileprivate static func encode(_ buf: MTLCommandBuffer, _ pass: MTLRenderPassDescriptor, _ pipe: MTLRenderPipelineState, _ numbers: [Float]) {
        guard let enc = buf.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(pipe)
        enc.setFragmentBytes(numbers, length: MemoryLayout<Float>.stride * numbers.count, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
    }

    /// 止まった1枚（タブの一覧や、設定の見本に使う）
    static func still(_ look: HomeLook, _ layout: HomeLayout, dark: Bool, scale: CGFloat) -> UIImage? {
        let w = Int(layout.size.width * scale), h = Int(layout.size.height * scale)
        guard let gear, w > 0, h > 0, w < 4000, h < 4000 else { return nil }
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        td.usage = [.renderTarget]
        td.storageMode = .shared
        guard let tex = gear.queue.device.makeTexture(descriptor: td), let buf = gear.queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = tex
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        encode(buf, pass, gear.pipe, numbers(look, layout, dark: dark, pixels: CGSize(width: w, height: h)))
        buf.commit()
        buf.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
        guard let data = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info,
                                  provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: image, scale: scale, orientation: .up)
    }

    /// 長さは、横幅を 1 として計算する（y は上が正）
    nonisolated static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Out { float4 at [[position]]; };
    vertex Out homeV(uint i [[vertex_id]]) { Out o; o.at = float4(i == 1 ? 3. : -1., i == 2 ? 3. : -1., 0., 1.); return o; }
    //BODY
    #define WARM float3(1., .87, .66)
    static float rnd(float2 p) { float3 q = fract(float3(p.x, p.y, p.x) * .1031); q += dot(q, float3(q.y, q.z, q.x) + 33.33); return fract((q.x + q.y) * q.z); }
    static float noise(float2 p) {
      float2 i = floor(p), f = p - floor(p); f = f * f * f * (f * (f * 6. - 15.) + 10.);
      return mix(mix(rnd(i), rnd(i + float2(1., 0.)), f.x), mix(rnd(i + float2(0., 1.)), rnd(i + float2(1., 1.)), f.x), f.y);
    }
    static float sq(float x) { return x * x; }
    static float3 silk(float2 u, float t) {
      float3 o = float3(.010, .010, .011);
      for (int i = 0; i < 5; i++) {
        float k = float(i), x = u.x, s = .018 * sin(t * 1.1 + k * 2.3);
        float y = .30 + k * .105 + (.34 - k * .035) * smoothstep(-.15, 1.1, x + s * 2.) + (.085 - .012 * k) * sin(x * (3.1 - k * .18) + k * .52 + t * .6) + s;
        float g = 1. + sq(.55 * (3.1 - k * .18) * cos(x * 3. + k * .52)) * .25;
        float d = (u.y - y) / sqrt(g);
        float a = exp(-sq((x - (.80 - k * .10 + .10 * sin(t * .9 + k))) / (.30 - .02 * k))) * (1. - k * .13);
        float w = mix(.0016, .010, smoothstep(.25, 1.05, x));
        float cr = exp(-d * d / (w * w)), so = exp(-abs(d) / mix(.075, .006, smoothstep(-.004, .004, d))), sh = smoothstep(-.012, .012, d) * exp(-max(d, 0.) / .045);
        o *= 1. - .75 * sh * smoothstep(0., .5, x);
        o += float3(.150, .138, .122) * so * a + WARM * cr * a * .64 + float3(.42, .33, .22) * exp(-abs(d) / .018) * a * .30;
      }
      return o * smoothstep(.20, .42, u.y);
    }
    static float3 rings(float2 v, float r, float ph, float am) {
      float2 e = v / max(r, .001);
      float li = .5 + .5 * dot(e, float2(.543, .840)), s = cos(ph) * am;
      float3 o = WARM * pow(max(s, 0.), 5.) * pow(li, 2.2) * 2.3;
      o += float3(.4, .45, .5) * pow(max(-s, 0.), 7.) * sq(1. - li) * .35;
      return o + float3(.05, .047, .043) * am * (.5 + .5 * sin(ph)) * li;
    }
    static float3 water(float2 p, float t, float2 tap, float age) {
      float2 q = p * float2(1., 2.5); float r = length(q);
      float3 o = float3(.008, .009, .010) + rings(q, r, r * (34. - r * 5.) - t * 4.5, exp(-r * .8) * smoothstep(0., .12, r));
      o += WARM * exp(-r * r / .0016) * .5;
      o *= smoothstep(-1.29, -.44, p.y);
      if (age >= 0.) {
        float2 z = (p - tap) * float2(1., 2.5); float l = length(z), f = age * .62;
        o += rings(z, l, (l - f) * 42., exp(-sq((l - f) / .16)) * exp(-age * 1.1) * smoothstep(0., .05, l)) * 2.2;
      }
      return o;
    }
    static float3 dial(float2 q, float t, float R) {
      float l = length(q), a = atan2(q.y, q.x) + .10 * sin(t * .5);
      float an = pow(abs(cos(a - .95)), 26.) * .30 + pow(abs(cos(a + .35)), 60.) * .12 + pow(abs(cos(a - 2.25)), 40.) * .07;
      float gr = .78 + .44 * noise(float2(l * 420., 1.));
      float3 o = float3(.006) + (1. - smoothstep(R - .002, R, l)) * (float3(.030, .029, .028) + float3(1., .93, .82) * an * gr * smoothstep(0., .10, l));
      float rg = smoothstep(R + .004, R + .006, l) * (1. - smoothstep(R + .026, R + .028, l));
      o += rg * (float3(.02) + WARM * (pow(abs(cos(a - 1.2)), 10.) * .62 + .05));
      return o * (1. - .8 * exp(-sq((l - R - .002) / .003)));
    }
    static float3 flutes(float2 p, float t) {
      float c = 11., k = p.x * c, f = k - floor(k) - .5, x = (floor(k) + .5 - f * 2.6) / c;
      float2 e = float2(x, p.y) - float2(.20 + .16 * sin(t * .55), .08 * cos(t * .4));
      float L = exp(-(e.x * e.x * 7. + e.y * e.y * 2.6) / .30);
      e = float2(x + .35, p.y + .35);
      float M = exp(-(e.x * e.x * 9. + e.y * e.y * 3.) / .18) * .22;
      float ed = 1. - .80 * pow(abs(f) * 2., 5.), li = exp(-sq((f + .36) / .045)) * .30;
      return float3(.007) + (WARM * pow(L, 2.6) * .62 + float3(.42, .36, .30) * M + WARM * li * L * .5) * ed * smoothstep(-.95, -.15, p.y);
    }
    static float3 ray(float2 p, float t) {
      float d = p.y, x = p.x - .05 * sin(t * .5), a = exp(-sq(x / .24));
      return float3(.004) + float3(1., .93, .80) * exp(-d * d / .0000035) * (a * 1.1 + .10) + WARM * exp(-abs(d) / .012) * a * .32
        + WARM * (d < 0. ? exp(d / .16) : exp(-d / .05)) * exp(-sq(x / .34)) * .13;
    }
    static float3 home(float2 at, float2 z, float t, float kind, float light, float cy, float R, float2 tap, float age) {
      float2 p = float2(at.x - .5 * z.x, cy - at.y) / z.x;
      float3 o;
      if (kind < .5) o = silk(float2(at.x / z.x, 1. - at.y / z.y), t);
      else if (kind < 1.5) o = water(p, t, float2(tap.x - .5 * z.x, cy - tap.y) / z.x, age);
      else if (kind < 2.5) o = dial(p, t, R);
      else if (kind < 3.5) o = flutes(p, t);
      else o = ray(p, t);
      o = 1. - exp(-o * 1.25);
      float g = rnd(at + floor(t * 9.)) - .5;
      if (light > .5) { float m = max(dot(o, float3(.36, .42, .22)) - .012, 0.); return 1. - m * float3(.50, .55, .64) + g * .012 * smoothstep(0., .1, m); }
      return o + g * (.010 + .035 * dot(o, float3(.333)));
    }
    //END
    fragment float4 homeF(Out o [[stage_in]], constant float *u [[buffer(0)]]) {
      return float4(clamp(home(o.at.xy, float2(u[0], u[1]), u[2], u[3], u[4], u[5], u[6], float2(u[7], u[8]), u[9]), 0., 1.), 1.);
    }
    """
}

/// ゆっくり動く絵。見えていないあいだは描かない
struct HomePaintView: UIViewRepresentable {
    let look: HomeLook
    let layout: HomeLayout
    var moving = true
    var tap: (at: CGPoint, time: Date)?
    @Environment(\.colorScheme) private var scheme

    func makeUIView(context: Context) -> HomePaintLayer {
        HomePaint.prepare()
        return HomePaintLayer()
    }

    func updateUIView(_ view: HomePaintLayer, context: Context) {
        view.look = look
        view.home = layout
        view.dark = scheme == .dark
        view.tap = tap
        view.moving = moving
    }
}

final class HomePaintLayer: MTKView, MTKViewDelegate {
    var look = HomeLook.silk { didSet { if look != oldValue { fresh = true } } }
    var home: HomeLayout? { didSet { if home?.size != oldValue?.size || home?.center != oldValue?.center { fresh = true } } }
    var dark = true { didSet { if dark != oldValue { fresh = true } } }
    var tap: (at: CGPoint, time: Date)?
    var moving = true
    /// 止めているあいだも、まだ描いていない変化があれば1枚だけ描く
    private var fresh = true

    init() {
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())
        colorPixelFormat = .bgra8Unorm
        preferredFramesPerSecond = 30
        contentScaleFactor = min(2, UIScreen.main.scale)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        alpha = 0 // 描けたら出す
        delegate = self
    }

    required init(coder: NSCoder) { fatalError() }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { fresh = true }

    private var seen: Bool {
        var v: UIView? = self
        while let now = v {
            if now.isHidden || (now !== self && now.alpha < 0.01) { return false }
            v = now.superview
        }
        return true
    }

    func draw(in view: MTKView) {
        guard fresh || (moving && !UIAccessibility.isReduceMotionEnabled), seen, let home, let gear = HomePaint.gear,
              let pass = currentRenderPassDescriptor, let drawable = currentDrawable, let buf = gear.queue.makeCommandBuffer() else { return }
        fresh = false
        var age = tap.map { Date().timeIntervalSince($0.time) } ?? -1
        if age > 5 || UIAccessibility.isReduceMotionEnabled { age = -1 }
        HomePaint.encode(buf, pass, gear.pipe, HomePaint.numbers(look, home, dark: dark, pixels: drawableSize, tap: tap?.at ?? .zero, age: age))
        buf.present(drawable)
        buf.commit()
        if alpha == 0 { UIView.animate(withDuration: 0.35) { self.alpha = 1 } }
    }
}

// MARK: - 絵と、日付や時計

/// ホームの絵と文字（お気に入りの4つは StartPageView が上に置く）
struct HomeFace: View {
    let look: HomeLook
    let layout: HomeLayout
    var live = true
    var moving = true
    var hidden = false // 開いたときの動きのあいだ、文字を出さない
    var isPrivate = false
    var tap: (at: CGPoint, time: Date)?
    @Environment(\.colorScheme) private var scheme
    @State private var still: UIImage?

    var body: some View {
        ZStack(alignment: .topLeading) {
            scheme == .dark ? Color.black : Color.white
            if live {
                HomePaintView(look: look, layout: layout, moving: moving, tap: tap)
            } else if let still {
                Image(uiImage: still).resizable()
            }
            if layout.roomy {
                words.opacity(hidden ? 0 : 1).animation(.easeOut(duration: 0.4), value: hidden)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .clipped()
        .task(id: "\(look.rawValue)\(scheme == .dark)\(layout.size)") {
            guard !live else { return }
            HomePaint.prepare()
            // 初めてのときは、シェーダーができるのを少し待つ
            for _ in 0..<40 {
                still = HomePaint.still(look, layout, dark: scheme == .dark, scale: 1.5)
                if still != nil || Task.isCancelled { return }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private var dim: Color { scheme == .dark ? Theme.hex(0xA19A8E) : Theme.hex(0x6F6A61) }

    private var words: some View {
        TimelineView(.everyMinute) { time in
            let now = time.date
            let day = now.formatted(.dateTime.month(.wide).day().locale(Locale(identifier: "ja_JP")))
            let week = isPrivate ? "履歴を残しません" : now.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "ja_JP")))
            ZStack(alignment: .topLeading) {
                Color.clear
                switch look {
                case .silk, .flutes, .dots:
                    VStack(alignment: .leading, spacing: 8) {
                        Text(day).font(.system(size: 52, weight: .medium)).tracking(-2).lineLimit(1).minimumScaleFactor(0.6)
                        Text(week).font(.system(size: 17)).foregroundStyle(dim)
                    }
                    .padding(.horizontal, 28)
                    .offset(y: layout.top + 16)
                case .water:
                    VStack(spacing: 6) {
                        Text(day).font(.system(size: 40)).tracking(-0.8)
                        Text(week).font(.system(size: 17)).foregroundStyle(dim)
                    }
                    .position(x: layout.size.width / 2, y: layout.rowTop - 30 - 70)
                case .dial:
                    DialHands(radius: layout.radius)
                        .position(x: layout.size.width / 2, y: layout.center)
                    VStack(spacing: 3) {
                        Text(day).font(.system(size: 26, weight: .medium)).tracking(-0.3)
                        Text(week).font(.system(size: 15)).foregroundStyle(dim)
                    }
                    .position(x: layout.size.width / 2, y: layout.center + layout.radius + 58)
                case .line:
                    Text(now.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "ja_JP"))))
                        .font(.system(size: 108, weight: .thin)).tracking(-4).lineLimit(1).minimumScaleFactor(0.5)
                        .offset(x: 2) // 最後の文字のうしろの詰めの分
                        .frame(width: layout.size.width - 40, height: 120)
                        .position(x: layout.size.width / 2, y: layout.center - 58)
                    Text("\(day)　\(week)").font(.system(size: 16)).foregroundStyle(dim)
                        .position(x: layout.size.width / 2, y: layout.center + 62)
                }
            }
        }
    }
}

/// 文字盤の目盛りと針
private struct DialHands: View {
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { time in
            let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: time.date)
            let s = Double(parts.second ?? 0), m = Double(parts.minute ?? 0) + s / 60, h = Double((parts.hour ?? 0) % 12) + m / 60
            Canvas { context, size in
                let dark = scheme == .dark, R = radius * 0.93
                let ink = dark ? Theme.hex(0xF6F2EA) : Theme.hex(0x1B1A18), gold = dark ? Theme.hex(0xD9B981) : Theme.hex(0x9A7436)
                func hand(_ degrees: Double, _ from: Double, _ to: Double, _ width: CGFloat, _ color: Color, _ cap: CGLineCap = .round) {
                    var c = context
                    c.translateBy(x: size.width / 2, y: size.height / 2)
                    c.rotate(by: .degrees(degrees))
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: -from * R))
                    p.addLine(to: CGPoint(x: 0, y: -to * R))
                    c.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: cap))
                }
                for i in 0..<12 {
                    let big = i % 3 == 0
                    hand(Double(i) * 30, 0.93, big ? 0.80 : 0.86, big ? 2.6 : 1.4, big ? (dark ? Theme.hex(0xF3E3C4) : ink) : (dark ? Theme.hex(0x8D8779) : Theme.hex(0x8A857B)), .butt)
                }
                hand(h * 30, -0.1, 0.5, 5, ink)
                hand(m * 6, -0.12, 0.78, 3.2, ink)
                hand(s * 6, -0.2, 0.84, 1, gold)
                let dot = Path(ellipseIn: CGRect(x: size.width / 2 - 5, y: size.height / 2 - 5, width: 10, height: 10))
                context.fill(dot, with: .color(dark ? .black : .white))
                context.stroke(dot, with: .color(gold), lineWidth: 1.5)
            }
        }
        .frame(width: radius * 2, height: radius * 2)
        .accessibilityHidden(true)
    }
}

// MARK: - お気に入りの4つ

struct HomeFavorites: View {
    @Environment(AppModel.self) private var app
    var circle = false
    @State private var editing: SpeedDialItem?
    @State private var adding = false
    @State private var arranging = false

    private struct Spot: Identifiable { let id: String; let title: String; let url: URL; let item: SpeedDialItem? }

    /// ブックマークの上から4つ。足りない分は、よく見るサイト（プライベートでは出さない）
    private var spots: [Spot] {
        let own = app.history.speedDial.prefix(4).compactMap { item in URL(string: item.url).map { Spot(id: item.url, title: item.title, url: $0, item: item) } }
        guard own.count < 4, !app.tabs.isPrivate else { return own }
        return own + app.history.topSites(4 - own.count).compactMap { entry in
            URL(string: entry.url).map { Spot(id: entry.url, title: entry.title.isEmpty ? entry.host : entry.title, url: $0, item: nil) }
        }
    }

    var body: some View {
        let list = spots
        HStack(alignment: .top, spacing: 8) {
            ForEach(list) { spot in
                Button { Haptic.tap(); app.openFromShelf(spot.url) } label: {
                    cell(spot.title) { SiteIcon(url: spot.url, size: 36, border: false).grayscale(1) }
                }
                .buttonStyle(PressStyle())
                .contextMenu {
                    if let item = spot.item {
                        Button { editing = item } label: { Label("名前を変更", systemImage: "pencil") }
                        Button { arranging = true } label: { Label("並べ替え", systemImage: "arrow.up.arrow.down") }
                        Button(role: .destructive) { app.history.removeFromSpeedDial(item) } label: { Label("ブックマークから外す", systemImage: "trash") }
                    } else {
                        Button { app.history.addToSpeedDial(title: spot.title, url: spot.url) } label: { Label("ブックマークに入れる", systemImage: "bookmark") }
                    }
                }
            }
            if list.count < 4 {
                Button { Haptic.tap(); adding = true } label: {
                    cell("追加") { Image(systemName: "plus").font(.system(size: 20, weight: .light)).foregroundStyle(.secondary) }
                }
                .buttonStyle(PressStyle())
                ForEach(0..<(3 - list.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
        }
        .padding(.horizontal, 20)
        .frame(height: HomeLayout.row, alignment: .top)
        .sheet(item: $editing) { FavoriteEditor(editing: $0).environment(app) }
        .sheet(isPresented: $adding) { FavoriteEditor().environment(app) }
        .sheet(isPresented: $arranging) { FavoritesListView().environment(app) }
    }

    private func cell<Icon: View>(_ title: String, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 8) {
            icon()
                .frame(width: HomeLayout.tile, height: HomeLayout.tile)
                .background { HomeTile(circle: circle) }
            Text(title).font(.system(size: 12)).lineLimit(1).foregroundStyle(.primary.opacity(0.85))
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

/// 黒いつやのある台（明るい画面では白）。上のふちだけ、細く光る
private struct HomeTile: View {
    let circle: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let shape = RoundedRectangle(cornerRadius: circle ? HomeLayout.tile / 2 : 18, style: .continuous)
        shape
            .fill(LinearGradient(colors: dark ? [Theme.hex(0x1B1B1D), Theme.hex(0x0A0A0B)] : [.white, Theme.hex(0xF4F3F1)], startPoint: .topLeading, endPoint: .bottom))
            .overlay { shape.strokeBorder(LinearGradient(colors: dark ? [Theme.hex(0xFFF0D6).opacity(0.42), .white.opacity(0.09)] : [.black.opacity(0.05), .black.opacity(0.13)], startPoint: .top, endPoint: .center), lineWidth: 0.7) }
            .shadow(color: .black.opacity(dark ? 0.6 : 0.1), radius: 12, y: 8)
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

// MARK: - 設定

/// 小さな見本を横に並べて、押して選ぶ
struct HomeLookPicker: View {
    @Binding var look: HomeLook
    private static let screen = CGSize(width: 393, height: 852), k: CGFloat = 0.27

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(HomeLook.allCases) { one in
                    let on = look == one
                    Button { Haptic.tap(); look = one } label: {
                        VStack(spacing: 8) {
                            picture(one)
                                .frame(width: Self.screen.width, height: Self.screen.height)
                                .scaleEffect(Self.k, anchor: .topLeading)
                                .frame(width: Self.screen.width * Self.k, height: Self.screen.height * Self.k, alignment: .topLeading)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .padding(4)
                                .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.primary.opacity(on ? 1 : 0.14), lineWidth: on ? 2 : 1) }
                            Text(one.label).font(.caption).fontWeight(on ? .semibold : .regular).foregroundStyle(on ? .primary : .secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(one.label)
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private func picture(_ one: HomeLook) -> some View {
        if one == .dots {
            ZStack { Color(.systemBackground); DotField() }
        } else {
            HomeFace(look: one, layout: HomeLayout(look: one, size: Self.screen, insets: EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0)), live: false)
        }
    }
}
