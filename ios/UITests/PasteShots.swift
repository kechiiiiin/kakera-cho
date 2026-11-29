import UIKit
import XCTest

/// クリップボードのスクリーンショット（画像）の貼り付け（かけら帳ネイティブ化設計「書く欄」・Web 版と同じ決まり:
/// 他所からの貼り付けは文字だけ・画像だけの貼り付けは写真に）。ローカルのかけら帳（astro dev :4321・DEV_BYPASS_AUTH）に
/// 向けて起動し、要所で build/ に paste-*.png を書く（`make test` には入れない・ローカルの Worker が要る）。
/// `make down` の対象ではない独自のシミュレータ（Kakera-Paste）で回す想定
final class PasteShots: XCTestCase {
    private var app: XCUIApplication!
    private var shots: URL?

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
        if let shots { try? png.write(to: shots.appendingPathComponent("paste-\(name).png")) }
        let buildDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build")
        try? png.write(to: buildDir.appendingPathComponent("paste-\(name).png"))
    }

    private func byID(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// 赤一色の小さな画像（ネットワークも写真ライブラリも要らない）
    private static func testImage(_ color: UIColor = .red) -> UIImage {
        let size = CGSize(width: 40, height: 30)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    /// 書く欄を開く（下の帯の「かけらを書く」が空のときの ＋ ＝ onWrite）
    private func openWriteScreen() -> XCUIElement {
        let add = byID("entryAdd")
        XCTAssertTrue(add.waitForExistence(timeout: 30), "下の帯の ＋ がある")
        add.tap()
        let bodyEditor = byID("bodyEditor")
        XCTAssertTrue(bodyEditor.waitForExistence(timeout: 10), "書く画面が開く")
        return bodyEditor
    }

    /// 長押しして出る「ペースト」（ja なら「ペースト」・en なら「Paste」）を押す。無ければ ⌘V で（外付けキーボード相当・同じ paste(_:) を呼ぶ）
    private func paste(on element: XCUIElement) {
        element.press(forDuration: 1.0)
        let item = app.menuItems.matching(NSPredicate(format: "label == 'ペースト' OR label == 'Paste'")).firstMatch
        if item.waitForExistence(timeout: 5) {
            item.tap()
        } else {
            element.typeKey("v", modifierFlags: .command)
        }
    }

    /// 受け入れ条件: 画像だけのクリップボードを「ペースト」すると写真として入る（長押しメニューに「ペースト」が出ることも含む）
    func testPasteImageBecomesPhoto() {
        let bodyEditor = openWriteScreen()
        bodyEditor.tap()

        UIPasteboard.general.image = Self.testImage()

        bodyEditor.press(forDuration: 1.0)
        let pasteItem = app.menuItems.matching(NSPredicate(format: "label == 'ペースト' OR label == 'Paste'")).firstMatch
        XCTAssertTrue(pasteItem.waitForExistence(timeout: 5), "画像があるとき長押しメニューに「ペースト」が出る")
        shot("menu-with-image")
        pasteItem.tap()

        // アップロード中は uploading の文字が出る。終われば本文に写真の行が入り、絵が重なって出る
        let uploaded = NSPredicate(format: "value CONTAINS '/api/photo/'")
        let expectation = XCTNSPredicateExpectation(predicate: uploaded, object: bodyEditor)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 20), .completed, "写真の記法が本文に入る")
        shot("after-image-paste")
        XCTAssertTrue((bodyEditor.value as? String ?? "").contains("![]("), "写真の記法 ![](...) が入っている")
    }

    /// 受け入れ条件: 下の帯からも画像を入れる道がある（「…」→ PasteButton。許可のダイアログを出さない）
    func testEntryDockPasteButton() {
        let add = byID("entryAdd")
        XCTAssertTrue(add.waitForExistence(timeout: 30), "下の帯の ＋ がある")

        UIPasteboard.general.image = Self.testImage(.systemBlue)

        let more = byID("entryMore")
        XCTAssertTrue(more.waitForExistence(timeout: 10), "「…」がある")
        more.tap()
        let pasteButton = app.buttons["pasteImages"]
        XCTAssertTrue(pasteButton.waitForExistence(timeout: 5), "「…」のメニューに画像を貼る項目が出る")
        shot("entrydock-menu")
        pasteButton.tap()

        let bodyEditor = byID("bodyEditor")
        XCTAssertTrue(bodyEditor.waitForExistence(timeout: 10), "書く画面が開く")
        let uploaded = NSPredicate(format: "value CONTAINS '/api/photo/'")
        let expectation = XCTNSPredicateExpectation(predicate: uploaded, object: bodyEditor)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 20), .completed, "下の帯から貼った画像も写真の記法で入る")
        shot("entrydock-after-paste")
    }

    /// 受け入れ条件: 文字のペーストは今どおり文字だけ（書式を持ち込まない）
    func testPasteTextStaysText() {
        let bodyEditor = openWriteScreen()
        bodyEditor.tap()

        UIPasteboard.general.string = "クリップボードの文字"
        paste(on: bodyEditor)

        let hasText = NSPredicate(format: "value CONTAINS 'クリップボードの文字'")
        let expectation = XCTNSPredicateExpectation(predicate: hasText, object: bodyEditor)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 10), .completed, "文字がそのまま入る")
        shot("after-text-paste")
        XCTAssertFalse((bodyEditor.value as? String ?? "").contains("![]("), "文字だけのペーストでは写真の記法は入らない")
    }
}
