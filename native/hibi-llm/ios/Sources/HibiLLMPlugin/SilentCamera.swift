import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import MetalKit
import UIKit
import Vision

/// 無音カメラの iPhone 側（写真）。映像を1こまずつ受け取り、画面に出し、シャッターではそのこまを使う（だから音が出ない）。
/// 映像はウェブ画面のうしろに置き、ボタンや枠はこれまでどおりページが描く。
/// 暗いところでは何こまか重ねて、ざらつきを減らす。動いたものは重ねない。
final class SilentCamera: NSObject {
    static let shared = SilentCamera()

    struct Info { var w = 0, h = 0, zoomMin = 1.0, zoomMax = 1.0, torch = false, front = false }
    enum Trouble: String, Error { case denied, none, failed }

    private let q = DispatchQueue(label: "hibi.cam", qos: .userInteractive)      // カメラの操作とこまの受け取り
    private let work = DispatchQueue(label: "hibi.cam.still", qos: .userInitiated) // 重ね合わせと JPEG
    private var session: AVCaptureSession?, device: AVCaptureDevice?, output: AVCaptureVideoDataOutput?
    private var turn: AVCaptureDevice.RotationCoordinator?, baseAngle: CGFloat = 90
    private var front = false, run = 0, latest: CVPixelBuffer?
    private var waiting: ((Result<Info, Trouble>) -> Void)?
    private var burst: (want: Int, got: [CVPixelBuffer], done: ([CVPixelBuffer]) -> Void)?
    private var film = Film(), ghost: AVCaptureVideoPreviewLayer?
    private(set) var view: CameraView?
    private var shots: [URL] = []
    /// 何回はじめたか（画面の側）。止める片づけが、そのあとに始めた映像を消さないように
    private var opened = 0

    // 色は見たままの数字で扱う（ページのフィルターと同じ計算になる）
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private let ci = CIContext(options: [.workingColorSpace: SilentCamera.space, .workingFormat: CIFormat.RGBAh, .cacheIntermediates: false])

    // MARK: - はじめる・止める

