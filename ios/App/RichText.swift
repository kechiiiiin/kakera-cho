import SwiftUI
import UIKit

// かけらの本文を Web 版（src/components/RichText.tsx・src/lib/markdown.ts）と同じ規則で描く。
//   写真の記法 `![](url)` → 幅いっぱいの写真（.assembled-photo）。縦長（高さ÷幅 > 2）は正方形で切って下をぼかす（.tall-img）
//   行として独立した URL でカードがあるもの → リンクカード（.link-card）。カードが無い URL は朱の素のリンク
//   見出し・箇条書き・番号付き・引用・区切り線（splitBlocks の写し）
//   行内: `code`・**太字**・~~打ち消し~~・*斜体*・[文字](url)・[[言葉]]・裸の URL（parseInline の写し）
// ⚠️ Web 側の規則を直したら、ここも同じように直すこと。X / YouTube / Spotify の埋め込みは開かず、素のリンクで代用する

/// 行内の木を AttributedString に（色は朱ひとつ・リンクは細い下線）
struct InlineStyle {
    var size: CGFloat = 16
    var bold = false
    var italic = false
    var strike = false
    var color: Color = Theme.ink
    /// 読む側（かたち）の明朝
    var mincho = false
    /// 言葉を押せるリンクにする（言葉のページを開ける画面だけ）
    var wordLinks = false
    /// いま開いている言葉のページの言葉（太字で出し、リンクにしない）
    var hereWord: String?

    func font() -> Font {
        let f = mincho ? Theme.mincho(size, bold: bold) : Theme.gothic(size, weight: bold ? .bold : .regular)
        return italic ? f.italic() : f
    }
}

/// 言葉のリンクの URL（kakera-word://open?w=…）。押されたら RichTextView が言葉のページを開く（外へは出ない）
enum WordLink {
    static let scheme = "kakera-word"

    static func url(_ word: String) -> URL? {
        var c = URLComponents()
        c.scheme = scheme
        c.host = "open"
        c.queryItems = [URLQueryItem(name: "w", value: word)]
        return c.url
    }

    static func word(_ url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "w" }?.value
    }
}

/// 本文の言葉を押したとき（nil なら言葉は押せない飾り）と、読む側の明朝・いまの言葉
struct RichContext {
    var openWord: ((String) -> Void)?
    var mincho = false
    var hereWord: String?
}

private struct RichContextKey: EnvironmentKey { static let defaultValue = RichContext() }

extension EnvironmentValues {
    var richContext: RichContext {
        get { self[RichContextKey.self] }
        set { self[RichContextKey.self] = newValue }
    }
}

enum InlineRender {
    static func attributed(_ nodes: [Inline], _ s: InlineStyle) -> AttributedString {
        var out = AttributedString()
        for n in nodes { out += piece(n, s) }
        return out
    }

    private static func plain(_ text: String, _ s: InlineStyle) -> AttributedString {
        var a = AttributedString(text)
        a.font = s.font()
        a.foregroundColor = s.strike ? Theme.muted : s.color
        if s.strike { a.strikethroughStyle = .init(pattern: .solid, color: Theme.muted) }
        return a
    }

    private static func piece(_ n: Inline, _ s: InlineStyle) -> AttributedString {
        switch n {
        case .text(let v):
            return plain(v, s)
        case .code(let v):
            var a = AttributedString(v)
            a.font = Theme.mono(s.size * 0.92)
            a.foregroundColor = s.color
            a.backgroundColor = Theme.line
            return a
        case .strong(let kids):
            var t = s; t.bold = true
            return attributed(kids, t)
        case .em(let kids):
            var t = s; t.italic = true
            return attributed(kids, t)
        case .del(let kids):
            var t = s; t.strike = true
            return attributed(kids, t)
        case .link(let href, let kids):
            var t = s; t.color = Theme.accent
            var a = attributed(kids, t)
            a.underlineStyle = .init(pattern: .solid, color: Theme.accent)
            if let u = URL(string: href) { a.link = u }
            return a
        case .word(let word, let kids):
            // 言葉のリンク（Web の a.word-link: 朱・1px の下線）。押すと言葉のページへ（RichTextView の wordOpener）。
            // いま開いている言葉のページの言葉自身は太字の黒（Web の WordLinkContext の here）
            if let here = s.hereWord, here == word {
                var t = s; t.bold = true
                return attributed(kids, t)
            }
            var t = s; t.color = Theme.accent
            var a = attributed(kids, t)
            a.underlineStyle = .init(pattern: .solid, color: Theme.accent)
            if s.wordLinks, let u = WordLink.url(word) { a.link = u }
            return a
        }
    }
}

// MARK: - 行のまとまり（RichText.tsx の splitBlocks の写し）

