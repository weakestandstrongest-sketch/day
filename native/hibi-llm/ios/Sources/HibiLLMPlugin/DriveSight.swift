@preconcurrency import AVFoundation
import CoreImage
import CoreML
import CoreMotion
import UIKit

/// ドライブ：背面のカメラで、前の車・人・自転車を見つける。
/// 見つけるのは iPhone の中のモデル（YOLOX-s、Apache License 2.0。drive/see.mlpackage）だけで、映像は保存も送信もしない。
/// 画面（drive/see.js）へは、見つけた四角とカメラの傾きだけを渡す。確認の画面を開いているあいだだけ、小さな映像も渡す。
final class DriveSight: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let W = 640, H = 384
    /// メインスレッドで呼ばれる
    var send: (@MainActor (String, [String: Any]) -> Void)?

    // ここから下は queue の中だけで使う
    private let queue = DispatchQueue(label: "hibi.drive.sight", qos: .userInitiated)
    private var session: AVCaptureSession?
    private var output: AVCaptureVideoDataOutput?
    private var device: AVCaptureDevice?
    private var model: MLModel?
    private var pool: CVPixelBuffer?
    private let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: NSNull()])
    private let motion = CMMotionManager()
    private var wanted = false
    private var preview = false
    private var side: UIInterfaceOrientation = .portrait
    private var last: CFTimeInterval = 0
    private var lastPicture: CFTimeInterval = 0
    private var hot = false
    private var line: Double?
    private var failed = 0
    private var note = ""
    private var watch: [NSObjectProtocol] = []

    // MARK: - 始める・止める

    @MainActor
    func set(on: Bool, preview p: Bool, side o: UIInterfaceOrientation) {
        guard on else { queue.async { self.wanted = false; self.preview = false; self.stop() }; return }
        guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil else { send?("seest", ["s": "none"]); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: queue.async { self.wanted = true; self.preview = p; self.side = o; self.start() }
        case .notDetermined:
            queue.async { self.wanted = true; self.preview = p; self.side = o }
            Task { @MainActor in
                let ok = await AVCaptureDevice.requestAccess(for: .video)
                if ok { self.queue.async { if self.wanted { self.start() } } } else { self.send?("seest", ["s": "denied"]) }
            }
        default: send?("seest", ["s": "denied"])
        }
    }

    /// 画面の向きが変わった
    @MainActor
    func turn(_ o: UIInterfaceOrientation) { queue.async { self.side = o; self.line = nil; self.aim() } }

    private func tell(_ k: String, _ o: [String: Any]) {
        nonisolated(unsafe) let box = o
        DispatchQueue.main.async { MainActor.assumeIsolated { self.send?(k, box) } }
    }

    private func start() {
        if let session { if !session.isRunning { session.startRunning() }; aim(); return }
        if model == nil {
            tell("seest", ["s": "load"])
            do { model = try Self.load() } catch { print("HIBI SIGHT model", error); tell("seest", ["s": "err"]); return }
        }
        guard wanted else { return }
        guard let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back), let input = try? AVCaptureDeviceInput(device: d) else { tell("seest", ["s": "none"]); return }
        let s = AVCaptureSession(), out = AVCaptureVideoDataOutput()
        s.beginConfiguration()
        s.automaticallyConfiguresApplicationAudioSession = false // ミュージックの音を止めない
        guard s.canAddInput(input), s.canAddOutput(out) else { tell("seest", ["s": "none"]); return }
        s.sessionPreset = .inputPriority
        s.addInput(input)
        out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: queue)
        s.addOutput(out)
        // 上下も広く写る 4:3 の、いちばん軽い大きさ
        let fits = d.formats.filter { f in
            let v = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return v.width * 3 == v.height * 4 && v.width >= 1280 && CMFormatDescriptionGetMediaSubType(f.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange && f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 15 && $0.maxFrameRate >= 15 }
        }.sorted { CMVideoFormatDescriptionGetDimensions($0.formatDescription).width < CMVideoFormatDescriptionGetDimensions($1.formatDescription).width }
        if (try? d.lockForConfiguration()) != nil {
            if let f = fits.first {
                d.activeFormat = f
                d.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 15)
                d.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 15)
            } else { s.sessionPreset = .hd1280x720 }
            if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
            if d.isAutoFocusRangeRestrictionSupported { d.autoFocusRangeRestriction = .far } // ガラスの汚れに合わないように
            d.unlockForConfiguration()
        }
        s.commitConfiguration()
        session = s; output = out; device = d
        aim()
        let c = NotificationCenter.default
        watch = [
            c.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: s, queue: nil) { [weak self] n in
                let r = (n.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue
                if r == AVCaptureSession.InterruptionReason.videoDeviceInUseByAnotherClient.rawValue { self?.tell("seest", ["s": "busy"]) }
                if r == AVCaptureSession.InterruptionReason.videoDeviceNotAvailableDueToSystemPressure.rawValue { self?.tell("seest", ["s": "hot"]) }
            },
            c.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: s, queue: nil) { [weak self] _ in
                self?.queue.asyncAfter(deadline: .now() + 2) { guard let self, self.wanted else { return }; self.stop(); self.start() }
            },
        ]
        if motion.isDeviceMotionAvailable { motion.deviceMotionUpdateInterval = 1 / 30; motion.startDeviceMotionUpdates() }
        s.startRunning()
    }

    private func stop() {
        watch.forEach { NotificationCenter.default.removeObserver($0) }
        watch = []
        output?.setSampleBufferDelegate(nil, queue: nil)
        session?.stopRunning()
        session = nil; output = nil; device = nil; line = nil; hot = false
        motion.stopDeviceMotionUpdates()
    }

    /// 写る向きを、画面の向きに合わせる
    private func aim() {
        guard let c = output?.connection(with: .video) else { return }
        let a: CGFloat = side == .landscapeRight ? 0 : side == .landscapeLeft ? 180 : 90
        if c.isVideoRotationAngleSupported(a), c.videoRotationAngle != a { c.videoRotationAngle = a }
        if c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = .off } // 補正で画角がずれないように
    }

    // MARK: - 見つける

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard wanted, let image = CMSampleBufferGetImageBuffer(buffer), let device else { return }
        // 熱くなったら回数を減らし、とても熱いときは休む
        let state = ProcessInfo.processInfo.thermalState, now = CACurrentMediaTime()
        if state == .critical { if !hot { hot = true; tell("seest", ["s": "hot"]) }; return }
        hot = false
        let rate = state == .serious ? 4.0 : ProcessInfo.processInfo.isLowPowerModeEnabled ? 6.0 : 10.0
        guard now - last >= 1 / rate - 0.02 else { return }
        last = now
        let w = Double(CVPixelBufferGetWidth(image)), h = Double(CVPixelBufferGetHeight(image))
        // 焦点距離（画素）。画角は、センサーの長いほうの辺のもの
        let long = max(w, h), focal = long / 2 / tan(Double(device.activeFormat.videoFieldOfView) * .pi / 360)
        let (pitch, roll) = lean()
        let age = max(0, now - CMSampleBufferGetPresentationTimeStamp(buffer).seconds)
        look(CIImage(cvPixelBuffer: image), w, h, focal, pitch, roll, age < 1 ? age : 0)
    }

    /// カメラの傾き。pitch は上向きが＋、roll は水平線の傾き
    private func lean() -> (Double, Double) {
        guard let g = motion.deviceMotion?.gravity else { return (0, 0) }
        let up = (-g.x, -g.y, -g.z), r: Double, u: Double
        switch side {
        case .landscapeRight: r = -up.1; u = up.0
        case .landscapeLeft: r = up.1; u = -up.0
        default: r = up.0; u = up.1
        }
        return (asin(max(-1, min(1, -up.2))), atan2(r, u))
    }

    /// w × h の正しい向きの絵から、水平線のまわりを切り出して調べる
    private func look(_ image: CIImage, _ w: Double, _ h: Double, _ focal: Double, _ pitch: Double, _ roll: Double, _ age: Double) {
        guard let model else { return }
        let cw = min(w, h * Double(Self.W) / Double(Self.H)), ch = cw * Double(Self.H) / Double(Self.W), k = Double(Self.W) / cw
        let horizon = h / 2 + focal * tan(max(-0.9, min(0.9, pitch)))
        line = line.map { $0 + (horizon - $0) * 0.15 } ?? horizon
        let top = max(0, min(h - ch, line! - ch * 0.45)), left = (w - cw) / 2
        if pool == nil { CVPixelBufferCreate(nil, Self.W, Self.H, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pool) }
        guard let pool else { return }
        let part = image.cropped(to: CGRect(x: left, y: h - top - ch, width: cw, height: ch)).transformed(by: CGAffineTransform(translationX: -left, y: -(h - top - ch))).transformed(by: CGAffineTransform(scaleX: k, y: k))
        context.render(part, to: pool, bounds: CGRect(x: 0, y: 0, width: Self.W, height: Self.H), colorSpace: nil)
        let out: MLMultiArray
        do {
            let input = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: pool)])
            guard let a = try model.prediction(from: input).featureValue(for: "boxes")?.multiArrayValue else { return }
            out = a
            failed = 0
        } catch {
            failed += 1
            note = "\(error)"
            print("HIBI SIGHT", error)
            if failed == 10 { tell("seest", ["s": "err"]) }
            return
        }
        var o: [String: Any] = ["list": Self.pick(out), "w": Self.W, "h": Self.H, "f": focal * k, "cx": Double(Self.W) / 2, "cy": (h / 2 - top) * k, "pitch": pitch, "roll": roll, "age": age + (CACurrentMediaTime() - last)]
        if preview, CACurrentMediaTime() - lastPicture > 0.24 {
            lastPicture = CACurrentMediaTime()
            let sm = CIImage(cvPixelBuffer: pool)
            if let c = context.createCGImage(sm, from: sm.extent), let j = UIImage(cgImage: c).jpegData(compressionQuality: 0.55) { o["img"] = "data:image/jpeg;base64," + j.base64EncodedString() }
        }
        tell("see", o)
    }

    /// [1, 10, N]（まんなか x・y、幅、高さ、6種類のたしかさ）→ 重なりをのぞいた四角 [種類, たしかさ, 左, 上, 右, 下]
    static func pick(_ m: MLMultiArray) -> [[Double]] {
        guard m.shape.count == 3, m.shape[1].intValue == 10 else { return [] }
        let n = m.shape[2].intValue, step = m.strides[1].intValue, hop = m.strides[2].intValue
        var all: [[Double]] = []
        let scan: (UnsafeRawPointer, Bool) -> Void = { raw, half in
            #if arch(arm64)
            let v: (Int, Int) -> Float = half ? { Float(raw.load(fromByteOffset: ($0 * step + $1 * hop) * 2, as: Float16.self)) } : { raw.load(fromByteOffset: ($0 * step + $1 * hop) * 4, as: Float.self) }
            #else
            let v: (Int, Int) -> Float = { raw.load(fromByteOffset: ($0 * step + $1 * hop) * 4, as: Float.self) }
            #endif
            for i in 0..<n {
                var best = 0, s: Float = 0
                for c in 0..<6 { let q = v(4 + c, i); if q > s { s = q; best = c } }
                guard s > (best == 0 ? 0.42 : 0.38) else { continue }
                let x = Double(v(0, i)), y = Double(v(1, i)), w = Double(v(2, i)) / 2, h = Double(v(3, i)) / 2
                all.append([Double(best), Double(s), max(0, x - w), max(0, y - h), min(Double(W), x + w), min(Double(H), y + h)])
            }
        }
        m.withUnsafeBytes { p in if let b = p.baseAddress { scan(b, m.dataType == .float16) } }
        all.sort { $0[1] > $1[1] }
        var keep: [[Double]] = []
        for q in all {
            let big = q[0] == 2 || q[0] >= 4
            let hit = keep.contains { p in
                guard p[0] == q[0] || big && (p[0] == 2 || p[0] >= 4) else { return false } // 車・バス・トラックは、同じ場所に1つだけ
                let w = min(p[4], q[4]) - max(p[2], q[2]), h = min(p[5], q[5]) - max(p[3], q[3])
                guard w > 0, h > 0 else { return false }
                let i = w * h, a = (p[4] - p[2]) * (p[5] - p[3]), b = (q[4] - q[2]) * (q[5] - q[3])
                return i / (a + b - i) > 0.5 || i / min(a, b) > 0.88
            }
            if !hit { keep.append(q.map { ($0 * 100).rounded() / 100 }) }
            if keep.count >= 24 { break }
        }
        return keep
    }

    /// モデルは、はじめの1回だけ iPhone に合わせて組み立て、次からはそれを使う
    static func load() throws -> MLModel {
        let fm = FileManager.default
        let from = Bundle.main.bundleURL.appendingPathComponent("public/drive/see.mlpackage", isDirectory: true)
        let dir = try fm.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let made = dir.appendingPathComponent("drive-see-1.mlmodelc", isDirectory: true)
        let c = MLModelConfiguration()
        #if targetEnvironment(simulator)
        c.computeUnits = .cpuOnly
        #else
        c.computeUnits = .all
        #endif
        if fm.fileExists(atPath: made.path), let m = try? MLModel(contentsOf: made, configuration: c) { return m }
        let t = try MLModel.compileModel(at: from)
        try? fm.removeItem(at: made)
        do { try fm.moveItem(at: t, to: made) } catch { return try MLModel(contentsOf: t, configuration: c) }
        return try MLModel(contentsOf: made, configuration: c)
    }

    /// 試験用：写真を、カメラのかわりに調べる（シミュレーターにはカメラがない）
    func test(_ url: URL, focal: Double, done: @escaping @Sendable (String) -> Void) {
        queue.async {
            do { if self.model == nil { self.model = try Self.load() } } catch { return done("model \(error)") }
            guard let i = CIImage(contentsOf: url) else { return done("no image") }
            self.preview = true; self.last = CACurrentMediaTime(); self.lastPicture = 0; self.line = nil; self.note = "ok"
            self.look(i, i.extent.width, i.extent.height, focal, 0, 0, 0)
            done("\(self.note) \(Int((CACurrentMediaTime() - self.last) * 1000))ms")
        }
    }
}
