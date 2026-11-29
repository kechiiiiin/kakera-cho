import XCTest

/// きょうの一覧の写真の「まとまり」（2026-11-29「写真をもっと大きく・横幅いっぱい・同じ時間と場所の写真はまとめ、
/// 枚数に応じてサイズ調整」）を実画面で通す。build/photos2-media（make.swift で作る・simctl addmedia で入れる）の
/// 2026-11-08 に 1・2・3・4・6枚のまとまりを置き、それぞれの大きさ・番号・「+2」の重なりを目で見る。
/// スクリーンショットは TEST_RUNNER_KAKERA_SHOTS に photos2-*.png で書く
final class DayPagePhotoGroupShots: XCTestCase {
    private var app: XCUIApplication!
    private var shots: URL?
    private let day = "2026-11-08"

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-kakeraBaseURL", "http://127.0.0.1:4321", "-minatoBaseURL", "http://127.0.0.1:8793",
                               "-kakeraResetPhotoAdds"]
        if let dir = ProcessInfo.processInfo.environment["KAKERA_SHOTS"] { shots = URL(fileURLWithPath: dir) }
        app.launch()
    }

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let a = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let shots { try? png.write(to: shots.appendingPathComponent("photos2-\(name).png")) }
    }

    private func any(_ pred: String, _ arg: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: pred, arg)).firstMatch
    }

    private func photo(_ hhmm: String) -> XCUIElement { any("label == %@", "写真 \(hhmm)") }

    private func scrollToShow(_ e: XCUIElement, up: Bool = true) {
        for _ in 0..<14 where !(e.exists && e.isHittable) { up ? app.swipeUp() : app.swipeDown() }
    }

    private func waitFor(_ seconds: TimeInterval = 20, _ cond: @escaping () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if cond() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        return cond()
    }

    private func allowPhotosIfAsked() {
        let ask = app.buttons["allowTimelinePhotos"]
        if ask.waitForExistence(timeout: 10) {
            ask.tap()
            let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let full = sb.buttons.matching(NSPredicate(format: "label CONTAINS 'フル' OR label CONTAINS 'Full' OR label CONTAINS 'すべて'")).firstMatch
            if full.waitForExistence(timeout: 10) { full.tap() }
        }
    }

    func testPhotoGroups() throws {
        app.goToDay(day)
        XCTAssertTrue(app.buttons["dayTitle"].waitForExistence(timeout: 30))
        allowPhotosIfAsked()
        XCTAssertTrue(waitFor(30) { self.photo("09:00").exists }, "写真が並ぶ")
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
