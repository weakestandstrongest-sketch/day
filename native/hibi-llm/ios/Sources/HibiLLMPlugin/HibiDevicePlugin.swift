import Foundation
import UIKit
import CoreLocation
import SwiftUI
import Capacitor
import PhotosUI
import Photos
import AVFoundation
import MediaPlayer
#if canImport(WidgetKit)
import WidgetKit
#endif
#if canImport(ActivityKit)
import ActivityKit
#endif
#if canImport(AlarmKit)
import AlarmKit
import SwiftUI
#endif

/// ひび手帳の iPhone アプリ版で、iPhone の機能を使う（AI のプラグインと同じパッケージ）。
///
/// - 場所：アプリを閉じていても、行った場所（滞在）と大きな移動を記録する（CLVisit・大きな位置の変化）。
///   iPhone の中に貯めておき、ひび手帳を開いたときに「この1週間の動き」へ渡す。どこにも送らない。
/// - アラーム：iOS 26 の AlarmKit で、目覚まし（毎週）と出発時刻のアラームを鳴らす（マナーモード・集中モードでも鳴る）。
@objc(HibiDevicePlugin)
public class HibiDevicePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "HibiDevicePlugin"
    public let jsName = "HibiDevice"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "bgLocStatus", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "bgLocStart", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "bgLocStop", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "bgLocTake", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "bgLocTrail", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "locNow", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "appSettings", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "camStart", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "camStop", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "camSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "camStill", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "camShoot", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "camThrough", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "voice", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "map", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "links", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "words", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "metroArm", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "metroState", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "alarmStatus", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "alarmAuth", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "alarmSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "alarmTest", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "alarmRing", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "alarmQuiet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "widgetSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "keysSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "keysInfo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "siriSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "takeIntent", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "liveSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "tabbarSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "glassSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "alert", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "share", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pickPhoto", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "ctxArm", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openApp", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "edgeOpen", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "edgeQuit", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "moonRise", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "edgeBack", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "musicNow", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "musicDo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "navSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "assistSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "saveMedia", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "orbitData", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "kbdLock", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "scanDoc", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "scanCode", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "brightness", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "readCode", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "orbitRestore", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "cover", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "songJSON", returnType: CAPPluginReturnPromise),
    ]

    /// ロックを使っているか（使っていれば、アプリの切り替え画面に中身を写さない）
    @objc func cover(_ call: CAPPluginCall) {
        let on = call.getBool("on") ?? false
        DispatchQueue.main.async { MainActor.assumeIsolated { HibiCover.on = on }; call.resolve() }
    }
    @objc func songJSON(_ call: CAPPluginCall) {
        let u = call.getString("url") ?? ""
        Task { do { call.resolve(["text": try await HibiSongs.get(u)]) } catch { call.reject("つながりませんでした") } }
    }

    override public func load() {
        // いちばん先に：iPhone の機能を呼べるのを、本体のページだけにする（ページを読み込む前）
        if Thread.isMainThread { MainActor.assumeIsolated { HibiGuard.install(bridge?.webView); HibiCover.start() } }
        else { DispatchQueue.main.sync { MainActor.assumeIsolated { HibiGuard.install(self.bridge?.webView); HibiCover.start() } } }
        // the app may have been started in the background by a visit: keep recording
        DispatchQueue.main.async { if PlaceRecorder.shared.enabled { PlaceRecorder.shared.start() } }
        // キーボードが出る・高さが変わる（日本語の候補の列など）・しまう を、高さと動く時間つきでページに知らせる。
        // one の入力欄を、LINE の入力欄のようにキーボードの上にぴったり合わせ、同じ速さで一緒に動かすため
        DispatchQueue.main.async { MainActor.assumeIsolated { HibiReturn.shared.start(); MoonOpen.prepare(); RoadOpen.prepare() } }
        let nc = NotificationCenter.default
        // ショートカットが動いた（もうアプリが前に出ているときは、ページの visibilitychange より後に来ることがある）
        nc.addObserver(forName: Notification.Name("hibi.intent"), object: nil, queue: .main) { [weak self] _ in self?.notifyListeners("intent", data: [:]) }
        for name in [UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardWillHideNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                guard let self, let end = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else { return }
                let dur = (n.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
                let screenH = self.bridge?.viewController?.view.window?.bounds.height ?? UIScreen.main.bounds.height
                let height = name == UIResponder.keyboardWillHideNotification ? 0 : max(0, screenH - end.minY)
                self.notifyListeners("keyboard", data: ["height": height, "duration": dur])
            }
        }
    }

    // MARK: - places in the background

    @objc func bgLocStatus(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            call.resolve(["enabled": PlaceRecorder.shared.enabled, "auth": PlaceRecorder.shared.authName(), "trail": PlaceRecorder.shared.trailWanted, "moving": PlaceRecorder.shared.trailing, "pending": PlaceRecorder.shared.count()])
        }
    }

    /// Asks for 「常に許可」 (iOS first shows 「使用中のみ」, and later asks the person again by itself) and starts.
    @objc func bgLocStart(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            PlaceRecorder.shared.enabled = true
            PlaceRecorder.shared.askAlways { auth in
                PlaceRecorder.shared.start()
                call.resolve(["enabled": true, "auth": auth])
            }
        }
    }

    @objc func bgLocStop(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            PlaceRecorder.shared.enabled = false
            PlaceRecorder.shared.stop()
            call.resolve(["enabled": false])
        }
    }

    /// The points recorded since the last time (and forget them here: ひび手帳 keeps them from now on).
    @objc func bgLocTake(_ call: CAPPluginCall) {
        DispatchQueue.main.async { call.resolve(["points": PlaceRecorder.shared.take(), "trail": PlaceRecorder.shared.takeTrail()]) }
    }

    /// 通った道も細かく記録するか
    @objc func bgLocTrail(_ call: CAPPluginCall) {
        let on = call.getBool("on") ?? true
        DispatchQueue.main.async { PlaceRecorder.shared.trailWanted = on; call.resolve(["on": on]) }
    }

    /// いまの場所を1回だけ（ページの geolocation と違い、開くたびの確認が出ない）
    @objc func locNow(_ call: CAPPluginCall) {
        let age = call.getDouble("maxAge") ?? 0, fine = call.getBool("fine") ?? true
        DispatchQueue.main.async {
            PlaceNow.get(maxAge: age / 1000, fine: fine) { l, why in
                guard let l else { return call.reject(why, why) }
                call.resolve(["latitude": l.coordinate.latitude, "longitude": l.coordinate.longitude, "accuracy": l.horizontalAccuracy])
            }
        }
    }

    // MARK: - 無音カメラ（映像はウェブ画面のうしろに出す）

    @objc func camStart(_ call: CAPPluginCall) {
        let front = call.getBool("front") ?? false
        DispatchQueue.main.async {
            guard let web = self.bridge?.webView else { return call.reject("no view", "failed") }
            SilentCamera.shared.start(front: front, under: web) { r in
                switch r {
                case .success(let i): call.resolve(["w": i.w, "h": i.h, "zoomMin": i.zoomMin, "zoomMax": i.zoomMax, "torch": i.torch, "front": i.front])
                case .failure(let t): call.reject("camera \(t.rawValue)", t.rawValue)
                }
            }
            self.camPlace(call)
        }
    }

    @objc func camStop(_ call: CAPPluginCall) {
        DispatchQueue.main.async { self.through(false); SilentCamera.shared.stop(); call.resolve() }
    }

    @objc func camSet(_ call: CAPPluginCall) {
        let film = call.getObject("film").map { Film($0) }
        let f = call.getObject("focus"), p = f.flatMap { o -> CGPoint? in
            guard let x = (o["x"] as? NSNumber)?.doubleValue, let y = (o["y"] as? NSNumber)?.doubleValue else { return nil }
            return CGPoint(x: x, y: y)
        }
        SilentCamera.shared.set(zoom: call.getDouble("zoom"), torch: call.getBool("torch"), film: film, focus: p, ev: call.getDouble("ev"))
        DispatchQueue.main.async { self.camPlace(call); call.resolve() }
    }

    /// 映像の枠（ページの中の位置）
    private func camPlace(_ call: CAPPluginCall) {
        guard let o = call.getObject("rect"), let x = (o["x"] as? NSNumber)?.doubleValue, let y = (o["y"] as? NSNumber)?.doubleValue, let w = (o["w"] as? NSNumber)?.doubleValue, let h = (o["h"] as? NSNumber)?.doubleValue else { return }
        SilentCamera.shared.view?.place(CGRect(x: x, y: y, width: w, height: h), radius: (o["r"] as? NSNumber)?.doubleValue ?? 0, dur: call.getDouble("dur") ?? 0)
    }

    @objc func camStill(_ call: CAPPluginCall) {
        SilentCamera.shared.still { d in call.resolve(["data": d?.base64EncodedString() ?? ""]) }
    }

    @objc func camShoot(_ call: CAPPluginCall) {
        SilentCamera.shared.shoot { url, w, h, n in
            guard let url, let u = self.bridge?.portablePath(fromLocalURL: url) else { return call.reject("no picture", "failed") }
            call.resolve(["url": u.absoluteString, "w": w, "h": h, "frames": n])
        }
    }

    /// ウェブ画面の地を透かして、うしろの映像を見せる
    @objc func camThrough(_ call: CAPPluginCall) {
        let on = call.getBool("on") ?? false
        DispatchQueue.main.async { self.through(on); call.resolve() }
    }

    private func through(_ on: Bool) {
        guard let web = bridge?.webView, web.isOpaque == on else { return }
        web.isOpaque = !on
        web.backgroundColor = on ? .clear : .black
        web.scrollView.backgroundColor = on ? .clear : .black
    }

    /// 録音アプリ：{ do: "start"|"pause"|"resume"|"stop"|"mark"|"state"|"list"|"patch"|"delete"|"url"|"read"|"share", id, title, audio }
    @objc func voice(_ call: CAPPluginCall) {
        let m = (call.options as? [String: Any]) ?? [:]
        Task { @MainActor in
            let v = VoiceNotes.shared
            v.tell = { [weak self] d in self?.notifyListeners("voice", data: d) }
            var o = await v.run(m)
            if let p = o["path"] as? String, let u = URL(string: p), let w = self.bridge?.portablePath(fromLocalURL: u) { o["url"] = w.absoluteString; o["path"] = nil }
            call.resolve(o)
        }
    }

    /// 地図アプリ：{ do: "on"|"off"|"find"|"near"|"rec"|"mu…", … }（MapHost）
    @objc func map(_ call: CAPPluginCall) {
        let m = (call.options as? [String: Any]) ?? [:]
        Task { @MainActor in
            let h = MapHost.shared
            h.tell = { [weak self] d in self?.notifyListeners("map", data: d) }
            call.resolve(await h.run(m))
        }
    }

    /// リンク保存アプリ：{ do: "take"|"done"|"meta"|"look"|"open", … }（LinkHost）
    @objc func links(_ call: CAPPluginCall) {
        let m = (call.options as? [String: Any]) ?? [:]
        Task { @MainActor in call.resolve(await LinkHost.run(m)) }
    }

    /// 翻訳アプリ：{ do: "apple"|"data"|"guess"|"say"|"hush"|"hear"|"deaf"|"read"|"can", … }（WordHost）
    @objc func words(_ call: CAPPluginCall) {
        let m = (call.options as? [String: Any]) ?? [:]
        Task { @MainActor in
            let h = WordHost.shared
            h.tell = { [weak self] d in self?.notifyListeners("words", data: d) }
            call.resolve(await h.run(m))
        }
    }

    /// メトロノームの1小節を預かる（pcm がなければ、もう鳴らさない）
    @objc func metroArm(_ call: CAPPluginCall) {
        let pcm = call.getString("pcm").flatMap { Data(base64Encoded: $0) }
        let rate = call.getDouble("rate") ?? 0, at = call.getDouble("at") ?? 0, title = call.getString("title") ?? "", sig = call.getString("sig") ?? ""
        DispatchQueue.main.async {
            guard let pcm else { MetroKeeper.shared.disarm(); return call.resolve(["ok": true]) }
            call.resolve(["ok": MetroKeeper.shared.arm(pcm: pcm, rate: rate, began: Date(timeIntervalSince1970: at / 1000), title: title, sig: sig)])
        }
    }

    /// ロック画面で止められたか
    @objc func metroState(_ call: CAPPluginCall) {
        DispatchQueue.main.async { call.resolve(["stopped": MetroKeeper.shared.stopped]) }
    }

    /// iPhone の設定の、このアプリのページを開く
    @objc func appSettings(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            call.resolve()
        }
    }


    // MARK: - widgets (the JSON goes to the App Group, then every widget reloads)

    @objc func widgetSet(_ call: CAPPluginCall) {
        guard let data = call.getString("json")?.data(using: .utf8), HibiGroup.write(data, HibiGroup.widgetName) else { return call.resolve(["ok": false, "group": HibiGroup.id]) }
        #if canImport(WidgetKit)
        if #available(iOS 14.0, *) { WidgetCenter.shared.reloadAllTimelines() }
        #endif
        call.resolve(["ok": true, "group": HibiGroup.id])
    }

    // MARK: - キーボード「ひび」に渡すもの（App Group の hibi-keys.json と hibi-keys.jpg）

    /// ok：どちらかの置き場に書けた。needPhoto：写真のきせかえなのに、写真がまだ渡っていない
    @objc func keysSet(_ call: CAPPluginCall) {
        guard let d = call.getString("json")?.data(using: .utf8), var o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return call.resolve(["ok": false]) }
        let titles = call.getArray("titles", String.self) ?? [], photo = call.getString("photo").flatMap { Data(base64Encoded: $0) }
        DispatchQueue.global(qos: .utility).async {
            // 予定の名前に、よみをつける
            let own = (o["words"] as? [[String: Any]]) ?? [], has = Set(own.compactMap { $0["w"] as? String })
            o["words"] = own + titles.filter { !has.contains($0) }.compactMap { t in Self.reading(t).map { ["w": t, "r": $0] } }
            o["at"] = Date().timeIntervalSince1970 // 置き場が2つあるので、新しいほうを選ぶため
            let wants = (o["photo"] as? Bool) == true
            // 渡した写真は、アプリの中にも1つ残す（置き場が変わったり空になったりしても、渡し直せる）
            let kept = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(HibiGroup.keysPhoto)
            if let photo { try? FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true); try? photo.write(to: kept, options: .atomic) }
            let picture = wants ? photo ?? (try? Data(contentsOf: kept)) : nil
            if wants, picture == nil { return call.resolve(["ok": false, "needPhoto": true]) }
            guard let json = try? JSONSerialization.data(withJSONObject: o) else { return call.resolve(["ok": false]) }
            if let picture { if photo != nil || HibiGroup.newest(HibiGroup.keysPhoto) == nil { HibiGroup.write(picture, HibiGroup.keysPhoto) } } else { HibiGroup.remove(HibiGroup.keysPhoto) }
            let shared = HibiGroup.write(json, HibiGroup.keysName)
            DispatchQueue.main.async {
                var item: [String: Any] = [HibiGroup.keysType: json]; if let picture { item[HibiGroup.keysPhotoType] = picture }
                let board = UIPasteboard(name: .init(HibiGroup.keysBoard), create: true); board?.items = [item]
                call.resolve(["ok": shared || board != nil, "group": shared])
            }
        }
    }
    private static func reading(_ s: String) -> String? {
        let c = s as CFString, all = CFRange(location: 0, length: CFStringGetLength(c))
        guard let z = CFStringTokenizerCreate(nil, c, all, kCFStringTokenizerUnitWordBoundary, Locale(identifier: "ja") as CFLocale) else { return nil }
        var out = ""
        while CFStringTokenizerAdvanceToNextToken(z) != [] {
            guard let l = CFStringTokenizerCopyCurrentTokenAttribute(z, kCFStringTokenizerAttributeLatinTranscription) as? String, let h = l.applyingTransform(.latinToHiragana, reverse: false) else { return nil }
            out += h
        }
        let ok = !out.isEmpty && out.unicodeScalars.allSatisfy { (0x3041...0x3096).contains($0.value) || $0.value == 0x30FC }
        return ok && out != s ? out : nil
    }
    /// 「ひび」のキーボードが、iPhone の設定でオンになっているか
    @objc func keysInfo(_ call: CAPPluginCall) {
        let a = UserDefaults.standard.object(forKey: "AppleKeyboards") as? [String] ?? [], me = Bundle.main.bundleIdentifier ?? "-"
        // キーボードが、どの設定まで受け取ったか（フルアクセスがオンのときだけ、キーボードが書ける）
        var seen: [String: Any] = [:], at = 0.0
        let notes = [HibiGroup.newest(HibiGroup.keysSeen).flatMap { try? Data(contentsOf: $0) }, UIPasteboard(name: .init(HibiGroup.keysBoard + ".seen"), create: false)?.data(forPasteboardType: HibiGroup.keysSeenType)]
        for d in notes.compactMap({ $0 }) { if let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let t = o["at"] as? Double, t > at { seen = o; at = t } }
        call.resolve(["on": a.contains { $0.hasPrefix(me) && $0.hasSuffix(".keys") }, "group": !HibiGroup.folders.isEmpty, "seen": seen["stamp"] as? String ?? "", "photo": seen["photo"] as? Bool ?? false])
    }

    // MARK: - what Siri / Shortcuts read without opening the app

    @objc func siriSet(_ call: CAPPluginCall) {
        let d = UserDefaults.standard
        d.set(call.getString("today") ?? "", forKey: "hibi.todayText")
        d.set(call.getString("date") ?? "", forKey: "hibi.todayDate")
        d.set(call.getArray("next", JSObject.self)?.map { o -> [String: Any] in ["at": (o["at"] as? Double) ?? Double((o["at"] as? Int) ?? 0), "say": (o["say"] as? String) ?? ""] } ?? [], forKey: "hibi.next")
        call.resolve()
    }

    /// What a shortcut asked for when it opened the app ("newEntry", "newEvent", "timer", "alarms", "music", "yoi"), once.
    @objc func takeIntent(_ call: CAPPluginCall) {
        let d = UserDefaults.standard, s = d.string(forKey: "hibi.intent") ?? "", at = d.double(forKey: "hibi.intent.at")
        d.removeObject(forKey: "hibi.intent")
        call.resolve(["intent": Date().timeIntervalSince1970 - at < 120 ? s : ""])
    }

    // MARK: - live activities: [{ key, kind: "timer"|"leave", title, symbol, startAt, endAt, sub }] — the ones not in the list end

    @objc func liveSet(_ call: CAPPluginCall) {
        #if canImport(ActivityKit)
        if #available(iOS 16.2, *) {
            let want = call.getArray("items", JSObject.self) ?? []
            Task {
                guard ActivityAuthorizationInfo().areActivitiesEnabled else { return call.resolve(["enabled": false]) }
                var keep = Set<String>()
                for o in want {
                    let key = (o["key"] as? String) ?? ""
                    let ms = { (k: String) -> Double in (o[k] as? Double) ?? Double((o[k] as? Int) ?? 0) }
                    let end = Date(timeIntervalSince1970: ms("endAt") / 1000), start = Date(timeIntervalSince1970: ms("startAt") / 1000)
                    if end <= Date() { continue }
                    keep.insert(key)
                    let state = HibiActivityAttributes.ContentState(endAt: end, startAt: start, sub: (o["sub"] as? String) ?? "")
                    let content = ActivityContent(state: state, staleDate: end.addingTimeInterval(60))
                    if let a = Activity<HibiActivityAttributes>.activities.first(where: { LiveKeys.key(of: $0.id) == key }) {
                        await a.update(content)
                    } else {
                        let attrs = HibiActivityAttributes(kind: (o["kind"] as? String) ?? "timer", title: (o["title"] as? String) ?? "ひび手帳", symbol: (o["symbol"] as? String) ?? "timer")
                        if let a = try? Activity.request(attributes: attrs, content: content, pushType: nil) { LiveKeys.set(a.id, key) }
                    }
                }
                for a in Activity<HibiActivityAttributes>.activities where !keep.contains(LiveKeys.key(of: a.id) ?? "") {
                    await a.end(nil, dismissalPolicy: .immediate)
                }
                call.resolve(["enabled": true, "count": keep.count])
            }
            return
        }
        #endif
        call.resolve(["enabled": false])
    }


    // MARK: - Orbit（ブラウザ）を ひび手帳 の上に重ねて開く

    /// Orbit に保存してあるもの（お気に入り・タブ・スペース・設定など。API キーは Keychain なので入らない）を、
    /// ひび手帳のバックアップ・Googleドライブに入れるために渡す → { data: base64（plist）} / { data: "" }
    @objc func orbitData(_ call: CAPPluginCall) {
        let dom = UserDefaults.standard.persistentDomain(forName: OrbitEmbed.suiteName) ?? [:]
        guard !dom.isEmpty, let d = try? PropertyListSerialization.data(fromPropertyList: dom, format: .binary, options: 0) else {
            return call.resolve(["data": ""])
        }
        call.resolve(["data": d.base64EncodedString()])
    }

    /// { data }：バックアップから Orbit を戻す。Orbit は閉じていれば作り直す（次に開くと、戻したタブ・お気に入りから）
    @objc func orbitRestore(_ call: CAPPluginCall) {
        guard let b64 = call.getString("data"), let d = Data(base64Encoded: b64),
              let dom = (try? PropertyListSerialization.propertyList(from: d, options: [], format: nil)) as? [String: Any] else { return call.reject("bad data") }
        DispatchQueue.main.async {
            let ok: Bool = MainActor.assumeIsolated { EdgeApps.orbit.reset() }
            guard ok else { return call.resolve(["ok": false, "open": true]) }
            UserDefaults.standard.setPersistentDomain(dom, forName: OrbitEmbed.suiteName)
            call.resolve(["ok": true])
        }
    }

    /// yoi とミュージックの、開いた・閉じたの知らせをつなぐ（1回だけ）
    private var lowMemory: NSObjectProtocol?
    @MainActor private func watchEdge() {
        if EdgeAppHost.anyChanged == nil { EdgeAppHost.anyChanged = { [weak self] app, open in self?.notifyListeners("edge", data: ["app": app, "open": open]) } }
        if lowMemory == nil {
            lowMemory = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { EdgeAppHost.sweep(low: true); self?.notifyListeners("lowmem", data: [:]) }
            }
        }
        let o = EdgeApps.orbit, m = EdgeApps.music
        if o.onChange == nil { o.onChange = { [weak self] open in self?.notifyListeners("orbit", data: ["open": open]) } }
        if m.onChange == nil { m.onChange = { [weak self] open in MuHost.stage(open); self?.notifyListeners("music", data: ["open": open]) } }
    }

    /// { app: "yoi" | "music" | "watch" | "jam" | "gyoukai" | "drive" | "", wait, url, search, rect }：ホーム画面・ショートカットから。
    /// ほかの重ねるアプリをしまって、そのアプリを開く（"" はしまうだけ）。rect：アイコンの場所（そこから広がる・そこへしまう）。
    /// url：yoi ではそのページを開く。Jam では開く先。search：yoi の検索の入力欄を出す。
    /// hold：このあとすぐ開くので、いまの画面を写真で止めておく（下の画面を入れかえても、見た目が変わらないように）
    /// wait：ひび手帳のロックがまだ解けていないとき。しまうだけにして、ロックの画面が見えるようにする → { open }
    @objc func edgeOpen(_ call: CAPPluginCall) {
        let app = call.getString("app") ?? "", wait = call.getBool("wait") ?? false, search = call.getBool("search") ?? false, player = call.getBool("player") ?? false, one = call.getBool("one") ?? false
        let events = (call.getArray("events") ?? []).compactMap { $0 as? [String: Any] }
        let page = call.getString("url").flatMap { URL(string: $0.trimmingCharacters(in: .whitespaces)) }.flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
        var rect: CGRect?
        if let r = call.getObject("rect") {
            let n: (String) -> CGFloat = { CGFloat((r[$0] as? NSNumber)?.doubleValue ?? 0) }
            if n("w") > 0 { rect = CGRect(x: n("x"), y: n("y"), width: n("w"), height: n("h")) }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let vc = self.bridge?.viewController else { return call.reject("no view") }
            let open: Bool = MainActor.assumeIsolated {
                self.watchEdge()
                let target = EdgeApps.host(app)
                if call.getBool("hold") ?? false { if let target, target.willShow, let root = vc.view { EdgeAppHost.freeze(root) }; return target?.isOpen ?? false }
                EdgeAppHost.hurry(except: target)
                if app == "jam" { EdgeWebController.jam.setURL(page) }
                if app == "drive" {
                    let d = DriveController.shared
                    d.norikae = call.getString("norikae").flatMap { URL(string: $0) }.flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
                    if d.toHibi == nil { d.toHibi = { [weak self] o in self?.notifyListeners("drive", data: o) } }
                    d.events = events
                }
                if app == "weather" {
                    SkyHost.from = rect
                    if let p = call.getObject("place"), let la = (p["lat"] as? NSNumber)?.doubleValue, let lo = (p["lng"] as? NSNumber)?.doubleValue, abs(la) <= 90, abs(lo) <= 180 {
                        SkyHost.seed = SkyPlace(name: (p["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "現在地", lat: la, lon: lo, here: true)
                    }
                    if SkyHost.told == nil { SkyHost.told = { [weak self] p in self?.notifyListeners("sky", data: ["lat": p.lat, "lng": p.lon, "name": p.name]) } }
                }
                if target == nil, one, let t = EdgeAppHost.top, EdgeAppHost.count > 1 { t.close(); return false } // いちばん上だけしまう
                let front = EdgeAppHost.top
                // 粒・道で開くもの：いま見えている画面（ミュージックや Jam など）が、そのままほどける。前のアプリは、写真の下で先にしまう
                let grand = !wait && !player && target?.willShow ?? false
                if grand, front != nil, let root = vc.view { EdgeAppHost.freeze(root) }
                if target == nil { front?.close(to: rect) } // しまうだけ：動かすのはいちばん上だけ
                for h in [EdgeApps.watch, EdgeApps.orbit, EdgeApps.music, EdgeApps.jam, EdgeApps.gyoukai, EdgeApps.drive, EdgeApps.sky] where h !== target && !(target == nil && h === front) {
                    if !grand, h === front || h.name.isEmpty { h.close() } else { h.closeNow() }
                }
                guard let t = target else { return false }
                if t.isOpen, wait { return true }
                guard !wait else { return false }
                if app == "music", player { MuHost.reveal() }
                if app == "yoi", let page { EdgeApps.openInYoi(page, vc: vc, from: rect) }
                else if app == "yoi", search { EdgeApps.searchInYoi(vc: vc, from: rect) }
                else { t.open(vc: vc, from: rect, quick: player) } // 鳴らしたまま戻ってきたとき（player）は、すぐ出す
                return true
            }
            call.resolve(["ok": true, "open": open])
        }
    }

    /// { rect }：ページの中のアプリ（tadori）を「ほどけて、組み上がる」で開く。夜空でおおわれたら答える → { ok }（そのあとで、ページの側が画面を出す）。
    /// ok が false なら、いつもの開き方で。{ wait: true }：組み上がったら答える。{ skip: true }：残りをとばす
    @objc func moonRise(_ call: CAPPluginCall) {
        var rect: CGRect?
        if let r = call.getObject("rect") {
            let n: (String) -> CGFloat = { CGFloat((r[$0] as? NSNumber)?.doubleValue ?? 0) }
            if n("w") > 0 { rect = CGRect(x: n("x"), y: n("y"), width: n("w"), height: n("h")) }
        }
        let wait = call.getBool("wait") ?? false, skip = call.getBool("skip") ?? false
        DispatchQueue.main.async { [weak self] in
            guard let self, let root = self.bridge?.viewController?.view, let web = self.bridge?.webView else { return call.resolve(["ok": false]) }
            MainActor.assumeIsolated {
                if skip { PageRise.skip(); return call.resolve(["ok": true]) }
                if wait { return PageRise.after { call.resolve(["ok": true]) } }
                PageRise.open(web, in: root, from: rect) { call.resolve(["ok": $0]) }
            }
        }
    }

    /// { apps: 名前の並び, keep }：最近使ったアプリの一覧から消した。中身を終わらせてメモリを空ける。keep：曲が鳴っているミュージックは、そのまま
    @objc func edgeQuit(_ call: CAPPluginCall) {
        let names = (call.getArray("apps") ?? []).compactMap { $0 as? String }, keep = call.getBool("keep") ?? false
        Task { @MainActor in
            for n in names { // ひとつずつ（まとめて片づけると、そのあいだ画面が止まる）
                guard let h = EdgeApps.host(n), !(keep && n == "music" && MuHost.playing) else { continue }
                await h.quit()
                try? await Task.sleep(for: .milliseconds(60))
            }
            call.resolve()
        }
    }

    /// ミュージックのいまの曲 → { title, artist, art, playing }（鳴らしていなければ空）
    @objc func musicNow(_ call: CAPPluginCall) {
        DispatchQueue.main.async { call.resolve(MainActor.assumeIsolated { MuHost.now }) }
    }

    /// お会計：ほかのアプリを開く { urls: 呼び名（URLスキーム）, bundles: アプリの番号, store: App Store のページ } → { ok, how }。上から順に試す
    @objc func openApp(_ call: CAPPluginCall) {
        let urls = (call.getArray("urls") ?? []).compactMap { $0 as? String }.compactMap { URL(string: $0) }.filter { !["javascript", "data", "file", "blob", "about"].contains($0.scheme?.lowercased() ?? "about") }
        let bundles = (call.getArray("bundles") ?? []).compactMap { $0 as? String }, store = call.getString("store").flatMap { URL(string: $0) }.flatMap { ["https", "itms-apps"].contains($0.scheme ?? "") && $0.host == "apps.apple.com" ? $0 : nil }
        DispatchQueue.main.async {
            func last() {
                for b in bundles where HibiDevicePlugin.launch(b) { return call.resolve(["ok": true, "how": "bundle"]) }
                guard let store else { return call.resolve(["ok": false]) }
                UIApplication.shared.open(store) { call.resolve(["ok": $0, "how": "store"]) }
            }
            func next(_ i: Int) {
                guard i < urls.count else { return last() }
                UIApplication.shared.open(urls[i]) { $0 ? call.resolve(["ok": true, "how": "url"]) : next(i + 1) }
            }
            next(0)
        }
    }
    /// アプリの番号で開く（入っていなければ false）
    private static func launch(_ bundle: String) -> Bool {
        guard let c = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type else { return false }
        let shared = NSSelectorFromString("defaultWorkspace"), open = NSSelectorFromString("openApplicationWithBundleID:")
        guard c.responds(to: shared), let w = c.perform(shared)?.takeUnretainedValue() as? NSObject, w.responds(to: open), let m = w.method(for: open) else { return false }
        typealias F = @convention(c) (NSObject, Selector, NSString) -> Bool
        return unsafeBitCast(m, to: F.self)(w, open, bundle as NSString)
    }

    /// { key: "toggle" | "next" | "prev" } → 操作したあとの曲
    @objc func musicDo(_ call: CAPPluginCall) {
        let key = call.getString("key") ?? ""
        DispatchQueue.main.async { call.resolve(MainActor.assumeIsolated { MuHost.press(key); return MuHost.now }) }
    }

    /// 3つのボタンの「戻る」：上に出ているアプリの中で1つ戻る → { handled }（戻るところがなければ false）
    @objc func edgeBack(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            let done: Bool = MainActor.assumeIsolated { EdgeAppHost.top?.back?() ?? false }
            call.resolve(["handled": done])
        }
    }

    /// { on, light, height }：ホーム画面とそこから開いたアプリの、下の3つのボタン。押されたら "nav" { key, shot }
    @objc func navSet(_ call: CAPPluginCall) {
        let on = call.getBool("on") ?? false, light = call.getBool("light") ?? false, height = CGFloat(call.getDouble("height") ?? 56)
        let clock = call.getString("clock") ?? "" // 時計や電波の色：いま出ている画面の明るさに合わせる（"dark"＝黒い字）
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let root = self.bridge?.viewController?.view else { return call.reject("no view") }
            MainActor.assumeIsolated {
                self.watchEdge()
                let n = HibiNav.shared
                if n.onTap == nil { n.onTap = { [weak self] key, shot in self?.notifyListeners("nav", data: ["key": key, "shot": shot ?? ""]) } }
                n.set(on: on, light: light, height: height, in: root)
                let style: UIStatusBarStyle = clock == "dark" ? .darkContent : clock == "light" ? .lightContent : .default
                if self.bridge?.statusBarStyle != style { self.bridge?.statusBarStyle = style }
            }
            call.resolve()
        }
    }

    /// { on, items: [{ key, label, symbol, image }], double, long, opacity }：画面に浮かぶボタン。えらばれたら "assist" { key }
    @objc func assistSet(_ call: CAPPluginCall) {
        let on = call.getBool("on") ?? false, double = call.getString("double") ?? "", long = call.getString("long") ?? "", opacity = CGFloat(call.getDouble("opacity") ?? 0.4)
        let items = (call.getArray("items") ?? []).compactMap { x -> HibiAssist.Item? in
            guard let o = x as? [String: Any], let key = o["key"] as? String else { return nil }
            return HibiAssist.Item(key: key, label: o["label"] as? String ?? "", symbol: o["symbol"] as? String ?? "", image: o["image"] as? String ?? "")
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let root = self.bridge?.viewController?.view else { return call.reject("no view") }
            MainActor.assumeIsolated {
                self.watchEdge()
                let a = HibiAssist.shared
                if a.onPick == nil { a.onPick = { [weak self] key in self?.notifyListeners("assist", data: ["key": key]) } }
                a.set(on: on, items: items, double: double, long: long, opacity: opacity, in: root)
            }
            call.resolve()
        }
    }

    /// { data (base64), mime }：写真・ビデオを iPhone の「写真」に入れる（無音カメラで撮ったもの）。
    /// 「写真を追加のみ」の許可で足りる。→ { ok } / { ok: false, denied: true }
    @objc func saveMedia(_ call: CAPPluginCall) {
        guard let b64 = call.getString("data"), let data = Data(base64Encoded: b64) else { return call.reject("no data") }
        let mime = (call.getString("mime") ?? "image/jpeg").lowercased()
        let video = mime.hasPrefix("video/")
        let ext = video ? (mime.contains("quicktime") ? "mov" : "mp4") : (mime.contains("png") ? "png" : mime.contains("heic") ? "heic" : "jpg")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("hibi-\(UUID().uuidString).\(ext)")
        do { try data.write(to: file) } catch { return call.reject("write failed") }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                try? FileManager.default.removeItem(at: file)
                return call.resolve(["ok": false, "denied": true])
            }
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: video ? .video : .photo, fileURL: file, options: nil)
            }, completionHandler: { done, error in
                try? FileManager.default.removeItem(at: file)
                if done { call.resolve(["ok": true]) } else { call.resolve(["ok": false, "error": error?.localizedDescription ?? ""]) }
            })
        }
    }

    /// one に書いているあいだ：iPhone がキーボードに合わせて画面（WKWebView）を上へずらすのを止める。
    /// 入力欄の場所はページが決めて固定する（ずらされると、見出しと入力欄が画面の上へ消えた）
    private var kbdObs: NSKeyValueObservation?
    @objc func kbdLock(_ call: CAPPluginCall) {
        let on = call.getBool("on") ?? false
        DispatchQueue.main.async { [weak self] in
            guard let self, let sv = self.bridge?.webView?.scrollView else { return call.resolve() }
            self.kbdObs?.invalidate(); self.kbdObs = nil
            if on {
                sv.contentOffset = .zero
                self.kbdObs = sv.observe(\.contentOffset, options: [.new]) { sv, _ in
                    if sv.contentOffset != .zero { sv.contentOffset = .zero }
                }
            }
            call.resolve()
        }
    }

    /// 書類スキャン（カメラの SCAN）→ {pages: [JPEG の base64]}（やめたら []、使えない端末では reject）
    @objc func scanDoc(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let top = HibiTop.vc(self?.bridge?.viewController), HibiScan.docSupported else { return call.reject("unsupported") }
                HibiScan.shared.scanDocument(from: top) { pages in
                    if let pages { call.resolve(["pages": pages]) } else { call.reject("failed") }
                }
            }
        }
    }

    /// バーコードを読む（財布）→ {value, format}（やめたら {}、使えない端末では reject）
    @objc func scanCode(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let top = HibiTop.vc(self?.bridge?.viewController), HibiScan.codeSupported else { return call.reject("unsupported") }
                HibiScan.shared.scanCode(from: top) { r in
                    if let r { call.resolve(["value": r.0, "format": r.1]) } else { call.resolve([:]) }
                }
            }
        }
    }

    /// 写真・スクショ（JPEG の base64）からバーコード・QR を読む → {value, format}（見つからなければ {}）
    @objc func readCode(_ call: CAPPluginCall) {
        guard let b64 = call.getString("data"), let data = Data(base64Encoded: b64) else { return call.reject("no image") }
        HibiScan.readCode(in: data) { r in
            DispatchQueue.main.async { if let r { call.resolve(["value": r.0, "format": r.1]) } else { call.resolve([:]) } }
        }
    }

    /// 財布のバーコードを見せるあいだ、画面を一番明るくする（on: false で元の明るさに戻す）
    private var savedBrightness: CGFloat?
    @objc func brightness(_ call: CAPPluginCall) {
        let on = call.getBool("on") ?? false
        DispatchQueue.main.async { [weak self] in
            guard let self else { return call.resolve() }
            let screen = self.bridge?.viewController?.view.window?.windowScene?.screen ?? UIScreen.main
            if on { if self.savedBrightness == nil { self.savedBrightness = screen.brightness }; screen.brightness = 1 }
            else if let b = self.savedBrightness { screen.brightness = b; self.savedBrightness = nil }
            call.resolve()
        }
    }

    // MARK: - the iPhone's own bottom bar (Liquid Glass) over ひび手帳's page

    /// { tabs: [{key, title, symbol}], selected, fab, fabLabel, tint, fabInk, scheme, hidden }. Taps come back as "tab" {key} / "fab".
    @objc func tabbarSet(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let vc = self.bridge?.viewController else { return call.reject("no view") }
            let bar = HibiTabBar.shared
            if bar.onTab == nil {
                bar.onTab = { [weak self] k in self?.notifyListeners("tab", data: ["key": k]) }
                bar.onFab = { [weak self] in self?.notifyListeners("fab", data: [:]) }
                bar.onFabHold = { [weak self] k, p in self?.notifyListeners("fabHold", data: ["s": k, "x": Double(p.x), "y": Double(p.y)]) }
                bar.onBar = { [weak self] in self?.notifyListeners("bar", data: [:]) }
            }
            bar.install(on: vc)
            MainActor.assumeIsolated {
                if EdgeAppHost.coverChanged == nil { EdgeAppHost.coverChanged = { HibiTabBar.shared.setCovered($0) } }
            }
            let st = bar.state
            // 中身（タブ・選んでいるもの・幅・高さ・色）を変える。
            // バーが出ているときにそのまま変えると、沈みながら・出てきながら中身や幅や高さが変わって、バーが動いて見えた（one の出入りなど）。
            // 隠れるときは、沈みきってから変える。隠れているところから出るときは、変えてから出す。出たままなら、そのまま変える
            let tabs = call.getArray("tabs", JSObject.self).map { $0.map { HibiTab(id: ($0["key"] as? String) ?? "", title: ($0["title"] as? String) ?? "", symbol: ($0["symbol"] as? String) ?? "circle") } }
            let selected = call.getString("selected"), fab = call.getString("fab"), fabLabel = call.getString("fabLabel")
            let tint = Color.hibi(call.getString("tint")), fabInk = Color.hibi(call.getString("fabInk")), fabShown = call.getBool("fabShown")
            let compact = call.getBool("compact") ?? false, fabHold = call.getBool("fabHold") ?? false
            let mw = call.getDouble("barWidth").map { CGFloat($0) }, lift = CGFloat(call.getDouble("barLift") ?? 0), scheme = call.getString("scheme") ?? ""
            let apply: (Bool) -> Void = { animated in
                let set = {
                    if let list = tabs, list != st.tabs { st.tabs = list }
                    if let v = selected, v != st.selected { st.selected = v }
                    if let v = fab, v != st.fab { st.fab = v }
                    if let v = fabLabel { st.fabLabel = v }
                    if let c = tint { st.tint = c }
                    if let c = fabInk { st.fabInk = c }
                    if let v = fabShown, v != st.fabShown { st.fabShown = v }
                    if mw != st.maxWidth { st.maxWidth = mw }
                    if compact != st.compact { st.compact = compact }
                    if fabHold != st.fabHold { st.fabHold = fabHold }
                }
                if animated { set() } else { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { set() } }
                bar.setLift(lift, animated: animated)
                bar.setScheme(scheme)
            }
            let wasHidden = st.hidden
            if wasHidden { bar.later(nil); apply(false) } // 隠れているあいだに変えておく（これから出るときも、出しはじめる前に）
            if let v = call.getBool("hidden") { bar.setJSHidden(v) } // Orbit などが上に出ているあいだは、ほかにも隠す（EdgeAppHost.coverChanged）
            if !wasHidden {
                if st.hidden { bar.later(HibiBarView.sinkTime + 0.04) { apply(false) } } // 沈みきったらすぐ（待ちを短く）
                else { bar.later(nil); apply(true) } // 出たまま：動かして変える
            }
            call.resolve(["ok": true, "safe": Double(bar.safeBottom)])
        }
    }

    /// [{id, x, y, w, h, symbol, ink, tint?}] in the page's points (CSS px); [] removes them all
    @objc func glassSet(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let vc = self.bridge?.viewController else { return call.reject("no view") }
            let g = HibiGlass.shared
            if g.onTap == nil {
                g.onTap = { [weak self] id in self?.notifyListeners("glass", data: ["id": id]) }
                g.onMenu = { [weak self] id, pick in self?.notifyListeners("glassMenu", data: ["id": id, "pick": pick]) }
                g.onTime = { [weak self] id, v in self?.notifyListeners("glassTime", data: ["id": id, "value": v]) }
            }
            g.install(on: vc)
            let num: (Any?) -> CGFloat = { v in CGFloat((v as? NSNumber)?.doubleValue ?? 0) }
            let list = (call.getArray("items", JSObject.self) ?? []).map { o in
                HibiGlassItem(id: (o["id"] as? String) ?? "",
                              frame: CGRect(x: num(o["x"]), y: num(o["y"]), width: num(o["w"]), height: num(o["h"])),
                              symbol: (o["symbol"] as? String) ?? ((o["title"] as? String ?? "").isEmpty ? "circle" : ""),
                              ink: Color.hibi(o["ink"] as? String) ?? .primary,
                              tint: Color.hibi(o["tint"] as? String),
                              kind: (o["kind"] as? String) ?? "btn",
                              value: (o["value"] as? String) ?? "",
                              menu: ((o["menu"] as? [Any]) ?? []).compactMap { $0 as? [String: Any] }.map {
                                  HibiMenuItem(id: ($0["id"] as? String) ?? "", title: ($0["title"] as? String) ?? "", symbol: ($0["symbol"] as? String) ?? "", destructive: ($0["destructive"] as? Bool) ?? false)
                              },
                              title: (o["title"] as? String) ?? "")
            }
            if list != g.state.items {
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { g.state.items = list }
            }
            g.setScheme(call.getString("scheme") ?? "")
            call.resolve(["ok": true])
        }
    }

    // MARK: - iPhone 本物の部品：確認・選ぶ・共有・写真・長押しメニュー

    /// {title, message, sheet, actions:[{title, style:"default"|"cancel"|"destructive"}]} → {index}
    @objc func alert(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let top = HibiTop.vc(self?.bridge?.viewController) else { return call.reject("no view") }
            let sheet = call.getBool("sheet") ?? false
            let t = call.getString("title"), m = call.getString("message")
            let a = UIAlertController(title: (t?.isEmpty ?? true) ? nil : t, message: (m?.isEmpty ?? true) ? nil : m, preferredStyle: sheet ? .actionSheet : .alert)
            let acts = call.getArray("actions", JSObject.self) ?? []
            for (i, o) in acts.enumerated() {
                let st = (o["style"] as? String) ?? "default"
                a.addAction(UIAlertAction(title: (o["title"] as? String) ?? "", style: st == "cancel" ? .cancel : st == "destructive" ? .destructive : .default) { _ in call.resolve(["index": i]) })
            }
            if acts.isEmpty { a.addAction(UIAlertAction(title: "OK", style: .default) { _ in call.resolve(["index": 0]) }) }
            if let pop = a.popoverPresentationController { pop.sourceView = top.view; pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 40, width: 1, height: 1) }
            top.present(a, animated: true)
        }
    }

    /// {files:[{name, data(base64), mime}], text} → iPhone の共有シート
    @objc func share(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let top = HibiTop.vc(self?.bridge?.viewController) else { return call.reject("no view") }
            var items: [Any] = []
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hibi-share", isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for o in call.getArray("files", JSObject.self) ?? [] {
                guard let b = o["data"] as? String, let d = Data(base64Encoded: b) else { continue }
                let name = ((o["name"] as? String) ?? "file").replacingOccurrences(of: "/", with: "_")
                let u = dir.appendingPathComponent(name)
                if (try? d.write(to: u)) != nil { items.append(u) }
            }
            if let t = call.getString("text"), !t.isEmpty { items.append(t) }
            guard !items.isEmpty else { return call.reject("nothing") }
            let v = UIActivityViewController(activityItems: items, applicationActivities: nil)
            v.completionWithItemsHandler = { _, ok, _, _ in call.resolve(["completed": ok]) }
            if let pop = v.popoverPresentationController { pop.sourceView = top.view; pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 40, width: 1, height: 1) }
            top.present(v, animated: true)
        }
    }

    /// iPhone の写真ピッカーで1枚 → {data(base64 JPEG), mime, name} か {cancelled}
    @objc func pickPhoto(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let top = HibiTop.vc(self?.bridge?.viewController) else { return call.reject("no view") }
            var cfg = PHPickerConfiguration()
            cfg.filter = .images
            cfg.selectionLimit = 1
            let p = PHPickerViewController(configuration: cfg)
            let d = HibiPhotoPick { o in call.resolve(o) }
            HibiPhotoPick.live = d
            p.delegate = d
            top.present(p, animated: true)
        }
    }

    /// 長押しメニューの準備：{x, y, w, h, radius, items:[{id, title, symbol, destructive}]}（ページの中の場所）
    @objc func ctxArm(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let web = self.bridge?.webView else { return call.reject("no view") }
            let c = HibiCtx.shared
            if c.onPick == nil { c.onPick = { [weak self] id in self?.notifyListeners("ctx", data: ["id": id]) } }
            c.install(on: web)
            let n: (String) -> CGFloat = { k in CGFloat(call.getDouble(k) ?? 0) }
            let items = (call.getArray("items", JSObject.self) ?? []).map { o -> [String: Any] in
                ["id": (o["id"] as? String) ?? "", "title": (o["title"] as? String) ?? "", "symbol": (o["symbol"] as? String) ?? "", "destructive": (o["destructive"] as? Bool) ?? false]
            }
            c.armed = items.isEmpty ? nil : HibiCtx.Armed(rect: CGRect(x: n("x"), y: n("y"), width: n("w"), height: n("h")), radius: n("radius"), items: items, at: Date())
            call.resolve(["ok": true])
        }
    }

    // MARK: - alarms (AlarmKit, iOS 26)

    @objc func alarmStatus(_ call: CAPPluginCall) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let s: String
            switch AlarmManager.shared.authorizationState {
            case .authorized: s = "authorized"
            case .denied: s = "denied"
            case .notDetermined: s = "notDetermined"
            @unknown default: s = "unknown"
            }
            // what the iPhone itself has waiting (not only what ひび手帳 remembers setting)
            let sys = (try? AlarmManager.shared.alarms) ?? []
            let alerting = sys.filter { if case .alerting = $0.state { return true } else { return false } }.count
            return call.resolve(["state": s, "count": AlarmStore.ids().count, "scheduled": sys.count, "alerting": alerting])
        }
        #endif
        call.resolve(["state": "unavailable", "count": 0])
    }

    @objc func alarmAuth(_ call: CAPPluginCall) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            Task {
                do {
                    let st = try await AlarmManager.shared.requestAuthorization()
                    call.resolve(["state": st == .authorized ? "authorized" : st == .denied ? "denied" : "notDetermined"])
                } catch { call.reject("アラームを許可できませんでした（\(error.localizedDescription)）") }
            }
            return
        }
        #endif
        call.resolve(["state": "unavailable"])
    }

    /// Replaces every alarm ひび手帳 has set with this list:
    /// [{ key, title, kind: "fixed", at: ms } | { key, title, kind: "weekly", hour, minute, weekdays: [0-6, 0 = 日] }]
    @objc func alarmSet(_ call: CAPPluginCall) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let list = call.getArray("alarms", JSObject.self) ?? []
            Task {
                HibiSounds.install()
                // cancel what was set before
                for id in AlarmStore.ids() { try? AlarmManager.shared.cancel(id: id) }
                var done: [UUID] = []
                var failed = 0
                var lastErr = ""
                for a in list.prefix(40) {
                    let title = (a["title"] as? String) ?? "ひび手帳"
                    let kind = (a["kind"] as? String) ?? "fixed"
                    let schedule: Alarm.Schedule
                    if kind == "weekly" {
                        let h = (a["hour"] as? Int) ?? 7, m = (a["minute"] as? Int) ?? 0
                        let wd = ((a["weekdays"] as? [Any]) ?? []).compactMap { $0 as? Int }.compactMap(AlarmStore.weekday)
                        schedule = .relative(.init(time: .init(hour: h, minute: m), repeats: wd.isEmpty ? .never : .weekly(wd)))
                    } else {
                        guard let ms = a["at"] as? Double ?? (a["at"] as? Int).map(Double.init) else { failed += 1; continue }
                        let date = Date(timeIntervalSince1970: ms / 1000)
                        if date <= Date() { continue }
                        schedule = .fixed(date)
                    }
                    do {
                        let id = try await HibiAlarms.schedule(title: title, schedule: schedule, sound: (a["sound"] as? String) ?? "", snooze: (a["snooze"] as? Bool) ?? true)
                        done.append(id)
                    } catch { failed += 1; lastErr = String(describing: error) }
                }
                AlarmStore.save(done)
                call.resolve(["count": done.count, "failed": failed, "error": lastErr])
            }
            return
        }
        #endif
        call.reject("アラームは iOS 26 以降で使えます", "UNAVAILABLE")
    }

    /// アプリを開いているあいだ（画面がついているとき）は、iPhone のアラームが鳴らないことがあるので、ひび手帳が自分で鳴らす。
    /// {sound}：消音モードでも鳴るように「再生」として、くり返し鳴らす
    @objc func alarmRing(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { EdgeApps.watch.close(); EdgeApps.orbit.close(); EdgeApps.music.close(); EdgeApps.jam.close(); EdgeApps.gyoukai.close(); EdgeApps.sky.close() } // アラームを止める画面が Orbit の下に隠れないように
            HibiRinger.shared.ring(call.getString("sound") ?? "")
            call.resolve(["ok": true])
        }
    }

    /// 鳴っているのを止める（ひび手帳の音も、iPhone のアラームで鳴っているものも）
    @objc func alarmQuiet(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            HibiRinger.shared.stop()
            #if canImport(AlarmKit)
            if #available(iOS 26.0, *) {
                for a in (try? AlarmManager.shared.alarms) ?? [] { if case .alerting = a.state { try? AlarmManager.shared.stop(id: a.id) } }
            }
            #endif
            call.resolve(["ok": true])
        }
    }

    /// 鳴らしてみる：{sound, title} を数秒後に1回だけ（ほかのアラームはそのまま）
    @objc func alarmTest(_ call: CAPPluginCall) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            Task {
                do {
                    if AlarmManager.shared.authorizationState != .authorized {
                        let st = try await AlarmManager.shared.requestAuthorization()
                        if st != .authorized { return call.reject("アラームが許可されていません", "DENIED") }
                    }
                    HibiSounds.install()
                    let at = Date().addingTimeInterval(Double(call.getInt("seconds") ?? 5))
                    _ = try await HibiAlarms.schedule(title: call.getString("title") ?? "ひび手帳のアラーム", schedule: .fixed(at), sound: call.getString("sound") ?? "", snooze: false)
                    call.resolve(["ok": true])
                } catch { call.reject(String(describing: error), "FAILED") }
            }
            return
        }
        #endif
        call.reject("アラームは iOS 26 以降で使えます", "UNAVAILABLE")
    }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
