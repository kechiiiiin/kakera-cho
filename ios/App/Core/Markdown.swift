import Foundation

// RichText.swift から、画面に依らない決まり・データの形を分けたもの（中身は元のまま）。
// アプリと Mac の swift test（ios/Package.swift・make unit）の両方がこのファイルをそのまま使う

// MARK: - リンクカード（/api/kakera が本文と一緒に返す cards）

/// src/lib/card/types.ts の LinkCard と同じ形
struct LinkCard: Decodable, Hashable {
    let url: String
    let title: String
    let description: String
    let siteName: String?
    let domain: String
    let image: String?
}

typealias LinkCards = [String: LinkCard]

// MARK: - 文字の読み方（markdown.ts の写し）

enum MD {
    static let escapable = Set("\\`*_~[]()!#-<>&|")

    /// http / https だけ。空白・山括弧・引用符・制御文字を含むものは弾く
    static func isSafeHref(_ url: String) -> Bool {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if u.isEmpty { return false }
        for s in u.unicodeScalars {
            if s.properties.isWhitespace || "<>\"'".unicodeScalars.contains(s) { return false }
            if s.value < 0x21 || s.value == 0x7F { return false }
        }
        let lower = u.lowercased()
        return (lower.hasPrefix("http://") && u.count > 7) || (lower.hasPrefix("https://") && u.count > 8)
    }

    private static func isUrlChar(_ c: Character) -> Bool {
        guard let a = c.asciiValue else { return false }
        return a >= 0x21 && a <= 0x7E
    }

    /// 裸の URL の終わり（ASCII の印字可能文字だけ・釣り合わない閉じ括弧と文末の記号は外す）
    static func matchBareUrl(_ t: [Character], _ i: Int) -> (url: String, end: Int)? {
        var j = i
        while j < t.count, isUrlChar(t[j]) { j += 1 }
        var url = String(t[i..<j])
        let lower = url.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return nil }
        while url.hasSuffix(")") {
            let opens = url.filter { $0 == "(" }.count
            let closes = url.filter { $0 == ")" }.count
            if opens >= closes { break }
            url.removeLast()
        }
        let trailing = Set(".,!?:;'\"`]}>")
        while let last = url.last, trailing.contains(last) { url.removeLast() }
        guard isSafeHref(url) else { return nil }
        return (url, i + url.count)
    }

    /// 行として独立した URL か（parseStandaloneUrls と同じ条件）
    static func standaloneUrl(_ line: String) -> String? {
        guard !line.isEmpty, isSafeHref(line), let m = matchBareUrl(Array(line), 0), m.url == line else { return nil }
        return line
    }

    private static let tracking: Set<String> = ["utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content",
                                                "fbclid", "gclid", "mc_cid", "mc_eid", "ref_src"]

    /// カードを引くキー（src/lib/card/url.ts の normalizeUrl と同じ規則に寄せる）
    static func normalizeUrl(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSafeHref(s), var c = URLComponents(string: s), let scheme = c.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = c.host, !host.isEmpty else { return nil }
        c.scheme = scheme
        c.host = host.lowercased()
        c.fragment = nil
        if c.percentEncodedPath.isEmpty { c.percentEncodedPath = "/" }
        if let items = c.queryItems, items.contains(where: { tracking.contains($0.name) }) {
            let kept = items.filter { !tracking.contains($0.name) }
            c.queryItems = kept.isEmpty ? nil : kept
        }
        if (scheme == "https" && c.port == 443) || (scheme == "http" && c.port == 80) { c.port = nil }
        return c.string
    }

    static func card(for url: String, in cards: LinkCards) -> LinkCard? {
        if let key = normalizeUrl(url), let hit = cards[key] { return hit }
        if let hit = cards[url] { return hit }
        let key = normalizeUrl(url)
        return cards.values.first { $0.url == key || $0.url == url }
    }
}

// MARK: - 行内書式

indirect enum Inline {
    case text(String)
    case code(String)
    case strong([Inline])
    case em([Inline])
    case del([Inline])
    case link(String, [Inline])
    /// [[言葉]]（言葉は ** と ~~ を除いて前後の空白を落としたもの）
    case word(String, [Inline])
}

enum InlineParser {
    static func parse(_ text: String) -> [Inline] {
        let t = Array(text)
        return nodes(t, noWord: false, noLink: false, fences: fenceRanges(t), base: 0)
    }