    func start(front: Bool, under web: UIView, done: @escaping (Result<Info, Trouble>) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async { ok ? self.start(front: front, under: web, done: done) : done(.failure(.denied)) }
            }
            return
        case .denied, .restricted: return done(.failure(.denied))
        default: break
        }
        opened += 1
        let v = view ?? CameraView(context: ci); view = v
        v.blank()
        v.frame = web.bounds; v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if v.superview !== web { web.insertSubview(v, at: 0) }
        let g = AVCaptureVideoPreviewLayer(sessionWithNoConnection: AVCaptureSession()); ghost = g
        g.frame = CGRect(x: 0, y: 0, width: 1, height: 1); g.isHidden = true; v.layer.addSublayer(g)
        q.async {
            self.run += 1; let run = self.run
            self.close(); self.front = front
            self.waiting?(.failure(.failed)); self.waiting = { r in DispatchQueue.main.async { done(r) } }
            #if targetEnvironment(simulator)
            self.fake(run)
            #else
            if let t = self.open(layer: g) { self.answer(.failure(t)) }
            #endif
            // 映像が来ないままなら、ページのほうのカメラに任せる
            self.q.asyncAfter(deadline: .now() + 4) { if self.run == run { self.answer(.failure(.failed)) } }
        }
    }

    func stop() {
        let mark = opened
        q.async {
            self.run += 1; self.close(); self.answer(.failure(.failed))
            DispatchQueue.main.async { if self.opened == mark { self.view?.removeFromSuperview(); self.view?.blank(); self.ghost?.removeFromSuperlayer(); self.ghost = nil } }
        }
    }

    private func answer(_ r: Result<Info, Trouble>) { let w = waiting; waiting = nil; w?(r) }

    private func close() {
        output?.setSampleBufferDelegate(nil, queue: nil)
        session?.stopRunning()
        session = nil; device = nil; output = nil; turn = nil; latest = nil
        let b = burst; burst = nil; b?.done(b?.got ?? [])
    }

    private func open(layer: AVCaptureVideoPreviewLayer) -> Trouble? {
        guard let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: front ? .front : .back) ?? AVCaptureDevice.default(for: .video) else { return Trouble.none }
        guard let input = try? AVCaptureDeviceInput(device: d) else { return .failed }
        let s = AVCaptureSession(), out = AVCaptureVideoDataOutput()
        s.beginConfiguration()
        s.automaticallyConfiguresApplicationAudioSession = false
        guard s.canAddInput(input), s.canAddOutput(out) else { return .failed }
        s.addInput(input); s.addOutput(out)
        out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        out.alwaysDiscardsLateVideoFrames = true
        out.automaticallyConfiguresOutputBufferDimensions = false
        out.deliversPreviewSizedOutputBuffers = false
        if let f = Self.best(d), (try? d.lockForConfiguration()) != nil {
            d.activeFormat = f
            d.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            // 暗いところでは、1こまを長めに受けて明るくする
            let slow = f.videoSupportedFrameRateRanges.map(\.minFrameRate).min() ?? 30
            d.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: CMTimeScale(max(12, slow.rounded(.up))))
            if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
            if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
            if d.isLowLightBoostSupported { d.automaticallyEnablesLowLightBoostWhenAvailable = true }
            d.videoZoomFactor = 1
            d.unlockForConfiguration()
        } else { s.sessionPreset = .photo }
        let t = AVCaptureDevice.RotationCoordinator(device: d, previewLayer: layer)
        baseAngle = t.videoRotationAngleForHorizonLevelPreview
        if let c = out.connection(with: .video) {
            if c.isVideoRotationAngleSupported(baseAngle) { c.videoRotationAngle = baseAngle }
            if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = false }
        }
        s.commitConfiguration()
        out.setSampleBufferDelegate(self, queue: q)
        session = s; device = d; output = out; turn = t
        s.startRunning()
        return s.isRunning ? nil : .failed
    }

    /// 縦横 4:3 で、いちばん細かい（1200万画素まで・毎秒30こま）
    private static func best(_ d: AVCaptureDevice) -> AVCaptureDevice.Format? {
        func size(_ f: AVCaptureDevice.Format) -> (Int, Int) { let s = CMVideoFormatDescriptionGetDimensions(f.formatDescription); return (Int(max(s.width, s.height)), Int(min(s.width, s.height))) }
        return d.formats.filter { f in
            let (w, h) = size(f)
            return CMFormatDescriptionGetMediaSubType(f.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                && abs(Double(w) / Double(h) - 4.0 / 3) < 0.03 && w <= 4224
                && (f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0) >= 29
        }.max { size($0).0 < size($1).0 }
    }

    // MARK: - 設定

    func set(zoom: Double?, torch: Bool?, film: Film?, focus: CGPoint?, ev: Double?) {
        q.async {
            if let film { self.film = film }
            guard let d = self.device, zoom != nil || torch != nil || focus != nil || ev != nil, (try? d.lockForConfiguration()) != nil else { return }
            defer { d.unlockForConfiguration() }
            if let zoom { d.videoZoomFactor = min(max(CGFloat(zoom), d.minAvailableVideoZoomFactor), d.maxAvailableVideoZoomFactor) }
            if let torch, d.hasTorch, d.isTorchModeSupported(torch ? .on : .off) { d.torchMode = torch ? .on : .off }
            if let p = focus {
                // 画面の位置（左上が 0,0・縦向き）→ カメラの向きの位置
                let x = self.front ? 1 - p.x : p.x, c: CGPoint
                switch Int(self.baseAngle) { case 90: c = CGPoint(x: p.y, y: 1 - x); case 270: c = CGPoint(x: 1 - p.y, y: x); case 180: c = CGPoint(x: 1 - x, y: 1 - p.y); default: c = CGPoint(x: x, y: p.y) }
                if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = c; if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus } }
                if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = c; if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure } }
            }
            if let ev { d.setExposureTargetBias(min(max(Float(ev), d.minExposureTargetBias), d.maxExposureTargetBias)) }
        }
    }

    // MARK: - こまが来た

    private func arrived(_ pb: CVPixelBuffer) {
        latest = pb
        if var b = burst {
            if let c = Self.copy(pb) { b.got.append(c) }
            if b.got.count >= b.want { burst = nil; b.done(b.got) } else { burst = b }
        }
        let img = Self.trim(CIImage(cvPixelBuffer: pb, options: [.colorSpace: Self.space]))
        view?.show(img, mirror: front, film: film)
        guard waiting != nil else { return }
        var i = Info(); i.w = Int(img.extent.width); i.h = Int(img.extent.height); i.front = front
        if let d = device { i.zoomMin = Double(d.minAvailableVideoZoomFactor); i.zoomMax = Double(d.maxAvailableVideoZoomFactor); i.torch = d.hasTorch }
        answer(.success(i))
    }

    /// 3:4 に切りそろえる
    private static func trim(_ i: CIImage) -> CIImage {
        let e = i.extent, tall = e.height >= e.width, a: CGFloat = tall ? 3.0 / 4 : 4.0 / 3
        var w = e.width, h = e.height
        if w / h > a { w = (h * a).rounded(.down) } else { h = (w / a).rounded(.down) }
        if e.width - w < 3, e.height - h < 3 { return i }
        let r = CGRect(x: e.minX + ((e.width - w) / 2).rounded(.down), y: e.minY + ((e.height - h) / 2).rounded(.down), width: w, height: h)
        return i.cropped(to: r).transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY))
    }

    private static func copy(_ s: CVPixelBuffer) -> CVPixelBuffer? {
        var o: CVPixelBuffer?
        CVPixelBufferCreate(nil, CVPixelBufferGetWidth(s), CVPixelBufferGetHeight(s), CVPixelBufferGetPixelFormatType(s), [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &o)
        guard let d = o else { return nil }
        CVPixelBufferLockBaseAddress(s, .readOnly); CVPixelBufferLockBaseAddress(d, [])
        defer { CVPixelBufferUnlockBaseAddress(s, .readOnly); CVPixelBufferUnlockBaseAddress(d, []) }
        CVBufferPropagateAttachments(s, d)
        for p in 0..<max(1, CVPixelBufferGetPlaneCount(s)) {
            let planar = CVPixelBufferIsPlanar(s)
            guard let a = planar ? CVPixelBufferGetBaseAddressOfPlane(s, p) : CVPixelBufferGetBaseAddress(s), let b = planar ? CVPixelBufferGetBaseAddressOfPlane(d, p) : CVPixelBufferGetBaseAddress(d) else { return nil }
            let from = planar ? CVPixelBufferGetBytesPerRowOfPlane(s, p) : CVPixelBufferGetBytesPerRow(s), to = planar ? CVPixelBufferGetBytesPerRowOfPlane(d, p) : CVPixelBufferGetBytesPerRow(d)
            let rows = planar ? CVPixelBufferGetHeightOfPlane(s, p) : CVPixelBufferGetHeight(s)
            if from == to { memcpy(b, a, from * rows) } else { for y in 0..<rows { memcpy(b + y * to, a + y * from, min(from, to)) } }
        }
        return d
    }

    // MARK: - 撮る

    /// 1枚とって、ファイルの場所を返す。色のフィルター・粒子・日付は、ページがこれまでどおり重ねる
    func shoot(done: @escaping (URL?, Int, Int, Int) -> Void) {
        q.async {
            guard let now = self.latest else { return DispatchQueue.main.async { done(nil, 0, 0, 0) } }
            let n = self.framesNeeded(), quarter = self.quarterTurns()
            let finish: ([CVPixelBuffer]) -> Void = { got in
                self.work.async {
                    autoreleasepool {
                        let imgs = got.map { Self.trim(CIImage(cvPixelBuffer: $0, options: [.colorSpace: Self.space])) }
                        guard var out = imgs.count > 1 ? Stack.merge(imgs, ci: self.ci) : imgs.first else { return DispatchQueue.main.async { done(nil, 0, 0, 0) } }
                        if quarter != 0 { out = out.oriented([.up, .right, .down, .left][quarter]) }
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hibi-shot-\(UUID().uuidString).jpg")
                        let ok = (try? self.ci.writeJPEGRepresentation(of: out, to: url, colorSpace: Self.space, options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.95])) != nil
                        DispatchQueue.main.async {
                            self.shots.append(url)
                            while self.shots.count > 3 { try? FileManager.default.removeItem(at: self.shots.removeFirst()) }
                            done(ok ? url : nil, Int(out.extent.width), Int(out.extent.height), got.count)
                        }
                    }
                }
            }
            if n <= 1 || self.burst != nil { finish([now]) } else { self.burst = (n, [], { $0.isEmpty ? finish([now]) : finish($0) }) }
        }
    }

    /// 暗いほど、たくさん重ねる
    private func framesNeeded() -> Int {
        #if targetEnvironment(simulator)
        return 6
        #else
        guard let d = device, !d.isAdjustingFocus else { return 1 }
        let iso = d.iso / max(1, d.activeFormat.minISO)
        return iso < 5 ? 1 : iso < 12 ? 3 : iso < 25 ? 5 : 8
        #endif
    }

    /// 横に構えて撮ったら、横長の写真にする（右へ何回まわすか）
    private func quarterTurns() -> Int {
        guard let t = turn else { return 0 }
        let a = Int((t.videoRotationAngleForHorizonLevelCapture - baseAngle).rounded())
        return ((a / 90) % 4 + 4) % 4
    }

    /// いま映っているものの小さな絵（画面をすべらせているあいだ、映像のかわりに出す）
    func still(done: @escaping (Data?) -> Void) {
        q.async {
            guard let pb = self.latest else { return DispatchQueue.main.async { done(nil) } }
            let img = Self.trim(CIImage(cvPixelBuffer: pb, options: [.colorSpace: Self.space])), k = 720 / img.extent.width
            let small = CameraView.paint(img.transformed(by: CGAffineTransform(scaleX: k, y: k)), film: self.film, mirror: self.front)
            let d = self.ci.jpegRepresentation(of: small, colorSpace: Self.space, options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.7])
            DispatchQueue.main.async { done(d) }
        }
    }

    // MARK: - シミュレータ用のにせ映像（確認にだけ使う。iPhone には入らない）
    #if targetEnvironment(simulator)
    var tick = 0
    private func fake(_ run: Int) {
        guard self.run == run else { return }
        tick += 1
        var o: CVPixelBuffer?
        CVPixelBufferCreate(nil, 1512, 2016, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &o)
        if let pb = o { ci.render(Self.scene(tick), to: pb, bounds: CGRect(x: 0, y: 0, width: 1512, height: 2016), colorSpace: Self.space); arrived(pb) }
        q.asyncAfter(deadline: .now() + 0.066) { self.fake(run) }
    }

    static let grain: CIImage = {
        let w = 2016, h = 2520
        var g = SystemRandomNumberGenerator(), d = [UInt8](repeating: 255, count: w * h * 4)
        for p in 0..<(w * h) {
            var v: UInt64 = g.next()
            for k in 0..<3 {
                let a = Int(v & 255), b = Int((v >> 8) & 255)
                d[p * 4 + k] = UInt8((a + b) / 2)
                v >>= 16
            }
        }
        return CIImage(bitmapData: Data(d), bytesPerRow: w * 4, size: CGSize(width: w, height: h), format: .RGBA8, colorSpace: space)
    }()
    static func scene(_ t: Int, noise: CGFloat = 0.16, clean: Bool = false) -> CIImage {
        let box = CGRect(x: -100, y: -100, width: 1712, height: 2216)
        let grad = CIFilter.linearGradient(); grad.point0 = .zero; grad.point1 = CGPoint(x: 1512, y: 2016); grad.color0 = CIColor(red: 0.15, green: 0.2, blue: 0.45); grad.color1 = CIColor(red: 0.95, green: 0.6, blue: 0.35)
        let ch = CIFilter.checkerboardGenerator(); ch.center = .zero; ch.color0 = CIColor(red: 1, green: 1, blue: 1, alpha: 0.35); ch.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0.25); ch.width = 126; ch.sharpness = 1
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: CIColor) -> CIImage { let g = CIFilter.radialGradient(); g.center = CGPoint(x: x, y: y); g.radius0 = Float(r); g.radius1 = Float(r + 2); g.color0 = c; g.color1 = CIColor.clear; return g.outputImage! }
        var i = ch.outputImage!.composited(over: grad.outputImage!)
        for (k, p) in [(300, 400), (1100, 500), (500, 1500), (1200, 1600), (760, 980)].enumerated() { i = dot(CGFloat(p.0), CGFloat(p.1), CGFloat(60 + k * 14), CIColor(red: k % 2 == 0 ? 0.9 : 0.1, green: 0.3, blue: k % 3 == 0 ? 0.2 : 0.8)).composited(over: i) }
        if !clean { i = dot(200 + CGFloat(t % 40) * 30, 1200, 70, CIColor(red: 1, green: 1, blue: 1)).composited(over: i) }
        i = i.cropped(to: box)
        if clean { return i.cropped(to: CGRect(x: 0, y: 0, width: 1512, height: 2016)) }
        let a = CGFloat(t)
        i = i.transformed(by: CGAffineTransform(translationX: 756, y: 1008).rotated(by: 0.002 * sin(a * 1.3)).translatedBy(x: -756 + 7 * sin(a * 0.9), y: -1008 + 6 * cos(a * 1.1)))
        guard noise > 0 else { return i.cropped(to: CGRect(x: 0, y: 0, width: 1512, height: 2016)) }
        // 灰色を中心にした、こまごとにちがうざらつき
        let r = grain.transformed(by: CGAffineTransform(translationX: CGFloat(-(t * 311 % 500)), y: CGFloat(-(t * 173 % 500))))
        let m = CIFilter.colorMatrix(); m.inputImage = r
        m.rVector = CIVector(x: noise, y: 0, z: 0, w: 0); m.gVector = CIVector(x: 0, y: noise, z: 0, w: 0); m.bVector = CIVector(x: 0, y: 0, z: noise, w: 0); m.biasVector = CIVector(x: -noise / 2, y: -noise / 2, z: -noise / 2, w: 0)
        let add = CIFilter.additionCompositing(); add.inputImage = m.outputImage; add.backgroundImage = i
        return add.outputImage!.cropped(to: CGRect(x: 0, y: 0, width: 1512, height: 2016))
    }
    #endif
}