enum Seg {
    case text(String)
    case blank(Int)
    case heading(Int, String)
    case ul([String])
    case ol(Int, [String])
    case quote(String)
    case hr
}

enum BlockSplitter {
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let hrLine = re(#"^ {0,3}(?:(?:-[ \t]*){3,}|(?:\*[ \t]*){3,}|(?:_[ \t]*){3,})$"#)
    private static let fenceLine = re(#"^ {0,3}(`{3,}|~{3,})"#)
    private static let heading = re(#"^(#{1,6}) (.*)$"#)
    private static let bullet = re(#"^([-*+]) (.*)$"#)
    private static let ordered = re(#"^(\d{1,9})([.)]) (.*)$"#)
    private static let cont = re(#"^ {2,}(\S.*)$"#)

    private static func groups(_ r: NSRegularExpression, _ s: String) -> [String]? {
        let ns = s as NSString
        guard let m = r.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }

    static func split(_ text: String) -> [Seg] {
        let lines = text.components(separatedBy: "\n")
        var segs: [Seg] = []
        var buf: [String] = []
        var fence: String?

        func flush() {
            guard !buf.isEmpty else { return }
            var a = 0, b = buf.count
            while a < b && buf[a].isEmpty { a += 1 }
            while b > a && buf[b - 1].isEmpty { b -= 1 }
            if a > 0 { segs.append(.blank(a)) }
            if b > a { segs.append(.text(buf[a..<b].joined(separator: "\n"))) }
            if buf.count - b > 0 && b > a { segs.append(.blank(buf.count - b)) }
            buf = []
        }

        var i = 0
        while i < lines.count {
            let line = lines[i]
            if let f = fence {
                buf.append(line)
                if let g = groups(fenceLine, line), g[1].first == f.first, g[1].count >= f.count,
                   line.trimmingCharacters(in: .whitespaces) == g[1] { fence = nil }
                i += 1; continue
            }
            if let g = groups(fenceLine, line) { fence = g[1]; buf.append(line); i += 1; continue }
            if groups(hrLine, line) != nil { flush(); segs.append(.hr); i += 1; continue }
            if let h = groups(heading, line), !h[2].trimmingCharacters(in: .whitespaces).isEmpty {
                flush(); segs.append(.heading(h[1].count, h[2])); i += 1; continue
            }
            let bm = groups(bullet, line)
            let om = bm == nil ? groups(ordered, line) : nil
            if bm != nil || om != nil {
                flush()
                var items: [String] = []
                while i < lines.count {
                    let l = lines[i]
                    let m = groups(hrLine, l) != nil ? nil : groups(bm != nil ? bullet : ordered, l)
                    if let m, bm != nil ? m[1] == bm![1] : m[2] == om![2] {
                        items.append(bm != nil ? m[2] : m[3]); i += 1; continue
                    }
                    if let c = groups(cont, l), !items.isEmpty { items[items.count - 1] += "\n" + c[1]; i += 1; continue }
                    break
                }
                segs.append(bm != nil ? .ul(items) : .ol(Int(om![1]) ?? 1, items))
                continue
            }
            if line.hasPrefix(">") {
                flush()
                var inner: [String] = []
                while i < lines.count, lines[i].hasPrefix(">") {
                    var l = String(lines[i].dropFirst())
                    if l.hasPrefix(" ") { l.removeFirst() }
                    inner.append(l); i += 1
                }
                segs.append(.quote(inner.joined(separator: "\n")))
                continue
            }
            buf.append(line)
            i += 1
        }
        flush()
        return segs
    }
}

// MARK: - 本文の割り方（写真・カード）

enum RichPart: Identifiable {
    case text(Int, String)
    case photo(Int, String)
    case card(Int, String, LinkCard)
    case embed(Int, Embed)

    var id: Int {
        switch self { case .text(let i, _), .photo(let i, _), .card(let i, _, _), .embed(let i, _): return i }
    }
}

enum RichSplitter {
    private static let imageToken = try! NSRegularExpression(pattern: #"!\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)"#)

    static func parts(_ body: String, cards: LinkCards) -> [RichPart] {
        let ns = body as NSString
        enum K { case photo(String), card(String, LinkCard), embed(Embed) }
        var slots: [(NSRange, K)] = imageToken.matches(in: body, range: NSRange(location: 0, length: ns.length)).map {
            ($0.range, .photo(ns.substring(with: $0.range(at: 1))))
        }
        var pos = 0
        let embeds = Dictionary(Embed.lines(body).map { ($0.line, $0.embed) }, uniquingKeysWith: { a, _ in a })
        for (n, line) in body.components(separatedBy: "\n").enumerated() {
            let len = (line as NSString).length
            if let e = embeds[n] {
                slots.append((NSRange(location: pos, length: len), .embed(e)))
            } else if Embed.match(line) == nil, let url = MD.standaloneUrl(line), let card = MD.card(for: url, in: cards) {
                slots.append((NSRange(location: pos, length: len), .card(url, card)))
            }
            pos += len + 1
        }
        slots.sort { $0.0.location < $1.0.location }

        var out: [RichPart] = []
        var at = 0
        var n = 0
        func addText(_ r: NSRange) {
            guard r.length > 0 else { return }
            let chunk = ns.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines)
            if !chunk.isEmpty { out.append(.text(n, chunk)); n += 1 }
        }
        for (r, k) in slots where r.location >= at {
            addText(NSRange(location: at, length: r.location - at))
            switch k {
            case .photo(let u): out.append(.photo(n, u))
            case .card(let u, let c): out.append(.card(n, u, c))
            case .embed(let e): out.append(.embed(n, e))
            }
            n += 1
            at = r.location + r.length
        }
        addText(NSRange(location: at, length: ns.length - at))
        return out
    }
}

// MARK: - 描く

/// かけらの本文（Web の <RichText imgClass="assembled-photo" clipTall cards={cards} />）
struct RichTextView: View {
    let body_: String
    let cards: LinkCards
    /// 縦長の写真を切って「全体を見る」を出す（読む画面と流れ・Web の clipTall）
    var clipTall = true
    @Environment(\.richContext) private var rich

    init(_ body: String, cards: LinkCards, clipTall: Bool = true) {
        self.body_ = body
        self.cards = cards
        self.clipTall = clipTall
    }

    var body: some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                if let w = WordLink.word(url) {
                    rich.openWord?(w)
                    return .handled
                }
                return .systemAction
            })
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: rich.mincho ? 12 : 8) {
            ForEach(RichSplitter.parts(body_, cards: cards)) { p in
                switch p {
                case .text(_, let t): RichBlock(text: t)
                case .photo(_, let u): AssembledPhoto(path: u, clipTall: clipTall)
                case .card(_, let u, let c): LinkCardView(href: u, card: c)
                case .embed(_, let e): EmbedCardView(embed: e)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 文字のひとかたまり（見出し・リスト等を開く）
struct RichBlock: View {
    let text: String
    var color: Color = Theme.ink
    @Environment(\.richContext) private var rich

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(BlockSplitter.split(text).enumerated()), id: \.offset) { _, seg in
                segView(seg)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func para(_ s: String, size: CGFloat = 16, bold: Bool = false) -> some View {
        Text(InlineRender.attributed(InlineParser.parse(s), InlineStyle(size: rich.mincho && size == 16 ? 17 : size, bold: bold, color: color,
                                                                        mincho: rich.mincho, wordLinks: rich.openWord != nil,
                                                                        hereWord: rich.hereWord)))
            .lineSpacing(size * (rich.mincho ? 0.8 : 0.3))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func segView(_ seg: Seg) -> some View {
        switch seg {
        case .text(let s):
            para(s)
        case .blank(let n):
            Color.clear.frame(height: max(0, CGFloat(n) * 25.6 - 6))
        case .heading(let level, let s):
            para(s, size: [21, 19, 17][safe: level - 1] ?? 16, bold: true)
        case .ul(let items):
            listView(items.map { ("•", $0) })
        case .ol(let start, let items):
            listView(items.enumerated().map { ("\(start + $0.offset).", $0.element) })
        case .quote(let s):
            HStack(alignment: .top, spacing: 0) {
                Rectangle().fill(Theme.line).frame(width: 3)
                RichBlock(text: s, color: Theme.muted).padding(.leading, 14)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .hr:
            Rule().padding(.vertical, 8)
        }
    }

    private func listView(_ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(r.0).font(Theme.gothic(16)).foregroundStyle(color).frame(minWidth: 16, alignment: .trailing)
                    para(r.1)
                }
            }
        }
        .padding(.leading, 4)
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// リンクカード（.link-card: 左に 80pt の画像、右に ドメイン（灰）→ タイトル（黒）→ 説明（灰）。罫枠・角丸 5pt）
struct LinkCardView: View {
    let href: String
    let card: LinkCard
    @State private var image: UIImage?

    /// 画像は自分の /api/photo/kakera/cards/* だけ（相手の URL を直接読まない）
    private static let imagePath = try! NSRegularExpression(pattern: #"^/api/photo/kakera/cards/[A-Za-z0-9_.-]+$"#)

    private var imageSrc: String? {
        guard let s = card.image else { return nil }
        let ns = s as NSString
        return Self.imagePath.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) != nil ? s : nil
    }

    var body: some View {
        let content = HStack(alignment: .center, spacing: 12) {
            ZStack {
                Color(uiColor: UIColor(hex: 0xF1EFEA))
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 80, height: 80).clipped()
                } else {
                    Image(systemName: "photo").font(.system(size: 20, weight: .ultraLight))
                        .foregroundStyle(Color(uiColor: UIColor(hex: 0xB9B4A9)))
                }
            }
            .frame(width: 80, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall))
            VStack(alignment: .leading, spacing: 2) {
                if !card.domain.isEmpty {
                    Text(card.domain).font(Theme.mono(11.5)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.tail)
                }
                Text(card.title).font(Theme.gothic(14.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2).lineSpacing(2)
                    .multilineTextAlignment(.leading)
                if !card.description.isEmpty {
                    Text(card.description).font(Theme.gothic(12.5)).foregroundStyle(Theme.muted).lineLimit(2).lineSpacing(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line, lineWidth: Theme.hairline))
        .contentShape(Rectangle())
        .padding(.vertical, 2)
        .task(id: imageSrc) {
            if let src = imageSrc { image = await PhotoCache.shared.image(src) }
        }

        if MD.isSafeHref(href), let url = URL(string: href) {
            Link(destination: url) { content }.buttonStyle(.plain)
        } else {
            content
        }
    }
}

/// 写真（.assembled-photo: 幅いっぱい・角丸 Theme.radius）。縦長（高さ÷幅 > 2）は横幅と同じ高さで切り、下を薄くして「全体を見る」
struct AssembledPhoto: View {
    let path: String
    var clipTall = true
    @State private var image: UIImage?
    @State private var failed = false
    @State private var showAll = false

    private static let tallRatio: CGFloat = 2

    var body: some View {
        Group {
            if let image {
                let tall = clipTall && image.size.width > 0 && image.size.height / image.size.width > Self.tallRatio
                if tall && !showAll {
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay(alignment: .top) {
                            Image(uiImage: image).resizable().scaledToFill()
                        }
                        .clipped()
                        .overlay {
                            GeometryReader { g in
                                VStack(spacing: 0) {
                                    Spacer(minLength: 0)
                                    LinearGradient(colors: [Theme.paper.opacity(0), Theme.paper], startPoint: .top, endPoint: .bottom)
                                        .frame(height: g.size.height * 0.3)
                                }
                            }
                            .allowsHitTesting(false)
                        }
                        .overlay(alignment: .bottom) {
                            Button("全体を見る") { showAll = true }
                                .font(Theme.mono(12.5)).tracking(12.5 * 0.06)
                                .foregroundStyle(Theme.ink)
                                .padding(.horizontal, 14).padding(.vertical, 6)
                                .background(Theme.paper, in: Capsule())
                                .overlay(Capsule().strokeBorder(Theme.line, lineWidth: Theme.hairline))
                                .buttonStyle(.plain)
                                .padding(.bottom, 12)
                        }
                } else {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity)
                }
            } else {
                Theme.line.opacity(0.5)
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .overlay {
                        if failed { Image(systemName: "photo").foregroundStyle(Theme.muted) } else { ProgressView() }
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        .task(id: path) {
            image = await PhotoCache.shared.image(path)
            failed = image == nil
        }
    }
}

/// 埋め込み（X・YouTube・Spotify）は中で再生せず、カードを押すとアプリか Safari で開く（かけら帳ネイティブ化設計「写真・埋め込み」）
struct EmbedCardView: View {
    let embed: Embed

    private var icon: String {
        switch embed {
        case .youtube: return "play.rectangle"
        case .tweet: return "text.bubble"
        case .spotify: return "music.note"
        }
    }

    private var domain: String {
        switch embed {
        case .youtube: return "youtube.com"
        case .tweet(let url): return URL(string: url)?.host ?? "x.com"
        case .spotify: return "open.spotify.com"
        }
    }

    var body: some View {
        let content = HStack(alignment: .center, spacing: 12) {
            ZStack {
                Color(uiColor: UIColor(hex: 0xF1EFEA))
                Image(systemName: icon).font(.system(size: 22, weight: .light)).foregroundStyle(Theme.muted)
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall))
            VStack(alignment: .leading, spacing: 2) {
                Text(domain).font(Theme.mono(11.5)).foregroundStyle(Theme.muted).lineLimit(1)
                Text(embed.title).font(Theme.gothic(14.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text("押すと開きます").font(Theme.gothic(12)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.up.forward").font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
        .padding(10)
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line, lineWidth: Theme.hairline))
        .contentShape(Rectangle())
        .padding(.vertical, 2)

        if let url = embed.openURL {
            Link(destination: url) { content }.buttonStyle(.plain).accessibilityLabel("\(embed.title)を開く")
        } else {
            content
        }
    }
}
