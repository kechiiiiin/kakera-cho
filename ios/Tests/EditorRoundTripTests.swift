import XCTest
@testable import Kakera

/// 書く欄（MarkdownEditor.swift）の往復と、日本語入力・道具・塊（添付）・配置の数値の検査
/// （かけら帳ネイティブ化設計・すぐ届く作り設計 段階3 の受け入れ条件）。画面は操作しない（XCUITest ではない）。
/// 本番の全かけらの本文での検査は make roundtrip（本文は build/ にだけ置く・ここには書かない）。
@MainActor
final class EditorRoundTripTests: XCTestCase {
    /// 書く欄に入れて、飾りを付けて、描いて、取り出す
    private func roundTrip(_ body: String, cards: LinkCards = [:]) -> String {
        let c = MarkdownEditorController()
        c.textView.frame = CGRect(x: 0, y: 0, width: 375, height: 600)
        c.start(markdown: body, cards: cards, placeholder: "", focus: false)
        c.textView.layoutIfNeeded()
        c.textView.restyle()
        c.textView.layoutIfNeeded()
        return c.markdown
    }

    private let samples: [String] = [
        "",
        "一行",
        "末尾に空白  \n\n\n",
        "\n\n前に空行",
        "改行\r\nCRLF\rCR",
        "行区切り\u{2028}段落区切り\u{2029}NEL\u{0085}",
        "全角　空白と\u{00A0}NBSP と\tタブ",
        "絵文字😀👨‍👩‍👧と結合文字が\u{3099}と异体字葛\u{E0100}",
        "## 見出し\n### 小見出し\n# 大\n####### 七つ",
        "**太字** と ~~取消~~ と *斜体* と `code`",
        "- 一\n- 二\n  続き\n1. いち\n2) に\n> 引用\n>引用2",
        "---\n***\n___",
        "```\n**囲いの中**\n[[言葉]]\n```\n外",
        "[[言葉]]と[リンク](https://example.com)と https://example.com/a_(b)。",
        "写真\n![](/api/photo/kakera/2026/11/28_0800_01JXXXXXXXXXXXXXXXXXXXXXXX_1.jpg)\n![alt](/api/photo/kakera/2026/11/a.jpg \"題\")",
        "https://youtu.be/dQw4w9WgXcQ\n\nhttps://open.spotify.com/track/abc\n\nhttps://example.com/card",
        "\\*打ち消し\\* と \\[[x]] と <b>html</b> と &amp;",
        String(repeating: "長い本文。", count: 800),
    ]

    func testRoundTripSamples() {
        let card = LinkCard(url: "https://example.com/card", title: "例", description: "説明", siteName: "例", domain: "example.com", image: nil)
        for s in samples {
            XCTAssertEqual(Array(roundTrip(s, cards: ["https://example.com/card": card]).utf8), Array(s.utf8), s.debugDescription.prefix(60).description)
        }
    }

    /// 触らずに保存すると送らない（本文は1文字も変わらない）。直したら前後の空白を落として送る（Web と同じ）
    func testUntouchedSaveSendsNothing() {
        for s in samples where !s.isEmpty {
            XCTAssertNil(EditorView.bodyPatch(current: roundTrip(s), original: s))
        }
        XCTAssertEqual(EditorView.bodyPatch(current: "直した  \n", original: "元"), "直した")
        XCTAssertNil(EditorView.bodyPatch(current: "元\n", original: "元"))
    }

