
extension DriveController {
    var testMap: MKMapView? { map }
    func testTune(_ k: String) {
        switch k {
        case "open": openTune()
        case "full": tune.full()
        default: withAnimation { tune.tab = DriveMusicState.Tab(rawValue: k) }; tune.moved()
        }
    }
    /// 板の上・板の外の指が、どこへ届くか
    func testHits() -> String {
        func at(_ y: CGFloat) -> String { view.hitTest(CGPoint(x: 210, y: y), with: nil).map { v in tuneBox.map { v.isDescendant(of: $0) } == true ? "tune" : v.isDescendant(of: map) ? "map" : String(describing: type(of: v)) } ?? "nil" }
        return "\(tune.frame) in=\(at(tune.frame.midY)) out=\(at(tune.frame.minY - 60))"
    }
}