extension SilentCamera: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ o: AVCaptureOutput, didOutput s: CMSampleBuffer, from c: AVCaptureConnection) {
        if let pb = CMSampleBufferGetImageBuffer(s) { arrived(pb) }
    }
}

/// 何こまかを、手ぶれを合わせて平均する。動いたところは最初の1こまのまま
enum Stack {
    static func merge(_ f: [CIImage], ci: CIContext) -> CIImage? {
        guard let ref = f.first else { return nil }
        let box = ref.extent, half = CGAffineTransform(scaleX: 0.5, y: 0.5)
        guard let base = ci.createCGImage(ref.transformed(by: half), from: ref.transformed(by: half).extent) else { return ref }
        var sum = ref, n: CGFloat = 1
        for x in f.dropFirst() {
            let small = x.transformed(by: half)
            guard let g = ci.createCGImage(small, from: small.extent), let moved = align(g, to: base, x, box) else { continue }
            n += 1
            // これまでの平均と、重ねる1こまを 1/n で混ぜる
            let mix = CIFilter.dissolveTransition(); mix.inputImage = sum; mix.targetImage = settled(moved, ref); mix.time = Float(1 / n)
            guard let o = mix.outputImage?.cropped(to: box), let flat = bake(o, box, ci) else { continue }
            sum = flat
        }
        guard n > 1 else { return ref }
        let s = CIFilter.sharpenLuminance(); s.inputImage = sum.clampedToExtent(); s.sharpness = 0.35; s.radius = 1.4
        return s.outputImage?.cropped(to: box) ?? sum
    }

