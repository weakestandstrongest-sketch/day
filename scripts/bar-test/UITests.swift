import XCTest

final class BarUITests: XCTestCase {
    let app = XCUIApplication()
    func p(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
    func test1() {
        continueAfterFailure = true; app.launch(); sleep(5)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/mu/a-rest.png"))
        for y in [CGFloat(131), 261, 471] {
            p(150, y).press(forDuration: 0.6, thenDragTo: p(270, y), withVelocity: 60, thenHoldForDuration: 0.8); sleep(1)
        }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/mu/z-end.png"))
        app.terminate()
    }
}
