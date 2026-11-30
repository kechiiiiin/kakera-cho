#if DEBUG
import SwiftUI
import UIKit
import Photos

// 検査だけ（DEBUG）: 場面の台帳と、検査用の起動引数の読み口（ここ1か所。ほかのファイルは起動引数を読まない）。
// かけら帳・すぐ届く作り設計 段階2。
//
//   make snap SCENE=<名前>  … -kakeraFixtureAPI（録った応答）＋ -kakeraScene <名前> ＋ -kakeraShot <出力先>
//     → 場面を開き、読み込みが全部済んだ合図（通信が止まった）で、画面を PNG に・主な部品の位置を JSON に書いて終わる
//     → -kakeraShotAt 0,100,300,1000 なら、場面の操作（写真を貼るなど）の後、その時刻（ms）ごとに撮る
//
// 起動引数の一覧（make shot・fixture.sh から使う古いものも、読むのはここだけ）:
//   -kakeraScene <名前>  -kakeraShot <出力の頭（拡張子なし）>  -kakeraShotAt <ms,ms,…>
//   -kakeraFixtureAPI <Fixtures/api の絶対パス>  -kakeraFixtureRecord  -kakeraFixtureDelay <写真の遅れ ms>
//   -kakeraBaseURL / -minatoBaseURL <URL|reset>  -kakeraDate YYYY-MM-DD[THH:mm]
//   -kakeraOpen <katachi|compose|nikki|words>  -kakeraPush read:<id>,convert:<id>,…  -kakeraOpenEditor  -kakeraDemoPastedPhoto
//   -kakeraScrollTo <map|行の id>  -kakeraSeedEvents YYYY-MM-DD  -kakeraResetPhotoAdds  -kakeraDryRunUpload
//   -kakeraFakeTrack "名前,点,開始,分"（繰り返し可）  -kakeraResetTrack  -kakeraFakeVisit "lat,lng,時刻"（繰り返し可）  -kakeraResetVisits
// （トークンの流し込み -kakeraAccessId / -kakeraAccessSecret は検査用ではないので App/Core/Config.swift の LaunchConfig に残す）

enum LaunchArgs {
    static let all = ProcessInfo.processInfo.arguments
    static func has(_ flag: String) -> Bool { all.contains(flag) }
    static func value(_ flag: String) -> String? {
        guard let i = all.firstIndex(of: flag), all.index(after: i) < all.endIndex else { return nil }
        return all[all.index(after: i)]
    }
    static func values(_ flag: String) -> [String] {
        all.enumerated().compactMap { i, a in a == flag && i + 1 < all.count ? all[i + 1] : nil }
    }
}

/// 場面（または古い起動引数）が画面に頼むこと。画面は DEBUG のときこれを読むだけ
@MainActor
final class SceneRequest {
    static let shared = SceneRequest()
    var openApp: AppStart?
    var push: [String] = []
    var openEditor = false
    /// 書く欄が開いてキーボードが出たら、見本の写真をこの縦横比（高さ÷幅）で貼る
    var pastePhotoAspect: CGFloat?
    /// 書く欄を開くときの本文（新しいかけらとして・キーボードあり）
    var editorBody: String?
    /// 写真を貼った後、キーボードを閉じる
    var hideKeyboardAfterPaste = false
    var scrollTo: String?
    var seedEventsDay: String?
    var resetPhotoAdds = false
    var dryRunUpload = false
    /// 一覧に足す見本の写真（端末のライブラリは許可できないので、絵の無い見本の写真で段の並びだけ見る）: (写真の id, 時刻)
    var fakePhotos: [(ref: String, at: Date)] = []
}

/// 見本の写真（Photos のライブラリに無い。id と撮影時刻だけを持つ。絵は読めず、一覧では灰色の枠になる）
final class FakePHAsset: PHAsset, @unchecked Sendable {
    var fakeRef = ""
    var fakeDate = Date()
    override var localIdentifier: String { fakeRef }
    override var creationDate: Date? { fakeDate }
    static func make(_ ref: String, _ at: Date) -> FakePHAsset { let a = FakePHAsset(); a.fakeRef = ref; a.fakeDate = at; return a }
}

