import XCTest

/// make fixture の最後に1回だけ流す（scripts/fixture.sh）: 写真のフルアクセスをアプリの中の許可ダイアログで与える。
/// iOS 26 のシミュレータでは simctl privacy grant photos が TCC に「許可」と書いても、アプリからは未決定・拒否に見える
/// （PHPhotoLibrary の readWrite はダイアログを通したときだけ許可になる）。fixture.sh は写真の許可を reset してからこれを流す
final class FixtureSetup: KakeraUITestCase {
    override class var shotPrefix: String { "fixture" }

    func testAllowPhotos() throws {
        launch(date: Fixture.day)
        XCTAssertTrue(text("06:40").waitForExistence(timeout: 60))
        allowPhotosIfAsked(timeout: 10)
        let ok = photo("08:05").waitForExistence(timeout: 20)
        if !ok { shot("photos-failed") }
        XCTAssertTrue(ok, "写真が並ぶ（フルアクセス）")
    }
}
