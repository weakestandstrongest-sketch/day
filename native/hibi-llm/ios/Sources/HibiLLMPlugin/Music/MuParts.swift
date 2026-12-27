import CoreImage
import SwiftUI
import UIKit
import AVKit

/// どの画面を見ているか
@MainActor
@Observable
final class MuNav {
    enum Tab: Int, CaseIterable {
        case home, explore, library, search
        var label: String { ["ホーム", "見つける", "ライブラリ", "検索"][rawValue] }
        var symbol: String { ["house.fill", "square.grid.2x2.fill", "music.note.square.stack.fill", "magnifyingglass"][rawValue] }
    }
    var tab = Tab.home
    var paths: [Tab: [MuRoute]] = [:]
    /// 下へ読み進めているあいだ、バーを小さくする
    var small = false
    var showAccount = false
    /// 再生画面の中で、下へ引いて閉じるのを止める（レコードの水面をなぞるとき）
    var hold = false

    func go(_ route: MuRoute) { paths[tab, default: []].append(route); small = false }
    func binding(_ tab: Tab) -> Binding<[MuRoute]> { Binding { self.paths[tab] ?? [] } set: { self.paths[tab] = $0 } }
}

/// 画面の地：「光」では時刻の空、ふだんは黒
struct MuGround: View {
    var body: some View { if HibiSky.shared.on { HibiSkyView() } else { Color.black.ignoresSafeArea() } }
}

/// 時計の下に、流れてきた文字が重ならないようにする地。「光」では、うしろと同じ空をもう一度描いて、つなぎ目を見せない
struct MuVeil: View {
    var body: some View {
        if HibiSky.shared.on {
            Color.clear.overlay(alignment: .top) {
                HibiSkyPaint().frame(width: UIScreen.main.bounds.width, height: UIScreen.main.bounds.height)
            }
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.6), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        } else {
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.8), location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }
}

enum MuLook {
    /// ひび手帳の「光」では、色は曲の絵だけにして、印や文字は白に
    @MainActor static var accent: Color { HibiSky.shared.on ? .white : Color(red: 1, green: 0.27, blue: 0.36) }
    /// accent の上にのせる文字
    @MainActor static var ink: Color { HibiSky.shared.on ? .black : .white }
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.86)
    static let edge: CGFloat = 20
    /// 下に浮かぶバーの分
    static let foot: CGFloat = 150
}

// MARK: 絵

@MainActor
final class MuImages {
    static let shared = MuImages()
    private let cache = NSCache<NSURL, UIImage>()
    private var running: [URL: Task<UIImage?, Never>] = [:]
    init() { cache.countLimit = 260 }

    /// 画面ににじませるための、先にぼかしておいた小さな絵（そのつどぼかすと重い）
    private let softs = NSCache<NSURL, UIImage>()
    func readySoft(_ url: URL?) -> UIImage? { url.flatMap { softs.object(forKey: $0 as NSURL) } }
    func soft(_ url: URL) async -> UIImage? {
        if let hit = readySoft(url) { return hit }
        guard let image = await load(url) else { return nil }
        let made = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            let box = CGRect(x: 0, y: 0, width: 120, height: 120)
            let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
            let small = UIGraphicsImageRenderer(size: box.size, format: format).image { _ in image.draw(in: box) }
            guard let input = CIImage(image: small) else { return nil }
            let out = input.clampedToExtent().applyingGaussianBlur(sigma: 14).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.5]).cropped(to: box)
            return CIContext().createCGImage(out, from: box).map { UIImage(cgImage: $0) }
        }.value
        if let made { softs.setObject(made, forKey: url as NSURL) }
        return made
    }

    func ready(_ url: URL?) -> UIImage? { url.flatMap { cache.object(forKey: $0 as NSURL) } }
    func load(_ url: URL) async -> UIImage? {
        if let hit = ready(url) { return hit }
        if let task = running[url] { return await task.value }
        let task = Task<UIImage?, Never> {
            guard let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data) else { return nil }
            return await image.byPreparingForDisplay() ?? image
        }
        running[url] = task
        let image = await task.value
        running[url] = nil
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }
}

