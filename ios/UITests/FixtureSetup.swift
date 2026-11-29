import XCTest

/// make fixture の最後に1回だけ流す（scripts/fixture.sh）: 写真のフルアクセスをアプリの中の許可ダイアログで与える。
/// iOS 26 のシミュレータでは simctl privacy grant photos が TCC に「許可」と書いても、アプリからは未決定に見える
/// （PHPhotoLibrary の readWrite はダイアログを通したときだけ許可になる）ため。許可済みなら何もしない
final class FixtureSetup: KakeraUITestCase {
    func testAllowPhotos() throws {
        launch(date: Fixture.day)
        XCTAssertTrue(text("06:40").waitForExistence(timeout: 60))
        let ask = app.buttons["allowTimelinePhotos"]
        if ask.waitForExistence(timeout: 10) {
            ask.tap()
            sleep(3)
            shot("1-dialog", prefix: "fixture")
            let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            if let shots { try? sb.debugDescription.write(to: shots.appendingPathComponent("fixture-sb-tree.txt"), atomically: true, encoding: .utf8) }
        }
        XCTAssertTrue(photo("08:05").waitForExistence(timeout: 20), "写真が並ぶ（フルアクセス）")
    }
}
