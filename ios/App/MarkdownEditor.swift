import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// 書く欄（かけら帳ネイティブ化設計「書く欄」・すぐ届く作り設計 段階3「書く欄を添付にする」）。Web 版の k-editor の代わり。
//
//   - UITextView（TextKit 2）。持つのは Markdown の文字列。`## `・`**` などの記号は薄く残し、見出しは大きく・太字は太く・
//     言葉とリンクは朱に「属性だけ」で飾る
//   - 行まるごとの塊（`![](/api/photo/…)` だけの行・カードのある URL・X / YouTube / Spotify）は、書く欄の中では添付の1文字
//     （U+FFFC・BlockAttachment）にして、元の行の文字列を添付に持たせる。大きさは添付の大きさ（attachmentBounds）が返し、
//     位置・スクロールの高さ・カーソルは TextKit が1か所で決める。写真・カードの絵は、TextKit が添付に割り当てた枠
//     （frameForTextAttachment）にそのまま重ねる（⚠️ UITextView は NSTextAttachmentViewProvider の view を置かない・iOS 26 で確認）
//   - 本文を取り出すときは添付を元の行に戻す（App/Core/EditorDocument.swift と同じ決まり・触らなければ1文字も変わらない）
//   - 塊は必ず1行に1つだけ。隣に字が入ったら改行を足して分ける（isolate）。写真の × と、直後の削除キーで行ごと消す
//   - 文字を変える操作（道具・貼り付け・写真・×・削除キー）は edit で、元の範囲を覚えて「戻す」に積む
//   - 飾り直しは変わった段落だけ（囲み ``` の並びが変わったときだけ全体）
//   - ⚠️ 日本語入力の変換中（markedTextRange がある間）は飾りも分け直しもしない（確定を壊さない）。確定した後で行う
//   - ⚠️ Enter は改行を入れるだけ。保存は画面のボタンだけ（確定の Enter を送信にしない）

// MARK: - 飾り

/// 本文の文字列に付ける属性（文字は変えない）。行の種類と行内の書式を正規表現で拾う（見た目のためだけ・保存には関わらない）
enum MarkdownStyler {
    static let bodySize: CGFloat = 16
    static var bodyFont: UIFont { Theme.uiGothic(bodySize) }
    static var boldFont: UIFont { UIFont(name: "HiraginoSans-W6", size: bodySize) ?? .boldSystemFont(ofSize: bodySize) }
    static let ink = UIColor(hex: 0x17171A)
    static let muted = UIColor(hex: 0x86837C)
    static let faint = UIColor(hex: 0xB9B4A9)
    static let accent = UIColor(hex: 0xB03A2E)
    static let codeBack = UIColor(hex: 0xF1EFEA)