    /// 途中の結果をいったん絵にする（重ねるたびに計算が長くならないように）
    private static func bake(_ i: CIImage, _ box: CGRect, _ ci: CIContext) -> CIImage? {
        var o: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(box.width), Int(box.height), kCVPixelFormatType_64RGBAHalf, [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &o)
        guard let pb = o else { return nil }
        ci.render(i, to: pb, bounds: box, colorSpace: SilentCamera.space)
        return CIImage(cvPixelBuffer: pb, options: [.colorSpace: SilentCamera.space])
    }

    private static func align(_ g: CGImage, to base: CGImage, _ x: CIImage, _ box: CGRect) -> CIImage? {
        let r = VNHomographicImageRegistrationRequest(targetedCGImage: g)
        guard (try? VNImageRequestHandler(cgImage: base).perform([r])) != nil, let m = r.results?.first?.warpTransform else { return nil }
        func at(_ p: CGPoint) -> CGPoint? {
            let v = m * SIMD3<Float>(Float(p.x / 2), Float(p.y / 2), 1)
            return v.z.isNormal ? CGPoint(x: CGFloat(v.x / v.z) * 2, y: CGFloat(v.y / v.z) * 2) : nil
        }
        let e = x.extent, c = [CGPoint(x: e.minX, y: e.maxY), CGPoint(x: e.maxX, y: e.maxY), CGPoint(x: e.minX, y: e.minY), CGPoint(x: e.maxX, y: e.minY)]
        let to = c.compactMap(at); guard to.count == 4 else { return nil }
        // 大きくずれたこまは、合わせそこないなので使わない
        for (a, b) in zip(c, to) where hypot(a.x - b.x, a.y - b.y) > box.width * 0.05 { return nil }
        let p = CIFilter.perspectiveTransform(); p.inputImage = x
        p.topLeft = to[0]; p.topRight = to[1]; p.bottomLeft = to[2]; p.bottomRight = to[3]
        return p.outputImage
    }

