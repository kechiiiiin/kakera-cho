import XCTest
@testable import Kakera

/// 貼り付けの判定（文字か画像か）。Web 版の決まり（他所からの貼り付けは文字だけ・画像だけは写真に）と同じかを確かめる。
final class PasteRulesTests: XCTestCase {
    func testTextOnlyBecomesText() {
        XCTAssertEqual(PasteRule.decide(string: "こんにちは", imageCount: 0), .text("こんにちは"))
    }

    func testImagesOnlyBecomePhotos() {
        XCTAssertEqual(PasteRule.decide(string: nil, imageCount: 1), .photos(1))
        XCTAssertEqual(PasteRule.decide(string: nil, imageCount: 3), .photos(3))
    }

    func testEmptyStringWithImagesBecomesPhotos() {
        // UIPasteboard.string が空文字を返すことがある（画像だけコピーしたときなど）
        XCTAssertEqual(PasteRule.decide(string: "", imageCount: 2), .photos(2))
    }

    func testWhitespaceOnlyStringWithImagesBecomesPhotos() {
        XCTAssertEqual(PasteRule.decide(string: "   \n", imageCount: 2), .photos(2))
    }

    func testTextWinsOverImagesWhenBothPresent() {
        // 文字と画像が両方あるときは文字を優先（Web 版と同じ・曖昧にしない）
        XCTAssertEqual(PasteRule.decide(string: "メモ", imageCount: 2), .text("メモ"))
    }

    func testNothingToPaste() {
        XCTAssertEqual(PasteRule.decide(string: nil, imageCount: 0), .none)
        XCTAssertEqual(PasteRule.decide(string: "", imageCount: 0), .none)
    }

    func testCanPaste() {
        XCTAssertTrue(PasteRule.canPaste(hasString: true, hasImages: false))
        XCTAssertTrue(PasteRule.canPaste(hasString: false, hasImages: true))
        XCTAssertTrue(PasteRule.canPaste(hasString: true, hasImages: true))
        XCTAssertFalse(PasteRule.canPaste(hasString: false, hasImages: false))
    }
}
