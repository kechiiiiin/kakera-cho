import Photos
import CoreLocation
import XCTest
@testable import Kakera

/// 1日のページ（かけら帳1日のページ設計・段階1）: きょうの一覧の並び・入力欄の時刻の初期値と範囲・API の形の読み。
/// Web の src/lib/kakera/day-db.ts（Place の形）と対になる。気分のハンコは 2026-11-28 に画面から外した。
final class DayPageTests: XCTestCase {
    private func kakera(_ id: String, _ at: String, katachi: String? = nil) -> Kakera {
        Kakera(id: id, body: "本文 \(id)", writtenAt: at, katachiId: katachi, updatedAt: at)
    }

    private func basho(_ id: String, _ at: String, lat: Double? = nil) -> Basho {
        Basho(id: id, at: at, name: "場所 \(id)", lat: lat, lng: lat, source: "manual", createdAt: at, updatedAt: at)
    }

    private func date(_ s: String) -> Date { JST.parse(s)! }

    func testMergeIsTimeOrderedAcrossKinds() {
        let items = DayPage.merge(
            kakera: [kakera("K2", "2026-11-27T21:10:00+09:00"), kakera("K1", "2026-11-27T08:05:00+09:00", katachi: "T")],
            basho: [basho("B1", "2026-11-27T12:00:00+09:00"), basho("B0", "2026-11-27T08:05:00+09:00")]
        )
        // 同じ時刻（08:05）は id 順
        XCTAssertEqual(items.map(\.id), ["basho-B0", "kakera-K1", "basho-B1", "kakera-K2"])
    }

    func testSameMinuteOrderIsPlaceThenPhotoThenKakera() {
        // 分が同じなら 予定→場所→写真→かけら（秒が後でも場所が先）
        let items = DayPage.merge(
            kakera: [kakera("K", "2026-11-27T12:30:00+09:00")],
            basho: [basho("B", "2026-11-27T12:30:50+09:00")]
        )
        XCTAssertEqual(items.map(\.id), ["basho-B", "kakera-K"])
        XCTAssertEqual(items.map(\.kindRank), [1, 4])
        // 分が違えば時刻順のまま
        let apart = DayPage.merge(kakera: [kakera("K", "2026-11-27T12:29:59+09:00")], basho: [basho("B", "2026-11-27T12:30:00+09:00")])
        XCTAssertEqual(apart.map(\.id), ["kakera-K", "basho-B"])
    }

    private func yotei(_ title: String, _ start: String, _ end: String, allDay: Bool = false, kind: YoteiKind = .private) -> Yotei {
        Yotei(ref: Yotei.ref(eventIdentifier: "EV-\(title)", start: date(start)), title: title, start: date(start), end: date(end),
              isAllDay: allDay, kind: kind)
    }

    func testYoteiRefSeparatesOccurrences() {
        // 繰り返し予定は eventIdentifier が同じなので、回の開始日時で分ける
        XCTAssertEqual(Yotei.ref(eventIdentifier: "ABC:123", start: date("2026-11-27T07:30:00+09:00")), "ABC:123|2026-11-27T07:30:00+09:00")
        XCTAssertNotEqual(Yotei.ref(eventIdentifier: "ABC:123", start: date("2026-11-27T07:30:00+09:00")),
                          Yotei.ref(eventIdentifier: "ABC:123", start: date("2026-11-28T07:30:00+09:00")))
    }

