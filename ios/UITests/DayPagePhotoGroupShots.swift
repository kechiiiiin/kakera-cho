import XCTest

/// きょうの一覧の写真の「まとまり」（2026-11-29「写真をもっと大きく・横幅いっぱい・同じ時間と場所の写真はまとめ、
/// 枚数に応じてサイズ調整」）を実画面で通す。make fixture の擬似写真の 2026-11-08 に 1・2・3・4・6枚のまとまりがある。
/// その日を -kakeraDate で開き、それぞれの大きさ・番号・「+2」の重なりを目で見る。
/// スクリーンショットは TEST_RUNNER_KAKERA_SHOTS に photos2-*.png で書く
final class DayPagePhotoGroupShots: KakeraUITestCase {
    override class var shotPrefix: String { "photos2" }

    override func setUp() {
        super.setUp()
        launch(date: Fixture.photoGroupDay)
    }

    func testPhotoGroups() throws {
        allowPhotosIfAsked()
        XCTAssertTrue(waitFor(30) { self.photo("09:00").exists }, "写真が並ぶ")
        // 1枚のまとまりは幅いっぱい（画面の幅の8割より広い）
        XCTAssertGreaterThan(photo("09:00").frame.width, app.frame.width * 0.8, "1枚は幅いっぱい")
        sleep(1)
        shot("1-top-g1")

        // 2枚のまとまり（正方形を横に）
        scrollToShow(photo("10:00"))
        sleep(1)
        shot("2-g2-pair")

        // 3枚のまとまり（左に大きい1枚＋右に2枚）
        scrollToShow(photo("11:00"))
        sleep(1)
        shot("3-g3-triple")

        // 4枚のまとまり（2×2）
        scrollToShow(photo("12:00"))
        sleep(1)
        shot("4-g4-quad")

        // 6枚のまとまり（2×2・4枚目に「+2」）
        scrollToShow(photo("13:00"))
        sleep(1)
        shot("5-g6-six-plus2")

        // 押すと全画面（まとまりの最初の1枚から）
        photo("09:00").tap()
        XCTAssertTrue(app.staticTexts["photoViewerIndex"].waitForExistence(timeout: 10))
        sleep(1)
        shot("6-viewer")
        app.buttons["closeViewer"].tap()

        // きょうの地図まで送って、まとまりごとに1つの番号になっているか見る
        for _ in 0..<10 { app.swipeUp() }
        sleep(1)
        shot("7-map")
    }
}