enum HibiAlarms {
    static func schedule(title: String, schedule: Alarm.Schedule, sound: String, snooze: Bool) async throws -> UUID {
        let stop = AlarmButton(text: "止める", textColor: .white, systemImageName: "stop.circle")
        let alert: AlarmPresentation.Alert
        if snooze {
            let sn = AlarmButton(text: "スヌーズ", textColor: .white, systemImageName: "zzz")
            alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), stopButton: stop, secondaryButton: sn, secondaryButtonBehavior: .countdown)
        } else {
            alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), stopButton: stop)
        }
        let countdown = AlarmPresentation.Countdown(title: LocalizedStringResource(stringLiteral: "スヌーズ中：" + title))
        let attrs = AlarmAttributes<HibiAlarmData>(presentation: AlarmPresentation(alert: alert, countdown: countdown), metadata: HibiAlarmData(), tintColor: Color(red: 0.88, green: 0.5, blue: 0.47))
        let file = HibiSounds.file(sound)
        let cfg = AlarmManager.AlarmConfiguration<HibiAlarmData>(
            countdownDuration: snooze ? Alarm.CountdownDuration(preAlert: nil, postAlert: 9 * 60) : nil,
            schedule: schedule, attributes: attrs,
            sound: file.map { AlertConfiguration.AlertSound.named($0) } ?? .default)
        let id = UUID()
        _ = try await AlarmManager.shared.schedule(id: id, configuration: cfg)
        return id
    }
}
#endif