    /// カレンダー名の振り分け（出すリスト方式）: 私用（山内家・啓輔）→ .private、仕事（会社の主カレンダー）→ .work、
    /// それ以外（優歌・悠・紘・いつまじ・日本の祝日・知らないカレンダーも）→ nil（一覧に出さない）
    func testYoteiCalendarsKindAllowlist() {
        XCTAssertEqual(YoteiCalendars.kind(forCalendarTitle: "山内家"), .private)
        XCTAssertEqual(YoteiCalendars.kind(forCalendarTitle: "啓輔"), .private)
        XCTAssertEqual(YoteiCalendars.kind(forCalendarTitle: "keisuke.yamauchi@medley.jp"), .work)
        XCTAssertNil(YoteiCalendars.kind(forCalendarTitle: "優歌"))
        XCTAssertNil(YoteiCalendars.kind(forCalendarTitle: "悠"))
        XCTAssertNil(YoteiCalendars.kind(forCalendarTitle: "紘"))
        XCTAssertNil(YoteiCalendars.kind(forCalendarTitle: "いつまじ"))
        XCTAssertNil(YoteiCalendars.kind(forCalendarTitle: "日本の祝日"))
        // 知らないカレンダーも出さない（出すリストに無ければ既定で落とす）
        XCTAssertNil(YoteiCalendars.kind(forCalendarTitle: "よく分からないカレンダー"))
    }

    func testYoteiAcrossDays() {
        let bus = yotei("bus", "2026-11-26T22:00:00+09:00", "2026-11-27T01:30:00+09:00")
        XCTAssertEqual(bus.rangeLabel(on: "2026-11-27"), "前日から〜01:30")
        XCTAssertEqual(bus.shownAt(on: "2026-11-27"), date("2026-11-27T00:00:00+09:00"))
        XCTAssertEqual(bus.rangeLabel(on: "2026-11-26"), "22:00〜翌日まで")
        XCTAssertEqual(yotei("m", "2026-11-27T10:00:00+09:00", "2026-11-27T11:30:00+09:00").rangeLabel(on: "2026-11-27"), "10:00〜11:30")
    }

    func testAllDayFirstThenSameMinuteYoteiBeforeOthers() {
        let ys = DayPage.yotei([
            yotei("lunch", "2026-11-27T12:30:00+09:00", "2026-11-27T13:00:00+09:00"),
            yotei("holiday", "2026-11-27T00:00:00+09:00", "2026-11-27T23:59:59+09:00", allDay: true),
            yotei("bus", "2026-11-26T22:00:00+09:00", "2026-11-27T01:30:00+09:00"),
            yotei("hidden", "2026-11-27T09:00:00+09:00", "2026-11-27T09:30:00+09:00"),
        ], on: "2026-11-27", hidden: [Yotei.ref(eventIdentifier: "EV-hidden", start: date("2026-11-27T09:00:00+09:00"))])
        let items = DayPage.merge(
            kakera: [kakera("K", "2026-11-27T12:30:00+09:00"), kakera("K0", "2026-11-27T00:00:00+09:00")],
            basho: [basho("B", "2026-11-27T12:30:10+09:00")], yotei: ys
        )
        XCTAssertEqual(items.map(\.id).map { $0.components(separatedBy: "|").first! },
                       ["yotei-EV-holiday", "yotei-EV-bus", "kakera-K0", "yotei-EV-lunch", "basho-B", "kakera-K"])
        XCTAssertEqual(items.first?.timeLabel, "終日")
    }

    // MARK: 見た目の刷新（C 丸 時間の帳）: 時ごとの段

    func testHoursGroupsByHourWithAllDayFirst() {
        let ys = DayPage.yotei([
            yotei("holiday", "2026-11-27T00:00:00+09:00", "2026-11-27T23:59:59+09:00", allDay: true),
            yotei("visit", "2026-11-27T13:00:00+09:00", "2026-11-27T14:00:00+09:00"),
        ], on: "2026-11-27", hidden: [])
        let items = DayPage.merge(
            kakera: [kakera("K1", "2026-11-27T08:40:00+09:00"), kakera("K2", "2026-11-27T13:42:00+09:00"),
                     kakera("K3", "2026-11-27T17:30:00+09:00")],
            basho: [basho("B", "2026-11-27T13:20:00+09:00")], yotei: ys
        )
        let blocks = DayPage.hours(items)
        XCTAssertEqual(blocks.map(\.label), ["終日", "08", "13", "17"])
        XCTAssertEqual(blocks[2].rows.map(\.minuteLabel), ["00", "20", "42"])
        XCTAssertEqual(blocks[0].rows.map(\.minuteLabel), [""]) // 終日の予定は分を出さない
        XCTAssertEqual(blocks.flatMap(\.rows).map(\.id), items.map(\.id)) // 段に分けても並びは変わらない
        // 一本に並べた行: 時は段の頭だけ、id は日ごとに違う（日を移ったとき前の日の行が残らない）
        let lines = DayPage.lines(blocks, day: "2026-11-27")
        XCTAssertEqual(lines.map(\.hour), ["終日", "08", "13", nil, nil, "17"])
        XCTAssertEqual(lines.filter(\.first).count, 4)
        XCTAssertNotEqual(lines.first?.id, DayPage.lines(blocks, day: "2026-11-28").first?.id)
    }

