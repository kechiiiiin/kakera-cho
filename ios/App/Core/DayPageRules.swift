import CoreLocation
import Foundation
import Photos

// DayPage.swift から、画面に依らない決まり・データの形を分けたもの（中身は元のまま）。
// アプリと Mac の swift test（ios/Package.swift・make unit）の両方がこのファイルをそのまま使う

/// 行った場所（D1 の place・Web の Place と同じ形）。座標は端末でジオコーディングしたもの（取れなければ nil）
struct Basho: Codable, Identifiable, Hashable {
    let id: String
    /// ISO8601（+09:00 付き）
    var at: String
    var name: String
    var lat: Double?
    var lng: Double?
    /// manual（手入力）| visit（訪問の自動検出・段階5）
    var source: String
    var createdAt: String
    var updatedAt: String

    var atDate: Date { JST.parse(at) ?? .distantPast }

    /// 自動記録（source=visit）で、名前が住所の形（施設名が付いていない）かどうか。
    /// 「丁目」「番地」を含む／末尾が番地の形（数字-数字）／取れなかったときの既定名「訪れた場所」のいずれか。
    /// 手入力（manual）はいつも false（名前が住所の形でも一覧・地図とも今までどおり出す）。
    /// 啓輔さん「名前のつかないような場所は地図上に記録されるだけで充分」（2026-11-29）
    static func isAddressOnly(name: String, source: String) -> Bool {
        guard source == "visit" else { return false }
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n == Houmon.fallbackName { return true }
        if n.contains("丁目") || n.contains("番地") { return true }
        return n.range(of: #"[0-9]+-[0-9]+$"#, options: .regularExpression) != nil
    }
}

/// 一覧の写真（端末のライブラリから毎回読む・上げない）。別の日に撮って足した写真は shownAt をこの日の同じ時刻に置く
struct TimelinePhoto: Hashable {
    let asset: PHAsset
    /// 一覧で並べる時刻（その日に撮った写真は撮影時刻そのもの）
    let shownAt: Date
    /// 別の日に撮って「写真を追加」で足した（端末の UserDefaults の印）
    let added: Bool

    var ref: String { asset.localIdentifier }
    var takenAt: Date? { asset.creationDate }
    /// 撮った位置（段階4の地図で使う）
    var location: CLLocation? {
        guard let l = asset.location, CLLocationCoordinate2DIsValid(l.coordinate),
              !(l.coordinate.latitude == 0 && l.coordinate.longitude == 0) else { return nil }
        return l
    }
}

/// 一覧の予定（その日に表示する時刻つき）
struct TimelineYotei: Hashable {
    let yotei: Yotei
    /// 一覧で並べる時刻（終日・前日から続く予定はその日の 0:00）
    let shownAt: Date
    /// 「10:00〜11:30」「終日」「前日から〜01:30」
    let rangeLabel: String

    var ref: String { yotei.ref }
}

/// 写真に紐づいたコメント（かけら）。写真の「まとまり」のすぐ下に出す（紐づけの鍵は PhotoComments.key）
struct PhotoComment: Hashable {
    let kakera: Kakera
    /// 紐づく写真（TimelinePhoto.ref）と、その写真の一覧での時刻
    let photoRef: String
    let shownAt: Date
}

/// 写真に付けるコメント（かけら）の決まり。紐づけは材料と同じ D1 の kakera_material（material_ref = 「photo|端末の写真の localIdentifier」）。
/// localIdentifier は日をまたいでも同じ写真なら同じ値（別の日から足した写真も同じ鍵）
enum PhotoComments {
    static let source = "photo"
    static func key(_ photoRef: String) -> String { "\(source)|\(photoRef)" }
    /// 写真に付けるコメントの時刻: 一覧での写真の時刻（撮影時刻。別の日から足した写真はこの日の同じ時刻）
    static func commentAt(_ p: TimelinePhoto) -> Date { p.shownAt }
}

/// きょうの一覧の一行（段階1はかけらと場所、段階2で写真、段階3で予定、2026-11-30 に港の材料とそのコメント）
enum TimelineItem: Identifiable, Hashable {
    case yotei(TimelineYotei)
    case basho(Basho)
    case material(TimelineMaterial)
    case photo(TimelinePhoto)
    case kakera(Kakera)
    /// 材料に紐づいたかけら（材料の行のすぐ下に出す。段と並びは材料に付いていく）
    case comment(TimelineComment)
    /// 写真に紐づいたかけら（merge が写真の直後に置き、rows が写真のまとまりのすぐ下へ寄せる）
    case photoComment(PhotoComment)

