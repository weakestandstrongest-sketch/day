import MapKit
import SwiftUI
import UIKit

// 天気の画面。案C「一日の帯」：上が 0 時、下が 23 時の空の色。白い線が気温、右の青い光が雨。
// なぞると、その時刻の数字に全部変わる。選んだ時刻は、地図・週間とつながっている。

enum SkyLook {
    static let spring = Animation.spring(response: 0.4, dampingFraction: 0.9)
    static let rain = c(0x7CC4FF)
    static let panel = c(0x0A1628)
    static func c(_ h: UInt32, _ a: Double = 1) -> Color { Color(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, opacity: a) }

    /// 晴れの日の空（日の出 6 時・日の入り 18 時として）
    private static let clear: [(Double, UInt32)] = [(0, 0x0C1536), (4, 0x1A2250), (5.2, 0x5A4C78), (6, 0xB9808C), (7, 0x7FA3C9), (9, 0x4E93D3), (12, 0x3A84CF), (15, 0x4A8AC8), (16.6, 0x8E8FA8), (17.6, 0xC4836A), (18.3, 0x7C5478), (19.3, 0x2E2F5E), (21, 0x141D42), (24, 0x0B1230)]

    static func sky(_ h: Double, _ d: SkyDay) -> Color {
        let rise = max(2, min(10, d.rise)), set = max(rise + 4, min(22, d.set))
        let t = h < rise ? h / rise * 6 : h < set ? 6 + (h - rise) / (set - rise) * 12 : 18 + (h - set) / max(1, 24 - set) * 6
        var i = 0
        while i < clear.count - 2, clear[i + 1].0 <= t { i += 1 }
        let a = clear[i], b = clear[i + 1], f = min(1, max(0, (t - a.0) / (b.0 - a.0)))
        func ch(_ s: UInt32) -> Double { Double(a.1 >> s & 255) * (1 - f) + Double(b.1 >> s & 255) * f }
        var r = ch(16), g = ch(8), l = ch(0)
        // くもり・雨の時間は、灰色に寄せる
        let light = max(0, min(1, sin((t - 5.5) / 13 * .pi) * 1.6)), rain = min(1, d.at(h, \.rain) / 1.5)
        let cloudy = min(1, max(0, (d.at(h, \.cloud) - 45) / 55)) * 0.7, k = max(cloudy, rain * 0.92)
        let gr = (0x1A * (1 - light) + 0x6A * light) * (1 - rain * 0.28), gg = (0x24 * (1 - light) + 0x7F * light) * (1 - rain * 0.26), gl = (0x38 * (1 - light) + 0x94 * light) * (1 - rain * 0.22)
        r += (gr - r) * k; g += (gg - g) * k; l += (gl - l) * k
        return Color(red: r / 255, green: g / 255, blue: l / 255)
    }
}

struct SkyRoot: View {
    @Bindable var model: SkyModel

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            ZStack(alignment: .bottom) {
                if model.place == nil {
                    SkyStart(model: model)
                } else {
                    page(.today) { SkyToday(model: model, safe: safe) }
                    if model.mapSeen { page(.map) { SkyMapPage(model: model, maps: model.maps, safe: safe) } }
                    page(.week) { SkyWeek(model: model, safe: safe) }
                    if model.newsSeen { page(.news) { SkyTimeline(model: model, safe: safe) } }
                    SkyTabs(model: model).padding(.horizontal, 24).padding(.bottom, max(safe.bottom, 12) + 4)
                }
                if model.alone { closer.padding(.top, safe.top + 4) }
                if model.picking { SkyPlaces(model: model, safe: safe).transition(.move(edge: .bottom).combined(with: .opacity)) }
            }
            .frame(width: geo.size.width + safe.leading + safe.trailing, height: geo.size.height + safe.top + safe.bottom)
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.keyboard)
        .background(SkyLook.c(0x0B1230).ignoresSafeArea())
        .foregroundStyle(.white)
        .monospacedDigit()
        .animation(SkyLook.spring, value: model.picking)
        .onChange(of: model.tab) { _, t in
            model.maps.awake = t == .map && model.visible
            if t != .map { model.maps.playing = false }
        }
    }

    /// 出したことのある画面は、かくすだけにする（もどったときに、すぐ出る）
    @ViewBuilder private func page<V: View>(_ t: SkyModel.Tab, @ViewBuilder _ v: () -> V) -> some View {
        v().opacity(model.tab == t ? 1 : 0).allowsHitTesting(model.tab == t).accessibilityHidden(model.tab != t).animation(.easeOut(duration: 0.22), value: model.tab)
    }

    private var closer: some View {
        VStack {
            HStack {
                Spacer()
                Button { model.close?() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 44, height: 44).contentShape(Circle()) }
                    .glass(Circle(), interactive: true).accessibilityLabel("天気を閉じる")
            }
            Spacer()
        }.padding(.horizontal, 14)
    }
}

/// 下の3つのタブ
private struct SkyTabs: View {
    @Bindable var model: SkyModel
    private static let list: [(SkyModel.Tab, String, String)] = [(.today, "今日", "sun.max"), (.map, "地図", "map"), (.week, "週間", "calendar"), (.news, "情報", "list.bullet.below.rectangle")]
    var body: some View {
        if #available(iOS 26.0, *) {
            LensTabs(tabs: Self.list.map { LensTab(id: $0.0.rawValue, title: $0.1, symbol: $0.2) }, selected: model.tab.rawValue, tint: .white) { k in
                if let t = SkyModel.Tab(rawValue: k) { model.tab = t }
            }.frame(maxWidth: 372)
        } else {
            HStack(spacing: 4) {
                ForEach(Self.list, id: \.0) { t, n, s in
                    Button { model.tab = t } label: {
                        VStack(spacing: 2) { Image(systemName: s).font(.system(size: 17, weight: .semibold)); Text(n).font(.system(size: 11, weight: .semibold)) }
                            .frame(maxWidth: .infinity).frame(height: 52).background(model.tab == t ? Color.white.opacity(0.18) : .clear, in: Capsule()).contentShape(Capsule())
                    }.accessibilityAddTraits(model.tab == t ? .isSelected : [])
                }
            }.buttonStyle(.plain).padding(5).glass(Capsule()).frame(maxWidth: 372)
        }
    }
}

/// 場所がまだないとき
private struct SkyStart: View {
    @Bindable var model: SkyModel
    var body: some View {
        ZStack {
            LinearGradient(colors: [SkyLook.c(0x142A52), SkyLook.c(0x3A84CF)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 14) {
                Text("どこの天気を見ますか？").font(.system(size: 26, weight: .semibold))
                Text(model.denied ? "位置情報が使えません。iPhoneの設定で「ひび手帳」の位置情報をオンにするか、場所を探してください。" : "現在地は、天気を調べるときだけ使います。").font(.system(size: 15)).opacity(0.85).multilineTextAlignment(.center)
                if !model.denied { big("現在地を使う", "location.fill") { model.locate() } }
                big("場所を探す", "magnifyingglass") { model.picking = true }
            }.padding(.horizontal, 36)
        }
    }
    private func big(_ t: String, _ s: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Label(t, systemImage: s).font(.system(size: 17, weight: .semibold)).frame(maxWidth: 280, minHeight: 52).contentShape(Capsule()) }.buttonStyle(.plain).glass(Capsule(), interactive: true)
    }
}

