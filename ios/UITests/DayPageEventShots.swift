import XCTest

/// 1日のページ段階3（予定）を実画面で通す。予定は make fixture が DEBUG の起動引数 -kakeraSeedEvents 2026-11-27 で
/// 検証用のカレンダー「かけら帳の検証」に入れてある（ほかのカレンダーには触らない）。開く日は -kakeraDate で固定する。
/// カレンダーの許可は Kakera-Fixture では済んでいる。make shots-events は取り消してから testEvents（理由の案内 → 許可）、
/// 拒否にして testDenied を回し、最後に許可へ戻す。外した印はテストの前後で取る。
/// スクリーンショットは TEST_RUNNER_KAKERA_SHOTS に stage3-*.png で書く
final class DayPageEventShots: KakeraUITestCase {
    override class var shotPrefix: String { "stage3" }
    private let nextDay = "2026-11-28"

    override func tearDown() {
        clearHidden(Fixture.day)
        clearHidden(nextDay)
        super.tearDown()
    }

    private func yotei(_ title: String) -> XCUIElement { any("identifier == %@", "yotei-\(title)") }

    func testEvents() throws {
        clearHidden(Fixture.day)
        clearHidden(nextDay)
        launch(date: Fixture.day)
        XCTAssertTrue(text("06:40").waitForExistence(timeout: 60))

        // 権限（取り消してあるときだけ）: 理由を出してから求める。許可の前もかけら・写真は出ている
        allowCalendarIfAsked(timeout: 5, shotName: "1-ask")
        XCTAssertTrue(yotei("祝日のような終日の予定").waitForExistence(timeout: 30))
        sleep(2)
        toTop()
        shot("2-top")

        // 終日が先頭・日をまたぐ予定は 0:00 から・その後にかけら
        let allDay = yotei("祝日のような終日の予定"), bus = yotei("夜行バス"), morning = text("朝いちばん")
        XCTAssertTrue(bus.exists && morning.exists)
        XCTAssertLessThan(allDay.frame.minY, bus.frame.minY)
        XCTAssertLessThan(bus.frame.minY, morning.frame.minY)
        XCTAssertTrue(bus.label.contains("前日から・01:30まで"), bus.label)

        // 場所つき
        let meeting = yotei("打ち合わせ")
        scrollToShow(meeting)
        XCTAssertTrue(meeting.label.contains("東京駅"), meeting.label)
        XCTAssertTrue(meeting.label.contains("11:30まで"), meeting.label)

        // 同じ分（12:30）は 予定→写真→かけら
        let lunchEvent = yotei("昼の約束"), photo = any("label == %@", "写真 12:30"), lunch = text("昼ごはん")
        scrollToShow(photo)
        XCTAssertTrue(lunchEvent.exists && lunch.exists)
        XCTAssertLessThan(lunchEvent.frame.minY, photo.frame.minY)
        XCTAssertLessThan(photo.frame.minY, lunch.frame.minY)
        shot("3-noon")
        let night = yotei("夜の勉強会")
        scrollToShow(night)
        XCTAssertTrue(night.label.contains("翌日まで"), night.label)

        // × で繰り返しのこの回だけ外す
        toTop()
        let walk = yotei("朝の散歩")
        scrollToShow(walk)
        let x = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'delete-yotei-' AND identifier CONTAINS '|2026-11-27T07:30'")).firstMatch
        XCTAssertTrue(x.exists)
        x.tap()
        XCTAssertTrue(waitFor { !self.yotei("朝の散歩").exists })
        shot("4-hidden")

        // 次の日（同じ繰り返しの別の回）は残る。次の日を「今日」にして開き直す
        launch(date: nextDay)
        XCTAssertTrue(yotei("朝の散歩").waitForExistence(timeout: 20), "繰り返しの他の回は残る")
        sleep(1)
        shot("5-next-day")
        // 同じ題の回がその日の夜にもあることがある（検証のカレンダーに別の日の種が残る）ので、どれかが前日からの回なら良い
        let nights = app.descendants(matching: .any).matching(identifier: "yotei-夜の勉強会").allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(nights.contains { $0.contains("前日から・01:00まで") }, nights.joined(separator: " / "))
        // 前の日へ戻っても外したまま（前の日のボタン自体も確かめる）
        app.buttons["prevDay"].tap()
        XCTAssertTrue(yotei("打ち合わせ").waitForExistence(timeout: 20))
        XCTAssertFalse(yotei("朝の散歩").exists)
    }

    /// make shots-events がカレンダーの許可を取り消してから呼ぶ: 一行と「設定」だけで、他の行は出る
    func testDenied() throws {
        launch(date: Fixture.day)
        XCTAssertTrue(text("06:40").waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["eventsDenied"].waitForExistence(timeout: 10))
        XCTAssertFalse(yotei("打ち合わせ").exists)
        sleep(1)
        shot("6-denied")
    }
}
