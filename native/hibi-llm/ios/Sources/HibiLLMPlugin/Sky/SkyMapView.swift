import MapKit
import SwiftUI

/// Apple の地図に、気象庁の絵・風・台風を重ねる
struct SkyMapView: UIViewRepresentable {
    let maps: SkyMaps
    let start: CLLocationCoordinate2D
    // 変わったら描き直すもの
    let layer: SkyLayer
    let frame: SkyFrame?
    let index: Int
    let storms: Int
    let moves: Int
    let awake: Bool

    func makeCoordinator() -> SkyMapper { SkyMapper(maps) }
    func makeUIView(context: Context) -> SkyMapBox { context.coordinator.make(start, layer) }
    func updateUIView(_ v: SkyMapBox, context: Context) { context.coordinator.show(layer, frame, index, storms, moves, awake) }
    static func dismantleUIView(_ v: SkyMapBox, coordinator: SkyMapper) { coordinator.end() }
}

final class SkyMapBox: UIView {
    let map = MKMapView()
    let wind = SkyWindView()
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.04, green: 0.06, blue: 0.1, alpha: 1)
        for v in [map, wind] as [UIView] { v.frame = bounds; v.autoresizingMask = [.flexibleWidth, .flexibleHeight]; addSubview(v) }
        wind.isUserInteractionEnabled = false
        wind.isHidden = true
    }
    required init?(coder: NSCoder) { nil }
}

@MainActor
final class SkyMapper: NSObject, MKMapViewDelegate {
    private let maps: SkyMaps
    private weak var box: SkyMapBox?
    private var layer: SkyLayer?
    private var frame: SkyFrame?
    private var tiles: [SkyTiles] = []
    private var shapes: [MKOverlay] = []
    private var marks: [MKAnnotation] = []
    private var stormCount = -1
    private var moves = 0
    private var swap: Task<Void, Never>?
    private let me = MKPointAnnotation()

    init(_ m: SkyMaps) { maps = m }