    func testYoteiUntilLabel() {
        XCTAssertEqual(yotei("m", "2026-11-27T13:00:00+09:00", "2026-11-27T14:00:00+09:00").untilLabel(on: "2026-11-27"), "14:00まで")
        let bus = yotei("bus", "2026-11-26T22:00:00+09:00", "2026-11-27T01:30:00+09:00")
        XCTAssertEqual(bus.untilLabel(on: "2026-11-27"), "前日から・01:30まで")
        XCTAssertEqual(bus.untilLabel(on: "2026-11-26"), "翌日まで")
        XCTAssertNil(yotei("h", "2026-11-27T00:00:00+09:00", "2026-11-27T23:59:59+09:00", allDay: true).untilLabel(on: "2026-11-27"))
    }

    func testNavDate() {
        XCTAssertEqual(JST.navDate("2026-11-28"), "11/28")
        XCTAssertEqual(JST.weekday("2026-11-28"), "土")
    }

    // MARK: 段階4 地図・訪問

    private func bashoAt(_ id: String, _ at: String, _ lat: Double?, _ lng: Double?) -> Basho {
        Basho(id: id, at: at, name: "場所 \(id)", lat: lat, lng: lng, source: "manual", createdAt: at, updatedAt: at)
    }

    func testPinsNumberRowsWithCoordinatesInListOrderAndSkipYotei() {
        let yoteiItem = Yotei(ref: "EV-a|x", title: "会議", start: date("2026-11-27T10:00:00+09:00"), end: date("2026-11-27T11:00:00+09:00"),
                               isAllDay: false, kind: .private)
        let items = DayPage.merge(
            kakera: [kakera("K", "2026-11-27T08:00:00+09:00")],
            basho: [bashoAt("B1", "2026-11-27T07:00:00+09:00", 35.0, 139.0), bashoAt("B2", "2026-11-27T12:00:00+09:00", nil, nil),
                    bashoAt("B3", "2026-11-27T15:00:00+09:00", 35.5, 139.5)],
            yotei: DayPage.yotei([yoteiItem], on: "2026-11-27", hidden: [])
        )
        let pins = Chizu.pins(items)
        // かけら・座標の無い場所・予定（2026-11-30 から番号・ピンを持たない）は飛ばし、残りに上から 1, 2
        XCTAssertEqual(pins.map(\.itemID), ["basho-B1", "basho-B3"])
        XCTAssertEqual(pins.map(\.number), [1, 2])
    }

    private func pin(_ n: Int) -> ChizuPin { ChizuPin(number: n, itemID: "p\(n)", lat: 35 + Double(n) / 100, lng: 139 + Double(n) / 100, title: "") }

    func testGoogleMapsURL() throws {
        XCTAssertNil(Chizu.googleMapsURL([pin(1)]), "ピンが2つ未満なら出さない")
        let two = try XCTUnwrap(Chizu.googleMapsURL([pin(1), pin(2)]))
        XCTAssertEqual(two.absoluteString,
                       "https://www.google.com/maps/dir/?api=1&origin=35.010000,139.010000&destination=35.020000,139.020000&waypoints=&travelmode=transit")
        let many = try XCTUnwrap(Chizu.googleMapsURL((1...15).map(pin)))
        let q = try XCTUnwrap(URLComponents(url: many, resolvingAgainstBaseURL: false)?.queryItems)
        let waypoints = try XCTUnwrap(q.first { $0.name == "waypoints" }?.value).split(separator: "|")
        XCTAssertEqual(waypoints.count, 9, "経由地は9まで")
        XCTAssertEqual(waypoints.first, "35.020000,139.020000")
        XCTAssertEqual(waypoints.last, "35.140000,139.140000")
        XCTAssertEqual(q.first { $0.name == "origin" }?.value, "35.010000,139.010000")
        XCTAssertEqual(q.first { $0.name == "destination" }?.value, "35.150000,139.150000")
    }

