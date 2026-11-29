import XCTest

/// UI テストの共通（2026-11-29 整理）。
/// - つなぎ先は make fixture の擬似データ（ios/build/fixture）を make dev-up で立てたかけら帳 :4321・港 :8793。
///   テストの中で D1 を入れ替えない。自分で足したもの・外した印だけを後始末する（作り直すなら make fixture）
/// - 開く日は起動引数 -kakeraDate で固定する（その日が「今日」になって開く）。今日の日付にも「前の日へ」にも頼らない
/// - シミュレータは Kakera-Fixture（写真・予定・軌跡入り・写真とカレンダーの許可済み）
enum Fixture {
    static let kakera = "http://127.0.0.1:4321"
    static let minato = "http://127.0.0.1:8793"
    /// 主な日: かけら6件・場所3件（上野公園・アメ横（自動）・名前だけの店）・写真3枚・予定・東京の軌跡・港の材料
    static let day = "2026-11-27"
    /// 写真のまとまり（1・2・3・4・6枚）の日
    static let photoGroupDay = "2026-11-08"
    /// 軌跡の日（make fixture が入れる。scripts/fixture.sh の -kakeraFakeTrack と同じ値にしておく＝同じ点は二重にならない）
    static let longTrackDay = "2026-11-25"
    static let shortTrackDay = "2026-11-26"
    static let longTrack = "fukuoka-long,40,2026-11-25T09:00:00+09:00,150"
    static let shortTrack = "fukuoka,30,2026-11-26T10:00:00+09:00,120"
    static let longTrackCount = 40
    static let shortTrackCount = 30
    /// 何も無い日
    static let emptyDay = "2026-11-04"
}