// MARK: - 今日

private struct SkyToday: View {
    @Bindable var model: SkyModel
    let safe: EdgeInsets
    @State private var axis: Bool?
    @State private var slide: CGFloat = 0
    private let tick = UISelectionFeedbackGenerator()

    var body: some View {
        GeometryReader { g in
            let foot = max(safe.bottom, 12) + 4
            let low = g.size.height - foot - 62 - 184 // しまってあるときの板の上
            let top = safe.top + 78, step = (low - 26 - top) / 23
            ZStack(alignment: .topLeading) {
                if let d = model.shown {
                    SkyBand(day: d, top: top, step: step, now: model.day == 0 ? model.nowHour : nil).equatable()
                    SkyPointer(model: model, day: d, top: top, step: step, width: g.size.width)
                        .opacity(model.raised ? 0 : 1)
                    Color.clear.contentShape(Rectangle()).frame(height: low)
                        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                            if axis == nil, hypot(v.translation.width, v.translation.height) > 9 { axis = abs(v.translation.width) > abs(v.translation.height) * 1.3 }
                            if axis == false { move((v.location.y - top) / step) }
                            if axis == true { slide = v.translation.width }
                        }.onEnded { v in
                            if axis == nil { move((v.location.y - top) / step) }
                            if axis == true { let p = v.predictedEndTranslation.width; if p < -90 { turn(1) } else if p > 90 { turn(-1) } }
                            axis = nil
                            withAnimation(SkyLook.spring) { slide = 0 }
                        })
                        .accessibilityElement().accessibilityLabel("時刻").accessibilityValue("\(Int(model.hour))時 \(Int(d.at(model.hour, \.temp).rounded()))度")
                        .accessibilityAdjustableAction { a in move(model.hour + (a == .increment ? 1 : -1)) }
                } else { waiting }
                header(g.size.width)
                if let d = model.shown { SkyPanel(model: model, day: d, low: low, high: safe.top + 58, foot: foot, height: g.size.height) }
            }
            .offset(x: slide * 0.16)
        }
    }

    private func move(_ h: Double) {
        let n = min(23, max(0, h))
        if Int(n.rounded()) != Int(model.hour.rounded()) { tick.selectionChanged() }
        model.hour = n
    }
    private func turn(_ by: Int) {
        guard let c = model.cast?.days.count else { return }
        let n = min(c - 1, max(0, model.day + by))
        guard n != model.day else { return }
        withAnimation(.easeOut(duration: 0.28)) { model.day = n }
        tick.selectionChanged()
    }

    private func header(_ w: CGFloat) -> some View {
        HStack(alignment: .top) {
            Button { model.picking = true } label: {
                HStack(spacing: 5) {
                    if model.place?.here == true { Image(systemName: "location.fill").font(.system(size: 13, weight: .semibold)) }
                    Text(model.place?.name ?? "").font(.system(size: 21, weight: .semibold)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).opacity(0.7)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityLabel("場所：\(model.place?.name ?? "")。変える")
            Spacer(minLength: 8)
            if let d = model.shown {
                HStack(spacing: 2) {
                    arrow("chevron.left", "前の日", model.day > 0) { turn(-1) }
                    VStack(spacing: 0) {
                        Text(title(d)).font(.system(size: 15, weight: .semibold))
                        Text("最高 \(Int(d.high.rounded()))°　最低 \(Int(d.low.rounded()))°").font(.system(size: 13, weight: .medium)).opacity(0.9)
                    }.lineLimit(1).fixedSize().onTapGesture { withAnimation(.easeOut(duration: 0.28)) { model.toNow() } }
                    arrow("chevron.right", "次の日", model.day < (model.cast?.days.count ?? 1) - 1) { turn(1) }
                }.frame(minHeight: 44).padding(.trailing, model.alone ? 48 : 0)
            }
        }.buttonStyle(.plain).padding(.leading, 22).padding(.trailing, 10).padding(.top, safe.top + 4).frame(width: w).shadow(color: .black.opacity(0.25), radius: 6)
    }
    private func title(_ d: SkyDay) -> String {
        let s = SkyClock.split(d.date)
        return (model.day == 0 ? "今日 " : model.day == 1 ? "明日 " : "\(s.0)月") + "\(s.1)日（\(s.2)）"
    }
    private func arrow(_ s: String, _ l: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: s).font(.system(size: 14, weight: .bold)).frame(width: 32, height: 44).contentShape(Rectangle()) }.opacity(on ? 0.85 : 0.2).disabled(!on).accessibilityLabel(l)
    }

    private var waiting: some View {
        ZStack {
            LinearGradient(colors: [SkyLook.c(0x0C1536), SkyLook.c(0x3A84CF), SkyLook.c(0x0C1536)], startPoint: .top, endPoint: .bottom)
            SkyTrouble(model: model)
        }
    }
}

struct SkyTrouble: View {
    let model: SkyModel
    var body: some View {
        if let t = model.trouble {
            VStack(spacing: 14) {
                Text(t).font(.system(size: 17, weight: .semibold))
                Button { model.load(force: true) } label: { Text("もう一度").font(.system(size: 16, weight: .semibold)).padding(.horizontal, 26).frame(height: 48).contentShape(Capsule()) }.buttonStyle(.plain).glass(Capsule(), interactive: true)
            }
        } else { ProgressView().tint(.white).controlSize(.large) }
    }
}

/// 空の帯・雨の光・気温の線（日が変わったときだけ描き直す）
private struct SkyBand: View, Equatable {
    let day: SkyDay
    let top: CGFloat, step: CGFloat
    let now: Double?
    static func == (a: Self, b: Self) -> Bool { a.day.date == b.day.date && a.day.hours.first?.temp == b.day.hours.first?.temp && a.day.high == b.day.high && a.top == b.top && a.step == b.step && a.now.map { Int($0 * 6) } == b.now.map { Int($0 * 6) } }

    static func x(_ day: SkyDay, _ i: Int, _ w: CGFloat) -> CGFloat { x(day, day.smooth(i), w) }
    static func x(_ day: SkyDay, _ t: Double, _ w: CGFloat) -> CGFloat {
        let v = day.hours.indices.map { day.smooth($0) }, lo = v.min() ?? 0, hi = v.max() ?? 1, span = max(5, hi - lo)
        return w * (0.27 + 0.3 * CGFloat((t - (lo + hi) / 2) / span + 0.5))
    }