    static func baseParagraph() -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 5
        return p
    }

    static var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: bodyFont, .foregroundColor: ink, .paragraphStyle: baseParagraph()]
    }

    /// 塊の行（写真・カード）の段落。上下に少し空ける
    static var blockParagraph: NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.paragraphSpacingBefore = 6
        p.paragraphSpacing = 6
        return p
    }

    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let heading = re(#"^(#{1,6}) (?=\S)"#)
    private static let bullet = re(#"^([-*+]) "#)
    private static let ordered = re(#"^(\d{1,9}[.)]) "#)
    private static let quote = re(#"^> ?"#)
    private static let hr = re(#"^ {0,3}(?:(?:-[ \t]*){3,}|(?:\*[ \t]*){3,}|(?:_[ \t]*){3,})$"#)
    private static let fence = re(#"^ {0,3}(`{3,}|~{3,})"#)
    private static let code = re(#"`[^`\n]+`"#)
    private static let bold = re(#"\*\*(?=\S)(.+?)(?<=\S)\*\*"#)
    private static let strike = re(#"~~(?=\S)(.+?)(?<=\S)~~"#)
    private static let italic = re(#"(?<![*\w])\*(?=[^\s*])([^*\n]+?)(?<=[^\s*])\*(?![*\w])"#)
    private static let link = re(#"(?<!!)\[([^\]\n]+)\]\((https?://[^)\s]+)\)"#)
    private static let word = re(#"\[\[([^\[\]\n]+)\]\]"#)
    private static let bareURL = re(#"https?://[\x21-\x7E]+"#)
    private static let image = re(#"!\[[^\]\n]*\]\([^)\s]+\)"#)

    /// 行（"\n" だけで区切る・UTF-16）。range は改行を含まない、withBreak は後ろの改行を含む
    struct LineSpan {
        let range: NSRange
        let withBreak: NSRange
    }

    static func lineSpans(_ ns: NSString) -> [LineSpan] {
        var out: [LineSpan] = []
        var start = 0
        for i in 0..<ns.length where ns.character(at: i) == 0x0A {
            out.append(LineSpan(range: NSRange(location: start, length: i - start), withBreak: NSRange(location: start, length: i - start + 1)))
            start = i + 1
        }
        out.append(LineSpan(range: NSRange(location: start, length: ns.length - start), withBreak: NSRange(location: start, length: ns.length - start)))
        return out
    }

    /// 囲み（```）の中か（行ごと・本文全体で決まる）と、囲みの行の番号（これが変わったら全体を飾り直す）
    static func codeFlags(_ ns: NSString, _ spans: [LineSpan]) -> (code: [Bool], fences: [Int]) {
        var inFence = false
        var code: [Bool] = []
        var fences: [Int] = []
        for (i, l) in spans.enumerated() {
            let isFence = fence.firstMatch(in: ns as String, range: l.range) != nil
            code.append(isFence || inFence)
            if isFence { inFence.toggle(); fences.append(i) }
        }
        return (code, fences)
    }

    /// 1行に飾りを付ける（textStorage の属性だけを書き換える）。添付（塊）は残す
    static func style(_ storage: NSTextStorage, _ l: LineSpan, code: Bool) {
        let ns = storage.string as NSString
        var keep: [(NSRange, Any)] = []
        storage.enumerateAttribute(.attachment, in: l.withBreak) { v, r, _ in
            if let v, r.length == 1, ns.character(at: r.location) == 0xFFFC { keep.append((r, v)) }
        }
        storage.setAttributes(baseAttributes, range: l.withBreak)
        for (r, v) in keep { storage.addAttribute(.attachment, value: v, range: r) }
        if !keep.isEmpty, l.range.length == 1 {
            storage.addAttribute(.paragraphStyle, value: blockParagraph, range: l.withBreak)
            return
        }
        let s = ns.substring(with: l.range)
        let ls = NSRange(location: 0, length: l.range.length)
        func on(_ local: NSRange, _ attrs: [NSAttributedString.Key: Any]) {
            guard local.location != NSNotFound, local.length > 0 else { return }
            storage.addAttributes(attrs, range: NSRange(location: l.range.location + local.location, length: local.length))
        }
        if code {
            on(ls, [.font: UIFont.monospacedSystemFont(ofSize: 14, weight: .regular), .foregroundColor: muted])
            return
        }
        if let m = heading.firstMatch(in: s, range: ls) {
            let level = m.range(at: 1).length
            let size: CGFloat = [22, 20, 18][min(level, 3) - 1]
            let f = UIFont(name: "HiraginoSans-W6", size: size) ?? .boldSystemFont(ofSize: size)
            on(ls, [.font: f])
            on(m.range, [.foregroundColor: faint, .font: UIFont(name: "HiraginoSans-W3", size: size * 0.8) ?? f])
        } else if hr.firstMatch(in: s, range: ls) != nil {
            on(ls, [.foregroundColor: faint, .kern: 2])
            return
        } else if let m = bullet.firstMatch(in: s, range: ls) ?? ordered.firstMatch(in: s, range: ls) {
            on(m.range(at: 1), [.foregroundColor: muted])
        } else if let m = quote.firstMatch(in: s, range: ls) {
            on(ls, [.foregroundColor: muted])
            on(m.range, [.foregroundColor: faint])
        }
        inline(s, ls, on)
    }

    private static func inline(_ s: String, _ ls: NSRange, _ on: (NSRange, [NSAttributedString.Key: Any]) -> Void) {
        for m in image.matches(in: s, range: ls) {
            on(m.range, [.foregroundColor: faint, .font: UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)])
        }
        for m in bold.matches(in: s, range: ls) {
            on(m.range, [.font: boldFont])
            on(NSRange(location: m.range.location, length: 2), [.foregroundColor: faint])
            on(NSRange(location: m.range.location + m.range.length - 2, length: 2), [.foregroundColor: faint])
        }
        for m in italic.matches(in: s, range: ls) {
            on(m.range(at: 1), [.obliqueness: 0.18])
            on(NSRange(location: m.range.location, length: 1), [.foregroundColor: faint])
            on(NSRange(location: m.range.location + m.range.length - 1, length: 1), [.foregroundColor: faint])
        }
        for m in strike.matches(in: s, range: ls) {
            on(m.range(at: 1), [.strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: muted, .foregroundColor: muted])
            on(NSRange(location: m.range.location, length: 2), [.foregroundColor: faint])
            on(NSRange(location: m.range.location + m.range.length - 2, length: 2), [.foregroundColor: faint])
        }
        for m in bareURL.matches(in: s, range: ls) {
            on(m.range, [.foregroundColor: accent])
        }
        for m in link.matches(in: s, range: ls) {
            on(m.range, [.foregroundColor: faint])
            on(m.range(at: 1), [.foregroundColor: accent, .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: accent])
        }
        for m in word.matches(in: s, range: ls) {
            on(m.range, [.foregroundColor: faint])
            on(m.range(at: 1), [.foregroundColor: accent, .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: accent])
        }
        for m in code.matches(in: s, range: ls) {
            on(m.range, [.font: UIFont.monospacedSystemFont(ofSize: 14, weight: .regular), .backgroundColor: codeBack, .foregroundColor: ink])
        }
    }
}

// MARK: - 塊（添付の1文字）

/// 行まるごとの塊1つ（写真・リンクカード・埋め込み）。元の行の文字列を持ち、本文を取り出すときはそれに戻る
final class BlockAttachment: NSTextAttachment {
    let line: String
    let block: EditorDocument.Block
    weak var host: MarkdownTextView?
    /// 読めた写真（並べ直しで view が作り直されても、読み直さずにすぐ出す）
    var loadedImage: UIImage?
    /// 添付の枠に重ねている絵（写真・カード）
    var board: UIView?

    init(line: String, block: EditorDocument.Block) {
        self.line = line
        self.block = block
        super.init(data: nil, ofType: nil)
        // 添付そのものは何も描かない（既定の書類の絵を出さない）。絵は MarkdownTextView が添付の枠に重ねる
        image = Self.clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static let clear: UIImage = {
        let f = UIGraphicsImageRendererFormat()
        f.opaque = false
        f.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: f).image { _ in }
    }()

    var photoURL: String? { if case .photo(let u) = block { u } else { nil } }

    /// 幅は欄いっぱい、高さは写真なら縦横比（PhotoPreviewRules）・カード 96・埋め込み 78。下端を行の下端にそろえる
    func size(proposed: CGRect) -> CGRect {
        let w = host?.blockWidth ?? max(120, proposed.width)
        let h = host?.blockHeight(self, width: w) ?? 96
        return CGRect(x: 0, y: MarkdownStyler.bodyFont.descender, width: w, height: h)
    }

    override func attachmentBounds(for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?,
                                   proposedLineFragment: CGRect, position: CGPoint) -> CGRect {
        size(proposed: proposedLineFragment)
    }
}

/// 塊の絵を作る。置き場所は TextKit が添付に割り当てた枠（MarkdownTextView.placeBoards がそのまま写す）
enum BlockBoard {
    @MainActor
    static func make(_ a: BlockAttachment) -> UIView {
        switch a.block {
        case .photo(let url):
            return PhotoBoard(attachment: a, url: url)
        case .card(let href, let card):
            let h = UIHostingController(rootView: LinkCardView(href: href, card: card))
            h.view.backgroundColor = .clear
            return h.view
        case .embed(let e):
            let h = UIHostingController(rootView: EmbedCardView(embed: e))
            h.view.backgroundColor = .clear
            return h.view
        }
    }
}

/// 写真の絵（角丸・幅いっぱい）と右上の ×（押すとその行を消す）
final class PhotoBoard: UIView {
    let imageView = UIImageView()
    let close = UIButton(type: .system)

    init(attachment a: BlockAttachment, url: String) {
        super.init(frame: .zero)
        clipsToBounds = true
        layer.cornerRadius = 12 // Theme.radius（C 丸）
        backgroundColor = UIColor(hex: 0xE4E1DA).withAlphaComponent(0.5)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(imageView)
        close.setTitle("×", for: .normal)
        close.titleLabel?.font = .systemFont(ofSize: 17, weight: .medium)
        close.tintColor = MarkdownStyler.ink
        close.backgroundColor = UIColor(hex: 0xFDFDFC).withAlphaComponent(0.92)
        close.layer.cornerRadius = 16 // 丸い ×
        close.accessibilityLabel = "この写真を外す"
        close.addAction(UIAction { [weak a] _ in
            guard let a else { return }
            a.host?.removeBlock(a)
        }, for: .touchUpInside)
        addSubview(close)
        if let img = a.loadedImage {
            imageView.image = img
        } else {
            Task { @MainActor [weak self, weak a] in
                guard let img = await PhotoCache.shared.image(url), let a else { return }
                a.loadedImage = img
                self?.imageView.image = img
                a.host?.imageLoaded(a, img)
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        close.frame = CGRect(x: max(0, bounds.width - 40), y: 8, width: 32, height: 32)
    }
}

// MARK: - 文字の欄

/// 本文の UITextView（TextKit 2）。塊は添付の1文字
final class MarkdownTextView: UITextView {
    var cards: LinkCards = [:]
    /// 写真の縦横比（高さ÷幅）。読み込んで分かったもの
    private var aspects: [String: CGFloat] = [:]

    /// 分かっている縦横比: 読み込んだ画像 → 先に分かっている寸法（上げる前の JPEG・サーバの photos）。どちらも無ければ nil（仮の 0.75）
    private func aspect(_ url: String) -> CGFloat? {
        aspects[url] ?? PhotoSizes.shared.aspect(url).map { CGFloat($0) }
    }
    private let placeholderLabel = UILabel()
    var placeholder: String = "" { didSet { placeholderLabel.text = placeholder } }
    /// 長押しメニューの「ペースト」・外付けキーボードの ⌘V で、クリップボードが文字のとき（書式は持ち込まない）
    var onPasteText: ((String) -> Void)?
    /// 同じ操作で、クリップボードが画像だけのとき（複数なら全部。写真ボタンと同じ道で入る）
    var onPasteImages: (([UIImage]) -> Void)?

    /// 前に飾ってから文字が変わった範囲（いまの座標）
    private var dirty: NSRange?
    private var lastFences: [Int] = []
    private var inAfterChange = false

    init() {
        super.init(frame: .zero, textContainer: nil)
        font = MarkdownStyler.bodyFont
        textColor = MarkdownStyler.ink
        backgroundColor = UIColor(hex: 0xFDFDFC)
        tintColor = MarkdownStyler.accent
        textContainerInset = UIEdgeInsets(top: 14, left: 14, bottom: 40, right: 14)
        alwaysBounceVertical = true
        keyboardDismissMode = .interactive
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        autocapitalizationType = .none
        dataDetectorTypes = []
        overrideUserInterfaceStyle = .light
        typingAttributes = MarkdownStyler.baseAttributes
        placeholderLabel.font = MarkdownStyler.bodyFont
        placeholderLabel.textColor = MarkdownStyler.faint
        placeholderLabel.numberOfLines = 0
        addSubview(placeholderLabel)
        NotificationCenter.default.addObserver(self, selector: #selector(storageEdited), name: NSTextStorage.didProcessEditingNotification, object: textStorage)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: 本文の出し入れ

    /// 本文を入れる（ここでだけ丸ごと差し替える。戻すの履歴も空にする）
    func load(_ markdown: String) {
        let s = NSMutableAttributedString()
        for p in EditorDocument.parse(markdown, cards: cards) {
            switch p {
            case .text(let t): s.append(NSAttributedString(string: t, attributes: MarkdownStyler.baseAttributes))
            case .block(let line, let kind): s.append(blockString(line, kind))
            }
        }
        attributedText = s
        restyle(all: true)
        undoManager?.removeAllActions()
    }

    /// いまの本文（塊を元の行に戻した Markdown）
    var markdown: String { Self.markdown(of: textStorage, in: NSRange(location: 0, length: textStorage.length)) }

    static func markdown(of s: NSAttributedString, in r: NSRange) -> String {
        var out = ""
        let ns = s.string as NSString
        s.enumerateAttribute(.attachment, in: r) { v, run, _ in
            guard let a = v as? BlockAttachment else { out += ns.substring(with: run); return }
            // 添付の付いた U+FFFC だけを元の行に戻す（ほかの字はそのまま。U+FFFC で切ってもサロゲートは割れない）
            var from = run.location
            for i in run.location..<(run.location + run.length) where ns.character(at: i) == 0xFFFC {
                out += ns.substring(with: NSRange(location: from, length: i - from)) + a.line
                from = i + 1
            }
            out += ns.substring(with: NSRange(location: from, length: run.location + run.length - from))
        }
        return out
    }

    private func blockString(_ line: String, _ kind: EditorDocument.Block) -> NSAttributedString {
        let a = BlockAttachment(line: line, block: kind)
        a.host = self
        var attrs = MarkdownStyler.baseAttributes
        attrs[.attachment] = a
        return NSAttributedString(string: "\u{FFFC}", attributes: attrs)
    }

    func block(at i: Int) -> BlockAttachment? {
        guard i >= 0, i < textStorage.length, (textStorage.string as NSString).character(at: i) == 0xFFFC else { return nil }
        return textStorage.attribute(.attachment, at: i, effectiveRange: nil) as? BlockAttachment
    }

    func blocks(in r: NSRange) -> [(Int, BlockAttachment)] {
        var out: [(Int, BlockAttachment)] = []
        textStorage.enumerateAttribute(.attachment, in: r) { v, run, _ in
            guard v is BlockAttachment else { return }
            for i in run.location..<(run.location + run.length) { if let a = block(at: i) { out.append((i, a)) } }
        }
        return out
    }

    // MARK: 文字を変える（戻すに積む）

    /// 本文の range を Markdown の文字 text に置き換える。text の中の U+FFFC は、元の範囲にあった塊を順に引き継ぐ。
    /// blockify なら、置き換えた行のうち写真・カード・埋め込みの行を塊にする（貼り付け・写真・埋め込みを入れるとき）。
    /// select は置き換えた直後（塊にする前）の座標。nil なら入れた文字の後ろ
    func edit(_ range: NSRange, with text: String, select: NSRange? = nil, blockify: Bool) {
        let ns = textStorage.string as NSString
        let region = lineAligned(range, ns)
        let m = NSMutableAttributedString(attributedString: textStorage.attributedSubstring(from: region))
        var inherit = blocks(in: range).map(\.1)
        let repl = NSMutableAttributedString(string: text, attributes: MarkdownStyler.baseAttributes)
        let tn = text as NSString
        for i in 0..<tn.length where tn.character(at: i) == 0xFFFC && !inherit.isEmpty {
            repl.addAttribute(.attachment, value: inherit.removeFirst(), range: NSRange(location: i, length: 1))
        }
        let local = NSRange(location: range.location - region.location, length: range.length)
        m.replaceCharacters(in: local, with: repl)
        let sel = select ?? NSRange(location: range.location + tn.length, length: 0)
        var steps: [Step] = []
        if blockify {
            let before = textStorage.attributedSubstring(from: NSRange(location: 0, length: region.location))
            let after = textStorage.attributedSubstring(from: NSRange(location: region.location + region.length, length: textStorage.length - region.location - region.length))
            let full = Self.markdown(of: before, in: NSRange(location: 0, length: before.length)) + Self.markdown(of: m, in: NSRange(location: 0, length: m.length))
                + Self.markdown(of: after, in: NSRange(location: 0, length: after.length))
            let firstLine = (ns.substring(to: region.location) as NSString).components(separatedBy: "\n").count - 1
            steps += blockifyLines(m, kinds: EditorDocument.blocks(full, cards: cards), firstLine: firstLine)
        }
        steps += isolate(m)
        let mapped = Step.map(NSRange(location: sel.location - region.location, length: sel.length), steps)
        swap(region, m, select: NSRange(location: region.location + mapped.location, length: mapped.length))
    }

    /// 塊1つを行ごと消す（× と、直後の削除キー）。後ろの改行ごと（最後の行なら前の改行ごと）
    func removeBlock(_ a: BlockAttachment) {
        guard let (i, _) = blocks(in: NSRange(location: 0, length: textStorage.length)).first(where: { $0.1 === a }) else { return }
        removeBlock(at: i)
    }

    private func removeBlock(at i: Int) {
        let ns = textStorage.string as NSString
        var r = NSRange(location: i, length: 1)
        if i + 1 < ns.length { r.length += 1 } else if i > 0 { r = NSRange(location: i - 1, length: 2) }
        edit(r, with: "", select: NSRange(location: r.location, length: 0), blockify: false)
    }

    /// 文字の変わった後（変換中でなければ）: 塊の隣に字が入っていたら分け、変わった段落を飾り直す
    func afterChange() {
        guard markedTextRange == nil, !inAfterChange else { return }
        inAfterChange = true
        defer { inAfterChange = false }
        if let d = dirty {
            let ns = textStorage.string as NSString
            let region = lineAligned(NSRange(location: min(d.location, ns.length), length: min(d.length, max(0, ns.length - d.location))), ns)
            let m = NSMutableAttributedString(attributedString: textStorage.attributedSubstring(from: region))
            let steps = isolate(m)
            if !steps.isEmpty {
                let sel = selectedRange
                let local = NSRange(location: max(0, sel.location - region.location), length: 0)
                let mapped = Step.map(local, steps)
                let inside = sel.location >= region.location && sel.location <= region.location + region.length
                swap(region, m, select: inside ? NSRange(location: region.location + mapped.location, length: 0) : sel)
            }
        }
        restyle()
    }

    /// 置き換え1つ（m の中の座標）。stick なら、ちょうどその位置のカーソルは前に残る
    struct Step {
        let location: Int
        let old: Int
        let new: Int
        var stick = false

        static func map(_ r: NSRange, _ steps: [Step]) -> NSRange {
            func f(_ p: Int) -> Int {
                var p = p
                for s in steps {
                    if p < s.location || (p == s.location && s.stick) { continue }
                    p = p >= s.location + s.old ? p + s.new - s.old : s.location + s.new
                }
                return p
            }
            let a = f(r.location), b = f(r.location + r.length)
            return NSRange(location: a, length: max(0, b - a))
        }
    }

    /// m の行のうち、塊になる行（kinds・本文全体の行番号）を添付にする。後ろの行から
    private func blockifyLines(_ m: NSMutableAttributedString, kinds: [EditorDocument.Block?], firstLine: Int) -> [Step] {
        var steps: [Step] = []
        let spans = MarkdownStyler.lineSpans(m.string as NSString)
        for (i, l) in spans.enumerated().reversed() {
            guard l.range.length > 0, firstLine + i < kinds.count, let kind = kinds[firstLine + i] else { continue }
            var hasBlock = false
            m.enumerateAttribute(.attachment, in: l.range) { v, _, _ in if v is BlockAttachment { hasBlock = true } }
            guard !hasBlock else { continue }
            let line = (m.string as NSString).substring(with: l.range)
            m.replaceCharacters(in: l.range, with: blockString(line, kind))
            steps.append(Step(location: l.range.location, old: l.range.length, new: 1))
        }
        return steps
    }

    /// 塊の隣に字がある行を、改行を足して分ける（塊は必ず1行に1つ）。後ろから
    private func isolate(_ m: NSMutableAttributedString) -> [Step] {
        var steps: [Step] = []
        let ns = m.string as NSString
        let spans = MarkdownStyler.lineSpans(ns)
        let nl = NSAttributedString(string: "\n", attributes: MarkdownStyler.baseAttributes)
        for l in spans.reversed() where l.range.length > 1 {
            var at: [Int] = []
            m.enumerateAttribute(.attachment, in: l.range) { v, r, _ in
                guard v is BlockAttachment else { return }
                for i in r.location..<(r.location + r.length) where ns.character(at: i) == 0xFFFC { at.append(i) }
            }
            for i in at.reversed() {
                let end = l.range.location + l.range.length
                if i + 1 < end { m.insert(nl, at: i + 1); steps.append(Step(location: i + 1, old: 0, new: 1)) }
                if i > l.range.location { m.insert(nl, at: i); steps.append(Step(location: i, old: 0, new: 1, stick: true)) }
            }
        }
        return steps
    }

    /// range を含む行の頭から、終わりの行の末尾（改行の手前）まで
    private func lineAligned(_ range: NSRange, _ ns: NSString) -> NSRange {
        var a = range.location
        while a > 0, ns.character(at: a - 1) != 0x0A { a -= 1 }
        var b = range.location + range.length
        while b < ns.length, ns.character(at: b) != 0x0A { b += 1 }
        return NSRange(location: a, length: b - a)
    }

    /// 範囲を丸ごと差し替え、元に戻す手を「戻す」に積む（戻すと、やり直すも積まれる）
    private func swap(_ r: NSRange, _ s: NSAttributedString, select: NSRange) {
        let old = textStorage.attributedSubstring(from: r)
        let before = selectedRange
        inputDelegate?.textWillChange(self)
        textStorage.replaceCharacters(in: r, with: s)
        inputDelegate?.textDidChange(self)
        undoManager?.registerUndo(withTarget: self) { tv in
            tv.swap(NSRange(location: r.location, length: s.length), old, select: before)
        }
        let len = textStorage.length
        selectedRange = NSRange(location: min(select.location, len), length: min(select.length, max(0, len - select.location)))
        delegate?.textViewDidChange?(self)
    }

    // MARK: 削除キー・コピー

    /// 写真（塊）の直後か、その下の行の頭で削除キー → 塊の行ごと消す
    override func deleteBackward() {
        let p = selectedRange.location
        if markedTextRange == nil, selectedRange.length == 0, p > 0 {
            let ns = textStorage.string as NSString
            if block(at: p - 1) != nil { removeBlock(at: p - 1); return }
            if p > 1, ns.character(at: p - 1) == 0x0A, block(at: p - 2) != nil { removeBlock(at: p - 2); return }
        }
        super.deleteBackward()
    }

    /// 塊を含む範囲のコピーは Markdown の文字で（書式は持ち出さない）
    override func copy(_ sender: Any?) {
        let r = selectedRange
        guard r.length > 0 else { super.copy(sender); return }
        UIPasteboard.general.string = Self.markdown(of: textStorage, in: r)
    }

    override func cut(_ sender: Any?) {
        let r = selectedRange
        guard r.length > 0 else { super.cut(sender); return }
        UIPasteboard.general.string = Self.markdown(of: textStorage, in: r)
        edit(r, with: "", select: NSRange(location: r.location, length: 0), blockify: false)
    }

    // MARK: 飾り

    @objc private func storageEdited(_ n: Notification) {
        guard textStorage.editedMask.contains(.editedCharacters) else { return }
        let er = textStorage.editedRange
        guard er.location != NSNotFound else { return }
        let delta = textStorage.changeInLength
        guard var d = dirty else { dirty = er; return }
        let oldEditEnd = er.location + er.length - delta
        var end = d.location + d.length
        if end > er.location { end = end >= oldEditEnd ? end + delta : er.location + er.length }
        d.location = min(d.location, er.location)
        end = max(end, er.location + er.length)
        d.length = max(0, end - d.location)
        dirty = d
    }

    /// 空かどうかで薄い案内文を出し入れする（変換中も。属性には触らない）
    func updatePlaceholder() {
        placeholderLabel.isHidden = textStorage.length > 0
    }

    /// 飾りを付け直す（変わった段落だけ。all か、囲み ``` の並びが変わったら全体）。⚠️ 変換中は何もしない
    func restyle(all: Bool = false) {
        guard markedTextRange == nil else { return }
        let ns = textStorage.string as NSString
        let spans = MarkdownStyler.lineSpans(ns)
        let (code, fences) = MarkdownStyler.codeFlags(ns, spans)
        var targets: [Int] = []
        if all || fences != lastFences {
            targets = Array(spans.indices)
        } else if let d = dirty {
            let a = min(d.location, ns.length), b = min(d.location + d.length, ns.length)
            targets = spans.indices.filter { i in
                let l = spans[i].withBreak
                return l.location <= b && (l.location + l.length >= a)
            }
        }
        lastFences = fences
        if !targets.isEmpty {
            textStorage.beginEditing()
            for i in targets { MarkdownStyler.style(textStorage, spans[i], code: code[i]) }
            textStorage.endEditing()
        }
        dirty = nil
        typingAttributes = MarkdownStyler.baseAttributes
        updatePlaceholder()
    }

    // MARK: 塊の大きさ

    var blockWidth: CGFloat {
        max(120, bounds.width - textContainerInset.left - textContainerInset.right - textContainer.lineFragmentPadding * 2)
    }

    /// 書く欄の見える高さ（キーボードが出ていれば、その分だけ bounds 自体が狭くなる）。写真の高さの上限に使う
    private var visibleHeight: CGFloat { max(0, bounds.height - textContainerInset.top) }

    /// 写真は幅いっぱい・縦横比を保ちつつ、見える高さの上限の内側（PhotoPreviewRules・単体テストあり）。カード 96・埋め込み 78
    func blockHeight(_ a: BlockAttachment, width: CGFloat) -> CGFloat {
        switch a.block {
        case .photo(let url):
            let v = visibleHeight
            return CGFloat(PhotoPreviewRules.height(width: Double(width), aspect: aspect(url).map(Double.init), visibleHeight: v > 0 ? Double(v) : nil))
        case .card: return 96
        case .embed: return 78
        }
    }

    /// 写真が読めた。先に分かっていた縦横比と違えば、その塊だけ並べ直す（新しく貼った写真は寸法が先に分かっているので動かない）
    func imageLoaded(_ a: BlockAttachment, _ img: UIImage) {
        guard let url = a.photoURL, img.size.width > 0 else { return }
        let r = img.size.height / img.size.width
        if let known = aspect(url), abs(known - r) < 0.002 { return }
        aspects[url] = r
        relayoutBlocks()
        if let caretBlock = blockBeforeCaret(), caretBlock.1 === a { revealBlockBeforeCaret() }
    }

    private var lastSize: CGSize = .zero

    override func layoutSubviews() {
        // 幅か見える高さ（キーボードの出し入れ）が変わったら、塊の大きさを決め直させてから並べる（位置は TextKit がそろえる）
        let size = CGSize(width: bounds.width, height: visibleHeight)
        if abs(size.width - lastSize.width) > 0.5 || abs(size.height - lastSize.height) > 0.5 {
            lastSize = size
            relayoutBlocks()
        }
        super.layoutSubviews()
        let inset = textContainerInset
        let pad = textContainer.lineFragmentPadding
        placeholderLabel.frame = CGRect(x: inset.left + pad, y: inset.top, width: max(0, bounds.width - inset.left - inset.right - pad * 2), height: 24)
        placeBoards()
    }

    /// 塊の絵を、TextKit が添付に割り当てた枠にそのまま重ねる（枠を自分で計算しない）。消えた塊の絵は外す
    private func placeBoards() {
        var live = Set<ObjectIdentifier>()
        for (i, a) in blocks(in: NSRange(location: 0, length: textStorage.length)) {
            live.insert(ObjectIdentifier(a))
            guard let frame = blockFrame(at: i) else { continue }
            let v = a.board ?? BlockBoard.make(a)
            a.board = v
            if v.superview !== self { addSubview(v) }
            if v.frame != frame { v.frame = frame }
            boards[ObjectIdentifier(a)] = v
        }
        for (k, v) in boards where !live.contains(k) {
            v.removeFromSuperview()
            boards[k] = nil
        }
    }

    private var boards: [ObjectIdentifier: UIView] = [:]

    private func relayoutBlocks() {
        guard let tlm = textLayoutManager, let tcm = tlm.textContentManager else { return }
        for (i, _) in blocks(in: NSRange(location: 0, length: textStorage.length)) {
            guard let s = tcm.location(tcm.documentRange.location, offsetBy: i), let e = tcm.location(s, offsetBy: 1),
                  let r = NSTextRange(location: s, end: e) else { continue }
            tlm.invalidateLayout(for: r)
        }
        setNeedsLayout()
    }

    /// カーソルより前で、いちばん近い塊
    private func blockBeforeCaret() -> (Int, BlockAttachment)? {
        let caret = min(selectedRange.location, textStorage.length)
        return blocks(in: NSRange(location: 0, length: caret)).last
    }

    /// 塊の絵の位置（本文の座標）。TextKit の並べた段落の位置から
    func blockFrame(at i: Int) -> CGRect? {
        guard let tlm = textLayoutManager, let tcm = tlm.textContentManager,
              let loc = tcm.location(tcm.documentRange.location, offsetBy: i) else { return nil }
        if let end = tcm.location(loc, offsetBy: 1), let r = NSTextRange(location: loc, end: end) { tlm.ensureLayout(for: r) }
        guard let frag = tlm.textLayoutFragment(for: loc) else { return nil }
        let f = frag.frameForTextAttachment(at: loc)
        guard !f.isEmpty else { return nil }
        return f.offsetBy(dx: frag.layoutFragmentFrame.minX + textContainerInset.left, dy: frag.layoutFragmentFrame.minY + textContainerInset.top)
    }

    /// 入れた（か、ちょうど絵の高さが決まった）直後、カーソルの直前の塊とカーソルが見える位置まで送る。
    /// 両方が入りきらなければ塊の上端を優先する。⚠️ UITextInput の replace を通さない差し替えでは UITextView が自分で送らないため
    func revealBlockBeforeCaret() {
        if let tlm = textLayoutManager, let tcm = tlm.textContentManager { tlm.ensureLayout(for: tcm.documentRange) }
        layoutIfNeeded()
        let caret = selectedTextRange.map { caretRect(for: $0.end) }
        let board = blockBeforeCaret().flatMap { blockFrame(at: $0.0) }
        guard var want = board ?? caret, want != .null else { scrollRangeToVisible(selectedRange); return }
        if let caret, board != nil { want = want.union(caret) }
        let visible = bounds.height - adjustedContentInset.top - adjustedContentInset.bottom
        let maxY = max(-adjustedContentInset.top, contentSize.height + adjustedContentInset.bottom - bounds.height)
        var y = contentOffset.y
        if want.height + 12 > visible || want.minY - 6 < y + adjustedContentInset.top {
            y = want.minY - 6 - adjustedContentInset.top
        } else if want.maxY + 6 > y + bounds.height - adjustedContentInset.bottom {
            y = want.maxY + 6 - bounds.height + adjustedContentInset.bottom
        }
        setContentOffset(CGPoint(x: contentOffset.x, y: max(-adjustedContentInset.top, min(y, maxY))), animated: false)
    }

    #if DEBUG
    /// 検査だけ（App/Debug/Scenes.swift の JSON）: 塊の絵（写真・カード・埋め込み）の位置（本文の座標）
    var debugBoards: [(kind: String, url: String?, frame: CGRect, imageLoaded: Bool)] {
        blocks(in: NSRange(location: 0, length: textStorage.length)).compactMap { i, a in
            let frame: CGRect
            if let v = a.board, v.superview != nil { frame = convert(v.bounds, from: v) } else if let f = blockFrame(at: i) { frame = f } else { return nil }
            let loaded = (a.board as? PhotoBoard)?.imageView.image != nil
            return (a.photoURL != nil ? "photo" : "card", a.photoURL, frame, loaded)
        }
    }

    /// 検査だけ: 文字の行（塊でない段落の行）が、どれかの塊の絵に重なっているか
    func debugTextOverlapsBoards() -> Bool {
        guard let tlm = textLayoutManager, let tcm = tlm.textContentManager else { return false }
        tlm.ensureLayout(for: tcm.documentRange)
        let frames = debugBoards.map(\.frame)
        var hit = false
        tlm.enumerateTextLayoutFragments(from: tcm.documentRange.location, options: []) { frag in
            let start = tcm.offset(from: tcm.documentRange.location, to: frag.rangeInElement.location)
            let len = tcm.offset(from: frag.rangeInElement.location, to: frag.rangeInElement.endLocation)
            if self.blocks(in: NSRange(location: start, length: min(len, max(0, self.textStorage.length - start)))).isEmpty {
                for line in frag.textLineFragments {
                    let r = line.typographicBounds.offsetBy(dx: frag.layoutFragmentFrame.minX + self.textContainerInset.left,
                                                            dy: frag.layoutFragmentFrame.minY + self.textContainerInset.top)
                    if frames.contains(where: { $0.insetBy(dx: 0, dy: 0.5).intersects(r) }) { hit = true }
                }
            }
            return !hit
        }
        return hit
    }

    /// 検査だけ: 写真の × の位置（本文の座標）
    func debugCloseButton(_ a: BlockAttachment) -> UIButton? { (a.board as? PhotoBoard)?.close }
    #endif

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout()
    }

    // MARK: ペースト（長押しメニュー・⌘V）
    //
    // ⚠️ UIPasteboard.general を読むのは、この paste(_:)（標準の編集アクション＝ユーザーがペーストを押した／⌘V を押したときだけ
    // システムが呼ぶ）の中だけ。canPerformAction は hasStrings／hasImages（型だけ）を見るので、ここも許可のダイアログは出ない

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(UIResponderStandardEditActions.paste(_:)) {
            let pb = UIPasteboard.general
            return PasteRule.canPaste(hasString: pb.hasStrings, hasImages: pb.hasImages)
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        let pb = UIPasteboard.general
        switch PasteRule.decide(string: pb.string, imageCount: pb.images?.count ?? 0) {
        case .text(let s):
            onPasteText?(s)
        case .photos:
            onPasteImages?(pb.images ?? [])
        case .none:
            super.paste(sender)
        }
    }
}

// MARK: - 操作口

/// SwiftUI の画面から書く欄を操作する（道具・保存の直前の取り直し・写真）
@MainActor
final class MarkdownEditorController: NSObject, ObservableObject, UITextViewDelegate, PHPickerViewControllerDelegate {
    let textView = MarkdownTextView()
    /// 変わるたび（変換中は呼ばない）
    var onChange: ((String) -> Void)?
    var onError: ((String) -> Void)?
    /// 写真を上げる先（かけらの id と、写真の key に使う written_at）
    var kakeraId = ""
    var photoWrittenAt = ""
    @Published var uploading: String?
    @Published var canUndo = false
    @Published var canRedo = false
    private var pickContinuation: CheckedContinuation<[NSItemProvider], Never>?

    override init() {
        super.init()
        textView.delegate = self
        textView.onPasteText = { [weak self] s in self?.pasteText(s) }
        textView.onPasteImages = { [weak self] imgs in self?.pastePhotos(imgs) }
    }

    func start(markdown: String, cards: LinkCards, placeholder: String, focus: Bool) {
        textView.cards = cards
        textView.placeholder = placeholder
        textView.load(markdown)
        if focus {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.textView.becomeFirstResponder()
                let end = self.textView.textStorage.length
                self.textView.selectedRange = NSRange(location: end, length: 0)
            }
        }
    }

    /// いまの本文（塊を元の行に戻した Markdown）
    var markdown: String { textView.markdown }

    // MARK: UITextViewDelegate

    func textViewDidChange(_ textView: UITextView) {
        refreshUndo()
        self.textView.updatePlaceholder()
        // ⚠️ 変換中は飾りも知らせもしない（確定したときにもう一度呼ばれる）
        guard textView.markedTextRange == nil else { return }
        self.textView.afterChange()
        onChange?(markdown)
    }

    /// 塊を含む範囲を打ち替える・消すときは、塊を戻せるように edit を通す（変換中は触らない）
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard textView.markedTextRange == nil, range.length > 0, !self.textView.blocks(in: range).isEmpty else { return true }
        self.textView.edit(range, with: text, blockify: false)
        return false
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        // 塊の直後にカーソルが来ても、打つ字に添付を持ち越さない
        if textView.typingAttributes[.attachment] != nil { textView.typingAttributes = MarkdownStyler.baseAttributes }
        refreshUndo()
    }

    private func refreshUndo() {
        canUndo = textView.undoManager?.canUndo ?? false
        canRedo = textView.undoManager?.canRedo ?? false
    }

    // MARK: 文字を入れる・囲む（MarkdownTextView.edit を通す＝戻せる・塊は引き継ぐ）

    private func commitMarked() {
        if textView.markedTextRange != nil { textView.unmarkText() }
    }

    private func replace(_ range: NSRange, with s: String, select: NSRange? = nil, blockify: Bool = false) {
        textView.edit(range, with: s, select: select, blockify: blockify)
    }

    private var ns: NSString { textView.textStorage.string as NSString }

    /// 選んだ所（無ければカーソルの所）を mark で囲む。既に囲んであれば外す
    func wrap(_ open: String, _ close: String? = nil) {
        commitMarked()
        let close = close ?? open
        let sel = textView.selectedRange
        let s = ns
        let ol = (open as NSString).length, cl = (close as NSString).length
        if sel.location >= ol, sel.location + sel.length + cl <= s.length,
           s.substring(with: NSRange(location: sel.location - ol, length: ol)) == open,
           s.substring(with: NSRange(location: sel.location + sel.length, length: cl)) == close {
            let inner = s.substring(with: sel)
            replace(NSRange(location: sel.location - ol, length: sel.length + ol + cl), with: inner,
                    select: NSRange(location: sel.location - ol, length: sel.length))
            return
        }
        let inner = s.substring(with: sel)
        replace(sel, with: open + inner + close, select: NSRange(location: sel.location + ol, length: (inner as NSString).length))
    }

    /// 選んだ行（カーソルの行）の頭の記号を付ける・外す。prefix が nil なら番号（1. 2. …）
    func toggleLinePrefix(_ prefix: String?, removing: [String]) {
        commitMarked()
        let s = ns
        let lines = s.lineRange(for: textView.selectedRange)
        var block = s.substring(with: lines)
        let endsWithNewline = block.hasSuffix("\n")
        if endsWithNewline { block.removeLast() }
        let rows = block.components(separatedBy: "\n")
        func strip(_ l: String) -> String {
            for p in removing {
                if let r = l.range(of: p, options: .regularExpression), r.lowerBound == l.startIndex { return String(l[r.upperBound...]) }
            }
            return l
        }
        let target = prefix.map { NSRegularExpression.escapedPattern(for: $0) } ?? #"\d{1,9}[.)] "#
        // 塊（写真・カード）の行には記号を付けない
        let isBlock = { (l: String) in l == "\u{FFFC}" }
        let allHave = rows.filter { !isBlock($0) }.allSatisfy { $0.range(of: "^" + target, options: .regularExpression) != nil }
        let out = rows.enumerated().map { i, l -> String in
            if isBlock(l) { return l }
            let bare = strip(l)
            if allHave { return bare }
            return (prefix ?? "\(i + 1). ") + bare
        }.joined(separator: "\n") + (endsWithNewline ? "\n" : "")
        // 選んだ行のまとまりを選んだままにする（続けて別の記号に切り替えられるように）
        replace(lines, with: out, select: NSRange(location: lines.location, length: (out as NSString).length - (endsWithNewline ? 1 : 0)))
    }

    private static let lineMarks = [#"#{1,6} "#, #"[-*+] "#, #"\d{1,9}[.)] "#, #"> ?"#]

    func heading(_ level: Int) { toggleLinePrefix(String(repeating: "#", count: level) + " ", removing: Self.lineMarks) }
    func bulletList() { toggleLinePrefix("- ", removing: Self.lineMarks) }
    func orderedList() { toggleLinePrefix(nil, removing: Self.lineMarks) }
    func blockquote() { toggleLinePrefix("> ", removing: Self.lineMarks) }

    /// 行として独立させて入れる（区切り線・埋め込みの URL・写真）。カーソルの行が空ならその行に、空でなければ次の行に。
    /// 位置・前後の改行の決め方は BlockInsertRules.plan（App/Core・純関数・単体テストあり）
    func insertBlock(_ block: String) {
        commitMarked()
        let s = ns
        let sel = textView.selectedRange
        let line = s.lineRange(for: NSRange(location: sel.location, length: 0))
        var lineText = s.substring(with: line)
        let hadNewline = lineText.hasSuffix("\n")
        if hadNewline { lineText.removeLast() }
        let plan = BlockInsertRules.plan(lineStart: line.location, lineText: lineText, hadNewline: hadNewline, block: block)
        replace(plan.replace, with: plan.text, select: plan.select, blockify: true)
        // 入れた直後は、入れた絵（写真・カード・埋め込み）が見える位置までスクロールする
        textView.revealBlockBeforeCaret()
    }

    func horizontalRule() { insertBlock("---") }

    /// リンク: 選んだ文字があれば [文字](url)、無ければ URL をそのまま
    func link(_ url: String) {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard MD.isSafeHref(u) else { onError?("http(s) の URL を入れてください"); return }
        commitMarked()
        let sel = textView.selectedRange
        let label = ns.substring(with: sel)
        let text = label.isEmpty ? u : "[\(label)](\(u))"
        replace(sel, with: text, select: NSRange(location: sel.location + (text as NSString).length, length: 0))
    }

    func embed(_ url: String) {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard MD.isSafeHref(u) else { onError?("http(s) の URL を入れてください"); return }
        insertBlock(u)
    }

    func undo() { textView.undoManager?.undo(); textViewDidChange(textView) }
    func redo() { textView.undoManager?.redo(); textViewDidChange(textView) }

    // MARK: 文字のペースト

    /// 長押しメニューの「ペースト」・⌘V で、クリップボードが文字のとき。書式は持ち込まず、選んでいた所に文字だけ入れる
    private func pasteText(_ s: String) {
        commitMarked()
        let sel = textView.selectedRange
        replace(sel, with: s, select: NSRange(location: sel.location + (s as NSString).length, length: 0), blockify: true)
    }

    // MARK: 写真

    func pickPhotos() {
        Task { @MainActor in
            let providers = await withCheckedContinuation { (c: CheckedContinuation<[NSItemProvider], Never>) in
                pickContinuation = c
                var conf = PHPickerConfiguration(photoLibrary: .shared())
                conf.filter = .images
                conf.selectionLimit = 10
                conf.selection = .ordered
                let picker = PHPickerViewController(configuration: conf)
                picker.delegate = self
                guard let top = Self.topViewController() else { c.resume(returning: []); pickContinuation = nil; return }
                top.present(picker, animated: true)
            }
            guard !providers.isEmpty else { return }
            await uploadAndInsert(providers.count) { i in try JPEG.make(from: try await Self.loadImageData(providers[i])) }
        }
    }

    /// 長押しメニューの「ペースト」・⌘V で、クリップボードが画像だけのとき。写真ボタン（pickPhotos）と同じ道（JPEG 化・
    /// EXIF を落とす・アップロード・本文に写真の記法）で入れる。すでに UIImage なので、二重に符号化し直さない
    private func pastePhotos(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        Task { @MainActor in
            await uploadAndInsert(images.count) { i in try JPEG.make(from: images[i]) }
        }
    }

    #if DEBUG
    /// 検査専用: 長押しペースト・写真ボタンと同じ道（uploadAndInsert）を、見本の画像1枚で通す
    /// （場面 editor.pasted-photo・App/Debug/Scenes.swift。「貼った直後」の見え方を撮るため。既定は横長）
    func demoPasteTestPhoto(aspect: CGFloat = 1200.0 / 1600.0) async {
        let size = CGSize(width: 1600, height: 1600 * aspect)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(hex: 0x8A6A46).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(hex: 0xD8C7A8).setFill()
            ctx.fill(CGRect(x: size.width * 0.2, y: size.height * 0.25, width: size.width * 0.6, height: size.height * 0.5))
        }
        await uploadAndInsert(1) { _ in try JPEG.make(from: img) }
    }
    #endif

    /// 写真を1枚ずつ JPEG にしてアップロードし、できた URL を写真の記法で本文に足す（pickPhotos・pastePhotos 共通）
    private func uploadAndInsert(_ count: Int, jpeg jpegAt: @escaping (Int) async throws -> Data) async {
        var lines: [String] = []
        for i in 0..<count {
            uploading = "写真を上げています（\(i + 1)/\(count)）"
            do {
                let jpeg = try await jpegAt(i)
                let n = KakeraBody.photoURLs(markdown).count + lines.count + 1
                #if DEBUG
                if SceneRequest.shared.dryRunUpload {
                    throw APIError.transport("試験のため上げずに止めました")
                }
                #endif
                let url = try await API.shared.uploadPhoto(jpeg: jpeg, kakeraId: kakeraId, writtenAt: photoWrittenAt, n: n)
                lines.append(KakeraBody.photoLine(url))
            } catch {
                onError?("写真を上げられませんでした: \(error.localizedDescription)")
                break
            }
        }
        uploading = nil
        if !lines.isEmpty { insertBlock(lines.joined(separator: "\n")) }
    }

    nonisolated func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        let providers = results.map(\.itemProvider)
        Task { @MainActor in
            picker.dismiss(animated: true)
            pickContinuation?.resume(returning: providers)
            pickContinuation = nil
        }
    }

    /// NSItemProvider（PHPicker・ペーストボードの両方）から画像の生データを読む。DayView の「…」の貼り付けも使う
    static func loadImageData(_ p: NSItemProvider) async throws -> Data {
        try await withCheckedThrowingContinuation { c in
            p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
                if let data { c.resume(returning: data) } else { c.resume(throwing: error ?? APIError.transport("写真を読めませんでした")) }
            }
        }
    }

    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let p = top?.presentedViewController { top = p }
        return top
    }
}

struct MarkdownEditorView: UIViewRepresentable {
    let controller: MarkdownEditorController

    func makeUIView(context: Context) -> MarkdownTextView { controller.textView }
    func updateUIView(_ uiView: MarkdownTextView, context: Context) {}
}

// MARK: - 道具の並び（Web の TOOLBAR と同じ順: 写真・埋め込み | [[ ]]・見出し・太字・取消線・リンク | リスト・引用・区切り線 | 戻す・やり直す）

struct MarkdownToolbar: View {
    @ObservedObject var controller: MarkdownEditorController
    @State private var asking: Ask?
    @State private var url = ""

    enum Ask: String, Identifiable { case link, embed; var id: String { rawValue } }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                tool("photo", "写真") { controller.pickPhotos() }
                tool("play.rectangle", "埋め込み") { url = ""; asking = .embed }
                divider
                textTool("[[ ]]", "言葉のリンク") { controller.wrap("[[", "]]") }
                textTool("H2", "見出し2") { controller.heading(2) }
                textTool("H3", "見出し3") { controller.heading(3) }
                tool("bold", "太字") { controller.wrap("**") }
                tool("strikethrough", "取消線") { controller.wrap("~~") }
                tool("link", "リンク") { url = ""; asking = .link }
                divider
                tool("list.bullet", "箇条書き") { controller.bulletList() }
                tool("list.number", "番号付き") { controller.orderedList() }
                tool("text.quote", "引用") { controller.blockquote() }
                tool("minus", "区切り線") { controller.horizontalRule() }
                divider
                tool("arrow.uturn.backward", "戻す") { controller.undo() }.disabled(!controller.canUndo)
                tool("arrow.uturn.forward", "やり直す") { controller.redo() }.disabled(!controller.canRedo)
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 40)
        .overlay(alignment: .top) { Rule() }
        .overlay(alignment: .bottom) { Rule() }
        #if DEBUG
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { SceneProbe.toolbar = $0 }
        #endif
        .alert(asking == .link ? "リンクの URL" : "埋め込む URL（X・YouTube・Spotify など）", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
            TextField("https://", text: $url)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("やめる", role: .cancel) { asking = nil }
            Button("入れる") {
                if asking == .link { controller.link(url) } else { controller.embed(url) }
                asking = nil
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(width: 1, height: 18).padding(.horizontal, 4)
    }

    private func tool(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .regular)).frame(width: 34, height: 34)
        }
        .buttonStyle(LinkButtonStyle(color: Theme.ink))
        .accessibilityLabel(label)
    }

    private func textTool(_ text: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(Theme.mono(12.5, weight: .medium)).frame(minWidth: 34, minHeight: 34)
        }
        .buttonStyle(LinkButtonStyle(color: Theme.ink))
        .accessibilityLabel(label)
    }
}