    /// 本番の全かけらの本文（make roundtrip が KAKERA_BODIES に置いた wrangler の --json の出力）。無ければ飛ばす
    func testRoundTripProductionBodies() throws {
        guard let path = ProcessInfo.processInfo.environment["KAKERA_BODIES"], !path.isEmpty else {
            throw XCTSkip("KAKERA_BODIES が無い（make roundtrip で回す）")
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let json = try JSONSerialization.jsonObject(with: data)
        let rows: [[String: Any]] = ((json as? [[String: Any]])?.first?["results"] as? [[String: Any]]) ?? []
        XCTAssertFalse(rows.isEmpty, "本文を読めませんでした")
        var same = 0
        var differ: [String] = []
        for r in rows {
            guard let id = r["id"] as? String, let body = r["body"] as? String else { continue }
            let back = roundTrip(body)
            if Array(back.utf8) == Array(body.utf8) && EditorView.bodyPatch(current: back, original: body) == nil {
                same += 1
            } else {
                differ.append(id) // ⚠️ 本文はログに出さない（実名を含む）。id だけ
            }
        }
        print("roundtrip: \(rows.count) 件中 \(same) 件が一致・違う \(differ.count) 件 \(differ.prefix(20))")
        XCTAssertEqual(differ, [], "書く欄を通すと変わる本文があります（id だけ表示）")
    }

    // MARK: 日本語入力

    /// 変換中（markedText がある間）は飾りを付け直さず・知らせもしない。確定してから知らせる。Enter（確定）で何も送らない
    func testMarkedTextIsLeftAlone() {
        let c = MarkdownEditorController()
        c.textView.frame = CGRect(x: 0, y: 0, width: 375, height: 600)
        c.start(markdown: "**太字**の後に", cards: [:], placeholder: "", focus: false)
        var changes: [String] = []
        c.onChange = { changes.append($0) }
        c.textView.selectedRange = NSRange(location: (c.markdown as NSString).length, length: 0)
        c.textView.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        c.textViewDidChange(c.textView)
        XCTAssertNotNil(c.textView.markedTextRange, "変換中の文字が確定されてしまった")
        XCTAssertEqual(changes, [], "変換中に知らせた")
        c.textView.setMarkedText("漢", selectedRange: NSRange(location: 1, length: 0))
        c.textViewDidChange(c.textView)
        XCTAssertNotNil(c.textView.markedTextRange)
        // 確定（日本語入力の Enter）。改行は入らず、保存もしない（保存はボタンだけ）
        c.textView.unmarkText()
        c.textViewDidChange(c.textView)
        XCTAssertEqual(c.markdown, "**太字**の後に漢")
        XCTAssertEqual(changes.last, "**太字**の後に漢")
        XCTAssertNil(c.textView.markedTextRange)
    }

    // MARK: 道具（文字を挿入・囲むだけ）

    private func editor(_ text: String, select: NSRange) -> MarkdownEditorController {
        let c = MarkdownEditorController()
        c.textView.frame = CGRect(x: 0, y: 0, width: 375, height: 600)
        c.start(markdown: text, cards: [:], placeholder: "", focus: false)
        c.textView.selectedRange = select
        return c
    }

    func testToolbarWrapsAndPrefixes() {
        var c = editor("猫と犬", select: NSRange(location: 0, length: 1))
        c.wrap("**")
        XCTAssertEqual(c.markdown, "**猫**と犬")
        c.wrap("**") // もう一度で外す
        XCTAssertEqual(c.markdown, "猫と犬")
        c = editor("猫と犬", select: NSRange(location: 2, length: 1))
        c.wrap("[[", "]]")
        XCTAssertEqual(c.markdown, "猫と[[犬]]")
        c = editor("一行目\n二行目", select: NSRange(location: 5, length: 0))
        c.heading(2)
        XCTAssertEqual(c.markdown, "一行目\n## 二行目")
        c.heading(3)
        XCTAssertEqual(c.markdown, "一行目\n### 二行目")
        c.heading(3)
        XCTAssertEqual(c.markdown, "一行目\n二行目")
        c = editor("一\n二\n三", select: NSRange(location: 0, length: 5))
        c.orderedList()
        XCTAssertEqual(c.markdown, "1. 一\n2. 二\n3. 三")
        c.bulletList()
        XCTAssertEqual(c.markdown, "- 一\n- 二\n- 三")
        c.bulletList()
        XCTAssertEqual(c.markdown, "一\n二\n三")
        c = editor("文", select: NSRange(location: 1, length: 0))
        c.horizontalRule()
        XCTAssertEqual(c.markdown, "文\n---\n")
        c = editor("見て", select: NSRange(location: 0, length: 2))
        c.link("https://example.com")
        XCTAssertEqual(c.markdown, "[見て](https://example.com)")
        c = editor("", select: NSRange(location: 0, length: 0))
        c.embed("https://youtu.be/dQw4w9WgXcQ")
        XCTAssertEqual(c.markdown, "https://youtu.be/dQw4w9WgXcQ\n")
        c.undo()
        XCTAssertEqual(c.markdown, "")
    }

    // MARK: 塊（写真・カード・埋め込みの行を添付の1文字に）

    private static let photo = "![](/api/photo/kakera/2026/11/test-a.jpg)"
    private static let card = LinkCard(url: "https://example.com/card", title: "例", description: "説明", siteName: "例", domain: "example.com", image: nil)

    private func blockEditor(_ text: String, height: CGFloat = 600, cards: LinkCards = [:]) -> MarkdownEditorController {
        PhotoSizes.shared.remember("/api/photo/kakera/2026/11/test-a.jpg", width: 1600, height: 1200)
        let c = MarkdownEditorController()
        c.textView.frame = CGRect(x: 0, y: 0, width: 375, height: height)
        c.start(markdown: text, cards: cards, placeholder: "", focus: false)
        c.textView.layoutIfNeeded()
        return c
    }

    private var storage: (MarkdownEditorController) -> String { { $0.textView.textStorage.string } }

    func testBlockLinesBecomeOneCharacter() {
        let body = "前\n\(Self.photo)\nhttps://example.com/card\nhttps://youtu.be/dQw4w9WgXcQ\n後"
        let c = blockEditor(body, cards: ["https://example.com/card": Self.card])
        XCTAssertEqual(storage(c), "前\n\u{FFFC}\n\u{FFFC}\n\u{FFFC}\n後", "記法の文字が欄に残っている")
        XCTAssertEqual(c.markdown, body)
    }

    func testCloseButtonRemovesPhotoLineAndUndoRestores() throws {
        let body = "前\n\(Self.photo)\n後"
        let c = blockEditor(body)
        let tv = c.textView
        let a = try XCTUnwrap(tv.blocks(in: NSRange(location: 0, length: tv.textStorage.length)).first?.1)
        let close = try XCTUnwrap(tv.debugCloseButton(a))
        // × は写真の右上に出ていて、そこを押すと × に届く（文字の欄の下に隠れない）
        let p = tv.convert(CGPoint(x: close.bounds.midX, y: close.bounds.midY), from: close)
        let board = try XCTUnwrap(tv.debugBoards.first?.frame)
        XCTAssertTrue(board.contains(p))
        XCTAssertGreaterThan(p.x, board.midX)
        XCTAssertLessThan(p.y, board.midY)
        XCTAssertTrue(tv.hitTest(p, with: nil) === close, "× に届かない")
        close.sendActions(for: .touchUpInside)
        XCTAssertEqual(c.markdown, "前\n後")
        c.undo()
        XCTAssertEqual(c.markdown, body)
        c.redo()
        XCTAssertEqual(c.markdown, "前\n後")
    }

    func testDeleteKeyRightAfterPhotoRemovesLine() {
        let body = "前\n\(Self.photo)\n後"
        // 写真の直後（同じ行の右）
        var c = blockEditor(body)
        c.textView.selectedRange = NSRange(location: 3, length: 0)
        c.textView.deleteBackward()
        XCTAssertEqual(c.markdown, "前\n後")
        c.undo()
        XCTAssertEqual(c.markdown, body)
        // 写真の下の行の頭
        c = blockEditor(body)
        c.textView.selectedRange = NSRange(location: 4, length: 0)
        c.textView.deleteBackward()
        XCTAssertEqual(c.markdown, "前\n後")
        // 本文の最後の写真（後ろに改行が無い）
        c = blockEditor("前\n\(Self.photo)")
        c.textView.selectedRange = NSRange(location: 3, length: 0)
        c.textView.deleteBackward()
        XCTAssertEqual(c.markdown, "前")
        // ふつうの字は1字ずつ
        c = blockEditor("前後")
        c.textView.selectedRange = NSRange(location: 2, length: 0)
        c.textView.deleteBackward()
        XCTAssertEqual(c.markdown, "前")
    }

    func testTypingNextToPhotoSplitsLine() {
        let body = "\(Self.photo)"
        let c = blockEditor(body)
        c.textView.selectedRange = NSRange(location: 1, length: 0)
        c.textView.insertText("次")
        XCTAssertEqual(c.markdown, "\(Self.photo)\n次")
        XCTAssertEqual(c.textView.selectedRange, NSRange(location: 3, length: 0))
        c.textView.selectedRange = NSRange(location: 0, length: 0)
        c.textView.insertText("上")
        XCTAssertEqual(c.markdown, "上\n\(Self.photo)\n次")
        XCTAssertEqual(c.textView.selectedRange, NSRange(location: 1, length: 0))
        // 日本語の変換中は分けない。確定してから分ける
        let d = blockEditor(body)
        d.textView.selectedRange = NSRange(location: 1, length: 0)
        d.textView.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        d.textViewDidChange(d.textView)
        XCTAssertNotNil(d.textView.markedTextRange)
        d.textView.unmarkText()
        d.textViewDidChange(d.textView)
        XCTAssertEqual(d.markdown, "\(Self.photo)\nか")
    }

    func testCopyAndCutGiveMarkdown() {
        let body = "前\n\(Self.photo)\n後"
        let c = blockEditor(body)
        c.textView.selectedRange = NSRange(location: 0, length: 5)
        c.textView.copy(nil)
        XCTAssertEqual(UIPasteboard.general.string, body)
        c.textView.selectedRange = NSRange(location: 2, length: 2)
        c.textView.cut(nil)
        XCTAssertEqual(UIPasteboard.general.string, "\(Self.photo)\n")
        XCTAssertEqual(c.markdown, "前\n後")
        c.undo()
        XCTAssertEqual(c.markdown, body)
    }

    func testReplacingSelectionWithPhotoKeepsUndo() {
        let body = "前\n\(Self.photo)\n後"
        let c = blockEditor(body)
        // 写真を含む範囲を打ち替える（delegate の shouldChangeTextIn → edit）
        XCTAssertFalse(c.textView(c.textView, shouldChangeTextIn: NSRange(location: 1, length: 3), replacementText: "x"))
        XCTAssertEqual(c.markdown, "前x後")
        c.undo()
        XCTAssertEqual(c.markdown, body)
    }

    func testPastedPhotoLineBecomesBlock() {
        let c = blockEditor("")
        c.textView.selectedRange = NSRange(location: 0, length: 0)
        c.insertBlock(Self.photo)
        XCTAssertEqual(storage(c), "\u{FFFC}\n")
        XCTAssertEqual(c.markdown, Self.photo + "\n")
        c.textView.insertText("後")
        c.undo()
        c.undo()
        XCTAssertEqual(c.markdown, "")
    }

    func testToolbarLeavesBlocksAlone() {
        let body = "一\n\(Self.photo)\n二"
        let c = blockEditor(body)
        c.textView.selectedRange = NSRange(location: 0, length: 5)
        c.bulletList()
        XCTAssertEqual(c.markdown, "- 一\n\(Self.photo)\n- 二")
        c.bulletList()
        XCTAssertEqual(c.markdown, body)
    }

    // MARK: 配置の数値（画面を操作しない・TextKit の並べた結果を読む）

    func testLayoutCaretBelowPhotoAndContentCoversIt() throws {
        for kb in [CGFloat(600), 300] { // キーボードが無い／ある（書く欄の高さが変わる）
            let c = blockEditor("文\n\(Self.photo)\n", height: kb)
            let tv = c.textView
            tv.selectedRange = NSRange(location: tv.textStorage.length, length: 0)
            tv.layoutIfNeeded()
            let board = try XCTUnwrap(tv.debugBoards.first?.frame)
            let caret = tv.caretRect(for: try XCTUnwrap(tv.selectedTextRange).end)
            XCTAssertGreaterThanOrEqual(caret.minY + 0.5, board.maxY, "カーソルが写真の上に出る（高さ \(kb)）")
            XCTAssertGreaterThanOrEqual(tv.contentSize.height + 0.5, board.maxY, "スクロールの高さが写真の下端に届かない（高さ \(kb)）")
            XCTAssertFalse(tv.debugTextOverlapsBoards(), "文字が写真に重なる（高さ \(kb)）")
            // 写真の高さは決まり（PhotoPreviewRules）どおり。幅いっぱい
            let want = PhotoPreviewRules.height(width: Double(tv.blockWidth), aspect: 0.75, visibleHeight: Double(kb - tv.textContainerInset.top))
            XCTAssertEqual(Double(board.height), want, accuracy: 0.5)
            XCTAssertEqual(board.width, tv.blockWidth, accuracy: 0.5)
        }
    }

    func testLayoutFollowsKeyboardHeightChange() throws {
        let c = blockEditor("上の文\n\(Self.photo)\n下の文\n\(Self.photo)\n", height: 600)
        let tv = c.textView
        for h in [CGFloat(280), 600, 320] { // キーボードを出す・閉じる・高さの違うキーボード
            tv.frame.size.height = h
            tv.layoutIfNeeded()
            let boards = tv.debugBoards.map(\.frame)
            XCTAssertEqual(boards.count, 2)
            // 板は TextKit が添付に割り当てた枠と同じ（ずれない）
            let i = tv.blocks(in: NSRange(location: 0, length: tv.textStorage.length)).map(\.0)
            for (k, f) in boards.enumerated() {
                let t = try XCTUnwrap(tv.blockFrame(at: i[k]))
                XCTAssertLessThan(max(abs(f.minX - t.minX), abs(f.minY - t.minY), abs(f.width - t.width), abs(f.height - t.height)), 0.01, "高さ \(h)")
            }
            let want = PhotoPreviewRules.height(width: Double(tv.blockWidth), aspect: 0.75, visibleHeight: Double(h - tv.textContainerInset.top))
            for f in boards { XCTAssertEqual(Double(f.height), want, accuracy: 0.5, "高さ \(h)") }
            XCTAssertFalse(boards[0].intersects(boards[1]))
            XCTAssertFalse(tv.debugTextOverlapsBoards(), "高さ \(h)")
            XCTAssertGreaterThanOrEqual(tv.contentSize.height + 0.5, boards[1].maxY)
        }
    }
}
