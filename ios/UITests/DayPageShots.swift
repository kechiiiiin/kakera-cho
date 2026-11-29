import XCTest

/// 1日のページ（段階1）を実画面で通す: 一覧に既存のかけらが時刻順に出る・気分のハンコが無い・かけらの追加と削除。
/// 入力は下の帯の欄だけ（2026-11-29「欄を押したら書く画面」。帯に直接は打てない・場所を足す道は外した）。
/// 時刻は分の字の読み上げ（「06:40」）で探す。
/// make fixture の主な日（11/27）を -kakeraDate で開く。足したかけらはテストの中で消す（前の回の残りも初めに消す）。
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

    /// 前の回が途中で落ちて残った足したかけらを消す（fixture に無いものだけ）
    private func removeLeftovers() {
        for k in kakera(Fixture.day) where (k["body"] as? String) == added { call("DELETE", "/api/kakera/\(k["id"] as! String)") }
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

        // かけらを足す（欄を押すと書く画面が開く・帯には直接打てない・2026-11-29）
        let field = byID("entryWrite")
        dragToShow(field)
        field.tap()
        let bodyEditor = byID("bodyEditor")
        XCTAssertTrue(bodyEditor.waitForExistence(timeout: 10), "欄を押すと書く画面が開く")
        shot("3-editor")
        bodyEditor.tap()
        bodyEditor.typeText(added)
        shot("5a-kakera-typed")
        app.buttons["save"].tap()
        XCTAssertTrue(waitFor(40) { !bodyEditor.exists }, "保存すると書く画面が閉じる")
        dragToShow(text(added)) // 書いた時刻の帯の位置（遅延で描くので送って探す。一覧の末尾とは限らない）
        if !text(added).exists, let shots {
            shot("5x-debug")
            try? app.debugDescription.write(to: shots.appendingPathComponent("stage1-debug.txt"), atomically: true, encoding: .utf8)
        }
        XCTAssertTrue(text(added).exists)
        shot("5-kakera-added")

        // かけらの × は念押しのあと消える。足したかけらの id は API で引く
        // （帯の既定の時刻は「いま」寄りで、fixture には後の時刻のかけらもあるので一覧の最後の行とは限らない）
        guard let createdId = kakera(Fixture.day).first(where: { ($0["body"] as? String) == added })?["id"] as? String else {
            XCTFail("足したかけらが見つからない"); return
        }
        let del = app.buttons["delete-kakera-" + createdId]
        dragToShow(del)
        del.tap()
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