final class HibiRinger {
    static let shared = HibiRinger()
    private var player: AVAudioPlayer?
    private var vol: MPVolumeView?
    private var ramp: Timer?
    private var saved: Float?
    private var started = Date()

    /// 鳴らす：iPhone の音量が 0 でも聞こえるよう、iPhone の音量を少しずつ上げて、30秒で最大に。
    /// 音量ボタンで下げられても、すぐ元の大きさへ戻す（止めるのは「止める」だけ）
    func ring(_ name: String) {
        stop()
        let n = HibiSounds.names.contains(name) ? name : "bell" // iPhone の標準の音はアプリからは鳴らせないので、ベルで
        guard let u = Bundle.main.url(forResource: n, withExtension: "wav", subdirectory: "public/sounds") else { return }
        let ses = AVAudioSession.sharedInstance()
        try? ses.setCategory(.playback, mode: .default, options: [])
        try? ses.setActive(true)
        saved = ses.outputVolume
        player = try? AVAudioPlayer(contentsOf: u)
        player?.numberOfLoops = -1
        player?.volume = 1
        player?.play()
        installVolumeView()
        started = Date()
        ramp?.invalidate()
        ramp = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }

    private func tick() {
        let t = Date().timeIntervalSince(started)
        let want = Float(min(1.0, 0.2 + 0.8 * t / 30))
        if abs(AVAudioSession.sharedInstance().outputVolume - want) > 0.02 { setVolume(want) }
    }

