import SwiftUI

/// ページの読み込みの進み具合：時計のすぐ下で、まん中から左右に伸びる細いガラスの棒。読み終わると端まで伸びて消える
struct LoadBar: View {
    let tab: BrowserTab
    @State private var shown = false
    @State private var amount: CGFloat = 0
    @State private var tint: Color?
    static let height: CGFloat = 7

    var body: some View {
        GeometryReader { g in
            if shown {
                Color.clear
                    .frame(width: max(14, g.size.width * amount), height: Self.height)
                    // 真っ黒・真っ白のページの上でも形がわかるように、うっすら色とふちをつける
                    .background(tint ?? Color.primary.opacity(0.24), in: Capsule())
                    .glass(Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.5))
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
                    .accessibilityElement()
                    .accessibilityLabel("読み込み中")
                    .accessibilityValue("\(Int(amount * 100))%")
            }
        }
        .frame(height: Self.height)
        .padding(.horizontal, 8)
        .allowsHitTesting(false)
        .onChange(of: tab.progress) { _, p in
            // 途中で別のページへ移って進み具合が戻ったときも、棒は縮めない
            guard shown, tab.isLoading else { return }
            withAnimation(.smooth(duration: 0.5)) { amount = max(amount, CGFloat(p)) }
        }
        .task(id: tab.isLoading) {
            if tab.isLoading {
                // すぐ終わる読み込みでは出さない（ちらつかないように）
                if !shown {
                    // 引っ張って読み込み直したときは、しずくがここへ来るのを待って、点から伸ばす
                    let pulled = tab.pull.flying
                    tint = pulled ? tab.pull.tint : tab.pageTint
                    try? await Task.sleep(for: .milliseconds(pulled ? 260 : 120))
                    if Task.isCancelled { return }
                    amount = pulled ? 0.02 : 0.06
                }
                withAnimation(.easeOut(duration: tab.pull.flying ? 0.05 : 0.2)) { shown = true }
                withAnimation(.smooth(duration: 0.5)) { amount = max(0.1, CGFloat(tab.progress)) }
                // 返事を待っているあいだも止まって見えないように、7割までは少しずつ進める
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(400))
                    if Task.isCancelled { return }
                    if amount < 0.7 { withAnimation(.linear(duration: 0.4)) { amount += (0.7 - amount) * 0.05 } }
                }
            } else if shown {
                withAnimation(.smooth(duration: 0.3)) { amount = 1 }
                try? await Task.sleep(for: .milliseconds(380))
                if Task.isCancelled { return }
                withAnimation(.easeOut(duration: 0.3)) { shown = false }
            }
        }
    }
}