    var id: String {
        switch self {
        case .kakera(let k): return "kakera-\(k.id)"
        case .basho(let b): return "basho-\(b.id)"
        case .photo(let p): return "photo-\(p.ref)"
        case .yotei(let y): return "yotei-\(y.ref)"
        case .material(let m): return "material-\(m.ref)"
        case .comment(let c): return "comment-\(c.kakera.id)"
        case .photoComment(let c): return "photocomment-\(c.kakera.id)"
        }
    }

    var date: Date {
        switch self {
        case .kakera(let k): return k.writtenDate
        case .basho(let b): return b.atDate
        case .photo(let p): return p.shownAt
        case .yotei(let y): return y.shownAt
        case .material(let m): return m.shownAt
        case .comment(let c): return c.parent.shownAt // 段は材料に付いていく（かけら自身の時刻は timeLabel）
        case .photoComment(let c): return c.shownAt
        }
    }

    /// 終日の予定・終日の材料（一覧の先頭・時刻欄は「終日」）。材料のコメントは材料に付いていく
    var isAllDay: Bool {
        switch self {
        case .yotei(let y): return y.yotei.isAllDay
        case .material(let m): return m.isAllDay
        case .comment(let c): return c.parent.isAllDay
        default: return false
        }
    }

    /// 時刻欄の文字（読み上げ用。材料のコメントはかけら自身の時刻）
    var timeLabel: String {
        if case .comment(let c) = self { return JST.time(c.kakera.writtenDate) }
        if case .photoComment(let c) = self { return JST.time(c.kakera.writtenDate) }
        return isAllDay ? "終日" : JST.time(date)
    }

    /// 同じ時刻（分まで同じ）のときの並び: 予定(0)→場所(1)→材料(2)→写真(3)→かけら(4)。コメントは merge で材料の直後に差し込む
    var kindRank: Int {
        switch self {
        case .yotei: return 0
        case .basho: return 1
        case .material, .comment: return 2
        case .photo, .photoComment: return 3
        case .kakera: return 4
        }
    }

    /// 同じ時刻・同じ種類のときの並び（かけら・場所は ULID なので作った順）
    var sortKey: String {
        switch self {
        case .kakera(let k): return k.id
        case .basho(let b): return b.id
        case .photo(let p): return p.ref
        case .yotei(let y): return y.ref
        case .material(let m): return MaterialTimeline.sortKey(m)
        case .comment(let c): return MaterialTimeline.sortKey(c.parent) + "|" + c.kakera.id
        case .photoComment(let c): return c.photoRef + "|" + c.kakera.id
        }
    }

    /// 並べ順の比較。終日の予定が先頭。あとは画面に出す時刻（分）で比べ、同じ分なら種類の順、その中は秒まで含めた時刻、最後に id
    static func ordered(_ a: TimelineItem, _ b: TimelineItem) -> Bool {
        if a.isAllDay != b.isAllDay { return a.isAllDay }
        let ma = (a.date.timeIntervalSince1970 / 60).rounded(.down), mb = (b.date.timeIntervalSince1970 / 60).rounded(.down)
        if ma != mb { return ma < mb }
        if a.kindRank != b.kindRank { return a.kindRank < b.kindRank }
        if a.date != b.date { return a.date < b.date }
        return a.sortKey < b.sortKey
    }
}

enum DayPage {
    /// かけら・場所・写真を時刻順に1本にする（同じ分は 予定→場所→写真→かけら）。
    /// 名前が住所の形の自動記録（Basho.isAddressOnly）は一覧に出さない（地図には小さな点で残す・DayView 側）
    /// 港の材料（MaterialTimeline.items で作ったもの）も時刻の位置に混ぜ、材料に紐づいたかけら（links: かけらの id → 材料の鍵）は
    /// その材料の行のすぐ下に寄せる（書いた順）。紐づいた材料が一覧に無い（外した・港が読めない）かけらは、ふつうのかけらとして自分の時刻に出す
    static func merge(kakera: [Kakera], basho: [Basho], photos: [TimelinePhoto] = [], yotei: [TimelineYotei] = [],
                      materials: [TimelineMaterial] = [], links: [String: String] = [:]) -> [TimelineItem] {
        let shown = basho.filter { !Basho.isAddressOnly(name: $0.name, source: $0.source) }
        let refs = Set(materials.map(\.ref))
        let photoKeys = Dictionary(photos.map { (PhotoComments.key($0.ref), $0) }, uniquingKeysWith: { a, _ in a })
        var notes: [String: [Kakera]] = [:]
        var photoNotes: [String: [Kakera]] = [:]
        var plain: [Kakera] = []
        for k in kakera {
            if let r = links[k.id], refs.contains(r) { notes[r, default: []].append(k) }
            else if let r = links[k.id], photoKeys[r] != nil { photoNotes[r, default: []].append(k) }
            else { plain.append(k) }
        }
        let base = (yotei.map(TimelineItem.yotei) + plain.map(TimelineItem.kakera) + shown.map(TimelineItem.basho)
                    + materials.map(TimelineItem.material) + photos.map(TimelineItem.photo))
            .sorted(by: TimelineItem.ordered)
        guard !notes.isEmpty || !photoNotes.isEmpty else { return base }
        func byWritten(_ ks: [Kakera]) -> [Kakera] { ks.sorted { ($0.writtenDate, $0.id) < ($1.writtenDate, $1.id) } }
        return base.flatMap { item -> [TimelineItem] in
            switch item {
            case .material(let m):
                guard let ks = notes[m.ref] else { return [item] }
                return [item] + byWritten(ks).map { .comment(TimelineComment(kakera: $0, parent: m)) }
            case .photo(let p):
                guard let ks = photoNotes[PhotoComments.key(p.ref)] else { return [item] }
                return [item] + byWritten(ks).map { .photoComment(PhotoComment(kakera: $0, photoRef: p.ref, shownAt: p.shownAt)) }
            default:
                return [item]
            }
        }
    }