/// 場面の台帳。名前 → その状態の画面を組む（日付と、画面に頼むこと）
struct SceneDef {
    let name: String
    let note: String
    var day = "2026-11-27"
    /// 撮る前に場面の操作（キーボードが出た・写真を貼った・送った）を待つか
    var needsAction = false
    let build: @MainActor (SceneRequest) -> Void
}

enum Scenes {
    static let fakePhotoRef = "fixture-photo-1/L0/001"
    static let fixtureKatachi = "01M8G1XQZ1N3GHFZ1HTWAQMXAM"

    static let table: [SceneDef] = [
        SceneDef(name: "day", note: "きょうの一覧（2026-11-27）") { _ in },
        SceneDef(name: "day.photo-comment", note: "写真の段（2枚）のすぐ下に、写真に付けたコメントが出ている（2026-11-28・見本の写真）", day: "2026-11-28") {
            $0.fakePhotos = [(Scenes.fakePhotoRef, JST.parse("2026-11-28T12:30:00+09:00") ?? Date()),
                             ("fixture-photo-2", JST.parse("2026-11-28T12:33:00+09:00") ?? Date())]
        },
        SceneDef(name: "day.map", note: "きょうの地図の節まで送ったところ", needsAction: true) { $0.scrollTo = "map" },
        SceneDef(name: "editor.empty", note: "新しいかけらを書く画面（キーボードあり）", needsAction: true) { $0.openEditor = true },
        SceneDef(name: "editor.pasted-photo", note: "末尾に横長の写真（4:3）を貼った直後・キーボードあり", needsAction: true) {
            $0.openEditor = true; $0.pastePhotoAspect = 1200.0 / 1600.0
        },
        SceneDef(name: "editor.pasted-photo-portrait", note: "末尾に縦長の写真（3:4）を貼った直後・キーボードあり", needsAction: true) {
            $0.openEditor = true; $0.pastePhotoAspect = 1600.0 / 1200.0
        },
        // 仮の縦横比（0.75）とも、キーボードがあるときの高さの上限とも違う高さになる比。読み込み前から最終の高さで空くかを見分ける
        SceneDef(name: "editor.pasted-photo-wide", note: "末尾に横に細長い写真（3:1）を貼った直後・キーボードあり", needsAction: true) {
            $0.openEditor = true; $0.pastePhotoAspect = 1.0 / 3.0
        },
        // 文の間の写真2枚（寸法の分からない既存の写真・読み込みは 600ms 遅れる）と YouTube の埋め込み。カーソルは末尾
        SceneDef(name: "editor.photos-in-text", note: "文の間に写真2枚（縦長・横長・寸法は読み込むまで分からない）と埋め込み", needsAction: true) {
            $0.openEditor = true
            $0.editorBody = "朝の散歩。\n![](/api/photo/kakera/fixture/sample-900x1200.jpg)\n川沿いを歩いた。\n![](/api/photo/kakera/fixture/sample-1600x900.jpg)\n"
                + "https://youtu.be/dQw4w9WgXcQ\n帰りにパンを買った。"
        },
        SceneDef(name: "editor.pasted-photo-kb-hide", note: "末尾に横長の写真を貼った後、キーボードを閉じたところ", needsAction: true) {
            $0.openEditor = true; $0.pastePhotoAspect = 1200.0 / 1600.0; $0.hideKeyboardAfterPaste = true
        },
        SceneDef(name: "katachi.read", note: "かたち（2026-11-27）を読む画面") {
            $0.openApp = .katachi; $0.push = ["read:\(fixtureKatachi)"]
        },
        SceneDef(name: "convert", note: "かたち（2026-11-27）の変換（名前・写真）") {
            $0.openApp = .katachi; $0.push = ["convert:\(fixtureKatachi)"]
        },
    ]

    nonisolated(unsafe) private(set) static var current: SceneDef?