    var body: some View {
        Canvas { c, size in
            let w = size.width, y = { (h: Double) in top + CGFloat(h) * step }
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(stops: (0...23).map { .init(color: SkyLook.sky(Double($0), day), location: min(1, max(0, y(Double($0)) / size.height))) }), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            // 星（夜の時間・晴れているところ）
            for i in 0..<90 {
                let px = CGFloat((i * 151) % 397) / 397 * w, h = Double((i * 89) % 230) / 10, a = Double((i * 31) % 10) / 11
                guard h < day.rise - 1 || h > day.set + 1.2 else { continue }
                c.fill(Path(ellipseIn: CGRect(x: px, y: y(h), width: 1.5, height: 1.5)), with: .color(.white.opacity((0.25 + a * 0.6) * max(0, 1 - day.at(h, \.cloud) / 80))))
            }
            // 雨・雪：右から差す光
            let wet = day.hours.contains { $0.rain > 0.05 }
            if wet {
                for snow in [false, true] {
                    var p = Path()
                    p.move(to: CGPoint(x: w + 40, y: y(-1)))
                    for h in day.hours { p.addLine(to: CGPoint(x: h.snowy == snow && h.rain > 0.05 ? w - w * CGFloat(min(0.5, 0.16 + 0.16 * sqrt(h.rain))) : w + 40, y: y(Double(h.hour)))) }
                    p.addLine(to: CGPoint(x: w + 40, y: y(24)))
                    p.closeSubpath()
                    var g = c
                    g.addFilter(.blur(radius: 20))
                    g.fill(p, with: .linearGradient(Gradient(colors: [(snow ? SkyLook.c(0xE9E2FF) : SkyLook.c(0x4DA3FF)).opacity(0.12), (snow ? SkyLook.c(0xE9E2FF) : SkyLook.c(0x4DA3FF)).opacity(snow ? 0.5 : 0.85)]), startPoint: CGPoint(x: w * 0.5, y: 0), endPoint: CGPoint(x: w, y: 0)))
                }
            }
            // 時刻
            for h in stride(from: 0, through: 21, by: 3) {
                c.draw(Text("\(h)時").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.88)), at: CGPoint(x: 22, y: y(Double(h))), anchor: .leading)
            }
            // 気温の線
            let pts = day.hours.indices.map { CGPoint(x: Self.x(day, $0, w), y: y(Double(day.hours[$0].hour))) }
            let line = SkyCurve.through(pts, down: true)
            var s = c
            s.addFilter(.shadow(color: .black.opacity(0.22), radius: 5))
            s.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            func mark(_ h: Int, _ t: String, left: Bool) {
                guard pts.indices.contains(h) else { return }
                let p = pts[h]
                s.stroke(Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)), with: .color(.white), lineWidth: 2)
                s.draw(Text(t).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white), at: CGPoint(x: p.x + (left ? -13 : 14), y: p.y), anchor: left ? .trailing : .leading)
            }
            mark(day.lowAt, "最低 \(Int(day.low.rounded()))°", left: false)
            mark(day.highAt, "最高 \(Int(day.high.rounded()))°", left: Self.x(day, day.highAt, w) > w * 0.44)
            if let now {
                c.stroke(Path { $0.move(to: CGPoint(x: 0, y: y(now))); $0.addLine(to: CGPoint(x: 12, y: y(now))) }, with: .color(SkyLook.c(0xFFD27A)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
    }
}

enum SkyCurve {
    static func through(_ p: [CGPoint], down: Bool) -> Path {
        var o = Path()
        guard let f = p.first else { return o }
        o.move(to: f)
        for i in 1..<max(1, p.count) {
            let a = p[max(0, i - 2)], b = p[i - 1], q = p[i], d = p[min(p.count - 1, i + 1)]
            o.addCurve(to: q, control1: CGPoint(x: b.x + (q.x - a.x) / 6, y: b.y + (q.y - a.y) / 6), control2: CGPoint(x: q.x - (d.x - b.x) / 6, y: q.y - (d.y - b.y) / 6))
        }
        return o
    }
}

/// なぞっている時刻の線・点・大きな気温
private struct SkyPointer: View {
    let model: SkyModel
    let day: SkyDay
    let top: CGFloat, step: CGFloat, width: CGFloat

    var body: some View {
        let h = model.hour, y = top + CGFloat(h) * step, i = min(max(0, Int(h)), max(0, day.hours.count - 1)), f = h - Double(i)
        let a = SkyBand.x(day, i, width), b = SkyBand.x(day, min(i + 1, day.hours.count - 1), width), x = a + (b - a) * f
        let above = h > 11.5
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(0.6)).frame(width: width - 66, height: 0.8).offset(x: 66, y: y)
            Circle().fill(.white).frame(width: 15, height: 15).shadow(color: .black.opacity(0.3), radius: 4).offset(x: x - 7.5, y: y - 7.5)
            VStack(alignment: .trailing, spacing: -2) {
                Text("\(Int(day.at(h, \.temp).rounded()))°").font(.system(size: 78, weight: .thin)).tracking(-3).contentTransition(.numericText())
                Text(Self.say(model, day, h)).font(.system(size: 17, weight: .semibold)).multilineTextAlignment(.trailing).lineLimit(2).frame(width: width * 0.4, alignment: .trailing)
            }
            .shadow(color: .black.opacity(0.4), radius: 8)
            .frame(width: width - 22, height: 134, alignment: above ? .bottomTrailing : .topTrailing)
            .offset(y: above ? y - 140 : y + 2)
        }.allowsHitTesting(false)
    }

    /// 空もようを、ことばで
    static func say(_ m: SkyModel, _ d: SkyDay, _ h: Double) -> String {
        guard let o = d.near(h) else { return "" }
        let word = SkyWord.name(o.code)
        guard let all = m.cast?.hours, let i = all.firstIndex(where: { $0.id == o.id }) else { return word }
        let wet = { (x: SkyHour) in x.rain >= 0.2 }
        let kind = { (x: SkyHour) in x.snowy ? "雪" : "雨" }
        if wet(o) {
            if let n = all[(i + 1)...].prefix(6).firstIndex(where: { !wet($0) }) { return "\(o.rain >= 3 && !o.snowy ? "本降りの雨" : word)\n\(n - i)時間でやみます" }
            return o.rain >= 3 && !o.snowy ? "本降りの雨\n続きます" : "\(word)\n続きます"
        }
        if let n = all[(i + 1)...].prefix(6).firstIndex(where: wet) { return n - i <= 1 ? "まもなく\(kind(all[n]))" : "\(word)\n\(n - i)時間後に\(kind(all[n]))" }
        return word
    }
}

// MARK: くわしい数字の板