    func testThinEvenly() {
        XCTAssertEqual(Chizu.thin(Array(0..<13), to: 9), [0, 2, 3, 5, 6, 8, 9, 11, 12])
        XCTAssertEqual(Chizu.thin([1, 2, 3], to: 9), [1, 2, 3])
    }

    // MARK: 名前のつかない自動記録（名前が住所の形の visit は一覧に出さない・地図は小さな点だけ・2026-11-29）

    private func bashoNamed(_ id: String, name: String, source: String, lat: Double? = 35.0, lng: Double? = 139.0,
                             at: String = "2026-11-27T12:00:00+09:00") -> Basho {
        Basho(id: id, at: at, name: name, lat: lat, lng: lng, source: source, createdAt: at, updatedAt: at)
    }

    func testIsAddressOnlyMatchesAddressFormVisits() {
        // 丁目を含む番地（天神2丁目1-1は公開の地名）
        XCTAssertTrue(Basho.isAddressOnly(name: "天神2丁目1-1", source: "visit"))
        // 丁目が無くても末尾が番地の形（数字-数字）
        XCTAssertTrue(Basho.isAddressOnly(name: "天神2-1", source: "visit"))
        // 地名も番地も取れなかったときの既定名
        XCTAssertTrue(Basho.isAddressOnly(name: Houmon.fallbackName, source: "visit"))
        // 施設名が付いた visit は住所の形ではない
        XCTAssertFalse(Basho.isAddressOnly(name: "天神駅", source: "visit"))
        // 手入力（manual）は名前が住所の形でもいつも false（今までどおり出す）
        XCTAssertFalse(Basho.isAddressOnly(name: "天神2丁目1-1", source: "manual"))
        XCTAssertFalse(Basho.isAddressOnly(name: Houmon.fallbackName, source: "manual"))
    }

    func testMergeHidesAddressOnlyVisitsFromTimelineButKeepsOthers() {
        let items = DayPage.merge(
            kakera: [],
            basho: [
                bashoNamed("B1", name: "天神2丁目1-1", source: "visit"),
                bashoNamed("B2", name: "天神駅", source: "visit"),
                bashoNamed("B3", name: "天神2丁目1-1", source: "manual"),
                bashoNamed("B4", name: Houmon.fallbackName, source: "visit"),
            ]
        )
        // 住所の形の自動記録（B1・B4）だけ一覧から消え、施設名のある visit（B2）と手入力（B3）は今までどおり出る
        XCTAssertEqual(items.map(\.id).sorted(), ["basho-B2", "basho-B3"])
    }

    func testChizuDotsOnlyAddressOnlyVisitsWithCoordinates() {
        let basho = [
            bashoNamed("B1", name: "天神2丁目1-1", source: "visit"),
            bashoNamed("B2", name: "天神駅", source: "visit"),
            bashoNamed("B3", name: "天神2丁目1-1", source: "manual"),
            bashoNamed("B4", name: "天神2-1", source: "visit", lat: nil, lng: nil), // 座標なしは出さない
        ]
        let dots = Chizu.dots(basho)
        XCTAssertEqual(dots.map(\.id), ["B1"])
    }

    func testTimelineAndMapNumbersStayAlignedWhenAddressOnlyVisitIsHidden() {
        let items = DayPage.merge(
            kakera: [],
            basho: [
                bashoAt("B1", "2026-11-27T07:00:00+09:00", 35.0, 139.0),
                bashoNamed("B2", name: "天神2丁目1-1", source: "visit", at: "2026-11-27T08:00:00+09:00"),
                bashoAt("B3", "2026-11-27T09:00:00+09:00", 35.5, 139.5),
            ]
        )
        // 一覧に出ない B2 は番号に数えない。一覧の番号と地図の番号は一致する
        let pins = Chizu.pins(items)
        XCTAssertEqual(pins.map(\.itemID), ["basho-B1", "basho-B3"])
        XCTAssertEqual(pins.map(\.number), [1, 2])
    }