    func make(_ at: CLLocationCoordinate2D, _ l: SkyLayer) -> SkyMapBox {
        let b = SkyMapBox(), m = b.map
        box = b
        m.delegate = self
        m.overrideUserInterfaceStyle = .dark
        let look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        look.showsTraffic = false
        m.preferredConfiguration = look
        m.isRotateEnabled = false
        m.isPitchEnabled = false
        m.showsCompass = false
        m.showsScale = false
        m.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 12_000, maxCenterCoordinateDistance: 9_000_000)
        m.layoutMargins = UIEdgeInsets(top: 0, left: 10, bottom: 262, right: 10) // 「マップ」の印と「法律に基づく情報」が、下の板にかくれないように
        moves = maps.moves
        me.coordinate = maps.center ?? at
        m.addAnnotation(me)
        m.setRegion(Self.region(me.coordinate, l), animated: false)
        return b
    }

    private static func region(_ c: CLLocationCoordinate2D, _ l: SkyLayer) -> MKCoordinateRegion {
        // 下の板のぶん、見たい場所を少し上へ
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: c.latitude - l.span * 0.09, longitude: c.longitude), span: MKCoordinateSpan(latitudeDelta: l.span, longitudeDelta: l.span * 0.5))
    }

    func show(_ l: SkyLayer, _ f: SkyFrame?, _ index: Int, _ storms: Int, _ moved: Int, _ awake: Bool) {
        guard let box else { return }
        let m = box.map
        if moved != moves {
            moves = moved
            if let c = maps.center { me.coordinate = c }
            m.setRegion(Self.region(me.coordinate, l), animated: awake)
        }
        if l != layer {
            let first = layer == nil
            layer = l
            clear()
            // 台風・衛星・風は広く見るもの。せまく見ていたら、広げる
            if !first, l.span > m.region.span.latitudeDelta * 1.8 || (l == .cloud && m.region.span.latitudeDelta > 12) { m.setRegion(Self.region(l == .storm ? CLLocationCoordinate2D(latitude: 29, longitude: 134) : me.coordinate, l), animated: true) }
        }
        let blow = l == .wind && maps.gusts != nil
        box.wind.isHidden = !blow
        if blow, let f, let g = maps.gusts, let i = g.times.firstIndex(of: f.at) { box.wind.set(g, i, m) }
        box.wind.running = blow && awake
        if l == .storm, storms != stormCount { stormCount = storms; draw(maps.storms, m) }
        guard l != .wind else { return }
        guard f != frame || tiles.isEmpty else { return }
        frame = f
        guard let f else { return }
        let t = SkyTiles(f, l)
        m.insertOverlay(t, at: 0, level: .aboveRoads)
        tiles.append(t)
        maps.settled = false
        // 新しい絵がそろってから、前の絵をはずす（切りかわりで、まばたきしないように）
        swap?.cancel()
        swap = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            for _ in 0..<45 where t.pending > 0 && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(55)) }
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(90))
            guard let self, !Task.isCancelled else { return }
            let old = self.tiles.filter { $0 !== t }
            self.box?.map.removeOverlays(old)
            self.tiles = [t]
            self.maps.settled = true
        }
        // すばやくなぞったとき：古いものがたまらないように
        if tiles.count > 3 { let old = Array(tiles.prefix(tiles.count - 3)); m.removeOverlays(old); tiles.removeFirst(old.count) }
    }

    private func clear() {
        guard let m = box?.map else { return }
        swap?.cancel()
        m.removeOverlays(tiles + shapes)
        m.removeAnnotations(marks)
        tiles = []; shapes = []; marks = []
        frame = nil
        stormCount = -1
        maps.settled = true
    }

    func end() {
        clear()
        box?.wind.running = false
        box?.map.delegate = nil
        SkyTiles.forget()
    }

    // MARK: 台風

    private func draw(_ list: [SkyStorm], _ m: MKMapView) {
        m.removeOverlays(shapes); m.removeAnnotations(marks)
        shapes = []; marks = []
        for s in list {
            guard let now = s.points.first else { continue }
            func ring(_ c: CLLocationCoordinate2D, _ r: Double, _ k: String) { let o = MKCircle(center: c, radius: r); o.title = k; shapes.append(o) }
            for p in s.points where p.ahead != 1 {
                if p.ahead == 0 {
                    if let g = p.gale { ring(g.spot, g.radius, "gale") }
                    if let g = p.storm { ring(g.spot, g.radius, "storm") }
                } else if p.circle > 0 {
                    ring(p.spot, p.circle, "guess")
                    if let g = p.storm { ring(g.spot, g.radius, "warn") }
                }
            }
            if s.track.count > 1 { let l = MKPolyline(coordinates: s.track, count: s.track.count); l.title = "track"; shapes.append(l) }
            let next = s.points.filter { $0.ahead != 1 }.map(\.spot)
            if next.count > 1 { let l = MKPolyline(coordinates: next, count: next.count); l.title = "next"; shapes.append(l) }
            let e = SkyMark(now.spot, s.name.components(separatedBy: "　").first ?? "", true)
            marks.append(e)
            for p in s.points where p.ahead > 1 && p.circle > 0 {
                guard let t = p.at else { continue }
                let c = SkyClock.parts(t, TimeZone(identifier: "Asia/Tokyo") ?? .current)
                marks.append(SkyMark(CLLocationCoordinate2D(latitude: p.spot.latitude - p.circle / 111_000, longitude: p.spot.longitude), "\(c.day ?? 0)日 \(c.hour ?? 0)時", false))
            }
        }
        m.addOverlays(shapes, level: .aboveLabels)
        m.addAnnotations(marks)
        if !shapes.isEmpty {
            let r = shapes.reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
            m.setVisibleMapRect(r, edgePadding: UIEdgeInsets(top: 130, left: 24, bottom: 290, right: 24), animated: true)
        }
    }

    func mapView(_ m: MKMapView, rendererFor o: MKOverlay) -> MKOverlayRenderer {
        if let t = o as? SkyTiles { let r = MKTileOverlayRenderer(tileOverlay: t); r.alpha = t.layer == .storm ? 0.75 : 1; return r }
        if let c = o as? MKCircle {
            let r = MKCircleRenderer(circle: c)
            switch c.title ?? "" {
            case "gale": r.fillColor = UIColor(red: 1, green: 0.85, blue: 0.3, alpha: 0.16); r.strokeColor = UIColor(red: 1, green: 0.85, blue: 0.35, alpha: 0.95); r.lineWidth = 2
            case "storm": r.fillColor = UIColor(red: 1, green: 0.3, blue: 0.3, alpha: 0.25); r.strokeColor = UIColor(red: 1, green: 0.38, blue: 0.34, alpha: 1); r.lineWidth = 2
            case "warn": r.strokeColor = UIColor(red: 1, green: 0.45, blue: 0.4, alpha: 0.8); r.lineWidth = 1.2
            default: r.fillColor = UIColor(white: 1, alpha: 0.07); r.strokeColor = UIColor(white: 1, alpha: 0.9); r.lineWidth = 1.5; r.lineDashPattern = [5, 5]
            }
            return r
        }
        if let l = o as? MKPolyline {
            let r = MKPolylineRenderer(polyline: l)
            r.strokeColor = l.title == "track" ? UIColor(red: 0.55, green: 0.78, blue: 1, alpha: 1) : UIColor(white: 1, alpha: 0.75)
            r.lineWidth = l.title == "track" ? 2.5 : 1.2
            r.lineJoin = .round; r.lineCap = .round
            return r
        }
        return MKOverlayRenderer(overlay: o)
    }

    func mapView(_ m: MKMapView, viewFor a: MKAnnotation) -> MKAnnotationView? {
        if a === me {
            let v = m.dequeueReusableAnnotationView(withIdentifier: "me") ?? MKAnnotationView(annotation: a, reuseIdentifier: "me")
            v.annotation = a
            v.image = Self.dot
            v.zPriority = .max
            v.isEnabled = false
            return v
        }
        guard let k = a as? SkyMark else { return nil }
        let v = MKAnnotationView(annotation: a, reuseIdentifier: nil)
        v.image = k.picture
        v.centerOffset = CGPoint(x: 0, y: k.eye ? -30 : 12)
        v.displayPriority = k.eye ? .required : .defaultHigh
        v.isEnabled = false
        return v
    }

    func mapViewDidChangeVisibleRegion(_ m: MKMapView) { if box?.wind.isHidden == false { box?.wind.moved(m) } }

    private static let dot: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { c in
        c.cgContext.setShadow(offset: CGSize(width: 0, height: 1), blur: 4, color: UIColor(white: 0, alpha: 0.5).cgColor)
        UIColor.white.setFill(); UIBezierPath(ovalIn: CGRect(x: 4, y: 4, width: 18, height: 18)).fill()
        c.cgContext.setShadow(offset: .zero, blur: 0, color: nil)
        UIColor(red: 0.18, green: 0.55, blue: 1, alpha: 1).setFill(); UIBezierPath(ovalIn: CGRect(x: 7, y: 7, width: 12, height: 12)).fill()
    }
}