private struct SkyPanel: View {
    @Bindable var model: SkyModel
    let day: SkyDay
    let low: CGFloat, high: CGFloat, foot: CGFloat, height: CGFloat
    @State private var drag: CGFloat = 0
    @State private var atTop = true
    @State private var fromTop = false

    var body: some View {
        let y = min(low + 30, max(high, (model.raised ? high : low) + drag))
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Capsule().fill(.white.opacity(0.45)).frame(width: 38, height: 5).frame(height: 22)
                HStack(alignment: .firstTextBaseline) {
                    Text("\(clock) の天気").font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Text(chance).font(.system(size: 15, weight: .medium))
                }
            }.contentShape(Rectangle())
            .onTapGesture { withAnimation(SkyLook.spring) { model.raised.toggle() } }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint(model.raised ? "しまう" : "くわしい数字を開く")
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    GeometryReader { p in Color.clear.preference(key: SkyTopKey.self, value: p.frame(in: .named("skypanel")).minY) }.frame(height: 0)
                    cells
                    more.opacity(model.raised || drag < -30 ? 1 : 0)
                    Color.clear.frame(height: foot + 84)
                }
            }
            .scrollDisabled(!model.raised)
            .coordinateSpace(name: "skypanel")
            .onPreferenceChange(SkyTopKey.self) { v in let t = v > -4; if t != atTop { atTop = t } }
        }
        .padding(.horizontal, 20)
        .frame(height: height - high, alignment: .top)
        .background { ZStack { Rectangle().fill(.ultraThinMaterial); SkyLook.panel.opacity(model.raised ? 0.72 : 0.42) }.clipShape(shape).overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7)) }
        .clipShape(shape)
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 10)
        .offset(y: y)
        .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { v in
            if drag == 0 { fromTop = !model.raised || atTop || v.startLocation.y < 60 }
            guard fromTop else { return }
            let t = v.translation.height
            drag = model.raised ? max(0, t) : t
        }.onEnded { v in
            guard fromTop else { return }
            fromTop = false
            let p = v.predictedEndTranslation.height
            withAnimation(SkyLook.spring) { if model.raised { if p > 140 { model.raised = false } } else if p < -70 { model.raised = true }; drag = 0 }
        })
    }

    private var shape: UnevenRoundedRectangle { UnevenRoundedRectangle(topLeadingRadius: 36, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 36, style: .continuous) }
    private var clock: String { let m = Int((model.hour * 6).rounded()) * 10; return String(format: "%d:%02d", m / 60, m % 60) }
    private var h: Double { model.hour }
    private var now: SkyHour? { day.near(h) }
    private var chance: String { let c = Int((day.at(h, \.chance) / 10).rounded()) * 10; return "\(c)% で\(now?.snowy == true ? "雪" : "雨")" }

    private var cells: some View {
        let wind = day.at(h, \.wind), rain = day.at(h, \.rain), snowy = now?.snowy == true, snow = now?.snow ?? 0, dir = now?.angle ?? 0, press = day.at(h, \.press), next = day.at(h + 2, \.press), uv = day.at(h, \.uv)
        let big = model.raised
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: big ? 14 : 8) {
            cell("風速", String(format: wind < 10 ? "%.1f" : "%.0f", wind), "m/s", "\(SkyWord.dir(dir))の風", big, dir)
            if snowy { cell("雪の量", String(format: "%.1f", snow), "cm", snow >= 3 ? "強い雪" : "積もるかも", big) }
            else { cell("雨の量", rain < 0.05 ? "0" : String(format: "%.1f", rain), "mm", rain < 0.05 ? "降りません" : rain < 1 ? "弱い雨" : rain < 3 ? "ふつうの雨" : rain < 10 ? "やや強い雨" : rain < 20 ? "強い雨" : "激しい雨", big) }
            cell("体感", "\(Int(day.at(h, \.feel).rounded()))°", "", clothes(day.at(h, \.feel)), big)
            cell("湿度", "\(Int(day.at(h, \.humid).rounded()))", "%", "露点 \(Int(day.at(h, \.dew).rounded()))°", big)
            cell("気圧", "\(Int(press.rounded()))", "hPa", next < press - 1 ? "下がっています" : next > press + 1 ? "上がっています" : "安定", big)
            cell("紫外線", "\(Int(uv.rounded()))", "", uv < 1 ? "なし" : uv < 3 ? "弱い" : uv < 6 ? "中くらい" : uv < 8 ? "強い" : "とても強い", big)
        }.padding(.top, 8)
    }
    private func clothes(_ t: Double) -> String { t >= 25 ? "半そでで" : t >= 20 ? "長そで1枚で" : t >= 15 ? "薄い上着を" : t >= 9 ? "上着を" : t >= 3 ? "コートを" : "しっかり防寒を" }

    private func cell(_ k: String, _ v: String, _ u: String, _ note: String, _ big: Bool, _ dir: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(k).font(.system(size: 13, weight: .medium)).opacity(0.78)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if let dir { Image(systemName: "location.north.fill").font(.system(size: 13)).rotationEffect(.degrees(dir + 180)).accessibilityHidden(true) }
                Text(v).font(.system(size: 22, weight: .medium)) + Text(u).font(.system(size: 13, weight: .medium))
            }.lineLimit(1).minimumScaleFactor(0.8)
            if big { Text(note).font(.system(size: 13)).opacity(0.82).lineLimit(1).minimumScaleFactor(0.85) }
        }
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
        .overlay(alignment: .top) { if big { Rectangle().fill(.white.opacity(0.2)).frame(height: 0.5).offset(y: -7) } }
        .accessibilityElement(children: .combine)
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("最大瞬間風速", String(format: "%.0f m/s", day.at(h, \.gust))).padding(.top, 10)
            row("雲の量", "\(Int(day.at(h, \.cloud).rounded()))%")
            row("見通し", day.at(h, \.sight) >= 20000 ? "20 km 以上" : String(format: "%.0f km", day.at(h, \.sight) / 1000))
            if (now?.depth ?? 0) >= 0.01 { row("積もっている雪", "\(Int(((now?.depth ?? 0) * 100).rounded())) cm") }
            HStack(spacing: 16) {
                bars("風速の1日", day.hours.map(\.wind), 8) { _ in .white }
                bars("雨の1日", day.hours.map(\.rain), 4) { $0 > 0.05 ? SkyLook.rain : .white.opacity(0.4) }
            }.padding(.top, 12).overlay(alignment: .top) { line }
            title(model.day == 0 ? "今日のまとめ" : "この日のまとめ")
            row("最高 / 最低", "\(Int(day.high.rounded()))°（\(day.highAt)時） / \(Int(day.low.rounded()))°（\(day.lowAt)時）")
            if let p = before { row(model.day == 0 ? "きのうとの差" : "前の日との差", "\(diff(day.high - p.high)) / \(diff(day.low - p.low))") }
            row("雨の合計", String(format: day.rain < 10 ? "%.1f mm" : "%.0f mm", day.rain))
            if let w = day.hours.max(by: { $0.wind < $1.wind }) { row("いちばん強い風", String(format: "%.0f m/s（%d時）", w.wind, w.hour)) }
            row("日の出 / 日の入り", "\(SkyClock.hm(day.rise)) / \(SkyClock.hm(day.set))")
            if !model.brief.isEmpty, model.day == 0 {
                title("天気概況")
                Text(model.brief).font(.system(size: 15)).lineSpacing(5).opacity(0.94).fixedSize(horizontal: false, vertical: true)
                Text(model.briefFrom).font(.system(size: 13)).opacity(0.7).padding(.top, 8)
            }
            SkyCredit().padding(.top, 18)
        }
    }
    private var before: SkyDay? { model.day == 0 ? model.cast?.past : model.cast?.days[min(model.day, (model.cast?.days.count ?? 1)) - 1] }
    private func diff(_ d: Double) -> String { let n = Int(d.rounded()); return n > 0 ? "+\(n)°" : n < 0 ? "−\(-n)°" : "同じ" }
    private func title(_ t: String) -> some View { Text(t).font(.system(size: 18, weight: .semibold)).padding(.top, 24).padding(.bottom, 8) }
    private var line: some View { Rectangle().fill(.white.opacity(0.2)).frame(height: 0.5) }
    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).opacity(0.82); Spacer(); Text(v).fontWeight(.semibold) }.font(.system(size: 15)).frame(minHeight: 44).overlay(alignment: .top) { line }.accessibilityElement(children: .combine)
    }
    private func bars(_ t: String, _ v: [Double], _ least: Double, _ color: @escaping (Double) -> Color) -> some View {
        let top = max(least, v.max() ?? 1), at = Int(h.rounded())
        return VStack(alignment: .leading, spacing: 6) {
            Text(t).font(.system(size: 13)).opacity(0.8)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(v.enumerated()), id: \.offset) { i, x in RoundedRectangle(cornerRadius: 1.5).fill(color(x)).opacity(i == at ? 1 : 0.45).frame(height: max(2.5, 52 * x / top)) }
            }.frame(height: 52, alignment: .bottom)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
    }
}

