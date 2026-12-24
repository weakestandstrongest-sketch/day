import XCTest
final class SC: XCTestCase {
    let sc = XCUIApplication(bundleIdentifier: "com.apple.shortcuts"), hibi = XCUIApplication(bundleIdentifier: "jp.weakestandstrongest.hibi"), sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    func shot(_ n: String) { try? XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.5)?.write(to: URL(fileURLWithPath: "/tmp/sc/\(n).jpg")) }
    func say(_ s: String) { print("TEST \(s)") }
    func find(_ s: String) -> XCUIElement { sc.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }
    func test1Links() {
        continueAfterFailure = true
        for (i, k) in ["yoi", "music", "yoi"].enumerated() {
            if i == 0 { hibi.terminate() }
            DispatchQueue.main.async { XCUIDevice.shared.system.open(URL(string: "jp.weakestandstrongest.hibi://open/\(k)")!) }; sleep(3)
            for l in ["開く", "Open"] where sb.buttons[l].exists { sb.buttons[l].tap(); break }
            sleep(i == 0 ? 12 : 6); say("link \(k) front=\(hibi.state == .runningForeground)"); shot("l\(i)-\(k)")
        }
    }
    func test2Shortcuts() {
        continueAfterFailure = true
        for (i, name) in ["今日の予定", "音楽アプリ", "yoi", "音楽アプリ"].enumerated() {
            sc.terminate(); sc.launch(); sleep(4)
            let h = sc.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "ひび手帳", "Hibi")).firstMatch; if h.exists { h.tap(); sleep(2) }
            let b = find(name); say("\(name) listed=\(b.exists)"); guard b.exists else { continue }
            b.tap(); sleep(9); say("\(name) hibi front=\(hibi.state == .runningForeground)"); shot("s\(i)-after")
        }
    }
}