    /// 動いたところを、もとの1こまに置きかえる
    private static func settled(_ x: CIImage, _ ref: CIImage) -> CIImage {
        let whole = x.composited(over: ref), d = CIFilter.differenceBlendMode(); d.inputImage = whole; d.backgroundImage = ref
        let b = CIFilter.boxBlur(); b.inputImage = d.outputImage?.clampedToExtent(); b.radius = 9
        // 差が 0.06 までは同じもの、0.13 をこえたら動いたもの（3色の大きいほうに近い重み）
        let m = CIFilter.colorMatrix(); m.inputImage = b.outputImage
        let k: CGFloat = -14, v = CIVector(x: k * 0.45, y: k * 0.45, z: k * 0.45, w: 0)
        m.rVector = v; m.gVector = v; m.bVector = v; m.aVector = CIVector(x: 0, y: 0, z: 0, w: 0); m.biasVector = CIVector(x: 1.85, y: 1.85, z: 1.85, w: 1)
        let c = CIFilter.colorClamp(); c.inputImage = m.outputImage
        let o = CIFilter.blendWithMask(); o.inputImage = whole; o.backgroundImage = ref; o.maskImage = c.outputImage?.cropped(to: ref.extent)
        return o.outputImage ?? ref
    }
}

/// 映像を出すところ。全体はカメラ画面の地の色で、枠の中にだけ映す
final class CameraView: UIView, MTKViewDelegate {
    private let mtk: MTKView, ci: CIContext, cmd: MTLCommandQueue?
    private let lock = NSLock()
    private var img: CIImage?, mirror = false, film = Film(), fresh = false

