import SwiftUI

/// ページの読み込みの進み具合：時計のすぐ下に、左から伸びる細いガラスの棒。読み終わると右端まで伸びて消える
struct LoadBar: View {
    let tab: BrowserTab
    @State private var shown = false
    @State private var amount: CGFloat = 0
    static let height: CGFloat = 7

    var body: some View {
        GeometryReader { g in
            if shown {
                Color.clear
                    .frame(width: max(28, g.size.width * amount), height: Self.height)
                    // 真っ黒・真っ白のページの上でも形がわかるように、うっすら色とふちをつける
                    .background(Color.primary.opacity(0.24), in: Capsule())
                    .glass(Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.5))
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
                    try? await Task.sleep(for: .milliseconds(120))
                    if Task.isCancelled { return }
                    amount = 0.06
                }
                withAnimation(.easeOut(duration: 0.2)) { shown = true }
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
