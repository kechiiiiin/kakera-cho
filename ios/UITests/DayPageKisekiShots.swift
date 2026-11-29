import XCTest

/// 移動の軌跡（かけら帳1日のページ設計「追加: 移動の軌跡」）を実画面で通す。make shots-kiseki。
/// 軌跡は make fixture が DEBUG の -kakeraFakeTrack で端末の溜まりに入れ、本物と同じ道（溜める → POST /api/track）で入れてある:
/// 長い日 11/25（福岡市内を東から西へ・博多駅 → 香椎 → 天神 → 姪浜 → 今宿）と短い日 11/26（西新 → 地行 → 大濠公園 → 天神）。
/// ここでは入れ直さない。開き直して同じ点がまた届いても二重にならないことだけ、同じ起動引数で送って確かめる。
/// スクリーンショットは TEST_RUNNER_KAKERA_SHOTS に track-*.png
final class DayPageKisekiShots: KakeraUITestCase {
    override class var shotPrefix: String { "track" }
    private let noTrackDay = "2026-11-15"

    private func trackCount(_ day: String) -> Int {
        guard let d = call("GET", "/api/track?date=\(day)"),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return -1 }
        return (o["points"] as? [Any])?.count ?? -1
    }

    /// 地図の下の一行（「移動 12.3 km・8,432歩」）から km を読む
    private func km(_ s: String) -> Double? {
        guard let r = s.range(of: #"移動 ([0-9.]+) km"#, options: .regularExpression) else { return nil }
        return Double(s[r].dropFirst(3).dropLast(3))
    }

    func testTrackOnMap() throws {
        XCTAssertEqual(trackCount(Fixture.longTrackDay), Fixture.longTrackCount, "fixture の長い日の軌跡")
        XCTAssertEqual(trackCount(Fixture.shortTrackDay), Fixture.shortTrackCount, "fixture の短い日の軌跡")

        // 長い日: 軌跡の線・範囲・下の一行
        launch(date: Fixture.longTrackDay)
        let summary = byID("chizuSummary")
        scrollToShow(summary)
        XCTAssertTrue(summary.waitForExistence(timeout: 30))
        scrollToShow(byID("googleMapsRoute"))
        sleep(5) // 地図の絵が出るのを待つ
        shot("1-long")
        let longKm = km(summary.label) ?? -1
        XCTAssertGreaterThan(longKm, 20, summary.label)
        XCTAssertLessThan(longKm, 50, summary.label)

        // 押すと全画面（動かせる・拡大できる・閉じられる）
        // 地図の要素は中身の分も "chizu" で当たるので、最初のものの真ん中を押す
        byID("chizu").firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let full = byID("chizuFull")
        XCTAssertTrue(full.waitForExistence(timeout: 10))
        sleep(4)
        shot("3-full")
        full.pinch(withScale: 2.5, velocity: 2)
        sleep(1)
        full.swipeLeft()
        sleep(3)
        shot("3b-full-moved")
        app.buttons["chizuClose"].tap()
        XCTAssertTrue(waitFor(10) { !full.exists })

        // 短い日（市内の数 km）
        launch(date: Fixture.shortTrackDay)
        let summary2 = byID("chizuSummary")
        scrollToShow(summary2)
        XCTAssertTrue(waitFor(30) { summary2.exists && (self.km(summary2.label) ?? 99) < 15 }, summary2.exists ? summary2.label : "なし")
        scrollToShow(byID("googleMapsRoute"))
        sleep(5)
        shot("2-short")

        // 軌跡の無い日も地図は出る。下の「移動」の一行は出ない
        launch(date: noTrackDay)
        let map = byID("chizu").firstMatch
        scrollToShow(map)
        XCTAssertTrue(map.waitForExistence(timeout: 10), "軌跡の無い日も地図を出す")
        sleep(4)
        shot("4-none")
        XCTAssertFalse(byID("chizuSummary").exists, "軌跡の無い日は一行を出さない")

        // 開き直して同じ点がまた届いても二重にならない（端末の溜まりを空にしても、サーバが同じ id を飛ばす）
        launch(date: Fixture.day, ["-kakeraResetTrack", "-kakeraFakeTrack", Fixture.longTrack, "-kakeraFakeTrack", Fixture.shortTrack])
        sleep(6)
        XCTAssertEqual(trackCount(Fixture.longTrackDay), Fixture.longTrackCount, "二重にならない")
        XCTAssertEqual(trackCount(Fixture.shortTrackDay), Fixture.shortTrackCount, "二重にならない")

        // 設定の文言
        app.tapMenu("openSettings", label: "設定")
        let toggle = app.switches["visitToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertTrue(toggle.label.contains("行った場所と軌跡を自動で残す"), toggle.label)
        sleep(1)
        shot("5-setting")
    }
}
