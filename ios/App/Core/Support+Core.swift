import Foundation
import Observation

// Support.swift から、画面に依らない決まり・データの形を分けたもの（中身は元のまま）。
// アプリと Mac の swift test（ios/Package.swift・make unit）の両方がこのファイルをそのまま使う

/// JST 固定の日付と時刻。かけらの written_at は必ず +09:00 付き（サーバの約束・控えのファイル名がずれないように）
enum JST {
    static let timeZone = TimeZone(identifier: "Asia/Tokyo")!

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.locale = Locale(identifier: "ja_JP")
        return c
    }

    private static func formatter(_ format: String, locale: String = "en_US_POSIX") -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: locale)
        f.timeZone = timeZone
        f.dateFormat = format
        return f
    }

    private static let dayFormatter = formatter("yyyy-MM-dd")
    private static let writtenFormatter = formatter("yyyy-MM-dd'T'HH:mm:ssxxx")
    private static let timeFormatter = formatter("HH:mm")
    private static let titleFormatter = formatter("M月d日（E）", locale: "ja_JP")
    private static let shortDateFormatter = formatter("M/d")
    private static let weekdayFormatter = formatter("E", locale: "ja_JP")
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let isoFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// 'YYYY-MM-DD'（JST）
    static func dayKey(_ d: Date) -> String { dayFormatter.string(from: d) }
    static var todayKey: String { dayKey(now) }

    /// いま。リリースでは Date() そのもの。
    /// DEBUG だけ: 場面の台帳（App/Debug/Scenes.swift）が「今日」を固定する（make snap・make shot）。
    /// 時刻を書かなければその日の 21:00 から、固定してからの経過ぶんだけ進む
    static var now: Date {
        #if DEBUG
        if let start = debugNowStart { return start.addingTimeInterval(Date().timeIntervalSince(debugNowSetAt)) }
        #endif
        return Date()
    }

    #if DEBUG
    nonisolated(unsafe) private static var debugNowStart: Date?
    nonisolated(unsafe) private static var debugNowSetAt = Date()

    /// 「今日」を固定する（`YYYY-MM-DD` または `YYYY-MM-DDTHH:mm`）。読めなければ何もしない
    static func fixNow(_ v: String) {
        guard let d = debugStart(v) else { return }
        debugNowStart = d
        debugNowSetAt = Date()
    }

    /// `YYYY-MM-DD[THH:mm]` → その時刻（時刻が無ければ 21:00）
    static func debugStart(_ v: String) -> Date? {
        let parts = v.split(separator: "T", maxSplits: 1).map(String.init)
        guard let first = parts.first, let r = dayRange(first) else { return nil }
        var minutes = 21 * 60
        if parts.count == 2 {
            let hm = parts[1].split(separator: ":").compactMap { Int($0) }
            guard hm.count == 2 else { return nil }
            minutes = hm[0] * 60 + hm[1]
        }
        return r.start.addingTimeInterval(TimeInterval(minutes * 60))
    }
    #endif

    /// その日の JST 0:00 と翌日 0:00
    static func dayRange(_ key: String) -> (start: Date, end: Date)? {
        guard let start = dayFormatter.date(from: key), let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        return (start, end)
    }

    static func shift(_ key: String, days: Int) -> String {
        guard let r = dayRange(key), let d = calendar.date(byAdding: .day, value: days, to: r.start) else { return key }
        return dayKey(d)
    }

    /// written_at の形（+09:00 付き・秒まで）
    static func writtenAt(_ d: Date) -> String { writtenFormatter.string(from: d) }

    /// +09:00 付きも、便りの UTC（ミリ秒つき Z）も読む
    static func parse(_ s: String) -> Date? { isoPlain.date(from: s) ?? isoFraction.date(from: s) }

    static func time(_ d: Date) -> String { timeFormatter.string(from: d) }
    /// 「11/20」（別の日の写真に添える）
    static func shortDate(_ d: Date) -> String { shortDateFormatter.string(from: d) }
    static func title(_ key: String) -> String { dayRange(key).map { titleFormatter.string(from: $0.start) } ?? key }
    /// 上の帯の日付「11/28」と曜日「土」
    static func navDate(_ key: String) -> String { dayRange(key).map { shortDateFormatter.string(from: $0.start) } ?? key }
    static func weekday(_ key: String) -> String { dayRange(key).map { weekdayFormatter.string(from: $0.start) } ?? "" }
}

