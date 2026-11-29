import XCTest

/// 見た目の刷新「C 丸 時間の帳」（かけら帳1日のページ設計「見た目の刷新」）を実画面で通す。make shots-c2。
/// 写真・予定・場所・かけら・軌跡（東京）・港の材料は make fixture が 11/27 に入れてある。その日と何も無い日（11/4）を -kakeraDate で開き、
/// 下の帯（欄を押すと書く画面・2026-11-29）、☰ のメニュー、月カレンダー、ほかの画面を撮る。
/// スクリーンショットは TEST_RUNNER_KAKERA_SHOTS に c2-*.png（下の帯の見どころは dock2-*.png）
final class DayPageC2Shots: KakeraUITestCase {
    override class var shotPrefix: String { "c2" }

    /// 下の帯をかけら専用にした直し（2026-11-29）の見どころだけ、別名で残す（dock2-*.png）
    private func shotDock(_ name: String) { shot(name, prefix: "dock2") }

    /// 写真・予定・場所・かけら・軌跡のそろった日
    func testFullDay() throws {
        clearHidden(Fixture.day)
        launch(date: Fixture.day)
        XCTAssertTrue(text("06:40").waitForExistence(timeout: 60))
        allowPhotosIfAsked()
        XCTAssertTrue(photo("08:05").waitForExistence(timeout: 20), "写真が並ぶ")
        XCTAssertTrue(text("上野公園").waitForExistence(timeout: 20), "場所が並ぶ")
        XCTAssertFalse(app.buttons["goToday"].exists, "今日は「今日へ」を出さない")
        XCTAssertFalse(app.buttons["write"].exists, "大きな「書く」は無い")
        XCTAssertTrue(byID("entryWrite").exists && byID("entryTime").exists, "下の帯は欄だけ（「…」＋＋は無い）")
        XCTAssertFalse(app.buttons["entryMore"].exists, "「…」は外した")
        XCTAssertFalse(app.buttons["entryAdd"].exists, "＋ は外した")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "kibun-")).count, 0, "気分のハンコが無い")
        sleep(3)
        shot("1-full-top")
        app.swipeUp()
        sleep(1)
        shot("2-full-mid")
        let chizu = byID("chizu")
        scrollToShow(chizu)
        sleep(2)
        shot("3-full-map")
        XCTAssertTrue(byID("chizuSummary").exists, "軌跡の日は地図の下に「移動」の一行")
        let tayori = byID("material-tayori-item:900001")
        scrollToShow(tayori)
        XCTAssertTrue(tayori.exists, "思い出す材料（便り）が出る")
        XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "material-vault-log")).count, 0,
                       "思い出す材料に vault-log を出さない")
        sleep(1)
        shot("4-full-materials")

        // 写真を押すと拡大
        for _ in 0..<8 { app.swipeDown() }
        let thumb = photo("08:05")
        scrollToShow(thumb)
        thumb.tap()
        XCTAssertTrue(app.staticTexts["photoViewerIndex"].waitForExistence(timeout: 10))
        sleep(1)
        shot("5-viewer")
        app.buttons["closeViewer"].tap()
    }

    /// 何も無い日・キーボードを出した下の帯・☰・月カレンダー
    func testEmptyDayDockMenuMonth() throws {
        launch(date: Fixture.emptyDay)
        sleep(4)
        shot("6-empty-day")
        XCTAssertTrue(text("この日の記録はまだありません").waitForExistence(timeout: 30))
        // ピンも軌跡も無い日も、同じ大きさの地図を出す（啓輔さん「地図はデータがあってもなくても、表示はして欲しい」2026-11-29）
        XCTAssertTrue(byID("chizu").waitForExistence(timeout: 10), "無い日も地図を出す")
        XCTAssertTrue(byID("chizuEmpty").exists, "地図の下に理由の一行は残す")
        XCTAssertFalse(byID("googleMapsRoute").exists, "ピンが無ければルートは出さない")

        // 下の帯（かけら専用・2026-11-29）: 空の帯。欄だけ（「…」＋＋は無い）・キーボードは出ない
        shotDock("1-empty")
        XCTAssertFalse(app.keyboards.element.exists, "帯だけでは触る前からキーボードは出ていない")
        XCTAssertFalse(app.buttons["entryMore"].exists)
        XCTAssertFalse(app.buttons["entryAdd"].exists)

        // 欄（時刻以外）を押すと書く画面が開く。帯にはキーボードを出さない
        let field = byID("entryWrite")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        let bodyEditor = byID("bodyEditor")
        XCTAssertTrue(bodyEditor.waitForExistence(timeout: 10), "欄を押すと書く画面が開く")
        sleep(1)
        shot("13-editor")
        shotDock("2-write-screen")
        app.buttons["やめる"].firstMatch.tap()
        if app.buttons["捨てる"].waitForExistence(timeout: 2) { app.buttons["捨てる"].tap() }
        XCTAssertTrue(waitFor(10) { !bodyEditor.exists }, "やめると書く画面が閉じる")
        XCTAssertFalse(app.keyboards.element.exists, "書く画面を閉じたあとも帯はキーボードを出さない")

        // ☰
        app.buttons["openMenu"].tap()
        sleep(1)
        shot("8-menu")
        let katachi = app.buttons["open-katachi"].exists ? app.buttons["open-katachi"] : app.collectionViews.buttons["かたち"]
        XCTAssertTrue(katachi.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["openSettings"].exists || app.collectionViews.buttons["設定"].exists)
        katachi.tap()
        XCTAssertTrue(app.textFields["search"].waitForExistence(timeout: 30))
        sleep(2)
        shot("10-katachi")
        app.buttons["tab-nikki"].tap()
        sleep(3)
        shot("11-nikki")
        app.buttons["tab-words"].tap()
        sleep(3)
        shot("12-words")
        app.buttons["closeApp"].tap()

        // 月カレンダー
        XCTAssertTrue(app.buttons["dayTitle"].waitForExistence(timeout: 10))
        app.buttons["dayTitle"].tap()
        XCTAssertTrue(app.staticTexts["monthTitle"].waitForExistence(timeout: 10))
        sleep(2)
        shot("9-month")
        app.buttons["閉じる"].firstMatch.tap()


        // 設定
        app.tapMenu("openSettings", label: "設定")
        XCTAssertTrue(app.buttons["exportAll"].waitForExistence(timeout: 10))
        sleep(1)
        shot("14-settings")
    }
}
