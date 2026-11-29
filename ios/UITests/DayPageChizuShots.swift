import XCTest

/// 1日のページ段階4（地図・訪問）を実画面で通す。fixture の主な日（11/27）を -kakeraDate で開く。
/// 場所（上野公園・アメ横（自動）・名前だけの店）と予定と写真は make fixture が入れてある。訪問は DEBUG の擬似訪問 -kakeraFakeVisit で送り、
/// 終わったら（前の回の残りも初めに）その訪問の場所だけ消す。make shots-chizu / shots-all は位置の許可を取り消してから回す。
/// スクリーンショットは TEST_RUNNER_KAKERA_SHOTS に stage4-*.png、Google マップの URL は stage4-google-url.txt
final class DayPageChizuShots: KakeraUITestCase {
    override class var shotPrefix: String { "stage4" }
    /// 擬似の訪問（同じ訪問を秒だけずらして2回）。都庁のあたり
    private let visitA = "35.689500,139.691700,2026-11-27T16:20:05+09:00"
    private let visitB = "35.689510,139.691720,2026-11-27T16:20:40+09:00"

    /// 擬似の訪問で入った場所（fixture のアメ横とは座標で見分ける）
    private func fakeVisits() -> [[String: Any]] {
        places(Fixture.day).filter {
            ($0["source"] as? String) == "visit" && abs((($0["lat"] as? Double) ?? 0) - 35.6895) < 0.001
        }
    }

    private func removeFakeVisits() {
        for p in fakeVisits() { call("DELETE", "/api/place/\(p["id"] as! String)") }
    }

    private func numbers(_ prefix: String) -> [String] {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex
            .map { String($0.identifier.dropFirst(prefix.count)) }
    }

    func testMapNumbersAndVisits() throws {
        removeFakeVisits()
        clearHidden(Fixture.day)
        defer { removeFakeVisits() }
        // 擬似の訪問を2回（同じ訪問）。端末の溜めと送り済みの鍵は空から
        launch(date: Fixture.day, ["-kakeraResetVisits", "-kakeraFakeVisit", visitA, "-kakeraFakeVisit", visitB])
        XCTAssertTrue(text("06:40").waitForExistence(timeout: 60))
        allowPhotosIfAsked(timeout: 3) // 位置つきの写真もピンにする
        XCTAssertTrue(photo("08:05").waitForExistence(timeout: 20))
        // 訪問は1件だけ・source=visit
        XCTAssertTrue(waitFor(40) { self.fakeVisits().count == 1 }, "訪問が1件入る")
        // 入った訪問を一覧に出すため開き直す（端末の鍵は残すので、もう送らない）
        launch(date: Fixture.day)
        XCTAssertTrue(text("06:40").waitForExistence(timeout: 60))
        sleep(3)
        shot("1-top")

        // 一覧の番号は、見えている行しか描かれないので、上から下まで送りながら集める
        var rowNums = Set(numbers("rowNumber-"))
        for _ in 0..<12 { app.swipeUp(); rowNums.formUnion(numbers("rowNumber-")) }
        toTop(); toTop()

        // 自動で残した場所の行
        let visitRow = text("自動")
        scrollToShow(visitRow)
        XCTAssertTrue(visitRow.exists)
        sleep(1)
        shot("2-visit-row")

        // 地図: 一覧の番号と地図のピンの番号が一致
        let map = app.descendants(matching: .any).matching(identifier: "chizu").firstMatch
        scrollToShow(map)
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        sleep(4) // 地図の絵が出るのを待つ
        shot("3-map")
        // 地図の注記は重なると読み上げに一部しか出ないので、地図に添えた番号の並び（accessibilityValue）で見る
        let pinNums = Set(((map.value as? String) ?? "").split(separator: ",").map(String.init))
        XCTAssertFalse(pinNums.isEmpty)
        XCTAssertEqual(rowNums, pinNums, "一覧と地図の番号が一致")
        XCTAssertEqual(pinNums, Set((1...pinNums.count).map(String.init)), "1 から抜けなく")

        // Google マップの URL（開かずに中身を見る）
        let route = byID("googleMapsRoute")
        scrollToShow(route)
        XCTAssertTrue(route.exists)
        let url = (route.value as? String) ?? ""
        if let shots { try? url.write(to: shots.appendingPathComponent("stage4-google-url.txt"), atomically: true, encoding: .utf8) }
        XCTAssertTrue(url.hasPrefix("https://www.google.com/maps/dir/?api=1&origin="), url)
        XCTAssertTrue(url.contains("&destination=") && url.contains("&waypoints=") && url.contains("&travelmode=transit"), url)
        let comps = URLComponents(string: url)
        let waypoints = comps?.queryItems?.first { $0.name == "waypoints" }?.value?.split(separator: "|") ?? []
        XCTAssertEqual(waypoints.count, min(9, pinNums.count - 2), "経由地はピンの数-2（9まで）")
        shot("4-route-link")

        // 開き直して同じ訪問がまた届いても二重にならない（端末の鍵を空にしても、サーバが同じ id を断る）
        launch(date: Fixture.day, ["-kakeraResetVisits", "-kakeraFakeVisit", visitA])
        sleep(5)
        XCTAssertEqual(fakeVisits().count, 1, "二重にならない")
    }

    /// 設定の「行った場所を自動で残す」: 理由 → 使用中のみ → 常に。終わったら切っておく（ほかのテストに訪問が混ざらないように）
    func testVisitSettingAsksWithReason() throws {
        launch(date: Fixture.day, ["-kakeraResetVisits"])
        app.tapMenu("openSettings", label: "設定")
        let toggle = app.switches["visitToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        if (toggle.value as? String) == "1" { toggle.switches.firstMatch.tap(); sleep(1) }
        shot("5-setting-off")
        toggle.switches.firstMatch.tap()
        let cont = app.alerts.buttons["続ける"].firstMatch
        XCTAssertTrue(cont.waitForExistence(timeout: 5), "理由を先に出す")
        shot("6-setting-reason")
        cont.tap()
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let whenInUse = sb.buttons.matching(NSPredicate(format: "label CONTAINS '使用中' OR label CONTAINS 'While Using'")).firstMatch
        XCTAssertTrue(whenInUse.waitForExistence(timeout: 10), "使用中のみの確認（位置の許可を取り消してから回す）")
        shot("7-when-in-use")
        whenInUse.tap()
        let always = sb.buttons.matching(NSPredicate(format: "label CONTAINS '常に' OR label CONTAINS 'Always'")).firstMatch
        if always.waitForExistence(timeout: 10) {
            shot("8-always")
            always.tap()
        }
        sleep(2)
        XCTAssertEqual(toggle.value as? String, "1")
        shot("9-setting-on")
        toggle.switches.firstMatch.tap()
        XCTAssertTrue(waitFor(5) { (toggle.value as? String) == "0" }, "切って終わる")
    }
}
