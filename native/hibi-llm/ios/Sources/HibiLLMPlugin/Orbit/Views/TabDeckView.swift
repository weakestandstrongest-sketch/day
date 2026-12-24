import SwiftUI

/// タブの写真（まだないものは、サイトの印と名前）
struct TabPicture: View {
    @Environment(AppModel.self) private var app
    let tab: BrowserTab

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(.systemBackground)
                if tab.isBlank {
                    HomePicture(space: app.tabs.currentSpace)
                        .padding(.bottom, 34)
                } else if let image = tab.thumbnail {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                } else {
                    VStack(spacing: 14) {
                        SiteIcon(url: tab.url, size: 72)
                        Text(tab.displayTitle).font(.title3.weight(.semibold)).multilineTextAlignment(.center).lineLimit(3)
                        Text(URLParser.displayHost(tab.url)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(30)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }
}

/// タブの一覧：カードを左右に送り、上へはじくと閉じる。上でスペースを切り替える。
struct TabDeckView: View {
    @Environment(AppModel.self) private var app
    let size: CGSize
    @State private var index = 0
    @State private var slide: CGFloat = 0
    @State private var throwUp: CGFloat = 0
    /// true なら左右、false なら上下に動かしている
    @State private var sideways: Bool?

    static let scale: CGFloat = 0.64

    var body: some View {
        let list = app.tabs.currentSpaceTabs
        let step = size.width * 0.62
        ZStack {
            Color.black.opacity(0.001)
                .onTapGesture { app.showDeck = false }

            ForEach(Array(list.enumerated()), id: \.element.id) { i, tab in
                let d = CGFloat(i - index) + slide / step
                if abs(d) < 3.2 { card(tab, i, d, step) }
            }

            VStack {
                SpaceChips()
                Spacer()
            }
            .padding(.top, 64)
        }
        .contentShape(Rectangle())
        .gesture(drag(list, step))
        .onAppear { index = list.firstIndex { $0.id == app.tabs.current?.id } ?? 0 }
        .onChange(of: app.tabs.currentSpaceID) { sync() }
        .onChange(of: app.tabs.tabs.map(\.id)) { withAnimation(BrowserView.spring) { index = min(index, max(0, app.tabs.currentSpaceTabs.count - 1)) } }
    }

    private func sync() {
        index = app.tabs.currentSpaceTabs.firstIndex { $0.id == app.tabs.current?.id } ?? 0
    }

    private func card(_ tab: BrowserTab, _ i: Int, _ d: CGFloat, _ step: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 44, style: .continuous)
        let s = Self.scale - min(0.08, abs(d) * 0.03)
        // 左に送ったカードは重なって残る
        let x = d < 0 ? d * step * 0.62 : d * step
        let y = i == index ? min(0, throwUp) : 0
        return TabPicture(tab: tab)
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.35), radius: 24, x: -6, y: 10)
            .scaleEffect(s)
            .frame(width: size.width * s, height: size.height * s)
            .overlay(alignment: .top) {
                HStack(spacing: 8) {
                    if tab.isBlank { Image(systemName: "sparkles").font(.footnote) } else { SiteIcon(url: tab.url, size: 24) }
                    Text(tab.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if tab.isPinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary) }
                }
                .offset(y: -36)
                .opacity(abs(d) > 0.6 ? 0 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if i == index {
                    Button { close(tab) } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).frame(width: 34, height: 34).glass(Circle())
                            .frame(width: 48, height: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("タブを閉じる")
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if i == index {
                    Haptic.tap()
                    app.tabs.select(tab)
                    app.showDeck = false
                } else {
                    withAnimation(BrowserView.spring) { index = i }
                }
            }
            .contextMenu {
                if !tab.isPrivate {
                    Button { app.tabs.togglePin(tab) } label: { Label(tab.isPinned ? "ピン留めを外す" : "ピン留め", systemImage: tab.isPinned ? "pin.slash" : "pin") }
                }
                Button(role: .destructive) { close(tab) } label: { Label("閉じる", systemImage: "xmark") }
                Button(role: .destructive) { app.tabs.closeAll(in: tab.spaceID) } label: { Label("ピン留め以外を全部閉じる", systemImage: "xmark.square") }
            }
            .offset(x: x, y: y + 16)
            .opacity(i == index ? 1 + Double(min(0, throwUp)) / 600 : 1)
            .zIndex(Double(i))
            .accessibilityLabel(tab.displayTitle)
    }

    private func close(_ tab: BrowserTab) {
        Haptic.tap()
        withAnimation(BrowserView.spring) {
            throwUp = 0
            app.tabs.close(tab)
        }
    }

    private func drag(_ list: [BrowserTab], _ step: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                let x = value.translation.width, y = value.translation.height
                if sideways == nil { sideways = abs(x) > abs(y) }
                if sideways == true {
                    let edge = (index == 0 && x > 0) || (index >= list.count - 1 && x < 0)
                    slide = edge ? x * 0.3 : x
                } else {
                    throwUp = y
                }
            }
            .onEnded { value in
                defer { sideways = nil }
                if sideways == true {
                    let moved = -(value.predictedEndTranslation.width * 0.55 + value.translation.width * 0.45) / step
                    let next = min(max(0, index + Int(moved.rounded())), max(0, list.count - 1))
                    if next != index { Haptic.tick() }
                    withAnimation(BrowserView.spring) { index = next; slide = 0 }
                } else if throwUp < -110 || value.predictedEndTranslation.height < -340, list.indices.contains(index) {
                    let tab = list[index]
                    Haptic.tap()
                    withAnimation(.easeIn(duration: 0.16)) { throwUp = -size.height * 0.8 } completion: {
                        throwUp = 0
                        withAnimation(BrowserView.spring) { app.tabs.close(tab) }
                    }
                } else if value.translation.height > 90 {
                    withAnimation(BrowserView.spring) { throwUp = 0 }
                    app.showDeck = false
                } else {
                    withAnimation(BrowserView.spring) { throwUp = 0 }
                }
            }
    }
}

/// スペースの切り替え（パーソナル・仕事・プライベート）
struct SpaceChips: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(app.tabs.spaces + [BrowserSpace.privateSpace]) { space in
                    let on = space.id == app.tabs.currentSpaceID
                    Button {
                        Haptic.tick()
                        withAnimation(BrowserView.spring) { app.tabs.switchSpace(to: space.id) }
                    } label: {
                        Label(space.name, systemImage: space.icon)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? Color(.systemBackground) : Color.primary)
                            .padding(.horizontal, 15)
                            .frame(height: 42)
                            .background { if on { Capsule().fill(Color.primary) } }
                            .modifier(GlassWhen(on: !on))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .frame(minWidth: UIScreen.main.bounds.width)
        }
    }
}

private struct GlassWhen: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content.glass(Capsule()) } else { content } }
}
