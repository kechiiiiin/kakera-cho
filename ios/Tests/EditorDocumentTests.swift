import XCTest
@testable import Kakera

/// 書く欄の本文の分け方（App/Core/EditorDocument.swift）。serialize(parse(s)) == s を UTF-8 のバイト列で確かめる。
/// 本番の全かけらは make roundtrip（本文は build/ にだけ置く・ここには書かない・本文はログに出さない）
final class EditorDocumentTests: XCTestCase {
    static let card = LinkCard(url: "https://example.com/card", title: "例", description: "説明", siteName: "例", domain: "example.com", image: nil)
    static let cards: LinkCards = ["https://example.com/card": card]

    /// EditorRoundTripTests.samples と同じもの（書く欄の往復の見本）
    static let samples: [String] = [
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
        "![](/api/photo/a.jpg)",
        "![](/api/photo/a.jpg)\n",
        "\n![](/api/photo/a.jpg)\n![](/api/photo/b.jpg)\n\n",
        "![](/api/photo/a.jpg)\r\n![](/api/photo/b.jpg)\r\n",
        "e\u{301}\n![](/api/photo/c.jpg)\n\u{FFFC}もとから在る置き換え文字",
        "https://x.com/someone/status/123\nhttps://open.spotify.com/track/abc\n続き",
    ]

    private func assertRoundTrip(_ s: String, file: StaticString = #filePath, line: UInt = #line) {
        let back = EditorDocument.serialize(EditorDocument.parse(s, cards: Self.cards))
        XCTAssertEqual(Array(back.utf8), Array(s.utf8), s.debugDescription.prefix(60).description, file: file, line: line)
    }

    func testSamplesRoundTripByBytes() {
        for s in Self.samples { assertRoundTrip(s) }
    }

    func testRandomBodiesRoundTrip() {
        // 写真・URL・改行・CR・結合文字・置き換え文字を混ぜた乱数の本文（種を固定）
        let parts = ["![](/api/photo/a.jpg)", "![x](/api/photo/b.jpg \"t\")", "https://youtu.be/dQw4w9WgXcQ", "https://example.com/card",
                     "https://open.spotify.com/track/abc", "文", "**太**", "\n", "\n", "\n", "\r", "\r\n", " ", "\u{FFFC}", "e\u{301}",
                     "😀", "## ", "- ", "```", "\u{2028}", "![](/api/photo/c.jpg)\n"]
        var rng = SplitMix(seed: 20261201)
        for _ in 0..<3000 {
            let n = Int(rng.next() % 24)
            let s = (0..<n).map { _ in parts[Int(rng.next() % UInt64(parts.count))] }.joined()
            assertRoundTrip(s)
        }
    }

    func testPhotoAndUrlLinesBecomeBlocks() {
        let s = "前\n![](/api/photo/a.jpg)\nhttps://example.com/card\nhttps://youtu.be/dQw4w9WgXcQ\n後"
        let p = EditorDocument.parse(s, cards: Self.cards)
        XCTAssertEqual(p, [
            .text("前\n"),
            .block(line: "![](/api/photo/a.jpg)", kind: .photo(url: "/api/photo/a.jpg")),
            .text("\n"),
            .block(line: "https://example.com/card", kind: .card(url: "https://example.com/card", card: Self.card)),
            .text("\n"),
            .block(line: "https://youtu.be/dQw4w9WgXcQ", kind: .embed(.youtube(id: "dQw4w9WgXcQ"))),
            .text("\n後"),
        ])
    }

    func testNotBlocks() {
        // 行の途中の写真・他所の画像・カードの無い URL・前後が空行でない Spotify は塊にしない
        for s in ["文 ![](/api/photo/a.jpg)", "![](https://example.com/a.jpg)", "https://example.com/nocard",
                  "https://open.spotify.com/track/abc\n続き", "`https://youtu.be/dQw4w9WgXcQ`"] {
            XCTAssertFalse(EditorDocument.parse(s, cards: Self.cards).contains { if case .block = $0 { return true } else { return false } }, s)
        }
    }

    func testLinesSplitOnlyOnLineFeed() {
        XCTAssertEqual(EditorDocument.lines("a\r\nb\u{2028}c\n"), ["a\r", "b\u{2028}c", ""])
        XCTAssertEqual(EditorDocument.lines(""), [""])
    }

    /// 本番の全かけらの本文（make roundtrip が KAKERA_BODIES に置いた wrangler の --json の出力）。無ければ飛ばす
    func testProductionBodiesRoundTrip() throws {
        guard let path = ProcessInfo.processInfo.environment["KAKERA_BODIES"], !path.isEmpty else {
            throw XCTSkip("KAKERA_BODIES が無い（make roundtrip で回す）")
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let json = try JSONSerialization.jsonObject(with: data)
        let rows: [[String: Any]] = ((json as? [[String: Any]])?.first?["results"] as? [[String: Any]]) ?? []
        XCTAssertFalse(rows.isEmpty, "本文を読めませんでした")
        var same = 0, blocks = 0
        var differ: [String] = []
        for r in rows {
            guard let id = r["id"] as? String, let body = r["body"] as? String else { continue }
            let pieces = EditorDocument.parse(body, cards: [:])
            blocks += pieces.filter { if case .block = $0 { return true } else { return false } }.count
            if Array(EditorDocument.serialize(pieces).utf8) == Array(body.utf8) { same += 1 } else { differ.append(id) } // ⚠️ 本文は出さない・id だけ
        }
        print("roundtrip-mac: \(rows.count) 件中 \(same) 件が一致（塊 \(blocks) 個）・違う \(differ.count) 件 \(differ.prefix(20))")
        XCTAssertEqual(differ, [])
    }
}

/// 種を固定した乱数（テストを毎回同じにする）
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