class KakeraUITestCase: XCTestCase {
    var app: XCUIApplication!
    var shots: URL?
    /// スクリーンショットのファイル名の頭（ios/build/<頭>-<名前>.png）
    class var shotPrefix: String { "shot" }

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        if let dir = ProcessInfo.processInfo.environment["KAKERA_SHOTS"] { shots = URL(fileURLWithPath: dir) }
    }

    /// date を「今日」にして開く（-kakeraDate は先に置く。起動引数は最初のものが効く）。別の日から足した写真の印は毎回空から
    func launch(date: String, _ extra: [String] = []) {
        if app.state != .notRunning { app.terminate() }
        app.launchArguments = ["-kakeraDate", date, "-kakeraBaseURL", Fixture.kakera, "-minatoBaseURL", Fixture.minato,
                               "-kakeraResetPhotoAdds"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["dayTitle"].waitForExistence(timeout: 30), "1日のページが開く")
    }

    func shot(_ name: String, prefix: String? = nil) {
        let p = prefix ?? Self.shotPrefix
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let a = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        a.name = "\(p)-\(name)"
        a.lifetime = .keepAlways
        add(a)
        if let shots { try? png.write(to: shots.appendingPathComponent("\(p)-\(name).png")) }
    }

    func any(_ pred: String, _ arg: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: pred, arg)).firstMatch
    }

    /// 行は子の文字がまとまって一つの要素になることがあるので、ラベルに含むもので探す
    func text(_ t: String) -> XCUIElement { any("label CONTAINS %@", t) }
    func byID(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    func photo(_ hhmm: String) -> XCUIElement { any("label == %@", "写真 \(hhmm)") }

    /// 見出し（上）と下の帯（下）のあいだに、要素が収まって見えているか。
    /// 下の帯の裏にある行も isHittable になるので、位置でも見る（写真が大きくなり、帯の裏の写真を押していた・2026-11-29）
    func isOnScreen(_ e: XCUIElement) -> Bool {
        guard e.exists, e.isHittable else { return false }
        let f = e.frame, h = app.frame.height
        return f.minY >= 100 && f.maxY <= h - 105 || (f.height > h - 205 && f.minY < h / 2 && f.maxY > h / 2)
    }

    /// 見えるまで送る。位置が分かれば向きは位置で決め、分からなければ up の向きへ。小刻みに引く（swipe は送りすぎる）
    func scrollToShow(_ e: XCUIElement, up: Bool = true, times: Int = 16) {
        for _ in 0..<times where !isOnScreen(e) {
            var toUp = up
            if e.exists, e.frame.height > 0 {
                if e.frame.maxY > app.frame.height - 105 { toUp = true } else if e.frame.minY < 100 { toUp = false }
            }
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: toUp ? 0.7 : 0.3))
            let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: toUp ? 0.3 : 0.7))
            a.press(forDuration: 0.05, thenDragTo: b)
        }
    }

    func toTop() { for _ in 0..<6 { app.swipeDown() } }

    func waitFor(_ seconds: TimeInterval = 20, _ cond: @escaping () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if cond() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        return cond()
    }

    // MARK: - 検証用のかけら帳の API（後始末と、入ったかの確かめだけに使う）

    @discardableResult
    func call(_ method: String, _ path: String, json: [String: Any]? = nil) -> Data? {
        var req = URLRequest(url: URL(string: Fixture.kakera + path)!)
        req.httpMethod = method
        req.setValue(Fixture.kakera, forHTTPHeaderField: "Origin")
        if let json {
            req.httpBody = try? JSONSerialization.data(withJSONObject: json)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let sem = DispatchSemaphore(value: 0)
        var out: Data?
        URLSession.shared.dataTask(with: req) { d, _, _ in out = d; sem.signal() }.resume()
        sem.wait()
        return out
    }

    func places(_ day: String) -> [[String: Any]] {
        guard let d = call("GET", "/api/place?date=\(day)"),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [] }
        return o["places"] as? [[String: Any]] ?? []
    }

    func kakera(_ day: String) -> [[String: Any]] {
        guard let d = call("GET", "/api/kakera?date=\(day)"),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [] }
        return o["kakera"] as? [[String: Any]] ?? []
    }

    /// 前の回に「外した」予定・写真の印を取る（fixture には外した印は無い）
    func clearHidden(_ day: String) {
        struct E: Decodable { struct R: Decodable { let kind: String; let ref: String }; let hidden: [R] }
        guard let d = call("GET", "/api/timeline-hidden?date=\(day)"), let e = try? JSONDecoder().decode(E.self, from: d) else { return }
        for h in e.hidden {
            let ref = h.ref.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? h.ref
            call("DELETE", "/api/timeline-hidden?kind=\(h.kind)&ref=\(ref)")
        }
    }

    // MARK: - 許可（Kakera-Fixture は写真・カレンダーを許可済み。make shots-photos / shots-events が取り消したときだけ出る）

    /// 写真の理由の案内が出ていれば押して「フルアクセス」。出たら true
    @discardableResult
    func allowPhotosIfAsked(timeout: TimeInterval = 5, shotName: String? = nil) -> Bool {
        let ask = app.buttons["allowTimelinePhotos"]
        guard ask.waitForExistence(timeout: timeout) else { return false }
        if let shotName { shot(shotName) }
        ask.tap()
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let full = sb.buttons.matching(NSPredicate(format: "label CONTAINS 'フル' OR label CONTAINS 'Full' OR label CONTAINS 'すべて'")).firstMatch
        if full.waitForExistence(timeout: 10) { full.tap() }
        return true
    }

    @discardableResult
    func allowCalendarIfAsked(timeout: TimeInterval = 5, shotName: String? = nil) -> Bool {
        let ask = app.buttons["allowTimelineEvents"]
        guard ask.waitForExistence(timeout: timeout) else { return false }
        if let shotName { shot(shotName) }
        ask.tap()
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ok = sb.buttons.matching(NSPredicate(format: "label CONTAINS 'フル' OR label CONTAINS 'Full' OR label == 'OK' OR label == '許可'")).firstMatch
        if ok.waitForExistence(timeout: 10) { ok.tap() }
        return true
    }
}