    /// KakeraApp.init の最初に呼ぶ（最初の API.shared より前）
    @MainActor
    static func configure() {
        for (flag, s) in [("-kakeraBaseURL", Service.kakera), ("-minatoBaseURL", .minato)] {
            if let v = LaunchArgs.value(flag) { ServerConfig.setDebugURL(s, v) }
        }
        if let root = LaunchArgs.value("-kakeraFixtureAPI") {
            FixtureURLProtocol.install(root: URL(fileURLWithPath: root, isDirectory: true), record: LaunchArgs.has("-kakeraFixtureRecord"),
                                       photoDelayMs: LaunchArgs.value("-kakeraFixtureDelay").flatMap(Int.init))
        }
        let r = SceneRequest.shared
        if let name = LaunchArgs.value("-kakeraScene") {
            guard let def = table.first(where: { $0.name == name }) else {
                print("❌ 場面がありません: \(name)（\(table.map(\.name).joined(separator: "・"))）")
                exit(2)
            }
            current = def
            JST.fixNow(def.day)
            def.build(r)
        }
        // 古い起動引数（make shot・fixture.sh）。場面より後に読むので、こちらが勝つ
        if let d = LaunchArgs.value("-kakeraDate") { JST.fixNow(d) }
        if let v = LaunchArgs.value("-kakeraOpen") { r.openApp = AppStart(rawValue: v) }
        if let v = LaunchArgs.value("-kakeraPush") { r.push = v.split(separator: ",").map(String.init) }
        if LaunchArgs.has("-kakeraOpenEditor") { r.openEditor = true }
        if LaunchArgs.has("-kakeraDemoPastedPhoto") { r.pastePhotoAspect = 1200.0 / 1600.0 }
        if let v = LaunchArgs.value("-kakeraScrollTo") { r.scrollTo = v }
        if let v = LaunchArgs.value("-kakeraSeedEvents") { r.seedEventsDay = v }
        if LaunchArgs.has("-kakeraResetPhotoAdds") { r.resetPhotoAdds = true }
        if LaunchArgs.has("-kakeraDryRunUpload") { r.dryRunUpload = true }
        SceneProbe.startObserving()
        if let out = LaunchArgs.value("-kakeraShot") {
            let at = LaunchArgs.value("-kakeraShotAt").map { $0.split(separator: ",").compactMap { Int($0) } }
            Task { @MainActor in await SceneShooter.run(base: out, at: at) }
        }
    }

    /// 擬似の訪問・軌跡（fixture.sh が入れる）。VisitRecorder.resume より前に
    @MainActor
    static func applyFakeLocations() async {
        await VisitRecorder.shared.applyFake(resetVisits: LaunchArgs.has("-kakeraResetVisits"), visits: LaunchArgs.values("-kakeraFakeVisit"),
                                             resetTrack: LaunchArgs.has("-kakeraResetTrack"), tracks: LaunchArgs.values("-kakeraFakeTrack"))
    }

    /// 書く欄が開いたとき（EditorView の .task）。キーボードが出るのを待ち、頼まれていれば見本の写真を貼り、操作の済みを知らせる
    @MainActor
    static func runEditor(_ editor: MarkdownEditorController) async {
        SceneProbe.editor = editor
        let r = SceneRequest.shared
        guard r.openEditor || r.pastePhotoAspect != nil else { return }
        await SceneProbe.waitKeyboardShown(timeout: 3)
        if let a = r.pastePhotoAspect { await editor.demoPasteTestPhoto(aspect: a) }
        if r.hideKeyboardAfterPaste {
            editor.textView.resignFirstResponder()
            let end = Date().addingTimeInterval(2)
            while SceneProbe.keyboardShownAt != nil, Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
        }
        SceneShooter.markAction()
    }

    /// 1日の画面が読み終えたら頼まれた所まで送る（決め打ちの待ちではなく、通信が止まるのを待つ）
    @MainActor
    static func scrollIfAsked(_ proxy: ScrollViewProxy) async {
        guard let target = SceneRequest.shared.scrollTo else { return }
        await SceneShooter.waitLoaded()
        withAnimation(nil) { proxy.scrollTo(target, anchor: .top) }
        try? await Task.sleep(for: .milliseconds(50))
        SceneShooter.markAction()
    }
}

