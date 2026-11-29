import XCTest

/// 1日のページ段階2（写真）を実画面で通す。fixture の主な日（11/27・写真3枚＋別の日 11/20 の1枚）を -kakeraDate で開く。
/// 写真の許可は Kakera-Fixture では済んでいる。make shots-photos は許可を取り消してから回すので、そのときは理由の案内から許可する。
/// 外した印はテストの前後で取る（足した写真の印は起動引数 -kakeraResetPhotoAdds で毎回空から）。
/// 下の帯からの「写真を足す」（外した写真を戻す・別の日の写真を足す）は 2026-11-29 に道を外したのでここでは触らない。
/// スクリーンショットは TEST_RUNNER_KAKERA_SHOTS に stage2-*.png で書く
final class DayPagePhotoShots: KakeraUITestCase {
    override class var shotPrefix: String { "stage2" }

    override func setUp() {
        super.setUp()
        clearHidden(Fixture.day)
        launch(date: Fixture.day)
    }

    override func tearDown() {
        clearHidden(Fixture.day)
        super.tearDown()
    }

    func testPhotos() throws {
        XCTAssertTrue(text("06:40").waitForExistence(timeout: 60))

        // 権限（取り消してあるときだけ）: 理由を出してから求める。許可の前もかけら・場所は出ている
        allowPhotosIfAsked(timeout: 5, shotName: "1-ask")
        XCTAssertTrue(photo("08:05").waitForExistence(timeout: 20))
        sleep(2)
        shot("2-list")

        // 撮影時刻の位置: 12:30:40 の写真は 12:30 のかけらより前（同じ分は 写真→かけら）、12:30 より後の 15:05 より前
        let p1230 = photo("12:30")
        scrollToShow(p1230)
        let lunch = text("昼ごはん")
        XCTAssertTrue(lunch.exists)
        XCTAssertLessThan(p1230.frame.minY, lunch.frame.minY)
        shot("3-same-minute")

        // 拡大して左右で送る・閉じる
        p1230.tap()
        XCTAssertTrue(app.staticTexts["photoViewerIndex"].waitForExistence(timeout: 10))
        sleep(1)
        shot("4-viewer")
        XCTAssertEqual(app.staticTexts["photoViewerIndex"].label, "2 / 3")
        app.swipeLeft()
        XCTAssertTrue(waitFor { self.app.staticTexts["photoViewerIndex"].label == "3 / 3" })
        app.buttons["closeViewer"].tap()
        XCTAssertTrue(waitFor { !self.app.staticTexts["photoViewerIndex"].exists })

        // × で外す（17:20）。戻す道（下の帯の「写真を足す」）は 2026-11-29 に外した（書く画面からは入れない機能のため今は戻せない）
        let p1720 = photo("17:20")
        scrollToShow(p1720)
        let x = app.buttons["delete-photo-" + (p1720.identifier.replacingOccurrences(of: "photoThumb-", with: ""))]
        XCTAssertTrue(x.exists)
        x.tap()
        XCTAssertTrue(waitFor { !self.photo("17:20").exists })
        shot("5-hidden")
    }
}
