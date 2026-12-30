import XCTest

final class MoonUITests: XCTestCase {
    let app = XCUIApplication(); static var n = 10
    func say(_ s: String) { let u = URL(fileURLWithPath: "/tmp/moon/log.txt"), old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""; try? (old + s + "\n").write(to: u, atomically: true, encoding: .utf8) }
    func state() -> [String] { ((try? String(contentsOfFile: "/tmp/moon/state.txt", encoding: .utf8)) ?? "").split(separator: " ").map(String.init) }
    var far: Double { Double(state().first ?? "0") ?? 0 }
    func shot(_ name: String) { Self.n += 1; try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/moon/\(Self.n)-\(name).png")) }
    func tell(_ s: String) { say("\(s) :: \(state().joined(separator: " "))") }
    /// つまむ：広げる・せばめるの前後と、そのあと数秒たっても大きさが残るか
    func pinch(_ name: String, _ e: XCUIElement) {
        tell("\(name) before"); let a = far
        e.pinch(withScale: 0.35, velocity: -1.2); usleep(400_000); let b = far; tell("\(name) out"); shot("\(name)-out")
        sleep(4); let c = far; tell("\(name) out later")
        e.pinch(withScale: 2.6, velocity: 1.8); usleep(400_000); let d = far; tell("\(name) in"); sleep(3); tell("\(name) in later")
        say("RESULT \(name) out x\(String(format: "%.2f", b / a)) kept x\(String(format: "%.2f", c / max(1, b))) in x\(String(format: "%.2f", d / c))")
    }
    func testPinch() {
        continueAfterFailure = true
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "-hibi.drive.notiles", "YES"]; app.launch(); sleep(14)
        let map = app.maps.firstMatch; say("map \(map.exists) \(map.exists ? "\(map.frame)" : "")")
        say("buttons \(app.buttons.allElementsBoundByIndex.prefix(24).map(\.label))")
        let pad = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'PAD'")).firstMatch; say("pad \(pad.exists) \(pad.exists ? "\(pad.frame) hit \(pad.isHittable)" : "")"); let e: XCUIElement = pad.exists ? pad : map.exists ? map : app
        pinch("flat", e)
        let back = app.buttons["もとの大きさに戻す"]; say("back button \(back.exists)"); if back.exists { back.tap(); sleep(3); tell("reset"); shot("reset"); say("back gone \(!back.exists)") }
        let d3 = app.buttons.matching(NSPredicate(format: "label CONTAINS '3D'")).firstMatch; say("d3 \(d3.exists) \(d3.exists ? d3.label : "")"); if d3.exists { d3.tap(); sleep(6); shot("d3"); pinch("d3", e) }
        pinch("again", e)
        let a = e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)); a.press(forDuration: 0.05, thenDragTo: e.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4))); sleep(3); tell("panned (free)"); shot("panned")
        say("DONE")
    }
}