    func testVisitIDIsStableULIDPerVisit() {
        let at = date("2026-11-27T14:05:31+09:00")
        let c = CLLocationCoordinate2D(latitude: 35.68123, longitude: 139.76712)
        let id = Houmon.visitID(arrival: at, coordinate: c)
        XCTAssertEqual(id.count, 26)
        XCTAssertNotNil(id.range(of: "^[0-9A-HJKMNP-TV-Z]{26}$", options: .regularExpression), "Web の isUlid を通る形")
        // 同じ訪問（同じ分・約100m以内）は同じ id
        XCTAssertEqual(id, Houmon.visitID(arrival: at.addingTimeInterval(10), coordinate: .init(latitude: 35.6814, longitude: 139.7669)))
        XCTAssertNotEqual(id, Houmon.visitID(arrival: at.addingTimeInterval(120), coordinate: c))
        XCTAssertNotEqual(id, Houmon.visitID(arrival: at, coordinate: .init(latitude: 35.70, longitude: 139.76712)))
        // 時刻の部分は到着の分（ULID の並びが時刻順になる）
        XCTAssertEqual(String(id.prefix(10)), String(ULID.make(date("2026-11-27T14:05:00+09:00")).prefix(10)))
    }

    // MARK: 段階5 月カレンダー・検索

    func testTsukiCells() {
        // 2026-11-01 は日曜（空き升なし）、2026-12-01 は火曜（空き2つ）
        let nov = Tsuki.cells("2026-11")
        XCTAssertEqual(nov.first!, "2026-11-01")
        XCTAssertEqual(nov.count, 30)
        let dec = Tsuki.cells("2026-12")
        XCTAssertEqual(Array(dec.prefix(3)), [nil, nil, "2026-12-01"])
        XCTAssertEqual(dec.last!, "2026-12-31")
        XCTAssertEqual(Tsuki.cells("2028-02").compactMap { $0 }.count, 29)
        XCTAssertEqual(Tsuki.shift("2026-12", by: 1), "2027-01")
        XCTAssertEqual(Tsuki.shift("2026-01", by: -1), "2025-12")
        XCTAssertEqual(Tsuki.title("2026-03"), "2026年3月")
        XCTAssertEqual(Tsuki.monthKey("2026-11-27"), "2026-11")
    }