    /// その日の一覧に出す予定（外した印のある回を除く）
    static func yotei(_ events: [Yotei], on day: String, hidden: Set<String>) -> [TimelineYotei] {
        events.filter { !hidden.contains($0.ref) }.map {
            TimelineYotei(yotei: $0, shownAt: $0.shownAt(on: day), rangeLabel: $0.rangeLabel(on: day))
        }
    }

    /// 別の日に撮った写真を、この日の同じ時刻（JST の時・分・秒）に置く
    static func shownAt(taken: Date, on day: String) -> Date {
        guard let r = JST.dayRange(day), let takenDay = JST.dayRange(JST.dayKey(taken)) else { return taken }
        return r.start.addingTimeInterval(taken.timeIntervalSince(takenDay.start))
    }

    /// 一覧に出す写真の参照: その日に撮ったもの（外した印のあるものを除く）＋足したもの（重なりは1回）
    static func photoRefs(dayRefs: [String], hidden: Set<String>, added: [String]) -> (own: [String], added: [String]) {
        let own = dayRefs.filter { !hidden.contains($0) }
        let ownSet = Set(dayRefs)
        var seen = Set<String>()
        let extra = added.filter { !ownSet.contains($0) && seen.insert($0).inserted }
        return (own, extra)
    }

    /// 入力欄の時刻の初期値: 今日なら今。過去の日は最後の項目の1分後（その日を越えるなら越えない所まで）、項目が無ければ 12:00
    static func defaultEntryDate(day: String, items: [TimelineItem], now: Date = JST.now) -> Date {
        guard let r = JST.dayRange(day), day < JST.dayKey(now) else { return now }
        if let last = items.map(\.date).max() {
            let next = last.addingTimeInterval(60)
            return next < r.end ? next : r.end.addingTimeInterval(-60)
        }
        return r.start.addingTimeInterval(12 * 3600)
    }

    /// 選べる時刻（その日の 0:00〜23:59。今日なら今まで）
    static func entryRange(day: String, now: Date = JST.now) -> ClosedRange<Date> {
        guard let r = JST.dayRange(day) else { return now...now }
        let upper = min(r.end.addingTimeInterval(-60), now)
        return r.start...max(r.start, upper)
    }
}

// MARK: - きょうの一覧（時の段・C 丸「時間の帳」）

/// 時の段の一行: 一つの項目か、写真の「まとまり」（2026-11-29「写真をもっと大きく」）
enum HourRow: Identifiable, Hashable {
    case item(TimelineItem)
    case photos([TimelinePhoto])

    var id: String {
        switch self {
        case .item(let i): return i.id
        case .photos(let ps): return "photos-\(ps.first?.ref ?? "")"
        }
    }

    var date: Date {
        switch self {
        case .item(let i): return i.date
        case .photos(let ps): return ps.first?.shownAt ?? .distantPast
        }
    }

