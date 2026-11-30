import XCTest
@testable import Kakera

/// 書く欄で「行として独立させて入れる」（写真・区切り線・埋め込みの URL）の位置の決め方。
/// App/MarkdownEditor.swift の insertBlock はこの計画どおりに置き換えるだけ（Tests/EditorRoundTripTests.swift が実機で裏取り）。
final class BlockInsertRulesTests: XCTestCase {
    func testEmptyBodyInsertsThenPutsCaretOnNextLine() {
        // 本文が空（カーソルの行も空）: その行に入れ、カーソルは入れた後の新しい行（画像の記法の直後）
        let block = "![](/api/photo/x.jpg)"
        let p = BlockInsertRules.plan(lineStart: 0, lineText: "", hadNewline: false, block: block)
        XCTAssertEqual(p.replace, NSRange(location: 0, length: 0))
        XCTAssertEqual(p.text, block + "\n")
        XCTAssertEqual(p.select, NSRange(location: (block as NSString).length + 1, length: 0))
    }

    func testWhitespaceOnlyLineCountsAsEmpty() {
        // 空白だけの行も「空」として扱う（trimmingCharacters(in: .whitespaces)）
        let p = BlockInsertRules.plan(lineStart: 5, lineText: "   ", hadNewline: true, block: "---")
        XCTAssertEqual(p.replace, NSRange(location: 5, length: 3))
        XCTAssertEqual(p.text, "---") // 既に改行で終わっていた行なので、末尾に改行を足さない
        XCTAssertEqual(p.select, NSRange(location: 9, length: 0)) // 5 + "---".length(3) + 1
    }

    func testNonEmptyLineInsertsOnNextLine() {
        // カーソルの行に文字があれば、その行の後ろに新しい行として入れる
        let p = BlockInsertRules.plan(lineStart: 0, lineText: "こんにちは", hadNewline: false, block: "---")
        let end = 0 + ("こんにちは" as NSString).length // 5
        XCTAssertEqual(p.replace, NSRange(location: end, length: 0))
        XCTAssertEqual(p.text, "\n---\n")
        XCTAssertEqual(p.select, NSRange(location: end + (p.text as NSString).length, length: 0))
    }

    func testNonEmptyLineThatAlreadyEndsWithNewlineDoesNotDoubleIt() {
        // 本文の最後の行でなければ（hadNewline=true）、末尾にもう一つ改行を足さない
        let p = BlockInsertRules.plan(lineStart: 10, lineText: "本文", hadNewline: true, block: "![](/api/photo/y.jpg)")
        let end = 10 + ("本文" as NSString).length
        XCTAssertEqual(p.text, "\n![](/api/photo/y.jpg)")
        XCTAssertEqual(p.replace, NSRange(location: end, length: 0))
        XCTAssertEqual(p.select, NSRange(location: end + (p.text as NSString).length, length: 0))
    }

    func testMultiLinePhotoBlockOnEmptyLine() {
        // 複数枚いっぺんに入れるとき（uploadAndInsert が改行でつないで渡す）
        let block = "![](/api/photo/a.jpg)\n![](/api/photo/b.jpg)"
        let p = BlockInsertRules.plan(lineStart: 0, lineText: "", hadNewline: false, block: block)
        XCTAssertEqual(p.text, block + "\n")
        XCTAssertEqual(p.select, NSRange(location: (block as NSString).length + 1, length: 0))
    }
}

/// 写真の行の下に空ける高さ（PhotoPreviewRules）。見える高さの上限を超えない・幅いっぱいの正方形で縦長を切る。
final class PhotoPreviewRulesTests: XCTestCase {
    func testUnknownAspectUsesDefaultFourThree() {
        XCTAssertEqual(PhotoPreviewRules.height(width: 400, aspect: nil, visibleHeight: nil), 300, accuracy: 0.001)
    }

    func testLandscapeKeepsAspect() {
        // 横長（高さ÷幅 0.6）はそのまま
        XCTAssertEqual(PhotoPreviewRules.height(width: 400, aspect: 0.6, visibleHeight: nil), 240, accuracy: 0.001)
    }

    func testPortraitIsClippedToSquare() {
        // 縦長は幅いっぱいの正方形で切る（アスペクト比 > 1 は 1 に丸める）
        XCTAssertEqual(PhotoPreviewRules.height(width: 400, aspect: 2.0, visibleHeight: nil), 400, accuracy: 0.001)
    }

    func testCapsToVisibleHeightFraction() {
        // 見える高さが狭ければ（キーボードが出ているなど）、その 6 割までに収める
        XCTAssertEqual(PhotoPreviewRules.height(width: 400, aspect: 1.0, visibleHeight: 300), 180, accuracy: 0.001)
    }

    func testDoesNotCapWhenAspectHeightAlreadyFitsWithinVisibleCap() {
        XCTAssertEqual(PhotoPreviewRules.height(width: 400, aspect: 0.5, visibleHeight: 1000), 200, accuracy: 0.001)
    }

    func testZeroOrNegativeWidthIsZero() {
        XCTAssertEqual(PhotoPreviewRules.height(width: 0, aspect: 1, visibleHeight: 100), 0)
        XCTAssertEqual(PhotoPreviewRules.height(width: -10, aspect: 1, visibleHeight: 100), 0)
    }
}