    func testDaySearchDecodeAndMerge() throws {
        let json = #"{"results":[],"kakera":[{"id":"K1","written_at":"2026-11-03T18:30:00+09:00","excerpt":"銀杏"},{"id":"K0","written_at":"2026-11-03T09:00:00+09:00","excerpt":"銀杏2"}],"places":[{"id":"P1","at":"2026-11-03T10:00:00+09:00","name":"公園"},{"id":"P2","at":"2026-11-20T12:00:00+09:00","name":"駅"}]}"#
        struct E: Decodable { let kakera: [KakeraHit]?; let places: [PlaceHit]? }
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        let e = try d.decode(E.self, from: Data(json.utf8))
        let hits = DayHit.merge(kakera: e.kakera ?? [], places: e.places ?? [])
        XCTAssertEqual(hits.map(\.id), ["b-P2", "k-K1", "b-P1", "k-K0"])
        XCTAssertEqual(hits[1].day, "2026-11-03")
        XCTAssertEqual(hits[1].time, "18:30")
        // かたち一覧の検索だけを返す古い形（kakera・places が無い）でも読める
        let old = try d.decode(E.self, from: Data(#"{"results":[]}"#.utf8))
        XCTAssertTrue(DayHit.merge(kakera: old.kakera ?? [], places: old.places ?? []).isEmpty)
        // mood は Web から返ってくるが読まない（気分の表示は外した）
        let days = try d.decode([DaySummaryRow].self, from: Data(#"[{"date":"2026-11-25","kakera":0,"places":0,"mood":"疲"},{"date":"2026-11-26","kakera":1,"places":0,"mood":null}]"#.utf8))
        XCTAssertFalse(days[0].written)
        XCTAssertTrue(days[1].written)
    }

    func testPhotoRefs() {
        let r = DayPage.photoRefs(dayRefs: ["a", "b", "c"], hidden: ["b"], added: ["x", "a", "x", "y"])
        XCTAssertEqual(r.own, ["a", "c"])
        // その日に撮ったもの（外したものも含む）は足した側に出さない。重なりは1回
        XCTAssertEqual(r.added, ["x", "y"])
    }

    func testShownAtKeepsTimeOfDay() {
        let taken = date("2026-11-20T17:42:31+09:00")
        XCTAssertEqual(DayPage.shownAt(taken: taken, on: "2026-11-27"), date("2026-11-27T17:42:31+09:00"))
        XCTAssertEqual(JST.shortDate(taken), "11/20")
    }

    func testDefaultEntryDate() {
        let now = date("2026-11-28T15:42:10+09:00")
        // 今日は今
        XCTAssertEqual(DayPage.defaultEntryDate(day: "2026-11-28", items: [], now: now), now)
        // 過去の日で項目が無ければ 12:00
        XCTAssertEqual(DayPage.defaultEntryDate(day: "2026-11-27", items: [], now: now), date("2026-11-27T12:00:00+09:00"))
        // 過去の日は最後の項目（種類を問わず）の1分後
        let items = DayPage.merge(kakera: [kakera("K", "2026-11-27T09:00:00+09:00")], basho: [basho("B", "2026-11-27T19:30:00+09:00")])
        XCTAssertEqual(DayPage.defaultEntryDate(day: "2026-11-27", items: items, now: now), date("2026-11-27T19:31:00+09:00"))
        // 23:59 の後でも日を越えない
        let late = DayPage.merge(kakera: [kakera("K", "2026-11-27T23:59:30+09:00")], basho: [])
        XCTAssertEqual(JST.dayKey(DayPage.defaultEntryDate(day: "2026-11-27", items: late, now: now)), "2026-11-27")
    }

    func testEntryRange() {
        let now = date("2026-11-28T15:42:00+09:00")
        let today = DayPage.entryRange(day: "2026-11-28", now: now)
        XCTAssertEqual(today.lowerBound, date("2026-11-28T00:00:00+09:00"))
        XCTAssertEqual(today.upperBound, now)
        let past = DayPage.entryRange(day: "2026-11-27", now: now)
        XCTAssertEqual(past.upperBound, date("2026-11-27T23:59:00+09:00"))
    }

    func testDecodePlaceAsWebSendsIt() throws {
        let json = #"{"places":[{"id":"01JD0000000000000000000000","at":"2026-11-27T12:00:00+09:00","name":"駅","lat":35.5,"lng":139.25,"source":"manual","created_at":"x","updated_at":"y"},{"id":"01JD0000000000000000000001","at":"2026-11-27T13:00:00+09:00","name":"家","lat":null,"lng":null,"source":"visit","created_at":"x","updated_at":"y"}]}"#
        struct Envelope: Decodable { let places: [Basho] }
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        let places = try d.decode(Envelope.self, from: Data(json.utf8)).places
        XCTAssertEqual(places.map(\.name), ["駅", "家"])
        XCTAssertEqual(places[0].lat, 35.5)
        XCTAssertNil(places[1].lng)
        XCTAssertEqual(places[1].createdAt, "x")
    }

    private func materialGroup(_ source: String, items: Int = 1) -> MaterialGroup {
        MaterialGroup(source: source, label: source, count: items,
                      items: (0..<items).map { i in
                          Material(id: i, source: source, externalId: "\(i)", occurredAt: nil, date: "2026-11-27", title: "t", url: nil, detail: .null)
                      })
    }

    private func materialStatus(_ source: String, status: String) -> MaterialStatus {
        MaterialStatus(source: source, label: source, status: status, count: 0, reason: nil, runAt: nil, trigger: nil)
    }

    /// vault-log（ヘスティアとのやりとり）と Mac の作業（ambient）は港の収集は続けるが、かけら帳の画面には出さない
    /// （啓輔さん「やりとりは消してOK」2026-11-29・Mac の作業は 2026-11-30「思い出す材料を一覧に混ぜる」）
    func testMaterialsHidesVaultLogAndAmbient() {
        let groups = [materialGroup("tayori"), materialGroup("vault-log"), materialGroup("ambient")]
        XCTAssertEqual(MinatoMaterials.sortedGroups(groups).map(\.source), ["tayori"])

        let status = [materialStatus("vault-log", status: "error"), materialStatus("ambient", status: "error"), materialStatus("hevy", status: "error")]
        XCTAssertEqual(MinatoMaterials.errors(status).map(\.source), ["hevy"])
    }

    // MARK: 写真のまとまり（2026-11-29「写真をもっと大きく」）
    // ⚠️ PHAsset は public な初期化が無く（Photos ライブラリの取得でしか作れない）TimelinePhoto を直に組み立てられないので、
    //    まとまりの決め方の核（samePhotoGroup）だけを素のデータ（Date・CLLocation）で確かめる。
    //    間にかけら・予定が挟まれば分ける・段をまたぐ、は rows()/hours() の作りそのもの（写真を含まない
    //    testHoursGroupsByHourWithAllDayFirst と同じ道筋: .photo 以外は常に新しい行になるので構造上分かれる）

    private func loc(_ lat: Double, _ lng: Double) -> CLLocation { CLLocation(latitude: lat, longitude: lng) }

    func testSamePhotoGroupWithinTimeAndDistance() {
        let a = date("2026-11-27T10:00:00+09:00")
        // 9分後・約90m → 同じまとまり
        XCTAssertTrue(DayPage.samePhotoGroup(prevAt: a, prevLocation: loc(35.0, 139.0),
                                              at: a.addingTimeInterval(9 * 60), location: loc(35.0, 139.001)))
    }

    func testSamePhotoGroupBreaksOnTime() {
        let a = date("2026-11-27T10:00:00+09:00")
        // 10分ぴったりは同じ、10分1秒は分ける（位置は同じ）
        XCTAssertTrue(DayPage.samePhotoGroup(prevAt: a, prevLocation: loc(35.0, 139.0), at: a.addingTimeInterval(10 * 60), location: loc(35.0, 139.0)))
        XCTAssertFalse(DayPage.samePhotoGroup(prevAt: a, prevLocation: loc(35.0, 139.0), at: a.addingTimeInterval(10 * 60 + 1), location: loc(35.0, 139.0)))
    }

    func testSamePhotoGroupBreaksOnDistance() {
        let a = date("2026-11-27T10:00:00+09:00")
        // 時間は近くても（1分後）150m を超える位置なら分ける（約1.1km）
        XCTAssertFalse(DayPage.samePhotoGroup(prevAt: a, prevLocation: loc(35.0, 139.0), at: a.addingTimeInterval(60), location: loc(35.01, 139.0)))
    }

    func testSamePhotoGroupWithoutLocationJudgesByTimeOnly() {
        let a = date("2026-11-27T10:00:00+09:00")
        // どちらかに位置が無ければ時間だけで判断（10分以内ならまとめる）
        XCTAssertTrue(DayPage.samePhotoGroup(prevAt: a, prevLocation: nil, at: a.addingTimeInterval(5 * 60), location: loc(35.0, 139.0)))
        XCTAssertTrue(DayPage.samePhotoGroup(prevAt: a, prevLocation: loc(35.0, 139.0), at: a.addingTimeInterval(5 * 60), location: nil))
        XCTAssertTrue(DayPage.samePhotoGroup(prevAt: a, prevLocation: nil, at: a.addingTimeInterval(5 * 60), location: nil))
        XCTAssertFalse(DayPage.samePhotoGroup(prevAt: a, prevLocation: nil, at: a.addingTimeInterval(11 * 60), location: nil))
    }

    // MARK: 写真に付けるコメント（写真の id は端末の localIdentifier・紐づけは「photo|id」）

    private final class FakeAsset: PHAsset, @unchecked Sendable {
        var rid = ""
        var cd = Date()
        override var localIdentifier: String { rid }
        override var creationDate: Date? { cd }
    }

    private func photo(_ ref: String, _ at: String) -> TimelinePhoto {
        let a = FakeAsset(); a.rid = ref; a.cd = date(at)
        return TimelinePhoto(asset: a, shownAt: a.cd, added: false)
    }

    private func note(_ id: String, _ at: String) -> Kakera {
        Kakera(id: id, body: "本文 \(id)", writtenAt: at, katachiId: nil, updatedAt: at)
    }

    func testPhotoCommentKey() {
        XCTAssertEqual(PhotoComments.key("AB/L0/001"), "photo|AB/L0/001")
    }

    func testPhotoCommentComesRightAfterPhotoGroup() {
        let p1 = photo("P1", "2026-11-27T12:30:00+09:00"), p2 = photo("P2", "2026-11-27T12:33:00+09:00")
        let c = note("C1", "2026-11-27T12:30:00+09:00")
        let before = note("K0", "2026-11-27T11:00:00+09:00"), after = note("K9", "2026-11-27T12:40:00+09:00")
        let items = DayPage.merge(kakera: [before, c, after], basho: [], photos: [p1, p2], links: ["C1": "photo|P1"])
        let rows = DayPage.rows(items)
        // 写真2枚は1つのまとまり（P1 のコメントが間に挟まっても分けない）で、コメントはそのすぐ下
        XCTAssertEqual(rows.map(\.id), ["kakera-K0", "photos-P1", "photocomment-C1", "kakera-K9"])
        XCTAssertEqual(rows[2].minuteLabel, "")
        XCTAssertEqual(rows[2].timeLabel, "12:30")
        if case .photos(let ps) = rows[1] { XCTAssertEqual(ps.map(\.ref), ["P1", "P2"]) } else { XCTFail("まとまりのはず") }
    }

    func testPhotoCommentsKeepWrittenOrderAndStayInGroupBlock() {
        // 11:58 と 12:02 は1つのまとまり。コメントは「11」の段のまとまりの下に付いていく
        let p1 = photo("P1", "2026-11-27T11:58:00+09:00"), p2 = photo("P2", "2026-11-27T12:02:00+09:00")
        let c1 = note("C1", "2026-11-27T12:02:00+09:00"), c2 = note("C2", "2026-11-27T11:58:00+09:00")
        let items = DayPage.merge(kakera: [c1, c2], basho: [], photos: [p1, p2], links: ["C1": "photo|P2", "C2": "photo|P1"])
        let blocks = DayPage.hours(items)
        XCTAssertEqual(blocks.map(\.label), ["11"])
        XCTAssertEqual(blocks[0].rows.map(\.id), ["photos-P1", "photocomment-C2", "photocomment-C1"])
    }

    func testPhotoCommentWithoutPhotoIsPlainKakera() {
        // 写真を外した日（または別の写真の鍵）は、ふつうのかけらとして自分の時刻に出る
        let c = note("C1", "2026-11-27T12:30:00+09:00")
        let items = DayPage.merge(kakera: [c], basho: [], photos: [photo("P2", "2026-11-27T09:00:00+09:00")], links: ["C1": "photo|P1"])
        XCTAssertEqual(items.map(\.id), ["photo-P2", "kakera-C1"])
        XCTAssertEqual(DayPage.merge(kakera: [c], basho: [], links: ["C1": "photo|P1"]).map(\.id), ["kakera-C1"])
    }

    func testPhotoCommentAtIsPhotoTime() {
        let p = photo("P1", "2026-11-27T12:30:00+09:00")
        XCTAssertEqual(PhotoComments.commentAt(p), date("2026-11-27T12:30:00+09:00"))
    }
}