    init(context: CIContext) {
        let d = MTLCreateSystemDefaultDevice()
        ci = context; cmd = d?.makeCommandQueue(); mtk = MTKView(frame: .zero, device: d)
        super.init(frame: .zero)
        backgroundColor = .black; isUserInteractionEnabled = false
        mtk.framebufferOnly = false; mtk.enableSetNeedsDisplay = true; mtk.isPaused = true; mtk.delegate = self
        mtk.colorPixelFormat = .bgra8Unorm; (mtk.layer as? CAMetalLayer)?.colorspace = SilentCamera.space
        mtk.clipsToBounds = true; mtk.layer.cornerCurve = .continuous; mtk.backgroundColor = .clear
        addSubview(mtk)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 枠を動かす。dur があれば、ページの側と同じ動きで
    func place(_ r: CGRect, radius: CGFloat, dur: Double = 0) {
        mtk.layer.cornerRadius = radius
        guard mtk.frame != r else { return }
        guard dur > 0, mtk.frame.width > 1 else { mtk.frame = r; return }
        let was = mtk.frame
        mtk.frame = r
        mtk.transform = CGAffineTransform(translationX: was.midX - r.midX, y: was.midY - r.midY).scaledBy(x: was.width / r.width, y: was.height / r.height)
        let a = UIViewPropertyAnimator(duration: dur, controlPoint1: CGPoint(x: 0.32, y: 0.72), controlPoint2: CGPoint(x: 0, y: 1)) { self.mtk.transform = .identity }
        a.startAnimation()
    }

    func blank() { lock.lock(); img = nil; fresh = false; lock.unlock(); mtk.alpha = 0 }

    func show(_ i: CIImage, mirror: Bool, film: Film) {
        lock.lock(); img = i; self.mirror = mirror; self.film = film; let first = !fresh; fresh = true; lock.unlock()
        DispatchQueue.main.async {
            self.mtk.setNeedsDisplay()
            if first { UIView.animate(withDuration: 0.25) { self.mtk.alpha = 1 } }
        }
    }

    static func paint(_ i: CIImage, film: Film, mirror: Bool) -> CIImage {
        var o = film.develop(i)
        if mirror { let e = o.extent; o = o.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: e.minX + e.maxX, ty: 0)) }
        return o
    }

    func mtkView(_ v: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in v: MTKView) {
        lock.lock(); let i = img, m = mirror, l = film; lock.unlock()
        guard let i, let d = v.currentDrawable, let b = cmd?.makeCommandBuffer() else { return }
        let s = v.drawableSize, k = max(s.width / i.extent.width, s.height / i.extent.height)
        guard s.width > 0, k.isFinite else { return }
        let o = Self.paint(i.transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true), film: l, mirror: m)
        let c = o.transformed(by: CGAffineTransform(translationX: (s.width - o.extent.width) / 2 - o.extent.minX, y: (s.height - o.extent.height) / 2 - o.extent.minY))
        ci.render(c, to: d.texture, commandBuffer: b, bounds: CGRect(origin: .zero, size: s), colorSpace: SilentCamera.space)
        b.present(d); b.commit()
    }
}

