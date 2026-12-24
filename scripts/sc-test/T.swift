import XCTest
final class SC: XCTestCase {
    let sc = XCUIApplication(bundleIdentifier: "com.apple.shortcuts"), hibi = XCUIApplication(bundleIdentifier: "jp.weakestandstrongest.hibi")
    func shot(_ n: String) { try? XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.5)?.write(to: URL(fileURLWithPath: "/tmp/sc/\(n).jpg")) }
    func say(_ s: String) { print("TEST \(s)") }
    func labels(_ a: XCUIApplication) -> String { (a.buttons.allElementsBoundByIndex.prefix(40).map(\.label) + a.staticTexts.allElementsBoundByIndex.prefix(40).map(\.label)).joined(separator: "|") }
    func testShortcuts() {
        continueAfterFailure = true
        for (i, name) in ["音楽アプリを開く", "yoiを開く", "音楽アプリを開く"].enumerated() {
            sc.activate(); sleep(4)
            for _ in 0..<4 { for l in ["続ける", "Continue", "今はしない"] where sc.buttons[l].firstMatch.exists { sc.buttons[l].firstMatch.tap(); sleep(2) } }
            shot("\(i)a-shortcuts")
            var b = sc.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            if !b.exists { let h = sc.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "ひび手帳", "Hibi")).firstMatch; if h.exists { h.tap(); sleep(3); shot("\(i)b-hibi") } else { say("no hibi: \(labels(sc))") } }
            b = sc.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            say("\(name) listed=\(b.exists)"); guard b.exists else { say(labels(sc)); continue }
            b.tap(); sleep(i == 0 ? 12 : 7); say("\(name) hibi front=\(hibi.state == .runningForeground)"); shot("\(i)c-after")
            say("in hibi: \(labels(hibi).prefix(700))")
        }
    }
}