/// 撮るときに読む部品の位置（画面の側から入れる）
@MainActor
enum SceneProbe {
    weak static var editor: MarkdownEditorController?
    /// 道具の帯（MarkdownToolbar）の位置（ウィンドウの座標）
    static var toolbar: CGRect?
    static var keyboardFrame: CGRect?
    static var keyboardShownAt: Date?
    private static var observing = false

    static func startObserving() {
        guard !observing else { return }
        observing = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { n in
            let f = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
            MainActor.assumeIsolated { keyboardFrame = f }
        }
        nc.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { n in
            let f = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
            MainActor.assumeIsolated { keyboardFrame = f; keyboardShownAt = Date() }
        }
        nc.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { keyboardFrame = nil; keyboardShownAt = nil }
        }
    }

    static func waitKeyboardShown(timeout: TimeInterval) async {
        let end = Date().addingTimeInterval(timeout)
        while keyboardShownAt == nil, Date() < end { try? await Task.sleep(for: .milliseconds(30)) }
    }
}

/// 読み込みが済んだ合図で撮って、PNG と JSON を書いて終わる
@MainActor
enum SceneShooter {
    private static var actionAt: Date?
    private static let launchedAt = Date()

    static func markAction() { if actionAt == nil { actionAt = Date() } }

    /// 通信が止まって 0.4 秒（録った応答のとき）。本物のサーバーのときは通信を数えられないので 2 秒待つだけ
    static func waitLoaded(timeout: TimeInterval = 15) async {
        guard FixtureURLProtocol.root != nil else { try? await Task.sleep(for: .seconds(2)); return }
        let end = Date().addingTimeInterval(timeout)
        try? await Task.sleep(for: .milliseconds(300))
        while !FixtureTraffic.shared.isIdle(quiet: 0.4), Date() < end { try? await Task.sleep(for: .milliseconds(50)) }
    }

    static func run(base: String, at: [Int]?) async {
        let def = Scenes.current
        var t0 = Date()
        if def?.needsAction == true {
            let end = Date().addingTimeInterval(25)
            while actionAt == nil, Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
            t0 = actionAt ?? Date()
        } else {
            // 画面が出てから（入れ替わりの動きが落ち着く分）
            while Date().timeIntervalSince(launchedAt) < 1.0 { try? await Task.sleep(for: .milliseconds(50)) }
        }
        var written: [String] = []
        if let at, !at.isEmpty {
            for ms in at.sorted() {
                let due = t0.addingTimeInterval(TimeInterval(ms) / 1000)
                let wait = due.timeIntervalSinceNow
                if wait > 0 { try? await Task.sleep(for: .milliseconds(Int(wait * 1000))) }
                written.append(shoot("\(base)@\(ms)ms", sinceAction: Date().timeIntervalSince(t0), label: "\(ms)ms"))
            }
        } else {
            await waitLoaded()
            try? await Task.sleep(for: .milliseconds(150)) // 最後の描き直し
            written.append(shoot(base, sinceAction: Date().timeIntervalSince(t0), label: nil))
        }
        try? (written.joined(separator: "\n") + "\n").write(toFile: base + ".done", atomically: true, encoding: .utf8)
        exit(0)
    }