struct SkyCredit: View {
    var body: some View { Text("予報：Open-Meteo　地図・概況：気象庁の情報を加工して表示").font(.system(size: 12)).opacity(0.6) }
}
private struct SkyTopKey: PreferenceKey { static let defaultValue: CGFloat = 0; static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() } }

// MARK: - 地図

private struct SkyMapPage: View {
    @Bindable var model: SkyModel
    @Bindable var maps: SkyMaps
    let safe: EdgeInsets
    @State private var told = false

    var body: some View {
        ZStack(alignment: .bottom) {
            SkyMapView(maps: maps, start: model.place?.spot ?? CLLocationCoordinate2D(latitude: 35.68, longitude: 139.76), layer: maps.layer, frame: maps.frame, index: maps.spot, storms: maps.storms.count + (maps.stormSeen ? 1000 : 0), moves: maps.moves, awake: maps.awake)
            VStack(spacing: 0) {
                chips.padding(.top, safe.top + 2)
                HStack(alignment: .top) {
                    legend
                    Spacer()
                    VStack(spacing: 10) {
                        tool("location.fill", "この場所へもどる") { maps.center = model.place?.spot; if model.place?.here == true { model.locate() } }
                        tool("arrow.clockwise", "新しくする") { Task { await maps.load(force: true) } }
                    }
                }.padding(.horizontal, 14).padding(.top, 10)
                Spacer()
            }
            foot.padding(.horizontal, 12).padding(.bottom, max(safe.bottom, 12) + 4 + 62 + 10)
        }
        .onChange(of: maps.busy) { _, b in // 「今日」で選んだ時刻のまま、地図へ
            guard !b, !told, !maps.list.isEmpty else { return }
            told = true
            if model.day > 0 || abs(model.hour - model.nowHour) > 0.6, let d = picked { maps.jump(to: d) }
        }
        .onChange(of: model.tab) { _, t in if t == .map, abs(model.hour - model.nowHour) > 0.6 || model.day > 0, let d = picked { maps.jump(to: d) } }
    }

    private var picked: Date? {
        guard let d = model.shown else { return nil }
        let p = d.date.split(separator: "-").compactMap { Int($0) }
        var c = Calendar(identifier: .gregorian); c.timeZone = model.zone
        return p.count == 3 ? c.date(from: DateComponents(year: p[0], month: p[1], day: p[2])).map { $0.addingTimeInterval(model.hour * 3600) } : nil
    }

