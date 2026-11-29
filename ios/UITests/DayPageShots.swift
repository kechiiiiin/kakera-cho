import XCTest

/// 1日のページ（段階1）を実画面で通す: 一覧に既存のかけらが時刻順に出る・気分のハンコが無い・場所とかけらの追加と削除。
/// 入力は下の帯（「…」＋書く欄 entryText＋朱の ＋ entryAdd）、場所は「…」のメニューの「場所を足す」。時刻は分の字の読み上げ（「06:40」）で探す。
/// make fixture の主な日（11/27）を -kakeraDate で開く。足した場所・かけらはテストの中で消す（前の回の残りも初めに消す）。
/// スクリーンショットは TEST_RUNNER_KAKERA_SHOTS に stage1-*.png
final class DayPageShots: KakeraUITestCase {
    override class var shotPrefix: String { "stage1" }
    private let added = "入力欄から足したかけら"

    override func setUp() {
        super.setUp()
        removeLeftovers()
        launch(date: Fixture.day)
    }

    override func tearDown() {
        removeLeftovers()
        super.tearDown()
    }

    /// 前の回が途中で落ちて残った「東京駅」の場所・足したかけらを消す（fixture に無いものだけ）
    private func removeLeftovers() {
        for p in places(Fixture.day) where (p["name"] as? String) == "東京駅" { call("DELETE", "/api/place/\(p["id"] as! String)") }
        for k in kakera(Fixture.day) where (k["body"] as? String) == added { call("DELETE", "/api/kakera/\(k["id"] as! String)") }
    }

    private func field() -> XCUIElement { byID("entryText") }

    private func deleteButtons(_ prefix: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    /// 下へ送って見えるまで。下の帯とキーボードが出ていても一覧を送れるよう、画面の上半分をつまんで引く
    private func dragToShow(_ e: XCUIElement) {
        for _ in 0..<14 where !(e.exists && e.isHittable) {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.16)))
        }
    }

    func testDayPage() throws {
        // fixture の主な日: かけら6件が時刻順に並ぶ
        XCTAssertTrue(text("06:40").waitForExistence(timeout: 60))
        sleep(2)
        shot("1-list")
        let times = ["06:40", "09:15", "12:30", "15:05", "19:45", "23:58"]
        var lastY: CGFloat = -1
        for t in times {
            let e = text(t)
            dragToShow(e)
            XCTAssertTrue(e.exists, t)
            if lastY >= 0, e.frame.minY < lastY { app.swipeDown() } // 位置の比較は同じ画面内でだけ
            lastY = e.frame.minY
        }
        app.swipeDown(); app.swipeDown(); app.swipeDown()

        // 気分のハンコは出さない（2026-11-28 に外した）
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "kibun-")).count, 0)

        // 場所を足す（「…」→「場所を足す」のシート。名前欄の Return では足さない）
        let field = byID("entryText")
        dragToShow(app.buttons["entryMore"])
        app.buttons["entryMore"].tap()
        let addPlaceItem = app.buttons["addPlace"]
        XCTAssertTrue(addPlaceItem.waitForExistence(timeout: 5))
        addPlaceItem.tap()
        let placeName = app.textFields["addPlaceName"]
        XCTAssertTrue(placeName.waitForExistence(timeout: 5))
        placeName.tap()
        placeName.typeText("東京駅\n")
        sleep(1)
        // Return の後も文字が残っていれば足していない（シートが開いたままなら足していない）
        XCTAssertTrue((placeName.value as? String ?? "").contains("東京駅"), "Return で追加しない")
        shot("3-basho-typed")
        app.buttons["addPlaceSubmit"].tap()
        XCTAssertTrue(waitFor(40) { !placeName.exists }, "足すとシートが閉じる")
        dragToShow(text("東京駅"))
        XCTAssertTrue(text("東京駅").exists)
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        sleep(1)
        shot("4-basho-added")

        // かけらを足す（下の帯はかけら専用）
        dragToShow(field)
        field.tap()
        field.typeText(added)
        dragToShow(app.buttons["entryAdd"])
        shot("5a-kakera-typed")
        app.buttons["entryAdd"].tap()
        XCTAssertTrue(waitFor(40) { !(self.field().value as? String ?? "").contains("足した") }, "足すと欄が空に戻る")
        dragToShow(text(added)) // 行は一覧の末尾（遅延で描くので下へ送って探す）
        if !text(added).exists, let shots {
            shot("5x-debug")
            try? app.debugDescription.write(to: shots.appendingPathComponent("stage1-debug.txt"), atomically: true, encoding: .utf8)
        }
        XCTAssertTrue(text(added).exists)
        shot("5-kakera-added")

        // 場所の × はすぐ消える
        // 足した場所＝最後の場所の行（23:59 近く。ほかの場所の行は残す）
        let places = deleteButtons("delete-basho-")
        let b = places.element(boundBy: places.count - 1)
        dragToShow(b)
        b.tap()
        XCTAssertTrue(waitFor { !self.text("東京駅").exists })

        // かけらの × は念押しのあと消える（足したかけら＝最後の行）
        let rows = deleteButtons("delete-kakera-")
        let last = rows.element(boundBy: rows.count - 1)
        dragToShow(last)
        last.tap()
        // 念押しの「消す」（行の × も読み上げは「消す」なので、識別子 delete-* のものは除く）
        let confirm = app.buttons.matching(NSPredicate(format: "label == '消す' AND NOT (identifier BEGINSWITH 'delete-')")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        shot("6-confirm-delete")
        confirm.tap()
        XCTAssertTrue(waitFor { !self.text(self.added).exists })
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        sleep(1)
        shot("7-after-delete")
    }
}
