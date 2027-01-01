import SwiftUI
@main struct A: App { var body: some Scene { WindowGroup { V() } } }
struct V: View {
    @State private var leap: WaLeap?
    @State private var leapOn = false
    var body: some View {
        ZStack { Color(red: 0.1, green: 0.25, blue: 0.3); if let leap { WaLeapView(leap: leap, on: leapOn).id(leap.side).transition(.identity) } }
            .frame(height: 236).frame(maxHeight: .infinity).background(.black)
            .task { while true { try? await Task.sleep(for: .seconds(2)); add(330); try? await Task.sleep(for: .seconds(0.3)); add(350); try? await Task.sleep(for: .seconds(0.7)); leapOn = false; try? await Task.sleep(for: .seconds(0.65)); leap = nil } }
    }
    func add(_ x: CGFloat) { leap = WaLeap(side: 1, sum: (leap?.sum ?? 0) + 10, taps: (leap?.taps ?? []) + [.init(at: CGPoint(x: x, y: 130))]); leapOn = true }
}