/// 台風の名前・時刻の札
final class SkyMark: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let text: String
    let eye: Bool
    init(_ c: CLLocationCoordinate2D, _ t: String, _ e: Bool) { coordinate = c; text = t; eye = e }
    var picture: UIImage {
        let f = UIFont.systemFont(ofSize: eye ? 15 : 12, weight: .semibold), at: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: UIColor.white], s = (text as NSString).size(withAttributes: at)
        let b = CGSize(width: s.width + 16, height: s.height + 8)
        return UIGraphicsImageRenderer(size: b).image { _ in
            (eye ? UIColor(red: 0.8, green: 0.2, blue: 0.22, alpha: 0.95) : UIColor(white: 0.05, alpha: 0.72)).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: b), cornerRadius: b.height / 2).fill()
            (text as NSString).draw(at: CGPoint(x: 8, y: 4), withAttributes: at)
        }
    }
}

/// 風：速さの色と、流れる線
final class SkyWindView: UIView {
    private var gusts: SkyGusts?
    private var index = 0
    private let field = CALayer(), flow = CALayer()
    private var link: CADisplayLink?
    private var ctx: CGContext?
    private struct Bit { var x, y: Float; var life: Int }
    private var bits: [Bit] = []
    /// 画面の点（pt）→ 緯度・経度。地図は回らない・傾かないので、左上と1点の大きさだけでわかる
    private var corner = MKMapPoint(), per = 1.0
    var running = false { didSet { guard running != oldValue else { return }; running ? start() : stop() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        field.contentsGravity = .resize; field.magnificationFilter = .linear; field.opacity = 0.46
        flow.contentsGravity = .resize
        layer.addSublayer(field); layer.addSublayer(flow)
    }
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        field.frame = bounds; flow.frame = bounds
        CATransaction.commit()
        guard bounds.width > 1 else { return }
        let w = Int(bounds.width), h = Int(bounds.height)
        if ctx?.width != w || ctx?.height != h {
            ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.setLineCap(.round)
            bits = (0..<520).map { _ in Bit(x: .random(in: 0..<Float(w)), y: .random(in: 0..<Float(h)), life: .random(in: 0..<60)) }
        }
        paint()
    }