    private var chips: some View {
        ScrollViewReader { r in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SkyLayer.allCases) { l in
                        let on = maps.layer == l
                        Button { UISelectionFeedbackGenerator().selectionChanged(); maps.layer = l } label: {
                            HStack(spacing: 6) { Image(systemName: l.symbol).font(.system(size: 14, weight: .semibold)); Text(l.name).font(.system(size: 15, weight: .semibold)) }
                                .foregroundStyle(on ? SkyLook.c(0x0B1626) : .white).padding(.horizontal, 15).frame(height: 44)
                                .background { if on { Capsule().fill(.white.opacity(0.94)) } }.contentShape(Capsule())
                        }.buttonStyle(.plain).glass(Capsule(), interactive: true).id(l.id).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }.padding(.horizontal, 14).padding(.vertical, 3).padding(.trailing, model.alone ? 50 : 0)
            }.scrollClipDisabled()
            .onChange(of: maps.layer) { _, l in withAnimation { r.scrollTo(l.id, anchor: .center) } }
        }.environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var legend: some View {
        let l = maps.layer.legend
        if !l.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(l.enumerated()), id: \.offset) { _, x in
                    if x.1.count == 1 {
                        HStack(spacing: 7) { RoundedRectangle(cornerRadius: 3).fill(SkyLook.c(x.1[0])).frame(width: 13, height: 13); Text(x.0) }
                    } else {
                        HStack(spacing: 6) {
                            Text(x.0).frame(minWidth: l.count > 1 ? 40 : 0, alignment: .leading)
                            if l.count == 1 { Text(x.2) }
                            HStack(spacing: 0) { ForEach(x.1, id: \.self) { SkyLook.c($0) } }.frame(width: CGFloat(x.1.count) * (l.count > 1 ? 13 : 11), height: 9).clipShape(Capsule())
                            if l.count == 1 { Text(x.3) }
                        }
                    }
                }
            }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 9).background(SkyLook.panel.opacity(0.66), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityElement(children: .combine)
        }
    }

    private func tool(_ s: String, _ l: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: s).font(.system(size: 16, weight: .semibold)).frame(width: 46, height: 46).contentShape(Circle()) }.buttonStyle(.plain).glass(Circle(), interactive: true).environment(\.colorScheme, .dark).accessibilityLabel(l)
    }

    @ViewBuilder private var foot: some View {
        VStack(alignment: .leading, spacing: 8) {
            if maps.layer == .storm { stormy }
            else if let f = maps.frame {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 8) {
                            Text(when(f.at)).font(.system(size: 20, weight: .semibold)).contentTransition(.numericText())
                            Text(tag(f)).font(.system(size: 12, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 3).background(f.ahead ? SkyLook.c(0x3F93FF, 0.7) : .white.opacity(0.2), in: Capsule())
                        }
                        Text("\(maps.layer.name)　\(maps.layer.source)").font(.system(size: 12)).opacity(0.72)
                    }
                    Spacer()
                    if maps.busy { ProgressView().tint(.white) }
                    Button { maps.playing.toggle() } label: { Image(systemName: maps.playing ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .semibold)).frame(width: 46, height: 46).background(.white.opacity(0.16), in: Circle()).contentShape(Circle()) }.buttonStyle(.plain).accessibilityLabel(maps.playing ? "止める" : "動かす")
                }
                SkySlider(maps: maps)
            } else if maps.trouble {
                HStack { Text("読み込めませんでした").font(.system(size: 16, weight: .semibold)); Spacer(); Button("もう一度") { Task { await maps.load(force: true) } }.font(.system(size: 15, weight: .semibold)).frame(minHeight: 44) }
            } else { HStack { Text(maps.layer.name).font(.system(size: 17, weight: .semibold)); Spacer(); ProgressView().tint(.white) }.frame(minHeight: 46) }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background { ZStack { Rectangle().fill(.ultraThinMaterial); SkyLook.panel.opacity(0.5) }.clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 0.7)) }
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var stormy: some View {
        if !maps.stormSeen { HStack { Text("台風").font(.system(size: 17, weight: .semibold)); Spacer(); if maps.trouble { Button("もう一度") { Task { await maps.load(force: true) } }.frame(minHeight: 44) } else { ProgressView().tint(.white) } }.frame(minHeight: 46) }
        else if maps.storms.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("いま、台風はありません").font(.system(size: 18, weight: .semibold))
                Text(maps.frame.map { "\(when($0.at)) の衛星　気象庁" } ?? "気象庁").font(.system(size: 13)).opacity(0.75)
            }.frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        } else {
            ForEach(maps.storms) { s in
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.name).font(.system(size: 18, weight: .semibold))
                    Text([s.scale, s.press.isEmpty ? "" : "\(s.press) hPa", s.wind.isEmpty ? "" : "最大風速 \(s.wind) m/s", s.gust.isEmpty ? "" : "瞬間 \(s.gust) m/s"].filter { !$0.isEmpty }.joined(separator: "　")).font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("黄色：強風域　赤：暴風域　点線の円：予報円　気象庁").font(.system(size: 12)).opacity(0.72)
        }
    }

    private func when(_ d: Date) -> String {
        let z = TimeZone(identifier: "Asia/Tokyo") ?? .current, p = SkyClock.parts(d, z), same = SkyClock.date(d, z) == SkyClock.date(Date(), z)
        return (same ? "" : "\(p.day ?? 0)日（\(SkyClock.week[(p.weekday ?? 1) - 1])） ") + String(format: "%d:%02d", p.hour ?? 0, p.minute ?? 0)
    }
    private func tag(_ f: SkyFrame) -> String { f.ahead ? "予想" : maps.now[maps.layer] == maps.spot ? "現在" : "これまで" }
}

/// 時刻のつまみ：白＝これまで、青＝予想
private struct SkySlider: View {
    @Bindable var maps: SkyMaps
    var body: some View {
        let n = max(1, maps.list.count), at = maps.spot, now = maps.now[maps.layer] ?? 0
        GeometryReader { g in
            let step = n > 1 ? (g.size.width - 16) / CGFloat(n - 1) : 0
            ZStack(alignment: .leading) {
                Canvas { c, s in
                    for i in 0..<n {
                        let x = 8 + CGFloat(i) * step, tall: CGFloat = i == now ? 22 : 12
                        c.fill(Path(roundedRect: CGRect(x: x - 1.2, y: (s.height - tall) / 2, width: 2.4, height: tall), cornerRadius: 1.2), with: .color(i == now ? SkyLook.c(0xFFD27A) : i > now ? SkyLook.c(0x6DB7FF, 0.75) : .white.opacity(0.42)))
                    }
                }
                Capsule().fill(.white).frame(width: 7, height: 32).shadow(color: .black.opacity(0.4), radius: 4).offset(x: 8 + CGFloat(at) * step - 3.5)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                guard step > 0 else { return }
                maps.playing = false
                let i = min(n - 1, max(0, Int(((v.location.x - 8) / step).rounded())))
                if i != maps.spot { maps.index[maps.layer] = i; UISelectionFeedbackGenerator().selectionChanged() }
            })
        }
        .frame(height: 40)
        .accessibilityElement().accessibilityLabel("時刻").accessibilityAdjustableAction { a in maps.index[maps.layer] = min(n - 1, max(0, at + (a == .increment ? 1 : -1))) }
    }
}

// MARK: - 週間

private struct SkyWeek: View {
    @Bindable var model: SkyModel
    let safe: EdgeInsets
    @State private var seen: Int?
    private static let cell: CGFloat = 50

    var body: some View {
        ZStack {
            LinearGradient(colors: [SkyLook.c(0x10244A), SkyLook.c(0x1B3D6B), SkyLook.c(0x0F2140)], startPoint: .top, endPoint: .bottom)
            if let f = model.cast { list(f) } else { SkyTrouble(model: model) }
        }
    }

