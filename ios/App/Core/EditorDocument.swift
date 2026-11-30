import Foundation

// 書く欄（App/MarkdownEditor.swift）の本文の分け方（かけら帳・すぐ届く作り設計 段階3）。UIKit を持ち込まない（Mac で swift test）。
//
//   本文の Markdown を「文字の区間」と「行まるごとの塊（写真・リンクカード・埋め込み）」の並びに分ける。
//   塊は元の行の文字列をそのまま持つので、つなぎ直すと1文字も変わらない（serialize(parse(s)) == s・UTF-8 のバイト列まで）。
//   書く欄では塊1つを添付の1文字（U+FFFC）にして、写真・カードを TextKit に並べさせる（位置・高さ・カーソルを TextKit が1か所で決める）。
//   行の区切りは "\n"（UTF-16 の 0x0A）だけ。"\r" や U+2028 は行の中身として扱う（今の書く欄と同じ）

enum EditorDocument {
    /// 行まるごとの塊の種類
    enum Block: Equatable {
        /// 自分の写真（`![](/api/photo/…)` だけの行）
        case photo(url: String)
        /// その日のリンクカードがある、行まるごとの URL
        case card(url: String, card: LinkCard)
        /// X・YouTube・Spotify の行まるごとの URL
        case embed(Embed)
    }

    enum Piece: Equatable {
        /// 文字の区間（改行を含む）
        case text(String)
        /// 塊の行（行の文字列そのもの・改行は含まない）
        case block(line: String, kind: Block)
    }

    /// 行に分ける（"\n" だけで区切る・UTF-16 の単位。空の行も残す。区切りの数＋1 個）
    static func lines(_ s: String) -> [String] {
        let ns = s as NSString
        var out: [String] = []
        var start = 0
        let n = ns.length
        var i = 0
        while i < n {
            if ns.character(at: i) == 0x0A {
                out.append(ns.substring(with: NSRange(location: start, length: i - start)))
                start = i + 1
            }
            i += 1
        }
        out.append(ns.substring(with: NSRange(location: start, length: n - start)))
        return out
    }

    /// 1行が塊か。embedLines は Embed.lines の行番号（Spotify は前後が空行のときだけ・本文全体で決まる）
    static func block(_ line: String, index: Int, embedLines: [Int: Embed], cards: LinkCards) -> Block? {
        if let url = KakeraBody.photoURL(in: line), url.hasPrefix("/api/photo/") { return .photo(url: url) }
        if let e = embedLines[index] { return .embed(e) }
        if Embed.match(line) == nil, let url = MD.standaloneUrl(line), let card = MD.card(for: url, in: cards) {
            return .card(url: url, card: card)
        }
        return nil
    }

    /// 本文全体の、行ごとの塊（塊でない行は nil）
    static func blocks(_ s: String, cards: LinkCards) -> [Block?] {
        let ls = lines(s)
        let embeds = Dictionary(Embed.lines(s).map { ($0.line, $0.embed) }, uniquingKeysWith: { a, _ in a })
        return ls.enumerated().map { i, l in block(l, index: i, embedLines: embeds, cards: cards) }
    }

    /// 分ける。文字の区間は隣り合うものをまとめる（塊の前後の改行は文字の区間に入る）
    static func parse(_ s: String, cards: LinkCards) -> [Piece] {
        let ls = lines(s)
        let kinds = blocks(s, cards: cards)
        var out: [Piece] = []
        var buf = ""
        for (i, l) in ls.enumerated() {
            if i > 0 { buf += "\n" }
            if let k = kinds[i] {
                if !buf.isEmpty { out.append(.text(buf)); buf = "" }
                out.append(.block(line: l, kind: k))
            } else {
                buf += l
            }
        }
        if !buf.isEmpty { out.append(.text(buf)) }
        return out
    }

    /// つなぎ直す（塊は元の行の文字列に戻す）
    static func serialize(_ pieces: [Piece]) -> String {
        var out = ""
        for p in pieces {
            switch p {
            case .text(let t): out += t
            case .block(let line, _): out += line
            }
        }
        return out
    }
}
