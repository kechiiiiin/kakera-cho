import CoreLocation
import EventKit
import Foundation

// Yotei.swift から、画面に依らない決まり・データの形を分けたもの（中身は元のまま）。
// アプリと Mac の swift test（ios/Package.swift・make unit）の両方がこのファイルをそのまま使う

/// 予定の一回分（繰り返し予定は回ごとに別の行）
struct Yotei: Hashable {
    /// 外す印の ref:「eventIdentifier|その回の開始日時（+09:00）」。繰り返し予定は全回で eventIdentifier が同じなので回の開始で分ける
    let ref: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    /// 場所の文字（無ければ nil）
    let locationName: String?
    /// 予定の位置（structuredLocation.geoLocation・段階4の地図で使う）
    let location: CLLocation?

    static func ref(eventIdentifier: String, start: Date) -> String { "\(eventIdentifier)|\(JST.writtenAt(start))" }

    /// その日にかかる分（日をまたぐ予定は、その日の 0:00〜24:00 に切る）
    func clipped(to day: String) -> (start: Date, end: Date, fromBefore: Bool, toAfter: Bool) {
        guard let r = JST.dayRange(day) else { return (start, end, false, false) }
        return (max(start, r.start), min(end, r.end), start < r.start, end > r.end)
    }

    /// 一覧の時刻（終日は その日の 0:00、日をまたいで前から続く予定も 0:00）
    func shownAt(on day: String) -> Date { isAllDay ? (JST.dayRange(day)?.start ?? start) : clipped(to: day).start }

    /// 「10:00〜11:30」。日をまたぐなら「前日から〜01:30」「22:00〜翌日まで」
    func rangeLabel(on day: String) -> String {
        if isAllDay { return "終日" }
        let c = clipped(to: day)
        let from = c.fromBefore ? "前日から" : JST.time(c.start)
        let to = c.toAfter ? "翌日まで" : JST.time(c.end)
        return "\(from)〜\(to)"
    }

    /// 1日のページの行の下の小さな字（始まりは行の左の時・分にあるので、終わりだけ）: 「14:00まで」「翌日まで」「前日から・01:30まで」。終日は nil
    func untilLabel(on day: String) -> String? {
        if isAllDay { return nil }
        let c = clipped(to: day)
        let to = c.toAfter ? "翌日まで" : "\(JST.time(c.end))まで"
        return c.fromBefore ? "前日から・\(to)" : to
    }
}