    private static let fenceLine = try! NSRegularExpression(pattern: #"^ {0,3}(`{3,}|~{3,})"#)

    /// コードフェンスの範囲（文字の位置・開き・閉じの行も含む）。閉じが無ければ終わりまで（markdown.ts の fenceRanges の写し）
    static func fenceRanges(_ t: [Character]) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var open: (char: Character, len: Int, start: Int)?
        var pos = 0
        for lineChars in t.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(lineChars)
            let ns = line as NSString
            var fence: String?
            if let m = fenceLine.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) { fence = ns.substring(with: m.range(at: 1)) }
            if let o = open {
                if let f = fence, f.first == o.char, f.count >= o.len, line.trimmingCharacters(in: .whitespaces) == f {
                    out.append(o.start..<(pos + lineChars.count))
                    open = nil
                }
            } else if let f = fence {
                let after = ns.range(of: f)
                let rest = ns.substring(from: after.location + after.length)
                if f.first != "`" || !rest.contains("`") { open = (f.first!, f.count, pos) }
            }
            pos += lineChars.count + 1
        }
        if let o = open { out.append(o.start..<t.count) }
        return out
    }

    private static func starts(_ t: [Character], _ mark: String, _ i: Int) -> Bool {
        let m = Array(mark)
        guard i + m.count <= t.count else { return false }
        return Array(t[i..<(i + m.count)]) == m
    }

    private static func blankLineAt(_ t: [Character], _ i: Int) -> Bool {
        i + 1 < t.count && t[i] == "\n" && t[i + 1] == "\n"
    }

    private static func findClosing(_ t: [Character], _ from: Int, _ mark: String) -> Int {
        var i = from
        while i < t.count {
            if t[i] == "\\" { i += 2; continue }
            if blankLineAt(t, i) { return -1 }
            if starts(t, mark, i) {
                if mark == "*" && i + 1 < t.count && t[i + 1] == "*" { i += 2; continue }
                return i
            }
            i += 1
        }
        return -1
    }

    /// `[ラベル](URL)`
    private static func matchLink(_ t: [Character], _ i: Int) -> (label: [Character], href: String, raw: String, end: Int)? {
        var depth = 0
        var j = i
        while j < t.count {
            let c = t[j]
            if c == "\\" { j += 2; continue }
            if blankLineAt(t, j) { return nil }
            if c == "[" { depth += 1 } else if c == "]" { depth -= 1; if depth == 0 { break } }
            j += 1
        }
        guard j + 1 < t.count, t[j] == "]", t[j + 1] == "(" else { return nil }
        var close = -1
        var k = j + 2
        while k < t.count {
            let c = t[k]
            if c == "\\" { k += 2; continue }
            if c == "\n" { return nil }
            if c == ")" { close = k; break }
            k += 1
        }
        guard close >= 0 else { return nil }
        let dest = String(t[(j + 2)..<close]).trimmingCharacters(in: .whitespaces)
        let href = dest.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        return (Array(t[(i + 1)..<j]), href, String(t[i...close]), close + 1)
    }

    /// `[[言葉]]`（`[ ] 改行` を含まない1文字以上）
    private static func matchWord(_ t: [Character], _ i: Int) -> (inner: [Character], word: String, end: Int)? {
        guard starts(t, "[[", i) else { return nil }
        var j = i + 2
        while j < t.count, t[j] != "[", t[j] != "]", t[j] != "\n" { j += 1 }
        guard j > i + 2, starts(t, "]]", j) else { return nil }
        let inner = Array(t[(i + 2)..<j])
        let word = String(inner).replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "~~", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if word.isEmpty { return nil }
        if String(inner).range(of: "`[^`]+`", options: .regularExpression) != nil { return nil }
        return (inner, word, j + 2)
    }

    private static func nodes(_ t: [Character], noWord: Bool, noLink: Bool, fences: [Range<Int>] = [], base: Int = 0) -> [Inline] {
        var out: [Inline] = []
        var buf = ""
        var i = 0
        func flush() { if !buf.isEmpty { out.append(.text(buf)); buf = "" } }

        while i < t.count {
            let c = t[i]
            if c == "\\", i + 1 < t.count, MD.escapable.contains(t[i + 1]) {
                buf.append(t[i + 1]); i += 2; continue
            }
            // 画像記法は文字のまま（写真は別に描く）
            if c == "!", i + 1 < t.count, t[i + 1] == "[", let img = matchLink(t, i + 1) {
                buf += String(t[i..<img.end]); i = img.end; continue
            }
            if c == "`", let close = t[(i + 1)...].firstIndex(of: "`"), close > i + 1 {
                flush(); out.append(.code(String(t[(i + 1)..<close]))); i = close + 1; continue
            }
            if c == "[" {
                let m = noLink ? nil : matchLink(t, i)
                if let m, MD.isSafeHref(m.href) {
                    flush()
                    out.append(.link(m.href.trimmingCharacters(in: .whitespaces), nodes(m.label, noWord: true, noLink: false)))
                    i = m.end; continue
                }
                if !fences.contains(where: { $0.contains(base + i) }), let w = matchWord(t, i) {
                    flush()
                    let children = nodes(w.inner, noWord: true, noLink: true)
                    if noWord { out.append(contentsOf: children) } else { out.append(.word(w.word, children)) }
                    i = w.end; continue
                }
                if let m {
                    flush(); out.append(.text(m.raw)); i = m.end; continue
                }
            }
            if !noLink, c == "h" || c == "H", let u = MD.matchBareUrl(t, i) {
                flush(); out.append(.link(u.url, [.text(u.url)])); i = u.end; continue
            }
            var matched = false
            for (mark, kind) in [("**", 0), ("~~", 1), ("*", 2)] where starts(t, mark, i) {
                let from = i + mark.count
                let close = findClosing(t, from, mark)
                guard close > from else { continue }
                let inner = Array(t[from..<close])
                if inner.first?.isWhitespace == true || inner.last?.isWhitespace == true { continue }
                flush()
                let kids = nodes(inner, noWord: noWord, noLink: noLink, fences: fences, base: base + from)
                out.append(kind == 0 ? .strong(kids) : kind == 1 ? .del(kids) : .em(kids))
                i = close + mark.count
                matched = true
                break
            }
            if matched { continue }
            buf.append(c)
            i += 1
        }
        flush()
        return out
    }
}
