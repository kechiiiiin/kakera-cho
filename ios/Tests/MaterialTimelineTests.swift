import XCTest
@testable import Kakera

/// 思い出す材料をきょうの一覧に混ぜる（かけら帳1日のページ設計「追加: 思い出す材料を一覧に混ぜる」・2026-11-30）:
/// 材料を一覧の項目に変える・終日の扱い・コメント（材料に紐づいたかけら）を材料の下に寄せる・外した材料は出さない
final class MaterialTimelineTests: XCTestCase {
    private let day = "2026-11-27"

    private func material(_ source: String, _ ext: String, at: String? = nil, title: String = "題") -> Material {
        Material(id: ext.hashValue, source: source, externalId: ext, occurredAt: at, date: day, title: title, url: nil, detail: .object([:]))
    }

    private func kakera(_ id: String, _ at: String) -> Kakera {
        Kakera(id: id, body: "本文 \(id)", writtenAt: at, katachiId: nil, updatedAt: at)
    }

    private var groups: [MaterialGroup] {
        let items = [
            material("tayori", "item:2", at: "2026-11-27T21:10:00+09:00"),
            material("tayori", "item:1", at: "2026-11-27T08:20:00+09:00"),
            material("nobu", "event:5", at: "2026-11-27T22:00:00+09:00"), // 本は時刻があっても終日（2026-11-30 追加の決定）
            material("hevy", "workout:w1", at: "2026-11-27T18:30:00+09:00"),
            material("weather", "day:2026-11-27"),
            material("health", "day:2026-11-27"),
            material("ambient", "a1", at: "2026-11-27T10:00:00+09:00"),
            material("vault-log", "v1"),
        ]
        return Dictionary(grouping: items, by: \.source).map { MaterialGroup(source: $0.key, label: $0.key, count: $0.value.count, items: $0.value) }
    }

    func testFuda() {
        XCTAssertEqual(MaterialTimeline.fuda("tayori"), "記事")
        XCTAssertEqual(MaterialTimeline.fuda("nobu"), "読書")
        XCTAssertEqual(MaterialTimeline.fuda("hevy"), "筋トレ")
        XCTAssertEqual(MaterialTimeline.fuda("weather"), "天気")
        XCTAssertEqual(MaterialTimeline.fuda("health"), "からだ")
        XCTAssertNil(MaterialTimeline.fuda("ambient"))
        XCTAssertNil(MaterialTimeline.fuda("vault-log"))
    }

    func testItemsSkipAmbientAndHiddenAndPutDaySummariesAllDay() {
        let ms = MaterialTimeline.items(groups, on: day, hidden: ["tayori|item:2"])
        XCTAssertEqual(Set(ms.map(\.ref)), ["tayori|item:1", "nobu|event:5", "hevy|workout:w1", "weather|day:2026-11-27", "health|day:2026-11-27"])
        let allDay = Set(ms.filter(\.isAllDay).map(\.material.source))
        XCTAssertEqual(allDay, ["weather", "health", "nobu"])
        let start = JST.dayRange(day)!.start
        XCTAssertTrue(ms.filter(\.isAllDay).allSatisfy { $0.shownAt == start })
        XCTAssertEqual(ms.first { $0.material.source == "hevy" }?.shownAt, JST.parse("2026-11-27T18:30:00+09:00"))
    }

    func testTimedMaterialWithoutTimeGoesAllDay() {
        let g = [MaterialGroup(source: "tayori", label: "", count: 1, items: [material("tayori", "item:9")])]
        XCTAssertEqual(MaterialTimeline.items(g, on: day, hidden: []).first?.isAllDay, true)
    }

    func testMergeOrdersMaterialsByTimeWithAllDayFirst() {
        let ms = MaterialTimeline.items(groups, on: day, hidden: [])
        let items = DayPage.merge(kakera: [kakera("K1", "2026-11-27T12:00:00+09:00")], basho: [], materials: ms)
        XCTAssertEqual(items.map(\.id), [
            "material-weather|day:2026-11-27", "material-health|day:2026-11-27", "material-nobu|event:5",
            "material-tayori|item:1", "kakera-K1", "material-hevy|workout:w1", "material-tayori|item:2",
        ])
        let blocks = DayPage.hours(items)
        XCTAssertEqual(blocks.map(\.label), ["終日", "08", "12", "18", "21"])
        XCTAssertEqual(blocks.first?.rows.count, 3)
    }