/// ULID（Crockford Base32・26文字）。かけらの id は端末で採番する（Web 版の src/lib/ulid.ts と同じ形）
enum ULID {
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    static func make(_ date: Date = Date()) -> String {
        var ms = UInt64(max(0, date.timeIntervalSince1970 * 1000))
        var time = [Character](repeating: "0", count: 10)
        for i in stride(from: 9, through: 0, by: -1) {
            time[i] = alphabet[Int(ms % 32)]
            ms /= 32
        }
        var rng = SystemRandomNumberGenerator()
        let random = (0..<16).map { _ in alphabet[Int(rng.next(upperBound: UInt8(32)))] }
        return String(time + random)
    }
}

/// 本文（Markdown のまま）の読み方。写真は Web 版と同じ `![](/api/photo/...)` だけの行
enum KakeraBody {
    private static let imageLine = try! NSRegularExpression(pattern: #"^!\[[^\]\n]*\]\(([^)\s]+)(?: "[^"\n]*")?\)$"#)

    /// 写真の行の URL（本文の順）
    static func photoURLs(_ body: String) -> [String] {
        body.split(separator: "\n", omittingEmptySubsequences: false).compactMap { photoURL(in: String($0)) }
    }

    static func photoURL(in line: String) -> String? {
        let ns = line as NSString
        guard let m = imageLine.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    /// 写真の行を除いた文字（一覧の見出し用）
    static func text(_ body: String) -> String {
        body.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { photoURL(in: String($0)) == nil }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 写真の記法（Web 版の k-editor と同じ `![](url)`・1枚1行）
    static func photoLine(_ url: String) -> String { "![](\(url))" }

    /// 本文の末尾に写真の行を足す（前の行とは改行で分ける）
    static func appendingPhotos(_ body: String, _ urls: [String]) -> String {
        guard !urls.isEmpty else { return body }
        let lines = urls.map(photoLine).joined(separator: "\n")
        let head = body.trimmingCharacters(in: .newlines)
        return head.isEmpty ? lines + "\n" : head + "\n" + lines + "\n"
    }
}

/// 「かけらにした」印（端末の中だけ・アプリを開き直しても残る）。
/// 写真は PHAsset の localIdentifier、記事は便りの item id（第一弾と同じ鍵。港の tayori の external_id `item:<id>` から引く）、
/// それ以外の港の材料と行った場所は「出どころ|id」の文字列
@Observable
final class UsedMarks {
    static let shared = UsedMarks()

    private static let photoKey = "usedPhotoAssets"
    private static let itemKey = "usedTayoriItems"
    private static let materialKey = "usedMaterials"
    private let defaults: UserDefaults

    private(set) var photos: Set<String>
    private(set) var items: Set<Int>
    private(set) var materials: Set<String>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        photos = Set(defaults.stringArray(forKey: Self.photoKey) ?? [])
        items = Set((defaults.array(forKey: Self.itemKey) as? [Int]) ?? [])
        materials = Set(defaults.stringArray(forKey: Self.materialKey) ?? [])
    }

    func isUsed(_ m: Material) -> Bool {
        if let id = m.tayoriItemID { return items.contains(id) }
        return materials.contains(m.markKey)
    }

    func markMaterial(_ key: String) {
        materials.insert(key)
        defaults.set(Array(materials), forKey: Self.materialKey)
    }

    func markPhotos(_ ids: [String]) {
        photos.formUnion(ids)
        defaults.set(Array(photos), forKey: Self.photoKey)
    }

    func markItem(_ id: Int) {
        items.insert(id)
        defaults.set(Array(items), forKey: Self.itemKey)
    }
}