    private func installVolumeView() {
        guard vol == nil else { return }
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow }
        let v = MPVolumeView(frame: CGRect(x: -3000, y: -3000, width: 20, height: 20)) // off screen: no volume bubble on screen
        v.alpha = 0.01
        w?.addSubview(v)
        vol = v
    }

    private func setVolume(_ x: Float) {
        guard let s = vol?.subviews.compactMap({ $0 as? UISlider }).first else { return }
        s.setValue(x, animated: false)
        s.sendActions(for: .valueChanged)
    }

    func stop() {
        ramp?.invalidate(); ramp = nil
        let had = player != nil
        player?.stop(); player = nil
        if had, let v = saved { setVolume(v) } // the volume the iPhone had before
        saved = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// ひび手帳のアラーム音（アプリに入っている sounds/*.wav）を、iPhone が鳴らせる場所（Library/Sounds）へ置く
enum HibiSounds {
    static let names = ["bell", "chime", "marimba", "harp", "musicbox", "piano", "kalimba", "sunrise", "birds", "waves", "digital", "clock"]
    static func file(_ name: String) -> String? { names.contains(name) ? "hibi-\(name).wav" : nil }
    static func install() {
        let fm = FileManager.default
        guard let lib = fm.urls(for: .libraryDirectory, in: .userDomainMask).first else { return }
        let dir = lib.appendingPathComponent("Sounds", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for n in names {
            let to = dir.appendingPathComponent("hibi-\(n).wav")
            guard let from = Bundle.main.url(forResource: n, withExtension: "wav", subdirectory: "public/sounds") else { continue }
            let a = (try? fm.attributesOfItem(atPath: from.path)[.size] as? Int) ?? -1
            let b = (try? fm.attributesOfItem(atPath: to.path)[.size] as? Int) ?? -2
            if a != b { try? fm.removeItem(at: to); try? fm.copyItem(at: from, to: to) }
        }
    }
}

/// Which live activity is which plan (the activity id → ひび手帳's key).
enum LiveKeys {
    private static let k = "hibi.live"
    static func key(of id: String) -> String? { (UserDefaults.standard.dictionary(forKey: k) as? [String: String])?[id] }
    static func set(_ id: String, _ key: String) { var d = (UserDefaults.standard.dictionary(forKey: k) as? [String: String]) ?? [:]; d[id] = key; if d.count > 40 { d = [id: key] }; UserDefaults.standard.set(d, forKey: k) }
}

/// The alarms ひび手帳 has set (so it can take them back before setting the new list).
enum AlarmStore {
    private static let key = "hibi.alarms"
    static func ids() -> [UUID] { (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:)) }
    static func save(_ ids: [UUID]) { UserDefaults.standard.set(ids.map(\.uuidString), forKey: key) }
    @available(iOS 16.0, *)
    static func weekday(_ n: Int) -> Locale.Weekday? {
        switch n { case 0: return .sunday; case 1: return .monday; case 2: return .tuesday; case 3: return .wednesday
        case 4: return .thursday; case 5: return .friday; case 6: return .saturday; default: return nil }
    }
}