    private static func shoot(_ path: String, sinceAction: TimeInterval, label: String?) -> String {
        let image = capture()
        if let data = image?.pngData() { try? data.write(to: URL(fileURLWithPath: path + ".png")) }
        var o = measure()
        o["scene"] = Scenes.current?.name ?? NSNull()
        o["at"] = label ?? NSNull()
        o["ms_since_action"] = Int(sinceAction * 1000)
        o["image"] = image.map { ["w": Int($0.size.width * $0.scale), "h": Int($0.size.height * $0.scale), "scale": $0.scale] } ?? NSNull()
        if let json = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
            try? json.write(to: URL(fileURLWithPath: path + ".json"))
        }
        return path
    }

    /// 前面のウィンドウ（キーボードのものも）を重ねて1枚に
    private static func capture() -> UIImage? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).filter { !$0.isHidden }.sorted { $0.windowLevel < $1.windowLevel }
        guard let screen = windows.first?.windowScene?.screen else { return nil }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = screen.scale
        return UIGraphicsImageRenderer(bounds: screen.bounds, format: fmt).image { _ in
            for w in windows { w.drawHierarchy(in: w.frame, afterScreenUpdates: true) }
        }
    }

    private static func r(_ c: CGRect) -> [String: Double] {
        ["x": round1(c.minX), "y": round1(c.minY), "w": round1(c.width), "h": round1(c.height), "bottom": round1(c.maxY)]
    }
    private static func round1(_ v: CGFloat) -> Double { (Double(v) * 10).rounded() / 10 }

    /// 主な部品の位置。書く欄の中の位置（content）は本文の座標（スクロールに依らない）、window は画面の上の座標
    private static func measure() -> [String: Any] {
        var o: [String: Any] = [:]
        let screen = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen.bounds ?? .zero
        o["screen"] = ["w": screen.width, "h": screen.height]
        let kb = SceneProbe.keyboardFrame.flatMap { $0.minY < screen.height - 1 && $0.height > 0 ? $0 : nil }
        o["keyboard_top"] = kb.map { round1($0.minY) } ?? NSNull()
        o["toolbar"] = SceneProbe.toolbar.map(r) ?? NSNull()
        guard let tv = SceneProbe.editor?.textView, tv.window != nil else { return o }
        let visible = tv.convert(tv.bounds, to: nil)
        var e: [String: Any] = [
            "window": r(visible),
            "content_size": ["w": round1(tv.contentSize.width), "h": round1(tv.contentSize.height)],
            "content_offset": ["x": round1(tv.contentOffset.x), "y": round1(tv.contentOffset.y)],
            "text_length": (tv.textStorage.string as NSString).length,
            "first_responder": tv.isFirstResponder,
        ]
        let caret = tv.selectedTextRange.map { tv.caretRect(for: $0.end) }
        if let caret { e["caret"] = r(caret); e["caret_window"] = r(tv.convert(caret, to: nil)) }
        let boards = tv.debugBoards
        e["boards"] = boards.map { b -> [String: Any] in
            let w = tv.convert(b.frame, to: nil)
            let v = w.intersection(visible)
            return ["kind": b.kind, "url": b.url ?? NSNull(), "content": r(b.frame), "window": r(w),
                    "visible": v.isNull || v.isEmpty ? NSNull() : r(v), "image_loaded": b.imageLoaded]
        }
        o["editor"] = e
        // 12-01 の不具合の条件（最後の写真の板について）
        if let last = boards.last(where: { $0.kind == "photo" }) {
            let w = tv.convert(last.frame, to: nil)
            let v = w.intersection(visible)
            var c: [String: Any] = [
                "content_covers_board": tv.contentSize.height + 0.5 >= last.frame.maxY,
            ]
            if let caret { c["caret_below_board"] = caret.minY + 0.5 >= last.frame.maxY }
            let vis = v.isNull || v.isEmpty ? nil : v
            c["board_clear_of_toolbar"] = vis.map { b in SceneProbe.toolbar.map { !b.insetBy(dx: 0, dy: 0.5).intersects($0) } ?? true } ?? true
            c["board_clear_of_keyboard"] = vis.map { b in kb.map { b.maxY <= $0.minY + 0.5 } ?? true } ?? true
            c["board_visible"] = vis != nil
            // 添付にしてから: 記法の文字が欄に無い・文字の行が板に重ならない・板どうしも重ならない
            c["no_photo_markup"] = !tv.textStorage.string.contains("](/api/photo/")
            c["text_clear_of_boards"] = !tv.debugTextOverlapsBoards()
            let frames = boards.map(\.frame)
            c["boards_disjoint"] = !frames.enumerated().contains { i, f in frames.dropFirst(i + 1).contains { $0.insetBy(dx: 0, dy: 0.5).intersects(f) } }
            o["checks"] = c
        }
        return o
    }
}
#endif
