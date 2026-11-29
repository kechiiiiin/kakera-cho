import XCTest

/// 1日のページ段階2（写真）を実画面で通す。fixture の主な日（11/27・写真3枚＋別の日 11/20 の1枚）を -kakeraDate で開く。
/// 写真の許可は Kakera-Fixture では済んでいる。make shots-photos は許可を取り消してから回すので、そのときは理由の案内から許可する。
/// 外した印はテストの前後で取る（足した写真の印は起動引数 -kakeraResetPhotoAdds で毎回空から）。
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
        scrollToShow(p1230, times: 8)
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

        // × で外す（17:20）
        let p1720 = photo("17:20")
        scrollToShow(p1720, times: 8)
        let x = app.buttons["delete-photo-" + (p1720.identifier.replacingOccurrences(of: "photoThumb-", with: ""))]
        XCTAssertTrue(x.exists)
        x.tap()
        XCTAssertTrue(waitFor { !self.photo("17:20").exists })
        shot("5-hidden")

        // 写真を追加: 外した 17:20 を戻し、11/20 の写真を足す
        // 写真は「…」のメニューの「写真を足す」から
        app.buttons["entryMore"].tap()
        let add = app.buttons["addPhotos"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        sleep(3)
        shot("6-picker")
        if let dir = shots { try? app.debugDescription.write(to: dir.appendingPathComponent("stage2-picker-tree.txt"), atomically: true, encoding: .utf8) }
        try pickInPicker()
        sleep(4)
        shot("6c-after-done")
        XCTAssertTrue(waitFor(30) { self.photo("17:20").exists }, "外した 17:20 が戻る")
        // 足した 11/20 の写真（10:10）は一覧の上の方。行は遅延で描くので上へ送って探す
        scrollToShow(photo("10:10"), up: false, times: 8)
        XCTAssertTrue(photo("10:10").exists, "別の日の写真が足される")
        sleep(1)
        shot("7-added")
        for _ in 0..<8 where !(text("11/20").exists && text("11/20").isHittable) { app.swipeDown() }
        XCTAssertTrue(text("11/20").exists, "別の日の写真に撮った日を添える")
    }

    /// ピッカーで 17:20 と 11/20 の写真を選んで「追加」。ピッカーの絵のラベルは日時を含む
    private func pickInPicker() throws {
        // ピッカーの絵は「写真, 11月27日, 17:20」のようなラベルの Image（まとめた親の要素は避ける）
        let cells = app.images.matching(NSPredicate(format: "label CONTAINS '11月27日, 17:20'"))
        let other = app.images.matching(NSPredicate(format: "label CONTAINS '11月20日, 10:10'"))
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 15), "ピッカーに 17:20 の写真")
        // ピッカーは別のプロセスが描くので、要素の位置を画面の座標で押す
        tapCenter(of: cells.firstMatch)
        XCTAssertTrue(other.firstMatch.waitForExistence(timeout: 5), "ピッカーに 11/20 の写真")
        tapCenter(of: other.firstMatch)
        sleep(1)
        shot("6b-picked")
        // ⚠️「追加」は裏のアプリの入力欄のボタンと同じ名前なので使わない。ピッカーの右上は「完了」
        let done = app.buttons.matching(NSPredicate(format: "label == '完了' OR label == 'Done'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        tapCenter(of: done)
    }

    private func tapCenter(of e: XCUIElement) {
        let f = e.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)).tap()
    }
}