/// ジャケット（読み込むまでは薄い地に音符）
struct MuArt: View {
    let url: URL?
    var round = false
    var symbol = true
    @State private var image: UIImage?

    var body: some View {
        Color.white.opacity(0.07)
            .overlay {
                if let shown = image ?? MuImages.shared.ready(url) {
                    Image(uiImage: shown).resizable().scaledToFill()
                } else if symbol {
                    Image(systemName: round ? "music.mic" : "music.note").font(.title2).foregroundStyle(.white.opacity(0.22))
                }
            }
            .clipped()
            .task(id: url) {
                image = MuImages.shared.ready(url)
                guard image == nil, let url else { return }
                let got = await MuImages.shared.load(url)
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { image = got } }
            }
            .accessibilityHidden(true)
    }
}

/// ジャケットの色を画面いっぱいににじませた背景
struct MuBackdrop: View {
    let item: MuItem?
    var dim = 0.42
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let image {
                    Image(uiImage: image).resizable().interpolation(.high).scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .id(image).transition(.opacity)
                }
                Color.black.opacity(dim)
            }
        }
        .task(id: item?.art) {
            guard let url = item?.art(160) else { return }
            let got = await MuImages.shared.soft(url)
            if !Task.isCancelled { withAnimation(image == nil ? .easeOut(duration: 0.25) : .easeInOut(duration: 0.8)) { image = got } }
        }
        .clipped()
        .ignoresSafeArea()
        .allowsHitTesting(false) // 絵は枠より大きいので、触れるようにすると外側のボタンまでふさぐ
        .accessibilityHidden(true)
    }
}

// MARK: 小さな部品

/// 高く評価した曲の印（名前の前に出す、小さな ♥）
struct MuHeart: View {
    @Environment(MuPlayer.self) private var player
    let item: MuItem
    var body: some View {
        if item.kind == "song", player.isFavorite(item) {
            Image(systemName: "heart.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(red: 1, green: 0.62, blue: 0.7)).accessibilityLabel("高く評価した曲").transition(.scale.combined(with: .opacity))
        }
    }
}

struct MuExplicit: View { var body: some View { Image(systemName: "e.square.fill").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("露骨な表現") } }

/// 丸いガラスのボタン
struct MuCircle: View {
    let symbol: String
    let label: String
    var size: CGFloat = 40
    var on = false
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Image(systemName: symbol).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(on ? MuLook.accent : .white)
                .frame(width: size, height: size).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(Circle(), interactive: true)
        .accessibilityLabel(label)
    }
}

struct MuPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).opacity(configuration.isPressed ? 0.8 : 1).animation(.snappy(duration: 0.18), value: configuration.isPressed) }
}

/// 曲・アルバムなどのメニュー
struct MuMenu: View {
    @Environment(MuPlayer.self) private var player
    @Environment(MuNav.self) private var nav
    let item: MuItem
    var inPlayer = false
    /// 自分のプレイリストの中の曲だけ：そこから外す
    var remove: (() -> Void)?

    var body: some View {
        if item.kind == "song" {
            if !inPlayer {
                Button("次に再生", systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(item) }
                Button("キューの最後に追加", systemImage: "text.line.last.and.arrowtriangle.forward") { player.playLast(item) }
            }
            Button("ラジオを始める", systemImage: "dot.radiowaves.left.and.right") { player.radio(item) }
            Button("プレイリストに追加", systemImage: "text.badge.plus") { player.adding = item }
        } else if !item.playlist.isEmpty {
            Button("再生", systemImage: "play") { player.play(list: item) }
            Button("シャッフル", systemImage: "shuffle") { player.play(list: item, shuffle: true) }
        }
        if item.kind != "mix" {
            let on = player.isFavorite(item)
            Button(item.kind == "song" ? (on ? "高評価を取り消す" : "高く評価") : on ? "お気に入りから外す" : "お気に入りに追加", systemImage: item.kind == "song" ? (on ? "heart.slash" : "heart") : on ? "star.slash" : "star") { Haptic.tap(); player.toggleFavorite(item) }
        }
        Divider()
        if let album = item.album { Button("アルバムを開く", systemImage: "square.stack") { open(MuItem(kind: "album", id: album.id, title: album.name)) } }
        ForEach(item.artists.filter { !$0.id.isEmpty && item.kind != "artist" }, id: \.id) { a in
            Button(a.name.isEmpty ? "アーティストを開く" : a.name, systemImage: "music.mic") { open(MuItem(kind: "artist", id: a.id, title: a.name)) }
        }
        if let url = item.share { ShareLink(item: url) { Label("共有", systemImage: "square.and.arrow.up") } }
        if let remove { Divider(); Button("このプレイリストから外す", systemImage: "minus.circle", role: .destructive) { Haptic.tap(); remove() } }
    }