    func testSameMinuteMaterialAfterPlaceBeforeKakera() {
        let m = MaterialTimeline.items([MaterialGroup(source: "tayori", label: "", count: 1,
                                                      items: [material("tayori", "item:1", at: "2026-11-27T08:20:30+09:00")])], on: day, hidden: [])
        let b = Basho(id: "B", at: "2026-11-27T08:20:50+09:00", name: "店", lat: nil, lng: nil, source: "manual", createdAt: "", updatedAt: "")
        let items = DayPage.merge(kakera: [kakera("K", "2026-11-27T08:20:00+09:00")], basho: [b], materials: m)
        XCTAssertEqual(items.map(\.id), ["basho-B", "material-tayori|item:1", "kakera-K"])
    }

    func testCommentsSitRightUnderTheirMaterial() {
        let ms = MaterialTimeline.items(groups, on: day, hidden: [])
        let items = DayPage.merge(
            kakera: [kakera("C2", "2026-11-27T15:00:00+09:00"), kakera("C1", "2026-11-27T08:20:00+09:00"),
                     kakera("CW", "2026-11-27T14:05:00+09:00"), kakera("K", "2026-11-27T09:00:00+09:00")],
            basho: [], materials: ms,
            links: ["C1": "tayori|item:1", "C2": "tayori|item:1", "CW": "weather|day:2026-11-27"]
        )
        XCTAssertEqual(Array(items.map(\.id).prefix(7)), [
            "material-weather|day:2026-11-27", "comment-CW", "material-health|day:2026-11-27", "material-nobu|event:5",
            "material-tayori|item:1", "comment-C1", "comment-C2",
        ])
        XCTAssertEqual(items[7].id, "kakera-K")
        // 段は材料に付いていく（天気のコメントは 14:05 に書いても終日の段・記事のコメントは 08 の段）。分の字は出さない
        let blocks = DayPage.hours(items)
        XCTAssertEqual(blocks[0].label, "終日")
        XCTAssertEqual(blocks[0].rows.map(\.id), ["material-weather|day:2026-11-27", "comment-CW", "material-health|day:2026-11-27", "material-nobu|event:5"])
        XCTAssertEqual(blocks[1].label, "08")
        XCTAssertEqual(blocks[1].rows.map(\.id), ["material-tayori|item:1", "comment-C1", "comment-C2"])
        XCTAssertEqual(blocks[1].rows[1].minuteLabel, "")
        XCTAssertEqual(blocks[1].rows[0].minuteLabel, "20")
        XCTAssertEqual(blocks[0].rows[1].timeLabel, "14:05")
    }

    func testCommentOfHiddenOrMissingMaterialFallsBackToPlainKakera() {
        let ms = MaterialTimeline.items(groups, on: day, hidden: ["tayori|item:1"])
        let items = DayPage.merge(kakera: [kakera("C1", "2026-11-27T08:20:00+09:00")], basho: [], materials: ms,
                                  links: ["C1": "tayori|item:1"])
        XCTAssertTrue(items.contains { $0.id == "kakera-C1" })
        XCTAssertFalse(items.contains { $0.id.hasPrefix("comment-") })
        // 港が読めない（材料が空）ときも、かけらは消えない
        let none = DayPage.merge(kakera: [kakera("C1", "2026-11-27T08:20:00+09:00")], basho: [], links: ["C1": "tayori|item:1"])
        XCTAssertEqual(none.map(\.id), ["kakera-C1"])
    }

    func testCommentTime() {
        let ms = MaterialTimeline.items(groups, on: day, hidden: [])
        let article = ms.first { $0.ref == "tayori|item:1" }!
        let weather = ms.first { $0.ref == "weather|day:2026-11-27" }!
        let now = JST.parse("2026-11-30T14:05:00+09:00")!
        // 時刻のある材料は材料の時刻
        XCTAssertEqual(MaterialTimeline.commentAt(article, on: day, now: now), JST.parse("2026-11-27T08:20:00+09:00"))
        // 終日の材料は、押した時刻をその日の同じ時・分に
        XCTAssertEqual(MaterialTimeline.commentAt(weather, on: day, now: now), JST.parse("2026-11-27T14:05:00+09:00"))
        // 今日なら今
        let todayNow = JST.parse("2026-11-27T09:30:00+09:00")!
        XCTAssertEqual(MaterialTimeline.commentAt(weather, on: day, now: todayNow), todayNow)
    }

    func testMaterialsHaveNoMapPins() {
        let ms = MaterialTimeline.items(groups, on: day, hidden: [])
        XCTAssertTrue(Chizu.pins(DayPage.merge(kakera: [], basho: [], materials: ms)).isEmpty)
    }
}