    private func list(_ f: SkyForecast) -> some View {
        let lo = f.days.map(\.low).min() ?? 0, hi = f.days.map(\.high).max() ?? 1, at = f.days.firstIndex { $0.id == seen } ?? 0
        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("週間").font(.system(size: 30, weight: .semibold))
                    Text(model.place?.name ?? "").font(.system(size: 16, weight: .medium)).opacity(0.8)
                }.padding(.horizontal, 22).padding(.top, safe.top + 8)
                if f.days.indices.contains(at) { // 帯の、いま左に見えている日
                    let d = f.days[at], s = SkyClock.split(d.date)
                    HStack { Text("\(s.0)月\(s.1)日（\(s.2)）\(at == 0 ? "　今日" : at == 1 ? "　明日" : "")").font(.system(size: 17, weight: .semibold)); Spacer(); Text("1時間ごと").font(.system(size: 13)).opacity(0.75) }.padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 8)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) { ForEach(f.days) { d in SkyStrip(day: d, lo: lo, hi: hi, cell: Self.cell, from: d.id == f.days[0].id ? Int(model.nowHour) : 0) { h in open(f, d, h) } } }.scrollTargetLayout()
                }
                .scrollPosition(id: $seen, anchor: .leading)
                .frame(height: SkyStrip.tall)
                .background(Color.black.opacity(0.14))
                VStack(spacing: 0) {
                    ForEach(Array(f.days.enumerated()), id: \.element.id) { i, d in row(d, i, i == at, lo, hi) }
                }.padding(.horizontal, 14).padding(.top, 10)
                if !model.brief.isEmpty {
                    Text("天気概況").font(.system(size: 18, weight: .semibold)).padding(.top, 26).padding(.horizontal, 22)
                    Text(model.brief).font(.system(size: 15)).lineSpacing(5).opacity(0.94).padding(.horizontal, 22).padding(.top, 8)
                    Text(model.briefFrom).font(.system(size: 13)).opacity(0.7).padding(.horizontal, 22).padding(.top, 8)
                }
                SkyCredit().padding(.horizontal, 22).padding(.top, 20)
                Color.clear.frame(height: max(safe.bottom, 12) + 96)
            }
        }
    }

    private func open(_ f: SkyForecast, _ d: SkyDay, _ h: Int) {
        model.day = f.days.firstIndex { $0.id == d.id } ?? 0
        model.hour = Double(h)
        withAnimation(SkyLook.spring) { model.tab = .today }
    }

    private func row(_ d: SkyDay, _ i: Int, _ on: Bool, _ lo: Double, _ hi: Double) -> some View {
        let s = SkyClock.split(d.date), span = max(1, hi - lo)
        return Button { withAnimation(SkyLook.spring) { seen = d.id } } label: {
            HStack(spacing: 8) {
                Text(i == 0 ? "今日" : "\(s.1)（\(s.2)）").font(.system(size: 17, weight: .medium)).foregroundStyle(s.3 == 0 ? SkyLook.c(0xFFB3A8) : s.3 == 6 ? SkyLook.c(0xA9D0FF) : .white).lineLimit(1).minimumScaleFactor(0.8).frame(width: 78, alignment: .leading)
                SkyIcon(code: d.code, day: true, size: 20).frame(width: 30)
                Text(d.chance >= 10 ? "\(Int((d.chance / 10).rounded()) * 10)%" : "").font(.system(size: 14, weight: .medium)).foregroundStyle(SkyLook.rain).lineLimit(1).frame(width: 46, alignment: .trailing)
                Text("\(Int(d.low.rounded()))°").font(.system(size: 17)).opacity(0.72).frame(width: 40, alignment: .trailing)
                GeometryReader { g in
                    let a = g.size.width * (d.low - lo) / span, b = g.size.width * (d.high - lo) / span
                    ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.14)); Capsule().fill(LinearGradient(colors: [SkyLook.c(0x8FD0FF), SkyLook.c(0xFFD27A)], startPoint: UnitPoint(x: -a / max(1, b - a), y: 0.5), endPoint: UnitPoint(x: (g.size.width - a) / max(1, b - a), y: 0.5))).frame(width: max(8, b - a)).offset(x: a) }
                }.frame(height: 5)
                Text("\(Int(d.high.rounded()))°").font(.system(size: 17, weight: .medium)).frame(width: 40, alignment: .trailing)
            }.padding(.horizontal, 10).frame(height: 48).background(on ? Color.white.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("1時間ごとの帯を、この日へ動かす")
    }
}

/// 1日ぶんの、1時間ごとの帯
private struct SkyStrip: View {
    static let tall: CGFloat = 232
    let day: SkyDay
    let lo: Double, hi: Double
    let cell: CGFloat
    let from: Int
    let open: (Int) -> Void

    private var hours: [SkyHour] { Array(day.hours.dropFirst(min(from, max(0, day.hours.count - 1)))) }

    var body: some View {
        let h = hours
        ZStack(alignment: .topLeading) {
            // 夜は少し暗く、日の変わり目に線
            Canvas { c, s in
                for (i, x) in h.enumerated() {
                    let X = CGFloat(i) * cell
                    if !x.day { c.fill(Path(CGRect(x: X, y: 0, width: cell, height: s.height)), with: .color(.black.opacity(0.16))) }
                    if x.rain > 0.05 { let t = min(34, 6 + CGFloat(sqrt(x.rain)) * 11); c.fill(Path(roundedRect: CGRect(x: X + cell / 2 - 7, y: 176 - t, width: 14, height: t), cornerRadius: 4), with: .color((x.snowy ? SkyLook.c(0xE4D4FF) : SkyLook.c(0x4DA3FF)).opacity(0.85))) }
                }
                if from == 0 { c.fill(Path(CGRect(x: 0, y: 0, width: 1, height: s.height)), with: .color(.white.opacity(0.4))) }
                let p = h.enumerated().map { CGPoint(x: CGFloat($0.offset) * cell + cell / 2, y: 128 - CGFloat(($0.element.temp - lo) / max(1, hi - lo)) * 34) }
                var line = SkyCurve.through(p, down: false)
                if let a = p.first, let z = p.last { line.move(to: a); line.addLine(to: CGPoint(x: a.x - cell / 2, y: a.y)); line.move(to: z); line.addLine(to: CGPoint(x: z.x + cell / 2, y: z.y)) }
                c.stroke(line, with: .linearGradient(Gradient(colors: [SkyLook.c(0xFFD27A), SkyLook.c(0x8FD0FF)]), startPoint: CGPoint(x: 0, y: 92), endPoint: CGPoint(x: 0, y: 130)), lineWidth: 2.4)
                for (i, q) in p.enumerated() { c.draw(Text("\(Int(h[i].temp.rounded()))°").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white), at: CGPoint(x: q.x, y: q.y - 14)) }
            }
            HStack(spacing: 0) {
                ForEach(h) { x in
                    Button { open(x.hour) } label: {
                        VStack(spacing: 0) {
                            Text("\(x.hour)時").font(.system(size: 13, weight: .medium)).opacity(0.85).frame(height: 28, alignment: .bottom)
                            SkyIcon(code: x.code, day: x.day, size: 21).frame(height: 34)
                            Spacer(minLength: 0)
                            Text(x.rain > 0.05 ? String(format: "%.1f", x.rain) : x.chance >= 10 ? "\(Int((x.chance / 10).rounded()) * 10)%" : " ").font(.system(size: 12, weight: .medium)).foregroundStyle(x.rain > 0.05 ? SkyLook.rain : .white.opacity(0.65)).frame(height: 16)
                            HStack(spacing: 2) { Image(systemName: "location.north.fill").font(.system(size: 9)).rotationEffect(.degrees(x.angle + 180)); Text("\(Int(x.wind.rounded()))").font(.system(size: 13, weight: .medium)) }.opacity(0.9).frame(height: 28)
                        }.padding(.bottom, 6).frame(width: cell, height: Self.tall).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityLabel("\(x.hour)時 \(SkyWord.name(x.code)) \(Int(x.temp.rounded()))度 雨 \(String(format: "%.1f", x.rain))ミリ 風 \(Int(x.wind.rounded()))メートル")
                }
            }
        }.frame(width: CGFloat(h.count) * cell, height: Self.tall)
    }
}