    private func open(_ to: MuItem) { withAnimation(MuLook.spring) { player.showPlayer = false }; nav.go(.item(to)) }
}

/// 曲の1行
struct MuRow: View {
    @Environment(MuPlayer.self) private var player
    let item: MuItem
    var number: Int?
    var menu = true
    var remove: (() -> Void)?
    let action: () -> Void

    var body: some View {
        let now = player.current?.id == item.id && item.kind == "song"
        HStack(spacing: 12) {
            Button { Haptic.tap(); action() } label: {
                HStack(spacing: 12) {
                    if let number {
                        ZStack { if now { wave } else { Text("\(number)").foregroundStyle(.secondary).monospacedDigit() } }.frame(width: 26)
                    } else {
                        MuArt(url: item.art(160), round: item.kind == "artist")
                            .overlay { if now { Color.black.opacity(0.5); wave } }
                            .frame(width: item.wide ? 88 : 50, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: item.kind == "artist" ? 25 : 8, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).lineLimit(1).foregroundStyle(now ? MuLook.accent : .white)
                        HStack(spacing: 4) { MuHeart(item: item); if item.explicit { MuExplicit() }; Text(item.line).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(MuPress())
            if item.kind != "song" { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
            else if menu {
                Menu { MuMenu(item: item, remove: remove) } label: { Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 36, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("\(item.title) のメニュー")
            }
        }
        .frame(minHeight: 58)
        .opacity(item.gone == true ? 0.35 : 1)
        .disabled(item.gone == true)
        .contextMenu { MuMenu(item: item, remove: remove) }
    }

    private var wave: some View { Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: player.playing).foregroundStyle(MuLook.accent).accessibilityLabel("再生中") }
}

/// 横に並ぶカード
struct MuCard: View {
    let item: MuItem
    var width: CGFloat = 158
    var body: some View {
        let round = item.kind == "artist"
        VStack(alignment: round ? .center : .leading, spacing: 3) {
            MuArt(url: item.art(400), round: round)
                .frame(width: item.wide ? width * 1.6 : width, height: item.wide ? width * 0.9 : width)
                .clipShape(RoundedRectangle(cornerRadius: round ? width / 2 : 12, style: .continuous))
                .padding(.bottom, 4)
            Text(item.title).font(.subheadline.weight(.medium)).lineLimit(1)
            HStack(spacing: 4) { MuHeart(item: item); if item.explicit { MuExplicit() }; Text(item.sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(width: item.wide ? width * 1.6 : width)
        .contentShape(Rectangle())
    }
}

/// 大きなカード（トップピック）：下のほうがジャケットの色でぼける
struct MuBigCard: View {
    let item: MuItem
    let width: CGFloat
    var body: some View {
        MuArt(url: item.art(720), round: item.kind == "artist")
            .frame(width: width, height: width * 1.28)
            .overlay(alignment: .bottom) {
                VStack(spacing: 3) {
                    Text(item.title).font(.headline).lineLimit(2)
                    Text(item.sub).font(.footnote).opacity(0.75).lineLimit(2)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14).padding(.top, 44).padding(.bottom, 16)
                .frame(maxWidth: .infinity)
                .background { Rectangle().fill(.ultraThinMaterial).mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.45)], startPoint: .top, endPoint: .bottom)) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.08)))
    }
}

/// AirPlay・スピーカー選び（iPhone の部品）
struct MuRoutes: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView(); v.tintColor = .white.withAlphaComponent(0.75); v.activeTintColor = .white; v.prioritizesVideoDevices = false; return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}
