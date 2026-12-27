import SwiftUI
import UIKit

/// ひび手帳の「光」の見た目。空の色は、ひび手帳のページ（index.html の hkSky）が時刻から決めて送ってくる。
/// ミュージック・yoi はこの空を背景に描き、Jam・Gyoukai はページに同じ空と色を入れる。
@MainActor
@Observable
final class HibiSky {
    static let shared = HibiSky()

    struct Sky: Equatable {
        var top: Color, mid: Color, low: Color, sun: Color
        var sunAlpha: Double
    }

    /// 「光」を使っているか（いままで・モノクロでは false で、どの画面も元の色のまま）
    private(set) var on = false
    private(set) var dark = true
    /// いまの明るさに合わせた空と、いつも暗い画面（ミュージック）用の空
    private(set) var day: Sky?
    private(set) var night = Sky(top: Color(red: 0.03, green: 0.05, blue: 0.13), mid: Color(red: 0.07, green: 0.12, blue: 0.23), low: Color(red: 0.1, green: 0.13, blue: 0.2), sun: Color(red: 0.43, green: 0.55, blue: 0.75), sunAlpha: 0.3)
    /// 太陽（月）の場所（画面の幅・高さに対する割合）
    private(set) var sun = UnitPoint(x: 0.8, y: 0.14)

    func set(on: Bool, dark: Bool, day: Sky?, night: Sky?, sun: UnitPoint) {
        if self.on != on { self.on = on }
        if self.dark != dark { self.dark = dark }
        if self.day != day { self.day = day }
        if let night, self.night != night { self.night = night }
        if self.sun != sun { self.sun = sun }
    }

    /// 4つの色の文字（rgb(…) ×3 と rgba(…)）から
    static func sky(_ list: [String]) -> Sky? {
        guard list.count == 4, let a = Color.hibi(list[0]), let b = Color.hibi(list[1]), let c = Color.hibi(list[2]), let s = Color.hibi(list[3]) else { return nil }
        let nums = list[3].components(separatedBy: CharacterSet(charactersIn: "(,) ")).compactMap { Double($0) }
        return Sky(top: a, mid: b, low: c, sun: s, sunAlpha: nums.count >= 4 ? min(1, max(0, nums[3])) : 0.3)
    }
}

/// 時刻で色が変わる空。上から下へ、だんだん地の色（黒・白）になる
struct HibiSkyView: View {
    var dark = true

    var body: some View {
        HibiSkyPaint(dark: dark)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 空の絵だけ（渡された大きさいっぱいに描く）
struct HibiSkyPaint: View {
    var dark = true
    private var look: HibiSky { HibiSky.shared }

    var body: some View {
        let base: Color = dark ? .black : .white
        let sky = dark || look.day == nil ? look.night : look.day!
        GeometryReader { geo in
            ZStack {
                LinearGradient(stops: [.init(color: sky.top, location: 0), .init(color: sky.mid, location: 0.22), .init(color: sky.low, location: 0.45), .init(color: base, location: 0.74), .init(color: base, location: 1)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [sky.sun.opacity(sky.sunAlpha), sky.sun.opacity(0)], center: look.sun, startRadius: 0, endRadius: 250)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}