/// 機種ごとの写り（camera/film.js と同じ数字）。映像につける。撮った写真は、ページが同じ計算で仕上げる
struct Film {
    var n = 0, cube = Data(), haze: CGFloat = 0, halo: CGFloat = 0, vig: CGFloat = 0, grain: CGFloat = 0

    init() {}
    /// ページから来る：cube は n×n×n の色の対応表（RGBA・1色1バイト）を base64 にしたもの
    init(_ o: [String: Any]) {
        func num(_ k: String) -> CGFloat { CGFloat((o[k] as? NSNumber)?.doubleValue ?? 0) }
        let size = Int(num("n"))
        if (2...64).contains(size), let b = o["cube"] as? String, let d = Data(base64Encoded: b), d.count == size * size * size * 4 {
            n = size; cube = d.map { Float($0) / 255 }.withUnsafeBufferPointer { Data(buffer: $0) }
        }
        haze = num("haze"); halo = num("halo"); vig = num("vig"); grain = num("grain")
    }

    func develop(_ i: CIImage) -> CIImage {
        guard n > 0 else { return i }
        let e = i.extent
        guard e.width > 1, e.height > 1, !e.isInfinite else { return i }
        var o = i, bright: CIImage?
        if haze > 0 || halo > 0 {
            // 小さくしてからぼかす（毎秒30こまでも軽いように）
            let k = 240 / max(e.width, e.height), back = CGAffineTransform(scaleX: 1 / k, y: 1 / k)
            let small = i.transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true), box = small.extent
            if haze > 0 {
                let w = Self.scaled(small.clampedToExtent().applyingGaussianBlur(sigma: 7).cropped(to: box), haze).clampedToExtent().transformed(by: back).cropped(to: e)
                o = Self.screen(w, o)
                // 全体が白っぽくなりすぎないよう、少し締める
                let c = haze * 0.10, g = 1 / (1 - c), m = CIFilter.colorMatrix(); m.inputImage = o
                m.rVector = CIVector(x: g, y: 0, z: 0, w: 0); m.gVector = CIVector(x: 0, y: g, z: 0, w: 0); m.bVector = CIVector(x: 0, y: 0, z: g, w: 0); m.biasVector = CIVector(x: -c * g, y: -c * g, z: -c * g, w: 0)
                o = Self.clamp(m.outputImage ?? o)
            }
            if halo > 0 {
                let m = CIFilter.colorMatrix(); m.inputImage = small; let g: CGFloat = 1 / 0.28 / 3
                func v(_ t: CGFloat) -> CIVector { CIVector(x: g * t, y: g * t, z: g * t, w: 0) }
                m.rVector = v(1); m.gVector = v(1); m.bVector = v(1); m.biasVector = CIVector(x: -0.72 / 0.28, y: -0.72 / 0.28, z: -0.72 / 0.28, w: 0)
                let b = Self.clamp(m.outputImage ?? small).clampedToExtent().applyingGaussianBlur(sigma: 2.4).cropped(to: box)
                let t = CIFilter.colorMatrix(); t.inputImage = b
                t.rVector = CIVector(x: halo * 0.75, y: 0, z: 0, w: 0); t.gVector = CIVector(x: 0, y: halo * 0.27, z: 0, w: 0); t.bVector = CIVector(x: 0, y: 0, z: halo * 0.1, w: 0)
                bright = t.outputImage?.clampedToExtent().transformed(by: back).cropped(to: e)
            }
        }
        let c = CIFilter.colorCube(); c.inputImage = o; c.cubeDimension = Float(n); c.cubeData = cube
        o = c.outputImage ?? o
        if let bright { o = Self.screen(bright, o) }
        if vig > 0 {
            let g = CIFilter.radialGradient(); g.center = .zero; g.radius0 = 0.38 * 500; g.radius1 = 500
            g.color0 = .white; g.color1 = CIColor(red: 1 - vig, green: 1 - vig, blue: 1 - vig)
            let r = CGAffineTransform(translationX: e.midX, y: e.midY).scaledBy(x: e.width / 2 * 1.41421 / 500, y: e.height / 2 * 1.41421 / 500)
            let m = CIFilter.multiplyCompositing(); m.inputImage = g.outputImage?.transformed(by: r).cropped(to: e); m.backgroundImage = o
            o = m.outputImage ?? o
        }
        if grain > 0 {
            // 灰色を中心にした粒を足し引きする（リニアライト：下 + 2×上 − 1）。
            // 足し算の合成だと透明度まで足されて 2 になり、画面が半分の明るさになっていた
            let t = Self.noise.transformed(by: CGAffineTransform(translationX: e.minX - .random(in: 0..<512).rounded(), y: e.minY - .random(in: 0..<512).rounded())).cropped(to: e)
            let a = grain * 0.55 / 2, m = CIFilter.colorMatrix(); m.inputImage = t
            m.rVector = CIVector(x: a, y: 0, z: 0, w: 0); m.gVector = CIVector(x: 0, y: a, z: 0, w: 0); m.bVector = CIVector(x: 0, y: 0, z: a, w: 0); m.biasVector = CIVector(x: 0.5 - a / 2, y: 0.5 - a / 2, z: 0.5 - a / 2, w: 0)
            let p = CIFilter.linearLightBlendMode(); p.inputImage = m.outputImage; p.backgroundImage = o
            o = Self.clamp(p.outputImage ?? o)
        }
        return o.cropped(to: e)
    }

    private static func screen(_ a: CIImage, _ b: CIImage) -> CIImage { let f = CIFilter.screenBlendMode(); f.inputImage = a; f.backgroundImage = b; return f.outputImage ?? b }
    private static func clamp(_ i: CIImage) -> CIImage { let f = CIFilter.colorClamp(); f.inputImage = i; return f.outputImage ?? i }
    private static func scaled(_ i: CIImage, _ k: CGFloat) -> CIImage {
        let m = CIFilter.colorMatrix(); m.inputImage = i
        m.rVector = CIVector(x: k, y: 0, z: 0, w: 0); m.gVector = CIVector(x: 0, y: k, z: 0, w: 0); m.bVector = CIVector(x: 0, y: 0, z: k, w: 0)
        return m.outputImage ?? i
    }
    /// 灰色の粒（512×512 を敷きつめる）
    private static let noise: CIImage = {
        let w = 512; var g = SystemRandomNumberGenerator(), a = [Float](repeating: 0, count: w * w), d = [UInt8](repeating: 255, count: w * w * 4)
        for i in a.indices { let v = g.next(); a[i] = (Float(v & 255) + Float((v >> 8) & 255) + Float((v >> 16) & 255)) / 255 - 1.5 }
        for y in 0..<w { for x in 0..<w {
            let side = a[y * w + (x + 1) % w] + a[y * w + (x + w - 1) % w] + a[((y + 1) % w) * w + x] + a[((y + w - 1) % w) * w + x]
            let v = UInt8(max(0, min(255, 127.5 + (a[y * w + x] * 0.62 + side * 0.24) * 118)))
            for c in 0..<3 { d[(y * w + x) * 4 + c] = v }
        } }
        let i = CIImage(bitmapData: Data(d), bytesPerRow: w * 4, size: CGSize(width: w, height: w), format: .RGBA8, colorSpace: SilentCamera.space)
        let t = CIFilter.affineTile(); t.inputImage = i; t.transform = .identity
        return t.outputImage ?? i
    }()
}
