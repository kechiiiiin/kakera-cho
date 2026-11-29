import XCTest

/// 1日のページ段階5（月カレンダー・検索・書き出し）を実画面で通す。make shots-tsuki。
/// かけら（11/10・11/27）・場所（11/15 銀杏並木の公園）・気分（11/12・11/15・11/27）は make fixture が入れてある
/// （気分は D1 にあっても画面に出ないことを見る）。「今日」は -kakeraDate で 11/27 に固定するので、11/28 からは未来。
/// スクリーンショットは stage5-*.png と、気分を外した画面の nokibun-*.png
final class DayPageTsukiShots: KakeraUITestCase {
    override class var shotPrefix: String { "stage5" }

    func testMonthSearchExport() throws {
        launch(date: Fixture.day)

        // 月カレンダー: 書いた日の印（気分は D1 にあっても出さない）・未来は押せない・押すとその日へ
        app.buttons["dayTitle"].tap()
        XCTAssertTrue(app.staticTexts["monthTitle"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["monthTitle"].label, "2026年11月")
        let d27 = app.buttons["cal-2026-11-27"], d15 = app.buttons["cal-2026-11-15"], d12 = app.buttons["cal-2026-11-12"]
        XCTAssertTrue(waitFor { d27.label.contains("書いた日") }, d27.label)
        XCTAssertTrue(d15.label.contains("書いた日"), d15.label)
        XCTAssertFalse(d12.label.contains("書いた日"), d12.label)
        for d in [d27, d15, d12] { XCTAssertFalse(d.label.contains("気分"), d.label) }
        XCTAssertFalse(any("label == %@", "気分").exists, "凡例に気分が無い")
        XCTAssertFalse(any("label == %@", "楽").exists, "升目に気分の字が無い")
        XCTAssertFalse(app.buttons["cal-2026-11-28"].isEnabled, "未来の日（今日＝11/27 の次の日）は押せない")
        XCTAssertFalse(app.buttons["nextMonth"].isEnabled)
        sleep(1)
        shot("1-month")
        shot("2-tsuki", prefix: "nokibun")
        app.buttons["prevMonth"].tap()
        XCTAssertTrue(waitFor { self.app.staticTexts["monthTitle"].label == "2026年10月" })
        shot("2-prev-month")
        app.buttons["nextMonth"].tap()
        XCTAssertTrue(waitFor { self.app.staticTexts["monthTitle"].label == "2026年11月" })
        app.buttons["cal-2026-11-10"].tap()
        XCTAssertTrue(waitFor { self.app.buttons["dayTitle"].label.contains("11月10日") }, app.buttons["dayTitle"].label)
        XCTAssertTrue(text("十日の短いかけら").waitForExistence(timeout: 20))
        shot("3-picked-day")

        // 検索: かけらと場所名が日付つきで出る。押すとその日へ
        app.tapMenu("openSearch", label: "さがす")
        let field = app.textFields["daySearchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.typeText("銀杏")
        let place = any("identifier == %@", "hit-b-01KR0000000000000000000002")
        XCTAssertTrue(place.waitForExistence(timeout: 20))
        XCTAssertTrue(text("すっかり黄色").exists, "かけらの本文も出る")
        sleep(1)
        shot("4-search")
        place.tap()
        XCTAssertTrue(waitFor { self.app.buttons["dayTitle"].label.contains("11月15日") }, app.buttons["dayTitle"].label)
        XCTAssertTrue(text("銀杏並木の公園").waitForExistence(timeout: 20))
        // 気分の入った日（11/15・楽）の頭にも気分のハンコは無い
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "kibun-")).count, 0, "気分のハンコが無い")
        shot("5-search-picked")
        shot("1-top", prefix: "nokibun")

        // かたち一覧の既存の検索も動く（results を読む）
        app.tapMenu("open-katachi", label: "かたち")
        let katachiSearch = app.textFields["search"]
        XCTAssertTrue(katachiSearch.waitForExistence(timeout: 20))
        katachiSearch.tap()
        katachiSearch.typeText("銀杏")
        XCTAssertTrue(text("すっかり黄色").waitForExistence(timeout: 20), "かたちの検索に、かたちの中のかけらが出る")
        sleep(1)
        shot("6-katachi-search")
    }

    func testExportShareSheet() throws {
        launch(date: Fixture.day)
        app.tapMenu("openSettings", label: "設定")
        let export = app.buttons["exportAll"]
        XCTAssertTrue(export.waitForExistence(timeout: 10))
        shot("7-settings")
        export.tap()
        // 共有シート（ファイル名 kakera-YYYY-MM-DD.txt）
        let sheet = app.otherElements["ActivityListView"]
        let fileName = text("kakera-")
        XCTAssertTrue(waitFor(30) { sheet.exists || fileName.exists }, "共有シートが出る")
        sleep(2)
        shot("8-share-sheet")
    }
}