    func set(_ g: SkyGusts, _ i: Int, _ m: MKMapView) {
        let new = gusts == nil || i != index
        gusts = g; index = i
        if new { moved(m) }
    }

    func moved(_ m: MKMapView) {
        guard bounds.width > 1 else { setNeedsLayout(); DispatchQueue.main.async { [weak self, weak m] in if let self, let m, self.bounds.width > 1 { self.moved(m) } }; return }
        let r = m.visibleMapRect
        let change = abs(r.minX - corner.x) > per * 0.5 || abs(r.minY - corner.y) > per * 0.5 || abs(r.width / Double(bounds.width) - per) > per * 0.002
        corner = r.origin
        per = r.width / Double(bounds.width)
        if change, let c = ctx { c.clear(CGRect(x: 0, y: 0, width: c.width, height: c.height)); flow.contents = nil }
        paint()
    }

    private func wind(_ x: Double, _ y: Double) -> (Float, Float)? {
        let c = MKMapPoint(x: corner.x + x * per, y: corner.y + y * per).coordinate
        return gusts?.at(index, c.latitude, c.longitude)
    }

    private static let steps: [(Float, Float, Float, Float)] = [(0, 0x4A, 0x7F, 0xB5), (5, 0x46, 0xC2, 0xB4), (10, 0xF2, 0xD6, 0x6B), (15, 0xF5, 0x8B, 0x4C), (22, 0xD8, 0x4C, 0x8A)]
    /// 速さの色を、あらい絵にして引きのばす
    private func paint() {
        guard gusts != nil, bounds.width > 1, per > 0 else { return }
        let w = 42, h = max(2, Int(42 * bounds.height / bounds.width))
        var b = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            guard let (u, v) = wind((Double(x) + 0.5) / Double(w) * Double(bounds.width), (Double(y) + 0.5) / Double(h) * Double(bounds.height)) else { continue }
            let s = (u * u + v * v).squareRoot(), i = max(0, (Self.steps.lastIndex { $0.0 <= s } ?? 0)), a = Self.steps[i], z = Self.steps[min(i + 1, Self.steps.count - 1)], f = z.0 > a.0 ? min(1, (s - a.0) / (z.0 - a.0)) : 0, k = (y * w + x) * 4
            b[k] = UInt8(a.1 + (z.1 - a.1) * f); b[k + 1] = UInt8(a.2 + (z.2 - a.2) * f); b[k + 2] = UInt8(a.3 + (z.3 - a.3) * f); b[k + 3] = 255
        } }
        let i = b.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage() }
        CATransaction.begin(); CATransaction.setDisableActions(true); field.contents = i; CATransaction.commit()
    }

    private func start() {
        guard link == nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let l = CADisplayLink(target: SkyBeat { [weak self] in self?.step() }, selector: #selector(SkyBeat.beat))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        l.add(to: .main, forMode: .common)
        link = l
    }
    private func stop() { link?.invalidate(); link = nil }

    private func step() {
        guard let c = ctx, gusts != nil, per > 0 else { return }
        let W = Float(c.width), H = Float(c.height)
        c.setBlendMode(.destinationIn)
        c.setFillColor(UIColor(white: 1, alpha: 0.925).cgColor)
        c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        c.setBlendMode(.normal)
        c.setLineWidth(1.3)
        c.setStrokeColor(UIColor(white: 1, alpha: 0.8).cgColor)
        c.beginPath()
        for i in bits.indices {
            var p = bits[i]
            p.life -= 1
            if p.life <= 0 || p.x < 0 || p.y < 0 || p.x >= W || p.y >= H { bits[i] = Bit(x: .random(in: 0..<W), y: .random(in: 0..<H), life: .random(in: 30..<80)); continue }
            guard let (u, v) = wind(Double(p.x), Double(p.y)) else { p.life = 0; bits[i] = p; continue }
            let x = p.x + u * 0.24, y = p.y - v * 0.24
            c.move(to: CGPoint(x: CGFloat(p.x), y: CGFloat(H - p.y))) // 絵の座標は、下が0
            c.addLine(to: CGPoint(x: CGFloat(x), y: CGFloat(H - y)))
            p.x = x; p.y = y
            bits[i] = p
        }
        c.strokePath()
        CATransaction.begin(); CATransaction.setDisableActions(true); flow.contents = c.makeImage(); CATransaction.commit()
    }
}

private final class SkyBeat: NSObject {
    let go: () -> Void
    init(_ g: @escaping () -> Void) { go = g }
    @objc func beat() { go() }
}