    /// 時刻の全体（「08:40」「終日」）。まとまりは最初の1枚の時刻。画面には時と分に分けて出し、読み上げと UI テストはこちらで探す
    var timeLabel: String {
        switch self {
        case .item(let i): return i.timeLabel
        case .photos: return JST.time(date)
        }
    }

    /// 行の左の分（「40」）。終日の予定・材料と、材料の下のコメントは空
    var minuteLabel: String {
        if case .item(let i) = self, i.isAllDay { return "" }
        if case .item(.comment) = self { return "" }
        if case .item(.photoComment) = self { return "" }
        return String(JST.time(date).suffix(2))
    }

    /// 段の見出し（「08」「終日」）。まとまりは最初の1枚の時刻で段が決まる（段をまたいでまとまることもある。
    /// 例: 11:58 と 12:02 が1つのまとまりなら「11」の段に1行）
    var hourLabel: String {
        if case .item(let i) = self, i.isAllDay { return "終日" }
        return String(JST.time(date).prefix(2))
    }
}

/// 時（「08」・終日は「終日」）ごとの段
struct HourBlock: Identifiable, Hashable {
    let label: String
    var rows: [HourRow]
    var id: String { label }
}

/// 段を一本に並べた一行（LazyVStack の直の子）。id は日・時・行で作る（同じ予定の回は日をまたいでも行の id が同じなので、
/// 日を移ったとき前の日の行の姿が残らないように）
struct HourLine: Identifiable {
    let id: String
    /// 段の最初の行だけ時を出す
    let hour: String?
    let row: HourRow
    let first: Bool
    let last: Bool
}

extension DayPage {
    static func lines(_ blocks: [HourBlock], day: String) -> [HourLine] {
        blocks.flatMap { b in
            b.rows.enumerated().map { i, r in
                HourLine(id: "\(day)|\(b.label)|\(r.id)", hour: i == 0 ? b.label : nil, row: r,
                         first: i == 0, last: i == b.rows.count - 1)
            }
        }
    }

    /// 同じ「まとまり」にする決まり（2026-11-29「写真をもっと大きく」）: 直前の写真との間が10分以内 かつ
    /// 撮影位置が150m以内（どちらかに位置が無ければ時間だけで判断）。PHAsset が無くてもテストできるよう素のデータで受ける
    static func samePhotoGroup(prevAt: Date, prevLocation: CLLocation?, at: Date, location: CLLocation?) -> Bool {
        guard abs(at.timeIntervalSince(prevAt)) <= 10 * 60 else { return false }
        guard let prevLocation, let location else { return true }
        return prevLocation.distance(from: location) <= 150
    }

    /// 続けて並ぶ写真を「まとまり」にした一覧（時の段に分ける前）。間にかけら・予定などが挟まれば分ける
    /// （時刻の順を崩さない。今の「同じ時の中で続けて撮った分を横に並べる」を置き換えた）
    static func rows(_ items: [TimelineItem]) -> [HourRow] {
        var rows: [HourRow] = []
        // 写真のコメントは、その写真が入っているまとまりが閉じるまで取っておき、まとまりのすぐ下に並べる（間に挟まっても分けない）
        var pending: [HourRow] = []
        func flush() { rows += pending; pending = [] }
        for item in items {
            if case .photoComment = item {
                pending.append(.item(item))
            } else if case .photo(let p) = item, case .photos(let ps)? = rows.last, let last = ps.last,
                      samePhotoGroup(prevAt: last.shownAt, prevLocation: last.location, at: p.shownAt, location: p.location) {
                rows[rows.count - 1] = .photos(ps + [p])
            } else if case .photo(let p) = item {
                flush()
                rows.append(.photos([p]))
            } else {
                flush()
                rows.append(.item(item))
            }
        }
        flush()
        return rows
    }

    /// 並べた一覧を時ごとの段にする。終日の予定は先頭の「終日」の段。まとまりは最初の1枚の時刻で段が決まる
    static func hours(_ items: [TimelineItem]) -> [HourBlock] {
        var blocks: [HourBlock] = []
        for row in rows(items) {
            // 写真のコメントはまとまりの段に付いていく（まとまりが段をまたいでも離れない）
            if case .item(.photoComment) = row, !blocks.isEmpty {
                blocks[blocks.count - 1].rows.append(row)
                continue
            }
            let label = row.hourLabel
            if blocks.last?.label != label { blocks.append(HourBlock(label: label, rows: [])) }
            blocks[blocks.count - 1].rows.append(row)
        }
        return blocks
    }
}