struct SkyIcon: View {
    let code: Int
    var day = true
    var size: CGFloat = 20
    var body: some View {
        Image(systemName: SkyWord.icon(code, day: day)).symbolRenderingMode(.palette).foregroundStyle(a, b).font(.system(size: size)).accessibilityLabel(SkyWord.name(code))
    }
    private var a: Color { code <= 1 ? (day ? SkyLook.c(0xFFC94D) : SkyLook.c(0xF1E6C4)) : SkyLook.c(0xE8EDF3) }
    private var b: Color { code <= 2 ? (day ? SkyLook.c(0xFFC94D) : SkyLook.c(0xF1E6C4)) : code >= 95 ? SkyLook.c(0xFFD65A) : (71...77).contains(code) || code == 85 || code == 86 ? .white : SkyLook.rain }
}

// MARK: - 場所をえらぶ

private struct SkyPlaces: View {
    @Bindable var model: SkyModel
    let safe: EdgeInsets
    @State private var finder = SkyFinder()
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("場所").font(.system(size: 28, weight: .semibold))
                Spacer()
                Button { typing = false; model.picking = false } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 44, height: 44).contentShape(Circle()) }.buttonStyle(.plain).glass(Circle(), interactive: true).accessibilityLabel("とじる")
            }.padding(.top, safe.top + 6)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").opacity(0.7)
                TextField("", text: $finder.text, prompt: Text("市区町村や駅の名前").foregroundStyle(.white.opacity(0.6))).focused($typing).submitLabel(.search).autocorrectionDisabled()
                if !finder.text.isEmpty { Button { finder.text = "" } label: { Image(systemName: "xmark.circle.fill").opacity(0.7).frame(width: 40, height: 48) }.buttonStyle(.plain).accessibilityLabel("消す") }
            }.font(.system(size: 17)).padding(.leading, 16).padding(.trailing, 6).frame(height: 50).background(.white.opacity(0.13), in: Capsule()).padding(.vertical, 12)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    if finder.text.isEmpty {
                        if let h = model.here { line(h) } else {
                            Button { model.locate(); if !model.denied { model.picking = false } } label: { name("現在地", model.denied ? "iPhoneの設定で、位置情報をオンにしてください" : "位置情報を使います", "location.fill", false) }
                        }
                        ForEach(model.places) { p in line(p) }
                        if model.places.isEmpty { Text("上の欄から、ほかの場所を足せます").font(.system(size: 14)).opacity(0.7).padding(.top, 18) }
                    } else {
                        ForEach(Array(finder.hits.enumerated()), id: \.offset) { _, h in
                            Button { Task { if let p = await finder.resolve(h) { typing = false; model.add(p); model.picking = false; finder.text = "" } } } label: { name(h.title, h.subtitle, "mappin", false) }
                        }
                        if finder.none { Text("見つかりませんでした").font(.system(size: 15)).opacity(0.75).padding(.top, 20) }
                    }
                }.buttonStyle(.plain)
                Color.clear.frame(height: safe.bottom + 40)
            }.scrollDismissesKeyboard(.immediately)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ZStack { Rectangle().fill(.ultraThinMaterial); SkyLook.panel.opacity(0.78) } }
        .environment(\.colorScheme, .dark)
    }

    private func line(_ p: SkyPlace) -> some View {
        HStack(spacing: 0) {
            Button { model.pick(p); model.picking = false } label: { name(p.name, p.here ? "現在地" : "", p.here ? "location.fill" : "mappin", model.place?.id == p.id) }
            if !p.here { Button { withAnimation(SkyLook.spring) { model.remove(p) } } label: { Image(systemName: "trash").font(.system(size: 15)).opacity(0.7).frame(width: 44, height: 56).contentShape(Rectangle()) }.accessibilityLabel("\(p.name)を消す") }
        }
    }
    private func name(_ t: String, _ s: String, _ i: String, _ on: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: i).font(.system(size: 15, weight: .semibold)).frame(width: 22).opacity(0.8)
            VStack(alignment: .leading, spacing: 1) { Text(t).font(.system(size: 17, weight: .medium)); if !s.isEmpty { Text(s).font(.system(size: 13)).opacity(0.7).lineLimit(1) } }
            Spacer(minLength: 0)
            if on { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)) }
        }.frame(minHeight: 58).contentShape(Rectangle()).overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.14)).frame(height: 0.5) }
    }
}

@MainActor @Observable
private final class SkyFinder: NSObject, MKLocalSearchCompleterDelegate {
    var text = "" { didSet { none = false; if text.isEmpty { hits = []; tool.cancel() } else { tool.queryFragment = text } } }
    var hits: [MKLocalSearchCompletion] = []
    var none = false
    @ObservationIgnored private let tool = MKLocalSearchCompleter()
    override init() { super.init(); tool.delegate = self; tool.resultTypes = [.address, .pointOfInterest]; tool.pointOfInterestFilter = MKPointOfInterestFilter(including: [.publicTransport, .airport, .park, .nationalPark, .beach]) }
    nonisolated func completerDidUpdateResults(_ c: MKLocalSearchCompleter) { MainActor.assumeIsolated { hits = text.isEmpty ? [] : tool.results; none = hits.isEmpty && !text.isEmpty } }
    nonisolated func completer(_ c: MKLocalSearchCompleter, didFailWithError e: Error) { MainActor.assumeIsolated { hits = []; none = !text.isEmpty } }
    func resolve(_ h: MKLocalSearchCompletion) async -> SkyPlace? {
        guard let i = try? await MKLocalSearch(request: MKLocalSearch.Request(completion: h)).start().mapItems.first else { none = true; return nil }
        let c = i.placemark.coordinate
        return SkyPlace(name: h.title, lat: (c.latitude * 1000).rounded() / 1000, lon: (c.longitude * 1000).rounded() / 1000)
    }
}

// MARK: - 入り口

@MainActor
enum SkyHost {
    private(set) static weak var model: SkyModel?
    /// ひび手帳の側の場所（最初に使う）
    static var seed: SkyPlace?
    /// 開いたボタンの場所（自分で閉じるとき、そこへしまう）
    static var from: CGRect?
    static var told: ((SkyPlace) -> Void)? { didSet { model?.told = told } }
    static func make() -> UIViewController {
        let m = SkyModel()
        m.told = told
        if let seed { m.seed(seed) }
        model = m
        let h = UIHostingController(rootView: SkyRoot(model: m))
        h.view.backgroundColor = UIColor(red: 0.04, green: 0.07, blue: 0.19, alpha: 1)
        h.overrideUserInterfaceStyle = .dark
        return h
    }
    static func quit() { model?.show(false); model = nil; SkyTiles.forget() }
}
